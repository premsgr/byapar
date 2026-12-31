import type { Range } from '../common/schemas.ts'
import { photoNameSql } from '../common/sqls.ts'
import type { BusinessDb, Queryable } from '../database/db.ts'

// One row per employee. $1 and $2 are the first and last day of the month; earlier days form "carried".
const salarySql = `
  select e.id as "employeeId", e.name, e.active, ${photoNameSql('e')} as photo,
    (e.opening_balance + a.before - p.before)::float8 as carried,
    a.hours::float8 as hours, a.overtime::float8 as overtime, a.earned::float8 as earned,
    p.advance::float8 as advance, p.expense::float8 as expense, p.salary::float8 as paid,
    (e.opening_balance + a.before - p.before + a.earned - p.advance - p.expense - p.salary)::float8 as due
  from employees e
  cross join lateral (
    select coalesce(sum(earned) filter (where work_date < $1), 0) as before,
      coalesce(sum(earned) filter (where work_date >= $1), 0) as earned,
      coalesce(sum(hours) filter (where work_date >= $1), 0) as hours,
      coalesce(sum(greatest(hours - 8, 0)) filter (where work_date >= $1), 0) as overtime
    from attendance where employee_id = e.id and work_date <= $2
  ) a
  cross join lateral (
    select coalesce(sum(amount) filter (where applies_on < $1), 0) as before,
      coalesce(sum(amount) filter (where applies_on >= $1 and kind = 'advance'), 0) as advance,
      coalesce(sum(amount) filter (where applies_on >= $1 and kind = 'expense'), 0) as expense,
      coalesce(sum(amount) filter (where applies_on >= $1 and kind = 'salary'), 0) as salary
    from employee_payments where employee_id = e.id and applies_on <= $2 and voided_at is null
  ) p`

export async function listSalary(db: BusinessDb, { from, to }: Range) {
  const { rows } = await db.query(
    `select * from (${salarySql}) s
     where active or hours <> 0 or due <> 0 or paid <> 0 order by name, "employeeId"`,
    [from, to],
  )
  return rows
}

/** Undefined when there is no such employee. */
export async function employeeSalary(db: Queryable, id: string | number, { from, to }: Range) {
  const { rows } = await db.query(`${salarySql} where e.id = $3`, [from, to, id])
  return rows[0]
}

export async function listDays(db: BusinessDb, id: string, { from, to }: Range) {
  const { rows } = await db.query(
    `select work_date as date, hours::float8 as hours, earned::float8 as earned from attendance
     where work_date between $1 and $2 and employee_id = $3 order by work_date`,
    [from, to, id],
  )
  return rows
}

export async function listPayments(db: BusinessDb, id: string, { from, to }: Range) {
  const { rows } = await db.query(
    `select id, kind, amount::float8 as amount, paid_on as "paidOn", note, voided_at is not null as voided
     from employee_payments
     where applies_on between $1 and $2 and employee_id = $3 order by paid_on, id`,
    [from, to, id],
  )
  return rows
}
