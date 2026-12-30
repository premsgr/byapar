import type { PoolClient } from 'pg'
import { isFutureSql, photoNameSql } from '../common/sql.ts'
import { transaction, type Db } from '../database/db.ts'

/**
 * codePrefix is the kind, size and colour, such as SO3W. The design number after it is designNo,
 * for furniture that already has a code, or else the next one.
 */
export type ProductDetails = { name: string; size?: string; price?: number; codePrefix?: string; designNo?: number }
export type NewProduct = ProductDetails & { requestId?: string }
/** from is null for newly made or found pieces, to is null for missing ones. */
export type Move = {
  id: string
  from: 'parts' | 'joined' | 'painted' | null
  to: 'parts' | 'joined' | 'painted' | 'delivered' | null
  quantity: number
  date: string
  note?: string
}

const countSql = (stage: string) => `(
    coalesce(sum(quantity) filter (where to_stage = '${stage}'), 0)
    - coalesce(sum(quantity) filter (where from_stage = '${stage}'), 0)
  )::int as ${stage}`
export const photoSql = photoNameSql('p')
const productSql = `
  select p.id, p.name, p.code, p.size, p.price::float8 as price, ${photoSql} as photo, m.*
  from products p cross join lateral (
    select ${['parts', 'joined', 'painted'].map(countSql).join(', ')}
    from product_moves where product_id = p.id and voided_at is null
  ) m`

export async function listProducts(db: Db) {
  return (await db.query(`${productSql} order by p.name, p.id`)).rows
}

/** Undefined when there is no such product. */
export async function getProduct(db: Db, id: string | number) {
  const product = (await db.query(`${productSql} where p.id = $1`, [id])).rows[0]
  if (!product) return undefined
  const { rows } = await db.query(
    `select id, from_stage as "from", to_stage as "to", quantity, move_date as date, note,
       voided_at is not null as voided
     from product_moves where product_id = $1 order by move_date desc, created_at desc`,
    [id],
  )
  return { ...product, moves: rows }
}

/** The next unused code for the prefix. */
async function nextCode(tx: PoolClient, prefix: string) {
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

/** Returns the product, or an error code. */
export async function createProduct(db: Db, { requestId, ...details }: NewProduct) {
  const earlier = await db.query('select id from products where request_id = $1', [requestId])
  if (earlier.rows[0]) {
    // A retry. He may have corrected something since, so what he sent last counts.
    const { id } = earlier.rows[0]
    return (await updateProduct(db, id, details)) ?? getProduct(db, id)
  }
  const { name, size = '', price = 0, codePrefix, designNo } = details
  try {
    const id = await transaction(db, async (tx) => {
      const code = codePrefix ? (designNo ? `${codePrefix}${designNo}` : await nextCode(tx, codePrefix)) : null
      const { rows } = await tx.query(
        'insert into products (name, size, price, code, request_id) values ($1, $2, $3, $4, $5) returning id',
        [name.trim(), size.trim(), price, code, requestId],
      )
      return rows[0].id as number
    })
    return getProduct(db, id)
  } catch (err) {
    if ((err as { constraint?: string }).constraint === 'products_code_key') return 'code_taken'
    throw err
  }
}

/** Returns an error code, or null when saved. */
export async function updateProduct(
  db: Db,
  id: string | number,
  { name, size, price, codePrefix, designNo }: ProductDetails,
) {
  try {
    return await transaction(db, async (tx) => {
      const old = (await tx.query('select code from products where id = $1 for update', [id])).rows[0]
      if (!old) return 'not_found'
      let code = old.code as string | null
      const wanted = designNo ? `${codePrefix}${designNo}` : codePrefix
      if (codePrefix && (designNo ? code : code?.replace(/[0-9]+$/, '')) !== wanted) {
        // Printed bills have the old code.
        const billed = await tx.query(
          `select 1 from bills where items @> jsonb_build_array(jsonb_build_object('productId', $1::int)) limit 1`,
          [id],
        )
        if (billed.rowCount) return 'code_used'
        code = designNo ? `${codePrefix}${designNo}` : await nextCode(tx, codePrefix)
      }
      await tx.query(
        `update products set name = $2, price = coalesce($3, price), code = $4, size = coalesce($5, size)
         where id = $1`,
        [id, name.trim(), price, code, size?.trim()],
      )
      return null
    })
  } catch (err) {
    if ((err as { constraint?: string }).constraint === 'products_code_key') return 'code_taken'
    throw err
  }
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

/** Returns an error code, or null when the move is saved (now or by an earlier identical request). */
export function recordMove(db: Db, productId: number, { id, from, to, quantity, date, note = '' }: Move) {
  return transaction(db, async (tx) => {
    // The lock keeps the counts still, and makes a retry wait and then see the first request's move.
    const product = await tx.query('select 1 from products where id = $1 for update', [productId])
    if (!product.rowCount) return 'unknown_product'
    const earlier = await tx.query(
      `select (product_id, from_stage, to_stage, quantity, move_date)
         is not distinct from ($2::int, $3::text, $4::text, $5::int, $6::date) as same
       from product_moves where id = $1`,
      [id, productId, from, to, quantity, date],
    )
    if (earlier.rows[0]) return earlier.rows[0].same ? null : 'already_saved'
    if (from === to) return 'same_stage'
    if ((await tx.query(isFutureSql, [date])).rows[0].future) return 'future_date'
    if (from) {
      const counts = (await tx.query(`${productSql} where p.id = $1`, [productId])).rows[0]
      if (counts[from] < quantity) return 'not_enough'
    }
    await tx.query(
      `insert into product_moves (id, product_id, from_stage, to_stage, quantity, move_date, note)
       values ($1, $2, $3, $4, $5, $6, $7)`,
      [id, productId, from, to, quantity, date, note],
    )
    return null
  })
}

/** Keeps the row but stops it counting. Returns an error code, or null when cancelled. */
export function voidMove(db: Db, id: string) {
  return transaction(db, async (tx) => {
    const product = await tx.query(
      'select id from products where id = (select product_id from product_moves where id = $1) for update',
      [id],
    )
    if (!product.rowCount) return 'not_found'
    const { rows } = await tx.query(
      `select m.to_stage, m.quantity, m.voided_at, b.id is not null as billed
       from product_moves m left join bills b on b.id = m.bill_id and b.voided_at is null where m.id = $1`,
      [id],
    )
    const move = rows[0]
    if (move.voided_at) return null
    if (move.billed) return 'billed'
    if (move.to_stage && move.to_stage !== 'delivered') {
      // The pieces must still be where this move put them.
      const counts = (await tx.query(`${productSql} where p.id = $1`, [product.rows[0].id])).rows[0]
      if (counts[move.to_stage] < move.quantity) return 'moved_on'
    }
    await tx.query('update product_moves set voided_at = now() where id = $1', [id])
    return null
  })
}
