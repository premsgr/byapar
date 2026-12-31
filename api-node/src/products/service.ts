import { isFuture } from '../common/sqls.ts'
import { transaction, type BusinessDb } from '../database/db.ts'
import * as sqls from './sqls.ts'

export { listProducts } from './sqls.ts'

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

/** Undefined when there is no such product. */
export async function getProduct(db: BusinessDb, id: string | number) {
  const product = await sqls.findProduct(db, id)
  if (!product) return undefined
  return { ...product, moves: await sqls.listMoves(db, id) }
}

/** Returns the product, or an error code. */
export async function createProduct(db: BusinessDb, { requestId, ...details }: NewProduct) {
  const earlier = await sqls.findByRequest(db, requestId)
  if (earlier) {
    // A retry. He may have corrected something since, so what he sent last counts.
    const { id } = earlier
    return (await updateProduct(db, id, details)) ?? getProduct(db, id)
  }
  const { name, size = '', price = 0, codePrefix, designNo } = details
  try {
    const id = await transaction(db, async (tx) => {
      const code = codePrefix ? (designNo ? `${codePrefix}${designNo}` : await sqls.nextCode(tx, codePrefix)) : null
      return sqls.insertProduct(tx, { name, size, price, code, requestId })
    })
    return getProduct(db, id)
  } catch (err) {
    if ((err as { constraint?: string }).constraint === 'products_code_key') return 'code_taken'
    throw err
  }
}

/** Returns an error code, or null when saved. */
export async function updateProduct(
  db: BusinessDb,
  id: string | number,
  { name, size, price, codePrefix, designNo }: ProductDetails,
) {
  try {
    return await transaction(db, async (tx) => {
      const old = await sqls.lockProduct(tx, id)
      if (!old) return 'not_found'
      let code = old.code as string | null
      const wanted = designNo ? `${codePrefix}${designNo}` : codePrefix
      if (codePrefix && (designNo ? code : code?.replace(/[0-9]+$/, '')) !== wanted) {
        // Printed bills have the old code.
        const billed = await sqls.isBilled(tx, id)
        if (billed) return 'code_used'
        code = designNo ? `${codePrefix}${designNo}` : await sqls.nextCode(tx, codePrefix)
      }
      await sqls.updateProduct(tx, id, { name, size, price, code })
      return null
    })
  } catch (err) {
    if ((err as { constraint?: string }).constraint === 'products_code_key') return 'code_taken'
    throw err
  }
}

/** Returns an error code, or null when the move is saved (now or by an earlier identical request). */
export function recordMove(db: BusinessDb, productId: number, { id, from, to, quantity, date, note = '' }: Move) {
  return transaction(db, async (tx) => {
    // The lock keeps the counts still, and makes a retry wait and then see the first request's move.
    const product = await sqls.lockProduct(tx, productId)
    if (!product) return 'unknown_product'
    const earlier = await sqls.findSaved(tx, productId, { id, from, to, quantity, date })
    if (earlier) return earlier.same ? null : 'already_saved'
    if (from === to) return 'same_stage'
    if (await isFuture(tx, date)) return 'future_date'
    if (from) {
      const counts = await sqls.findProduct(tx, productId)
      if (counts[from] < quantity) return 'not_enough'
    }
    await sqls.insertMove(tx, productId, { id, from, to, quantity, date, note })
    return null
  })
}

/** Keeps the row but stops it counting. Returns an error code, or null when cancelled. */
export function voidMove(db: BusinessDb, id: string) {
  return transaction(db, async (tx) => {
    const product = await sqls.lockProductOf(tx, id)
    if (!product) return 'not_found'
    const move = await sqls.findMove(tx, id)
    if (move.voided_at) return null
    if (move.billed) return 'billed'
    if (move.to_stage && move.to_stage !== 'delivered') {
      // The pieces must still be where this move put them.
      const counts = await sqls.findProduct(tx, product.id)
      if (counts[move.to_stage] < move.quantity) return 'moved_on'
    }
    await sqls.voidMove(tx, id)
    return null
  })
}
