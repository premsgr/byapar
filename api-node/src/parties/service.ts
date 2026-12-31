import { billCustomer } from '../common/sqls.ts'
import type { BusinessDb } from '../database/db.ts'
import * as sqls from './sqls.ts'

export { listParties } from './sqls.ts'

export type NewParty = { name: string; phone?: string; pan?: string; openingBalance?: number }

/** Undefined when there is no such party. */
export async function getParty(db: BusinessDb, id: string | number) {
  const party = await sqls.findParty(db, id)
  if (!party) return undefined
  const entries = await sqls.listPartyEntries(db, id)
  const customer = await billCustomer(db, id)
  return { ...party, customer, entries }
}

/** Null when the name is already used. */
export async function createParty(db: BusinessDb, { name, phone = '', pan = '', openingBalance = 0 }: NewParty) {
  const party = await sqls.insertParty(db, { name, phone, pan, openingBalance })
  return party ? getParty(db, party.id) : null
}

/** Undefined when there is no such party, null when the name is already used. */
export async function updateParty(db: BusinessDb, id: string, changes: Partial<NewParty>) {
  try {
    await sqls.updateParty(db, id, changes)
  } catch (err) {
    if ((err as { code?: string }).code === '23505') return null // unique_violation
    throw err
  }
  return getParty(db, id)
}
