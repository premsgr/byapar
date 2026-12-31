import type { PoolClient } from 'pg'
import { photoNameSql } from '../common/sqls.ts'
import type { BusinessDb } from '../database/db.ts'
import type { Entry } from './service.ts'

/**
 * hours is null when nothing is saved for that employee on that day.
 * The project is then a suggestion: the one from their last working day, unless it is finished.
 */
export async function listAttendance(db: BusinessDb, date: string) {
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

export async function hasUnknownProject(db: BusinessDb, projectIds: Entry['projectId'][]) {
  const { rowCount } = await db.query(
    'select 1 from unnest($1::uuid[]) as x(id) where x.id is not null and x.id not in (select id from projects)',
    [projectIds],
  )
  return rowCount !== 0
}

/** Returns how many were saved: fewer than asked when an employee does not exist. */
export async function saveDay(tx: PoolClient, date: string, entries: Entry[]) {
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
      entries.map((e) => e.employeeId),
      entries.map((e) => e.hours),
      entries.map((e) => e.projectId),
      entries.map((e) => e.projectId === undefined),
    ],
  )
  return rowCount
}
