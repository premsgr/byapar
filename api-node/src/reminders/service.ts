import { transaction, type BusinessDb } from '../database/db.ts'
import { lockParty } from '../parties/sqls.ts'
import * as sqls from './sqls.ts'

export { closeReminder, listReminders } from './sqls.ts'

export type Reminder = {
  id: string
  partyId: number
  kind: 'receive' | 'pay'
  amount: number
  date: string
  note?: string
}

/** Returns an error code, or null when saved (now or by an earlier identical request). */
export function recordReminder(db: BusinessDb, { id, partyId, kind, amount, date, note = '' }: Reminder) {
  return transaction(db, async (tx) => {
    // The lock makes a retry wait for the first request, then see its reminder.
    if (!(await lockParty(tx, partyId))) return 'unknown_party'
    const earlier = await sqls.findSaved(tx, { id, partyId, kind, amount, date, note })
    if (earlier) return earlier.same ? null : 'already_saved'
    if (await sqls.isPast(tx, date)) return 'past_date'
    await sqls.insertReminder(tx, { id, partyId, kind, amount, date, note })
    return null
  })
}

/** Returns an error code, or null when moved to another day. */
export async function moveReminder(db: BusinessDb, id: string, date: string) {
  if (await sqls.isPast(db, date)) return 'past_date'
  return (await sqls.setDate(db, id, date)) ? null : 'unknown_reminder'
}
