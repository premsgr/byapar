import type { BusinessDb, Db } from '../database/db.ts'

export async function setPushId(db: Db, tokenHash: string, id: string | null, english: boolean) {
  await db.query(
    `update public.sessions set push_id = case when token_hash = $2 then $1::text end,
       english = case when token_hash = $2 then $3 else english end
     where token_hash = $2 or push_id = $1`,
    [id, tokenHash, english],
  )
}

/** Of one employee, or of the owner when employeeId is null. */
export async function listPhones(db: BusinessDb, employeeId: number | null) {
  const { rows } = await db.query(
    `select s.push_id as id, s.english, b.name,
       (select count(*) from public.business where owner_id = u.id) > 1 as "ownsSeveral"
     from public.business b
       join public.users u on case when $2::int is null then u.id = b.owner_id
         else u.business_id = b.id and u.employee_id = $2 end
       join public.sessions s on s.user_id = u.id
     where b.id = $1 and s.push_id is not null and s.expires_at > now()`,
    [db.businessId, employeeId],
  )
  return rows
}

export async function forgetPhone(db: BusinessDb, id: string) {
  await db.query('update public.sessions set push_id = null where push_id = $1', [id])
}

export async function findAsker(db: BusinessDb, requestId: string) {
  const { rows } = await db.query('select employee_id from advance_requests where id = $1', [requestId])
  return rows[0].employee_id as number
}

/** Whether today's attendance is not saved although there is someone to mark. */
export async function isAttendanceMissing(db: BusinessDb) {
  const { rows } = await db.query(
    `select exists (select 1 from employees where active) and not exists (
       select 1 from attendance where work_date = (now() at time zone 'Asia/Kathmandu')::date
     ) as missing`,
  )
  return rows[0].missing as boolean
}

/** How many open plans there are for today, to receive and to pay. */
export async function countDue(db: BusinessDb) {
  const { rows } = await db.query(
    `select count(*) filter (where kind = 'receive')::int as receive, count(*) filter (where kind = 'pay')::int as pay
     from reminders where closed_at is null and due_date = (now() at time zone 'Asia/Kathmandu')::date`,
  )
  return rows[0] as { receive: number; pay: number }
}
