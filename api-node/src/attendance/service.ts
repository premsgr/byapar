import { isFutureSql, photoNameSql } from '../common/sql.ts'
import { Refused, refusal, transaction, type Db } from '../database/db.ts'
import { insertPayment } from '../payments/service.ts'

export type Entry = {
  employeeId: number
  hours: number
  /** Null for no project. Left out (by an older app), the saved project stays. */
  projectId?: string | null
  /** A new advance given that day, on top of earlier ones. The app makes the id, so a retry is stored once. */
  advance?: { id: string; amount: number }
}

/**
 * hours is null when nothing is saved for that employee on that day.
 * The project is then a suggestion: the one from their last working day, unless it is finished.
 */
export async function listAttendance(db: Db, date: string) {
  const { rows } = await db.query(
    `select e.id as "employeeId", e.name, a.hours::float8 as hours,
       p.id as "projectId", p.name as "projectName", ${photoNameSql('e')} as photo,
       (select coalesce(sum(amount), 0)::float8 from employee_payments
        where employee_id = e.id and kind = 'advance' and paid_on = $1 and voided_at is null) as "advanceToday"
     from employees e left join attendance a on a.employee_id = e.id and a.work_date = $1
     left join lateral (
       select project_id from attendance
       where employee_id = e.id and work_date < $1 and hours > 0 order by work_date desc limit 1
     ) last on a.hours is null
     left join projects p on p.id = a.project_id or (p.id = last.project_id and not p.done)
     where e.active or a.hours is not null order by e.name, e.id`,
    [date],
  )
  return rows
}

/** Saves the whole day or nothing. Returns an error code, or null when saved. */
export async function saveAttendance(db: Db, date: string, entries: Entry[]) {
  const ids = entries.map((e) => e.employeeId)
  if (new Set(ids).size !== ids.length) return 'duplicate_employee'
  if ((await db.query(isFutureSql, [date])).rows[0].future) return 'future_date'
  const unknown = await db.query(
    'select 1 from unnest($1::uuid[]) as x(id) where x.id is not null and x.id not in (select id from projects)',
    [entries.map((e) => e.projectId)],
  )
  if (unknown.rowCount) return 'unknown_project'
  return transaction(db, async (tx) => {
    // Before the attendance and always in the same order, so that two saves cannot deadlock.
    for (const { employeeId, advance } of entries.toSorted((a, b) => a.employeeId - b.employeeId)) {
      if (!advance) continue
      const error = await insertPayment(tx, { ...advance, employeeId, kind: 'advance', paidOn: date })
      if (error) throw new Refused(error)
    }
    const { rowCount } = await tx.query(
      `insert into attendance (employee_id, work_date, hours, daily_rate, project_id)
       select e.id, $1, x.hours, e.daily_rate, case when x.keep_project then a.project_id else x.project_id end
       from unnest($2::int[], $3::numeric[], $4::uuid[], $5::boolean[]) as x(id, hours, project_id, keep_project)
       join employees e on e.id = x.id
       left join attendance a on a.employee_id = e.id and a.work_date = $1
       order by e.id
       on conflict (employee_id, work_date) do update
         set hours = excluded.hours, project_id = excluded.project_id`,
      [
        date,
        ids,
        entries.map((e) => e.hours),
        entries.map((e) => e.projectId),
        entries.map((e) => e.projectId === undefined),
      ],
    )
    if (rowCount !== ids.length) throw Object.assign(new Error('unknown employee'), { statusCode: 400 })
    return null
  }).catch(refusal)
}
