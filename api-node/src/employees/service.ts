import { hashPin, loginError, saveLogin } from '../auth/service.ts'
import { photoNameSql } from '../common/sql.ts'
import { transaction, type Db } from '../database/db.ts'

export type NewEmployee = { name: string; phone?: string; dailyRate: number; openingBalance?: number }
export type EmployeeChanges = Partial<NewEmployee> & { active?: boolean; rateFrom?: string }

const employeeColumns = `id, name, phone, daily_rate::float8 as "dailyRate",
  opening_balance::float8 as "openingBalance", active, ${photoNameSql('employees')} as photo,
  (select users.phone from users where users.employee_id = employees.id) as "loginPhone"`

export async function listEmployees(db: Db) {
  return (await db.query(`select ${employeeColumns} from employees order by active desc, name, id`)).rows
}

/** With a PIN they also get a login. Returns the employee, or an error code when nothing is saved. */
export async function createEmployee(
  db: Db,
  { name, phone = '', dailyRate, openingBalance = 0 }: NewEmployee,
  pin?: string,
) {
  const pinHash = pin && (await hashPin(pin))
  try {
    return await transaction(db, async (tx) => {
      const { rows } = await tx.query(
        `insert into employees (name, phone, daily_rate, opening_balance)
         values ($1, $2, $3, $4) returning ${employeeColumns}`,
        [name.trim(), phone, dailyRate, openingBalance],
      )
      if (!pinHash) return rows[0]
      await saveLogin(tx, rows[0].id, phone, pinHash)
      return { ...rows[0], loginPhone: phone }
    })
  } catch (err) {
    return loginError(err)
  }
}

/** rateFrom also moves days already saved from that date on to the new rate. Undefined when there is no such employee. */
export function updateEmployee(db: Db, id: string, changes: EmployeeChanges) {
  const { name, phone, dailyRate, openingBalance, active, rateFrom } = changes
  return transaction(db, async (tx) => {
    const { rows } = await tx.query(
      `update employees set name = coalesce($2, name), phone = coalesce($3, phone),
         daily_rate = coalesce($4, daily_rate), opening_balance = coalesce($5, opening_balance),
         active = coalesce($6, active)
       where id = $1 returning ${employeeColumns}`,
      [id, name?.trim(), phone, dailyRate, openingBalance, active],
    )
    if (rows[0] && rateFrom) {
      await tx.query('update attendance set daily_rate = $2 where employee_id = $1 and work_date >= $3', [
        id,
        rows[0].dailyRate,
        rateFrom,
      ])
    }
    return rows[0]
  })
}
