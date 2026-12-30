import { randomUUID } from 'node:crypto'
import type { Range } from '../common/schemas.ts'
import type { PoolClient } from 'pg'
import { hasBill, photoNameSql } from '../common/sql.ts'
import { Refused, refusal, transaction, type Db } from '../database/db.ts'
import { deliverBilled } from '../products/service.ts'

export type Business = { name: string; address: string; phone: string; pan: string; vatRegistered: boolean }
export type NewBill = {
  id: string
  date: string
  /** The same day in the Nepali calendar, which only the app can work out. */
  bsDate: string
  discount: number
  customerAddress: string
  customerPan: string
}
/** A line is a product from stock, or something else with just a name, such as a repair. */
export type Line = { productId?: number; name?: string; quantity: number; price: number }
/** settled is the part paid on the spot. */
export type DirectBill = NewBill & { partyId: number; items: Line[]; settled: number }
type Item = {
  name: string
  quantity: number
  price: number
  amount: number
  productId?: number
  code?: string
  size?: string
  /** The product's photo on the day of the bill. A replaced photo stays in the bucket, so it always prints the same. */
  photoKey?: string
}
export type Bill = {
  id: string
  /** The fiscal year and a count, such as 2083/84-7. */
  number: string
  date: string
  bsDate: string
  seller: Omit<Business, 'vatRegistered'>
  customerName: string
  customerAddress: string
  customerPan: string
  items: Item[]
  subtotal: number
  discount: number
  vatRate: number
  vat: number
  total: number
  voided: boolean
}

const vatRate = 13

/** What a line keeps of its product p; nothing when it has none. */
const productSql = `jsonb_strip_nulls(jsonb_build_object(
  'productId', p.id, 'code', p.code, 'size', nullif(p.size, ''), 'photoKey', p.photo_key))`

export async function getBusiness(db: Db) {
  const { rows } = await db.query(
    `select name, address, phone, pan, vat_registered as "vatRegistered", ${photoNameSql('business')} as photo
     from business`,
  )
  return { ...rows[0], vatRate }
}

export async function saveBusiness(db: Db, { name, address, phone, pan, vatRegistered }: Business) {
  await db.query('update business set name = $1, address = $2, phone = $3, pan = $4, vat_registered = $5', [
    name.trim(),
    address.trim(),
    phone.trim(),
    pan,
    vatRegistered,
  ])
  return getBusiness(db)
}

/** The Nepali fiscal year starts with the fourth month, Shrawan. */
function fiscalYear(bsDate: string) {
  const [year, month] = bsDate.split('-').map(Number)
  const start = month >= 4 ? year : year - 1
  return `${start}/${String((start + 1) % 100).padStart(2, '0')}`
}

/** Numbers and saves the bill. Returns its number and total, or an error code. */
async function insertBill(
  tx: PoolClient,
  bill: NewBill,
  from: { projectId: string | null; partyId: number; items: Item[]; subtotal: string },
) {
  // Bills are numbered in order, so they cannot be dated back. The two years differ by 56 or 57.
  const yearGap = Number(bill.bsDate.slice(0, 4)) - Number(bill.date.slice(0, 4))
  const day = await tx.query(`select $1::date = (now() at time zone 'Asia/Kathmandu')::date as today`, [bill.date])
  if (!day.rows[0].today || yearGap < 56 || yearGap > 57) return 'wrong_day'

  // This lock makes bills wait for each other, so no number is used twice or skipped.
  const business = (await tx.query('select * from business for update')).rows[0]
  if (!business.name || !business.address || !business.pan) return 'no_business'
  const { rows } = await tx.query('select $1::numeric > $2::numeric as enough', [from.subtotal, bill.discount])
  if (!rows[0].enough) return 'discount_too_much'

  const saved = await tx.query(
    `insert into bills (id, project_id, party_id, fiscal_year, number, bill_date, bs_date, seller,
       customer_name, customer_address, customer_pan, items, subtotal, discount, vat_rate)
     select $1, $2, p.id, $3, (select coalesce(max(number), 0) + 1 from bills where fiscal_year = $3), $4, $5,
       $6, p.name, $7, $8, $9, $10, $11, $12
     from parties p where p.id = $13
     returning fiscal_year || '-' || number as number, total`,
    [
      bill.id,
      from.projectId,
      fiscalYear(bill.bsDate),
      bill.date,
      bill.bsDate,
      { name: business.name, address: business.address, phone: business.phone, pan: business.pan },
      bill.customerAddress.trim(),
      bill.customerPan,
      JSON.stringify(from.items), // pg would send an array as a Postgres array, not as JSON
      from.subtotal,
      bill.discount,
      business.vat_registered ? vatRate : 0,
      from.partyId,
    ],
  )
  return saved.rows[0] as { number: string; total: string } // total is numeric, so a string
}

/** Puts the sale made with the bill in the customer's balance. */
async function addSale(
  tx: PoolClient,
  bill: NewBill,
  sale: { partyId: number; projectId: string | null; number: string; amount: string; settled: number },
) {
  const entryId = randomUUID()
  await tx.query(
    `insert into entries (id, party_id, kind, amount, settled, entry_date, note, project_id)
     values ($1, $2, 'sale', $3, $4, $5, $6, $7)`,
    [entryId, sale.partyId, sale.amount, sale.settled, bill.date, `बिल नं. ${sale.number}`, sale.projectId],
  )
  await tx.query('update bills set entry_id = $2 where id = $1', [bill.id, entryId])
}

/**
 * Makes the project's bill and brings the customer's balance up to its total.
 * Returns an error code, or null when saved (now or by an earlier identical request).
 */
export function createBill(db: Db, projectId: string, bill: NewBill) {
  return transaction(db, async (tx) => {
    // Customer first, then project: the same order as recordEntry, so the two cannot deadlock.
    await tx.query('select 1 from parties where id = (select party_id from projects where id = $1) for update', [
      projectId,
    ])
    const project = (await tx.query('select party_id from projects where id = $1 for update', [projectId])).rows[0]
    if (!project) return 'unknown_project'
    const earlier = await tx.query(
      `select (project_id, discount, customer_address, customer_pan)
         is not distinct from ($2::uuid, round($3::numeric, 2), $4::text, $5::text) as same
       from bills where id = $1`,
      [bill.id, projectId, bill.discount, bill.customerAddress.trim(), bill.customerPan],
    )
    if (earlier.rows[0]) return earlier.rows[0].same ? null : 'already_saved'
    if (await hasBill(tx, projectId)) return 'billed'

    // Keeps the codes the same until the bill is saved.
    await tx.query(
      `select 1 from products where id in (select product_id from project_items where project_id = $1)
       order by id for share`,
      [projectId],
    )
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
    const partyId = project.party_id as number
    const saved = await insertBill(tx, bill, { projectId, partyId, ...rows[0] })
    if (typeof saved === 'string') return saved

    const sold = await tx.query(
      `select $2::numeric - coalesce(sum(amount), 0) as unsold
       from entries where project_id = $1 and kind = 'sale' and voided_at is null`,
      [projectId, saved.total],
    )
    const unsold = sold.rows[0].unsold as string
    if (Number(unsold) < 0) throw new Refused('sold_more')
    if (Number(unsold) > 0) {
      await addSale(tx, bill, { partyId, projectId, number: saved.number, amount: unsold, settled: 0 })
    }
    return null
  }).catch(refusal)
}

/**
 * Makes a bill without a project, adds its sale to the customer's balance and takes the products out of stock.
 * Returns an error code, or null when saved (now or by an earlier identical request).
 */
export function createDirectBill(db: Db, { partyId, items, settled, ...bill }: DirectBill) {
  return transaction(db, async (tx) => {
    // The lock makes a retry wait for the first request, then see its bill.
    const party = await tx.query('select 1 from parties where id = $1 for update', [partyId])
    if (!party.rowCount) return 'unknown_party'
    // Keeps codes and counts still. Always in the same order, so two bills cannot deadlock.
    const productIds = [...new Set(items.flatMap((i) => i.productId ?? []))]
    const products = await tx.query('select code from products where id = any($1::int[]) order by id for update', [
      productIds,
    ])
    if (products.rowCount !== productIds.length) return 'unknown_product'

    const lines = (
      await tx.query(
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
    ).rows[0] as { items: Item[]; subtotal: string }

    const earlier = await tx.query(
      `select b.items, (b.party_id, b.discount, b.customer_address, b.customer_pan, e.settled) is not distinct from
         ($2::int, round($3::numeric, 2), $4::text, $5::text, round($6::numeric, 2)) and b.project_id is null as same
       from bills b left join entries e on e.id = b.entry_id where b.id = $1`,
      [bill.id, partyId, bill.discount, bill.customerAddress.trim(), bill.customerPan, settled],
    )
    if (earlier.rows[0]) {
      // Without a product's name and code, which may have been changed since.
      const asked = (all: Item[]) => JSON.stringify(all.map((i) => [i.productId ?? i.name, i.quantity, i.price]))
      return earlier.rows[0].same && asked(earlier.rows[0].items) === asked(lines.items) ? null : 'already_saved'
    }
    if (products.rows.some((p) => !p.code)) return 'no_code'

    const saved = await insertBill(tx, bill, { projectId: null, partyId, ...lines })
    if (typeof saved === 'string') return saved
    if (settled > Number(saved.total)) throw new Refused('settled_too_much')
    await addSale(tx, bill, { partyId, projectId: null, number: saved.number, amount: saved.total, settled })
    for (const id of productIds) {
      const quantity = items.reduce((sum, i) => (i.productId === id ? sum + i.quantity : sum), 0)
      await deliverBilled(tx, id, quantity, { id: bill.id, date: bill.date, note: `बिल नं. ${saved.number}` })
    }
    return null
  }).catch(refusal)
}

/** Cancels the bill and the sale made with it, and puts its pieces back in stock. The number stays used. False when there is no such bill. */
export function voidBill(db: Db, id: string) {
  return transaction(db, async (tx) => {
    await tx.query('select 1 from projects where id = (select project_id from bills where id = $1) for update', [id])
    const { rows } = await tx.query(
      'update bills set voided_at = coalesce(voided_at, now()) where id = $1 returning entry_id',
      [id],
    )
    if (!rows[0]) return false
    await tx.query('update entries set voided_at = coalesce(voided_at, now()) where id = $1', [rows[0].entry_id])
    await tx.query('update product_moves set voided_at = coalesce(voided_at, now()) where bill_id = $1', [id])
    return true
  })
}

/** The bills between two days, the newest first. Cancelled ones are listed but not in the totals. */
export async function listBills(db: Db, { from, to }: Range) {
  const totals = await db.query(
    `select count(*)::int as count, coalesce(sum(total), 0)::float8 as total, coalesce(sum(vat), 0)::float8 as vat
     from bills where bill_date between $1 and $2 and voided_at is null`,
    [from, to],
  )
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
  return { ...totals.rows[0], bills: rows }
}

/** Undefined when there is no such bill. */
export async function getBill(db: Db, id: string): Promise<Bill | undefined> {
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
