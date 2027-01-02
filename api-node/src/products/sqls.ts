import type { PoolClient } from 'pg'
import { photoNameSql } from '../common/sqls.ts'
import type { BusinessDb, Queryable } from '../database/db.ts'
import type { Move } from './service.ts'

const countSql = (stage: string) => `(
    coalesce(sum(quantity) filter (where to_stage = '${stage}'), 0)
    - coalesce(sum(quantity) filter (where from_stage = '${stage}'), 0)
  )::int as ${stage}`
export const photoSql = photoNameSql('p')
// The colour is the letters after the size. A code without a size needs a known kind, to tell where the colour starts.
const colourSql = `(
    select c.name from product_options c where c.type = 'colour' and (
      p.code ~ ('^[A-Z]{2,3}[0-9]+' || c.letters || '[0-9]+$')
      or exists (
        select 1 from product_options k where k.type = 'kind' and p.code ~ ('^' || k.letters || c.letters || '[0-9]+$')
      )
    ) order by c.id limit 1
  )`
const projectsSql = `(
    select coalesce(json_agg(json_build_object(
      'projectName', j.name, 'partyName', c.name, 'quantity', i.quantity, 'size', i.size, 'price', i.price, 'note', i.note
    ) order by j.created_at desc, i.position desc), '[]')
    from project_items i join projects j on j.id = i.project_id join parties c on c.id = j.party_id
    where i.product_id = p.id
  )`
const productSql = `
  select p.id, p.name, p.code, p.size, p.price::float8 as price, ${photoSql} as photo,
    ${colourSql} as colour, ${projectsSql} as projects, m.*
  from products p cross join lateral (
    select ${['parts', 'joined', 'painted', 'delivered'].map(countSql).join(', ')}
    from product_moves where product_id = p.id and voided_at is null
  ) m`

export async function listProducts(db: BusinessDb) {
  return (await db.query(`${productSql} order by p.name, p.id`)).rows
}

export async function findProduct(db: Queryable, id: string | number) {
  const { rows } = await db.query(`${productSql} where p.id = $1`, [id])
  return rows[0]
}

export async function listMoves(db: BusinessDb, productId: string | number) {
  const { rows } = await db.query(
    `select id, from_stage as "from", to_stage as "to", quantity, move_date as date, note,
       voided_at is not null as voided
     from product_moves where product_id = $1 order by move_date desc, created_at desc`,
    [productId],
  )
  return rows
}

/** The next unused code for the prefix. */
export async function nextCode(tx: PoolClient, prefix: string) {
  // Makes others wait, so that no two products get the same code.
  await tx.query('lock table products in share row exclusive mode')
  // A prefix ends in a letter, so everything after it is the count.
  const { rows } = await tx.query(
    `select $1 || (coalesce(max(substr(code, length($1) + 1)::int), 0) + 1) as code
     from products where code ~ ('^' || $1 || '[0-9]+$')`,
    [prefix],
  )
  return rows[0].code as string
}

export async function findByRequest(db: BusinessDb, requestId: string) {
  const { rows } = await db.query('select id from products where request_id = $1', [requestId])
  return rows[0]
}

export async function insertProduct(
  tx: PoolClient,
  { name, size, price, code, requestId }: { name: string; size: string; price: number; code: string; requestId: string },
) {
  const { rows } = await tx.query(
    'insert into products (name, size, price, code, request_id) values ($1, $2, $3, $4, $5) returning id',
    [name.trim(), size.trim(), price, code, requestId],
  )
  return rows[0].id as number
}

export async function lockProduct(tx: PoolClient, id: string | number) {
  const { rows } = await tx.query('select code from products where id = $1 for update', [id])
  return rows[0]
}

export async function isBilled(tx: PoolClient, id: string | number) {
  const { rowCount } = await tx.query(
    `select 1 from bills where items @> jsonb_build_array(jsonb_build_object('productId', $1::int)) limit 1`,
    [id],
  )
  return rowCount !== 0
}

export async function updateProduct(
  tx: PoolClient,
  id: string | number,
  { name, size, price, code }: { name: string; size?: string; price?: number; code: string },
) {
  await tx.query(
    `update products set name = $2, price = coalesce($3, price), code = $4, size = coalesce($5, size)
     where id = $1`,
    [id, name.trim(), price, code, size?.trim()],
  )
}

/** Takes billed pieces out of the finished stock: as many as there are, never more. Lock the product first. */
export async function deliverBilled(
  tx: PoolClient,
  productId: number,
  quantity: number,
  bill: { id: string; date: string; note: string },
) {
  await tx.query(
    `insert into product_moves (id, product_id, from_stage, to_stage, quantity, move_date, note, bill_id)
     select gen_random_uuid(), s.id, 'painted', 'delivered', least(s.painted, $2::int), $3, $4, $5
     from (${productSql} where p.id = $1) s where s.painted > 0`,
    [productId, quantity, bill.date, bill.note, bill.id],
  )
}

/** Undefined when nothing has this id yet. same is false when it is a different one. */
export async function findSaved(tx: PoolClient, productId: number, { id, from, to, quantity, date }: Move) {
  const { rows } = await tx.query(
    `select (product_id, from_stage, to_stage, quantity, move_date)
       is not distinct from ($2::int, $3::text, $4::text, $5::int, $6::date) as same
     from product_moves where id = $1`,
    [id, productId, from, to, quantity, date],
  )
  return rows[0]
}

export async function insertMove(tx: PoolClient, productId: number, { id, from, to, quantity, date, note }: Required<Move>) {
  await tx.query(
    `insert into product_moves (id, product_id, from_stage, to_stage, quantity, move_date, note)
     values ($1, $2, $3, $4, $5, $6, $7)`,
    [id, productId, from, to, quantity, date, note],
  )
}

export async function lockProductOf(tx: PoolClient, moveId: string) {
  const { rows } = await tx.query(
    'select id from products where id = (select product_id from product_moves where id = $1) for update',
    [moveId],
  )
  return rows[0]
}

export async function findMove(tx: PoolClient, id: string) {
  const { rows } = await tx.query(
    `select m.to_stage, m.quantity, m.voided_at, b.id is not null as billed
     from product_moves m left join bills b on b.id = m.bill_id and b.voided_at is null where m.id = $1`,
    [id],
  )
  return rows[0]
}

export async function voidMove(tx: PoolClient, id: string) {
  await tx.query('update product_moves set voided_at = now() where id = $1', [id])
}
