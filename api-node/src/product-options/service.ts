import type { BusinessDb } from '../database/db.ts'
import * as sqls from './sqls.ts'

export { listOptions } from './sqls.ts'

/** A kind of furniture or a colour, with the letters it has in a product code. */
export type ProductOption = { type: 'kind' | 'colour'; name: string; letters: string }

export async function createOption(db: BusinessDb, option: ProductOption) {
  return (await sqls.insertOption(db, option)) ?? 'option_taken'
}

/** Codes already given keep their old letters. Returns the changed option or an error code. */
export async function updateOption(db: BusinessDb, id: string, option: ProductOption) {
  try {
    return (await sqls.updateOption(db, id, option)) ?? 'not_found'
  } catch (err) {
    if ((err as { code?: string }).code === '23505') return 'option_taken' // unique_violation
    throw err
  }
}
