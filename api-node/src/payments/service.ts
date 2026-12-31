import type { PoolClient } from 'pg'
import type { Range } from '../common/schemas.ts'
import { isFuture } from '../common/sqls.ts'
import { transaction, type BusinessDb } from '../database/db.ts'
import { employeeSalary } from '../salary/sqls.ts'
import * as sqls from './sqls.ts'

export { voidPayment } from './sqls.ts'

/** Salary needs the month it is for. Advances and expenses count on the day they are given. */
export type Payment = {
  id: string
  employeeId: number
  kind: 'advance' | 'expense' | 'salary'
  amount: number
  paidOn: string
  month?: Range
  note?: string
}

/** Returns an error code, or null when the payment is saved (now or by an earlier identical request). */
export const recordPayment = (db: BusinessDb, payment: Payment) => transaction(db, (tx) => insertPayment(tx, payment))

/** The same, as part of a larger transaction. */
export async function insertPayment(
  tx: PoolClient,
  { id, employeeId, kind, amount, paidOn, month, note = '' }: Payment,
) {
  // The lock makes a second salary payment wait, then see the first one.
  if (!(await sqls.lockEmployee(tx, employeeId))) return 'unknown_employee'
  const earlier = await sqls.findSaved(tx, { id, employeeId, kind, amount, paidOn })
  if (earlier) return earlier.same ? null : 'already_saved'
  if (await isFuture(tx, paidOn)) return 'future_date'
  if (kind === 'salary') {
    const salary = await employeeSalary(tx, employeeId, month!)
    if (amount > salary.due) return 'more_than_due'
  }
  const appliesOn = kind === 'salary' ? month!.to : paidOn
  await sqls.insertPayment(tx, { id, employeeId, kind, amount, paidOn, appliesOn, note })
  return null
}
