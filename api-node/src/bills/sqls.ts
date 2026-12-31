import type { PoolClient } from 'pg'
import type { Range } from '../common/schemas.ts'
import { photoNameSql } from '../common/sqls.ts'
import type { BusinessDb } from '../database/db.ts'
import type { Bill, Business, Item, Line, NewBill } from './service.ts'

/** What a line keeps of its product p; nothing when it has none. */
const productSql = `jsonb_strip_nulls(jsonb_build_object(
  'productId', p.id, 'code', p.code, 'size', nullif(p.size, ''), 'photoKey', p.photo_key))`

export async function getBusiness(db: BusinessDb) {
  const { rows } = await db.query(
    `select name, address, phone, pan, vat_registered as "vatRegistered", bill_hides as "billHides", ${photoNameSql('business')} as photo,
       (select count(*) from public.business o where o.owner_id = business.owner_id) > 1 as "ownsSeveral"
     from public.business where id = $1`,
    [db.businessId],
  )
  return rows[0]
}

export async function updateBusiness(db: BusinessDb, { name, address, phone, pan, vatRegistered, billHides }: Business) {
  await db.query(
    `update public.business set name = $1, address = $2, phone = $3, pan = $4, vat_registered = $5,
       bill_hides = coalesce($6, bill_hides) where id = $7`,
    [name.trim(), address.trim(), phone.trim(), pan, vatRegistered, billHides, db.businessId],
  )
}

export async function isToday(tx: PoolClient, date: string) {
  const { rows } = await tx.query(`select $1::date = (now() at time zone 'Asia/Kathmandu')::date as today`, [date])
  return rows[0].today as boolean
}

export async function lockBusiness(tx: PoolClient, id: number) {
  const { rows } = await tx.query('select * from public.business where id = $1 for update', [id])
  return rows[0]
}

/** In SQL, because amount is numeric. */
export async function isMore(tx: PoolClient, amount: string, than: number) {
  const { rows } = await tx.query('select $1::numeric > $2::numeric as more', [amount, than])
  return rows[0].more as boolean
}

export async function insertBill(
  tx: PoolClient,
  bill: NewBill & {
    projectId: string | null
    partyId: number
    items: Item[]
    subtotal: string
    fiscalYear: string
    seller: Bill['seller']
    vatRate: number
  },
) {
  const { rows } = await tx.query(
    `insert into bills (id, project_id, party_id, fiscal_year, number, bill_date, bs_date, seller,
       customer_name, customer_address, customer_pan, items, subtotal, discount, vat_rate)
     select $1, $2, p.id, $3, (select coalesce(max(number), 0) + 1 from bills where fiscal_year = $3), $4, $5,
       $6, p.name, $7, $8, $9, $10, $11, $12
     from parties p where p.id = $13
     returning fiscal_year || '-' || number as number, total`,
    [
      bill.id,
      bill.projectId,
      bill.fiscalYear,
      bill.date,
      bill.bsDate,
      bill.seller,
      bill.customerAddress.trim(),
      bill.customerPan,
      JSON.stringify(bill.items), // pg would send an array as a Postgres array, not as JSON
      bill.subtotal,
      bill.discount,
      bill.vatRate,
      bill.partyId,
    ],
  )
  return rows[0] as { number: string; total: string } // total is numeric, so a string
}

export async function insertSale(
  tx: PoolClient,
  sale: { id: string; partyId: number; projectId: string | null; amount: string; settled: number; date: string; note: string },
) {
  await tx.query(
    `insert into entries (id, party_id, kind, amount, settled, entry_date, note, project_id)
     values ($1, $2, 'sale', $3, $4, $5, $6, $7)`,
    [sale.id, sale.partyId, sale.amount, sale.settled, sale.date, sale.note, sale.projectId],
  )
}

export async function setEntry(tx: PoolClient, id: string, entryId: string) {
  await tx.query('update bills set entry_id = $2 where id = $1', [id, entryId])
}

export async function lockCustomerOf(tx: PoolClient, projectId: string) {
  await tx.query('select 1 from parties where id = (select party_id from projects where id = $1) for update', [
    projectId,
  ])
}

/** Undefined when nothing has this id yet. same is false when it is a different one. */
export async function findSavedOfProject(tx: PoolClient, projectId: string, bill: NewBill) {
  const { rows } = await tx.query(
    `select (project_id, discount, customer_address, customer_pan)
       is not distinct from ($2::uuid, round($3::numeric, 2), $4::text, $5::text) as same
     from bills where id = $1`,
    [bill.id, projectId, bill.discount, bill.customerAddress.trim(), bill.customerPan],
  )
  return rows[0]
}

export async function lockProductsOf(tx: PoolClient, projectId: string) {
  await tx.query(
    `select 1 from products where id in (select product_id from project_items where project_id = $1)
     order by id for share`,
    [projectId],
  )
}

export async function linesOfProject(tx: PoolClient, projectId: string) {
  const { rows } = await tx.query(
    `select jsonb_agg(
         jsonb_build_object('name', i.name, 'quantity', i.quantity, 'price', i.price, 'amount', i.amount)
         || ${productSql}
         -- The size he agreed with the customer comes before the product's own.
         || jsonb_strip_nulls(jsonb_build_object('size', nullif(i.size, ''))) order by i.position
       ) as items, coalesce(sum(i.amount), 0) as subtotal
     from project_items i left join products p on p.id = i.product_id where i.project_id = $1`,
    [projectId],
  )
  return rows[0]
}

/** The part of the total that is not in the customer's balance yet. Negative when more was sold. */
export async function unsoldPart(tx: PoolClient, projectId: string, total: string) {
  const { rows } = await tx.query(
    `select $2::numeric - coalesce(sum(amount), 0) as unsold
     from entries where project_id = $1 and kind = 'sale' and voided_at is null`,
    [projectId, total],
  )
  return rows[0].unsold as string
}

export async function lockProducts(tx: PoolClient, ids: number[]) {
  const { rows } = await tx.query('select code from products where id = any($1::int[]) order by id for update', [
    ids,
  ])
  return rows
}

export async function priceLines(tx: PoolClient, items: Line[]) {
  const { rows } = await tx.query(
    `select jsonb_agg(
         jsonb_build_object('name', coalesce(p.name, x.name), 'quantity', x.quantity,
           'price', round(x.price, 2), 'amount', round(x.quantity * round(x.price, 2), 2))
         || ${productSql} order by x.position
       ) as items, sum(round(x.quantity * round(x.price, 2), 2)) as subtotal
     from unnest($1::int[], $2::text[], $3::int[], $4::numeric[])
       with ordinality as x(product_id, name, quantity, price, position)
     left join products p on p.id = x.product_id`,
    [
      items.map((i) => i.productId ?? null),
      items.map((i) => i.name?.trim() ?? null),
      items.map((i) => i.quantity),
      items.map((i) => i.price),
    ],
  )
  return rows[0] as { items: Item[]; subtotal: string }
}

/** Undefined when nothing has this id yet. same is false when it is a different one. */
export async function findSavedDirect(tx: PoolClient, partyId: number, settled: number, projectId: string | null, bill: NewBill) {
  const { rows } = await tx.query(
    `select b.items, (b.party_id, b.discount, b.customer_address, b.customer_pan, coalesce(a.amount, e.settled), b.project_id) is not distinct from
       ($2::int, round($3::numeric, 2), $4::text, $5::text, round($6::numeric, 2), $7::uuid) as same
     from bills b left join entries e on e.id = b.entry_id
       left join entries a on a.id = b.id -- the advance of a project started with the bill
     where b.id = $1`,
    [bill.id, partyId, bill.discount, bill.customerAddress.trim(), bill.customerPan, settled, projectId],
  )
  return rows[0]
}

export async function lockProjectOf(tx: PoolClient, id: string) {
  await tx.query('select 1 from projects where id = (select project_id from bills where id = $1) for update', [id])
}

export async function voidBill(tx: PoolClient, id: string) {
  const { rows } = await tx.query(
    'update bills set voided_at = coalesce(voided_at, now()) where id = $1 returning entry_id',
    [id],
  )
  return rows[0]
}

export async function voidMovesOf(tx: PoolClient, id: string) {
  await tx.query('update product_moves set voided_at = coalesce(voided_at, now()) where bill_id = $1', [id])
}

export async function sumBills(db: BusinessDb, { from, to }: Range) {
  const { rows } = await db.query(
    `select count(*)::int as count, coalesce(sum(total), 0)::float8 as total, coalesce(sum(vat), 0)::float8 as vat
     from bills where bill_date between $1 and $2 and voided_at is null`,
    [from, to],
  )
  return rows[0]
}

export async function listBills(db: BusinessDb, { from, to }: Range) {
  const { rows } = await db.query(
    `select b.id, b.fiscal_year || '-' || b.number as number, b.bill_date as date, b.bs_date as "bsDate",
       b.customer_name as "customerName", b.customer_pan as "customerPan", b.subtotal::float8 as subtotal,
       b.discount::float8 as discount, b.vat::float8 as vat, b.total::float8 as total, b.voided_at is not null as voided,
       b.project_id as "projectId", p.name as "projectName"
     from bills b left join projects p on p.id = b.project_id
     where b.bill_date between $1 and $2
     order by b.bill_date desc, b.number desc`,
    [from, to],
  )
  return rows
}

/** Undefined when there is no such bill. */
export async function getBill(db: BusinessDb, id: string): Promise<Bill | undefined> {
  const { rows } = await db.query(
    `select id, fiscal_year || '-' || number as number, bill_date as date, bs_date as "bsDate", seller, customer_name as "customerName",
       customer_address as "customerAddress", customer_pan as "customerPan", items, subtotal::float8 as subtotal,
       discount::float8 as discount, vat_rate::float8 as "vatRate", vat::float8 as vat, total::float8 as total,
       voided_at is not null as voided
     from bills where id = $1`,
    [id],
  )
  return rows[0]
}
