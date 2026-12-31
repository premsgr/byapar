import type { Range } from '../common/schemas.ts'
import type { BusinessDb } from '../database/db.ts'
import * as sqls from './sqls.ts'

export { listSalary } from './sqls.ts'

/** One employee's month with its days and payments. Null when there is no such employee. */
export async function employeeMonth(db: BusinessDb, id: string, range: Range) {
  const salary = await sqls.employeeSalary(db, id, range)
  if (!salary) return null
  const days = await sqls.listDays(db, id, range)
  const payments = await sqls.listPayments(db, id, range)
  return { salary, days, payments }
}
