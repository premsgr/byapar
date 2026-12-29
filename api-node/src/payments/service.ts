import type { PoolClient } from 'pg'
import type { Range } from '../common/schemas.ts'
import { isFutureSql } from '../common/sql.ts'
import { transaction, type Db } from '../database/db.ts'
import { salarySql } from '../salary/sql.ts'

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
export const recordPayment = (db: Db, payment: Payment) => transaction(db, (tx) => insertPayment(tx, payment))

/** The same, as part of a larger transaction. */
export async function insertPayment(
  tx: PoolClient,
  { id, employeeId, kind, amount, paidOn, month, note = '' }: Payment,
) {
  // The lock makes a second salary payment wait, then see the first one.
  const employee = await tx.query('select 1 from employees where id = $1 for update', [employeeId])
  if (!employee.rowCount) return 'unknown_employee'
  const earlier = await tx.query(
    `select (employee_id, kind, amount, paid_on) = ($2::int, $3::text, round($4::numeric, 2), $5::date) as same
     from employee_payments where id = $1`,
    [id, employeeId, kind, amount, paidOn],
  )
  if (earlier.rows[0]) return earlier.rows[0].same ? null : 'already_saved'
  if ((await tx.query(isFutureSql, [paidOn])).rows[0].future) return 'future_date'
  if (kind === 'salary') {
    const { rows } = await tx.query(`${salarySql} where e.id = $3`, [month!.from, month!.to, employeeId])
    if (amount > rows[0].due) return 'more_than_due'
  }
  await tx.query(
    `insert into employee_payments (id, employee_id, kind, amount, paid_on, applies_on, note)
     values ($1, $2, $3, $4, $5, $6, $7)`,
    [id, employeeId, kind, amount, paidOn, kind === 'salary' ? month!.to : paidOn, note],
  )
  return null
}

/** Keeps the row but stops it counting. False when there is no such payment. */
export async function voidPayment(db: Db, id: string) {
  const { rowCount } = await db.query(
    'update employee_payments set voided_at = coalesce(voided_at, now()) where id = $1',
    [id],
  )
  return rowCount === 1
}
