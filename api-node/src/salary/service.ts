import type { Range } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import { salarySql } from './sql.ts'

export async function listSalary(db: Db, { from, to }: Range) {
  const { rows } = await db.query(
    `select * from (${salarySql}) s
     where active or hours <> 0 or due <> 0 or paid <> 0 order by name, "employeeId"`,
    [from, to],
  )
  return rows
}

/** One employee's month with its days and payments. Null when there is no such employee. */
export async function employeeMonth(db: Db, id: string, { from, to }: Range) {
  const args = [from, to, id]
  const salary = await db.query(`${salarySql} where e.id = $3`, args)
  if (!salary.rows[0]) return null
  const days = await db.query(
    `select work_date as date, hours::float8 as hours, earned::float8 as earned from attendance
     where work_date between $1 and $2 and employee_id = $3 order by work_date`,
    args,
  )
  const payments = await db.query(
    `select id, kind, amount::float8 as amount, paid_on as "paidOn", note, voided_at is not null as voided
     from employee_payments
     where applies_on between $1 and $2 and employee_id = $3 order by paid_on, id`,
    args,
  )
  return { salary: salary.rows[0], days: days.rows, payments: payments.rows }
}
