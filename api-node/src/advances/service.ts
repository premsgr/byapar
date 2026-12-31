import { randomUUID } from 'node:crypto'
import { transaction, type BusinessDb } from '../database/db.ts'
import { insertPayment } from '../payments/service.ts'
import * as sqls from './sqls.ts'

export { declineAdvance, listAdvances, listMyAdvances, withdrawAdvance } from './sqls.ts'

export type AdvanceRequest = { id: string; amount: number; note?: string }

/** Returns an error code, or null when the request is saved (now or by an earlier identical one). */
export async function askAdvance(db: BusinessDb, employeeId: number, { id, amount, note = '' }: AdvanceRequest) {
  if (await sqls.insertRequest(db, employeeId, { id, amount, note })) return null
  return (await sqls.isSameRequest(db, employeeId, { id, amount, note })) ? null : 'already_asked'
}

/** Records the advance as given today. Returns an error code, or null when done. */
export function giveAdvance(db: BusinessDb, id: string, amount: number) {
  return transaction(db, async (tx) => {
    // The lock makes a second answer wait, then find nothing.
    const request = await sqls.lockWaitingRequest(tx, id)
    if (!request) return 'already_answered'
    const { employeeId, note, today } = request
    // Not the request's id: the employee's phone chose that one.
    const paymentId = randomUUID()
    const error = await insertPayment(tx, { id: paymentId, employeeId, kind: 'advance', amount, paidOn: today, note })
    if (error) return error
    await sqls.setGiven(tx, id, paymentId)
    return null
  })
}
