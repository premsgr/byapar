import { hashPin, loginError, saveLogin } from '../auth/service.ts'
import { transaction, type BusinessDb } from '../database/db.ts'
import * as sqls from './sqls.ts'

export { listEmployees } from './sqls.ts'

type Details = { name: string; phone?: string; dailyRate: number; openingBalance?: number }
/** The app makes requestId, so a retry is stored once. */
export type NewEmployee = Details & { requestId: string }
export type EmployeeChanges = Partial<Details> & { active?: boolean; rateFrom?: string }

/** With a PIN they also get a login. Returns the employee, or an error code when nothing is saved. */
export async function createEmployee(
  db: BusinessDb,
  { requestId, name, phone = '', dailyRate, openingBalance = 0 }: NewEmployee,
  pin?: string,
) {
  const pinHash = pin && (await hashPin(pin))
  try {
    return await transaction(db, async (tx) => {
      const employee = await sqls.insertEmployee(tx, db.businessId, { requestId, name, phone, dailyRate, openingBalance })
      if (!pinHash) return employee
      await saveLogin(tx, db.businessId, employee.id, phone, pinHash)
      return { ...employee, loginPhone: phone }
    })
  } catch (err) {
    return loginError(err)
  }
}

/** rateFrom also moves days already saved from that date on to the new rate. Undefined when there is no such employee. */
export function updateEmployee(db: BusinessDb, id: string, changes: EmployeeChanges) {
  return transaction(db, async (tx) => {
    const employee = await sqls.updateEmployee(tx, db.businessId, id, changes)
    if (employee && changes.rateFrom) {
      await sqls.setRateFrom(tx, id, employee.dailyRate, changes.rateFrom)
    }
    return employee
  })
}
