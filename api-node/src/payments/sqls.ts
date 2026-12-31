import type { PoolClient } from 'pg'
import type { BusinessDb } from '../database/db.ts'
import type { Payment } from './service.ts'

export async function lockEmployee(tx: PoolClient, id: number) {
  const { rowCount } = await tx.query('select 1 from employees where id = $1 for update', [id])
  return rowCount !== 0
}

/** Undefined when nothing has this id yet. same is false when it is a different one. */
export async function findSaved(tx: PoolClient, { id, employeeId, kind, amount, paidOn }: Payment) {
  const { rows } = await tx.query(
    `select (employee_id, kind, amount, paid_on) = ($2::int, $3::text, round($4::numeric, 2), $5::date) as same
     from employee_payments where id = $1`,
    [id, employeeId, kind, amount, paidOn],
  )
  return rows[0]
}

export async function insertPayment(
  tx: PoolClient,
  { id, employeeId, kind, amount, paidOn, appliesOn, note }: Omit<Required<Payment>, 'month'> & { appliesOn: string },
) {
  await tx.query(
    `insert into employee_payments (id, employee_id, kind, amount, paid_on, applies_on, note)
     values ($1, $2, $3, $4, $5, $6, $7)`,
    [id, employeeId, kind, amount, paidOn, appliesOn, note],
  )
}

/** Keeps the row but stops it counting. False when there is no such payment. */
export async function voidPayment(db: BusinessDb, id: string) {
  const { rowCount } = await db.query(
    'update employee_payments set voided_at = coalesce(voided_at, now()) where id = $1',
    [id],
  )
  return rowCount === 1
}
