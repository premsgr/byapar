import { isFuture } from '../common/sqls.ts'
import { transaction, type BusinessDb } from '../database/db.ts'
import * as sqls from './sqls.ts'

export { listMaterials } from './sqls.ts'

export type NewMaterial = { name: string; unit: string }
export type Move = {
  id: string
  kind: 'in' | 'used' | 'found' | 'lost'
  quantity: number
  /** For one unit. When material is used for a project, it decides the project's cost. */
  price?: number
  projectId?: string
  date: string
  note?: string
}

/** Undefined when there is no such material. */
export async function getMaterial(db: BusinessDb, id: string | number) {
  const material = await sqls.findMaterial(db, id)
  if (!material) return undefined
  return { ...material, moves: await sqls.listMoves(db, id) }
}

/** Null when the name is already used. */
export async function createMaterial(db: BusinessDb, material: NewMaterial) {
  const created = await sqls.insertMaterial(db, material)
  return created ? getMaterial(db, created.id) : null
}

/** Undefined when there is no such material, null when the name is already used. */
export async function updateMaterial(db: BusinessDb, id: string, material: NewMaterial) {
  try {
    await sqls.updateMaterial(db, id, material)
  } catch (err) {
    if ((err as { code?: string }).code === '23505') return null // unique_violation
    throw err
  }
  return getMaterial(db, id)
}

/** Returns an error code, or null when the move is saved (now or by an earlier identical request). */
export function recordMove(
  db: BusinessDb,
  materialId: number,
  { id, kind, quantity, price = 0, projectId, date, note = '' }: Move,
) {
  return transaction(db, async (tx) => {
    // The lock keeps the count still, and makes a retry wait and then see the first request's move.
    if (!(await sqls.lockMaterial(tx, materialId))) return 'unknown_material'
    const earlier = await sqls.findSaved(tx, materialId, { id, kind, quantity, price, projectId, date })
    if (earlier) return earlier.same ? null : 'already_saved'
    if (await isFuture(tx, date)) return 'future_date'
    if (projectId) {
      if (kind !== 'used') return 'not_for_project'
      if (!(await sqls.projectExists(tx, projectId))) return 'unknown_project'
    }
    if ((kind === 'used' || kind === 'lost') && !(await sqls.hasEnough(tx, materialId, quantity))) {
      return 'not_enough'
    }
    await sqls.insertMove(tx, materialId, { id, kind, quantity, price, projectId, date, note })
    return null
  })
}

/** Keeps the row but stops it counting. Returns an error code, or null when cancelled. */
export function voidMove(db: BusinessDb, id: string) {
  return transaction(db, async (tx) => {
    const material = await sqls.lockMaterialOf(tx, id)
    if (!material) return 'not_found'
    const move = await sqls.findMove(tx, id)
    if (move.voided_at) return null
    // What came in must not have been used already. Cancelling a use only adds stock.
    if (!(await sqls.hasEnough(tx, material.id, move.change))) return 'moved_on'
    await sqls.voidMove(tx, id)
    return null
  })
}
