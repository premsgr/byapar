import { isFuture } from '../common/sqls.ts'
import { Refused, refusal, transaction, type BusinessDb } from '../database/db.ts'
import { insertPayment } from '../payments/service.ts'
import * as sqls from './sqls.ts'

export { listAttendance } from './sqls.ts'

export type Entry = {
  employeeId: number
  hours: number
  /** Null for no project. Left out (by an older app), the saved project stays. */
  projectId?: string | null
  /** A new advance given that day, on top of earlier ones. The app makes the id, so a retry is stored once. */
  advance?: { id: string; amount: number }
}

/** Saves the whole day or nothing. Returns an error code, or null when saved. */
export async function saveAttendance(db: BusinessDb, date: string, entries: Entry[]) {
  const ids = entries.map((e) => e.employeeId)
  if (new Set(ids).size !== ids.length) return 'duplicate_employee'
  if (await isFuture(db, date)) return 'future_date'
  if (await sqls.hasUnknownProject(db, entries.map((e) => e.projectId))) return 'unknown_project'
  return transaction(db, async (tx) => {
    // Before the attendance and always in the same order, so that two saves cannot deadlock.
    for (const { employeeId, advance } of entries.toSorted((a, b) => a.employeeId - b.employeeId)) {
      if (!advance) continue
      const error = await insertPayment(tx, { ...advance, employeeId, kind: 'advance', paidOn: date })
      if (error) throw new Refused(error)
    }
    const saved = await sqls.saveDay(tx, date, entries)
    if (saved !== ids.length) throw Object.assign(new Error('unknown employee'), { statusCode: 400 })
    return null
  }).catch(refusal)
}
