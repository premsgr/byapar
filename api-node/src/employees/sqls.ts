import type { PoolClient } from 'pg'
import { photoNameSql } from '../common/sqls.ts'
import type { BusinessDb } from '../database/db.ts'
import type { EmployeeChanges, NewEmployee } from './service.ts'

const employeeColumns = (businessId: number) => `id, name, phone, daily_rate::float8 as "dailyRate",
  opening_balance::float8 as "openingBalance", active, ${photoNameSql('employees')} as photo,
  (select u.phone from public.users u where u.business_id = ${businessId} and u.employee_id = employees.id) as "loginPhone"`

export async function listEmployees(db: BusinessDb) {
  return (await db.query(`select ${employeeColumns(db.businessId)} from employees order by active desc, name, id`)).rows
}

/** For a retry it changes the one already there. He may have corrected something, so what he sent last counts. */
export async function insertEmployee(
  tx: PoolClient,
  businessId: number,
  { requestId, name, phone, dailyRate, openingBalance }: Required<NewEmployee>,
) {
  const { rows } = await tx.query(
    `insert into employees (name, phone, daily_rate, opening_balance, request_id)
     values ($1, $2, $3, $4, $5)
     on conflict (request_id) do update set name = excluded.name, phone = excluded.phone,
       daily_rate = excluded.daily_rate, opening_balance = excluded.opening_balance
     returning ${employeeColumns(businessId)}`,
    [name.trim(), phone, dailyRate, openingBalance, requestId],
  )
  return rows[0]
}

export async function updateEmployee(
  tx: PoolClient,
  businessId: number,
  id: string,
  { name, phone, dailyRate, openingBalance, active }: EmployeeChanges,
) {
  const { rows } = await tx.query(
    `update employees set name = coalesce($2, name), phone = coalesce($3, phone),
       daily_rate = coalesce($4, daily_rate), opening_balance = coalesce($5, opening_balance),
       active = coalesce($6, active)
     where id = $1 returning ${employeeColumns(businessId)}`,
    [id, name?.trim(), phone, dailyRate, openingBalance, active],
  )
  return rows[0]
}

export async function setRateFrom(tx: PoolClient, id: string, dailyRate: number, from: string) {
  await tx.query('update attendance set daily_rate = $2 where employee_id = $1 and work_date >= $3', [
    id,
    dailyRate,
    from,
  ])
}
