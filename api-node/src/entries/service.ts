import type { Range } from '../common/schemas.ts'
import { hasBill, isFuture } from '../common/sqls.ts'
import { transaction, type BusinessDb } from '../database/db.ts'
import { lockParty } from '../parties/sqls.ts'
import { lockProject } from '../projects/sqls.ts'
import { reopenReminder, settleReminder } from '../reminders/sqls.ts'
import * as sqls from './sqls.ts'

/** settled is the part of a sale or purchase that was paid on the spot. */
export type Entry = {
  id: string
  partyId: number
  /** A discount is one given on a project after the price was agreed, apart from the one on its bill. */
  kind: 'sale' | 'purchase' | 'received' | 'paid' | 'discount'
  amount: number
  settled?: number
  date: string
  /** Counts a purchase as a cost of the project, and the other kinds as the project's own. */
  projectId?: string
  /** The reminder this money was planned in, which it closes or lowers. */
  reminderId?: string
  /** The number on the supplier's bill, for a purchase. */
  billNumber?: string
  note?: string
}

/** Returns an error code, or null when the entry is saved (now or by an earlier identical request). */
export function recordEntry(db: BusinessDb, { id, partyId, kind, amount, settled = 0, date, projectId, reminderId, billNumber = '', note = '' }: Entry) {
  return transaction(db, async (tx) => {
    // The lock makes a retry wait for the first request, then see its entry.
    if (!(await lockParty(tx, partyId))) return 'unknown_party'
    const earlier = await sqls.findSaved(tx, { id, partyId, kind, amount, settled, date, projectId, billNumber })
    if (earlier) return earlier.same ? null : 'already_saved'
    if (await isFuture(tx, date)) return 'future_date'
    if (settled > (kind === 'sale' || kind === 'purchase' ? amount : 0)) return 'settled_too_much'
    if (billNumber.trim() && kind !== 'purchase') return 'not_a_purchase'
    if (kind === 'discount' && !projectId) return 'unknown_project'
    if (projectId) {
      if (kind === 'paid') return 'not_for_project'
      // The lock keeps the customer the same until this entry is saved.
      const project = await sqls.holdProject(tx, projectId)
      if (!project) return 'unknown_project'
      if (kind !== 'purchase' && project.party_id !== partyId) return 'wrong_customer'
      if (kind === 'sale' && (await hasBill(tx, projectId))) return 'billed'
      if (kind === 'discount' && (await sqls.isOverDue(tx, projectId, amount))) return 'discount_over_due'
    }
    let reminderAmount: number | undefined
    if (reminderId) {
      if (kind !== 'received' && kind !== 'paid') return 'unknown_reminder'
      const direction = kind === 'received' ? 'receive' : 'pay'
      reminderAmount = await settleReminder(tx, reminderId, { partyId, kind: direction, amount })
      if (reminderAmount === undefined) return 'unknown_reminder'
    }
    await sqls.insertEntry(tx, { id, partyId, kind, amount, settled, date, note, projectId, billNumber, reminderId, reminderAmount })
    return null
  })
}

/** Adds or corrects the supplier's bill number. Returns an error code, or null when saved. */
export async function setBillNumber(db: BusinessDb, id: string, billNumber: string) {
  const entry = await sqls.findKind(db, id)
  if (!entry) return 'not_found'
  if (entry.kind !== 'purchase') return 'not_a_purchase'
  await sqls.setBillNumber(db, id, billNumber)
  return null
}

/** Keeps the row but stops it counting, and plans again what it had paid of a reminder. Returns an error code, or null when cancelled. */
export function voidEntry(db: BusinessDb, id: string) {
  return transaction(db, async (tx) => {
    const entry = await sqls.findEntry(tx, id)
    if (!entry) return 'not_found'
    const { kind, project_id, voided_at } = entry
    if (voided_at) return null
    if (kind === 'sale' && project_id) {
      await lockProject(tx, project_id)
      // The bill's total is in the balance as long as the bill counts.
      if (await hasBill(tx, project_id)) return 'billed'
    }
    // The same for a bill without a project, whose sale is made together with it.
    if (await sqls.hasOwnBill(tx, id)) return 'billed'
    const paid = await sqls.voidEntry(tx, id)
    if (paid?.reminderId) await reopenReminder(tx, paid.reminderId, paid.reminderAmount)
    return null
  })
}

export type EntryQuery = Range & { kind: 'sale' | 'purchase' }

/** The sales or purchases between two days, the newest first. Cancelled ones are listed but not in the totals. */
export async function listEntries(db: BusinessDb, query: EntryQuery) {
  return { ...(await sqls.sumEntries(db, query)), entries: await sqls.listEntries(db, query) }
}
