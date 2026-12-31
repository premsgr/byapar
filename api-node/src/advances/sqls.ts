import type { PoolClient } from 'pg'
import { photoNameSql } from '../common/sqls.ts'
import type { BusinessDb } from '../database/db.ts'
import type { AdvanceRequest } from './service.ts'

const askedOnSql = `(r.created_at at time zone 'Asia/Kathmandu')::date`

// Employees see these columns, so nothing about anyone's pay belongs here.
// A given advance that the owner cancelled later is `cancelled`.
const columnsSql = `r.id, r.amount::float8 as amount, r.note, ${askedOnSql} as "askedOn",
  case when p.voided_at is null then r.answer else 'cancelled' end as answer, p.amount::float8 as given`

/** The employee's own latest requests, newest first. */
export async function listMyAdvances(db: BusinessDb, employeeId: number) {
  const { rows } = await db.query(
    `select ${columnsSql} from advance_requests r left join employee_payments p on p.id = r.payment_id
     where r.employee_id = $1 order by r.created_at desc limit 20`,
    [employeeId],
  )
  return rows
}

export async function insertRequest(db: BusinessDb, employeeId: number, { id, amount, note }: Required<AdvanceRequest>) {
  const { rowCount } = await db.query(
    `insert into advance_requests (id, employee_id, amount, note) values ($1, $2, $3, $4) on conflict do nothing`,
    [id, employeeId, amount, note],
  )
  return rowCount !== 0
}

export async function isSameRequest(db: BusinessDb, employeeId: number, { id, amount, note }: Required<AdvanceRequest>) {
  const { rowCount } = await db.query(
    `select 1 from advance_requests
     where id = $1 and employee_id = $2 and amount = round($3::numeric, 2) and note = $4`,
    [id, employeeId, amount, note],
  )
  return rowCount !== 0
}

/** False when it is not theirs or no longer waiting. */
export async function withdrawAdvance(db: BusinessDb, employeeId: number, id: string) {
  const { rowCount } = await db.query(
    `update advance_requests set answer = 'withdrawn' where id = $1 and employee_id = $2 and answer is null`,
    [id, employeeId],
  )
  return rowCount === 1
}

/** For the owner: the waiting requests first, then the latest answered ones. */
export async function listAdvances(db: BusinessDb) {
  const { rows } = await db.query(
    // givenSince warns him when he already gave an advance the usual way, before he gives it twice.
    `select ${columnsSql}, e.id as "employeeId", e.name, ${photoNameSql('e')} as photo,
       (select coalesce(sum(a.amount), 0)::float8 from employee_payments a
        where a.employee_id = r.employee_id and a.kind <> 'salary' and a.voided_at is null
          and a.paid_on >= ${askedOnSql}) as "givenSince"
     from advance_requests r join employees e on e.id = r.employee_id
       left join employee_payments p on p.id = r.payment_id
     where case when r.answer is null then e.active else r.answer <> 'withdrawn' end
     order by r.answer is null desc, r.created_at desc limit 50`,
  )
  return rows
}

export async function lockWaitingRequest(tx: PoolClient, id: string) {
  const { rows } = await tx.query(
    `select employee_id as "employeeId", note, (now() at time zone 'Asia/Kathmandu')::date as today
     from advance_requests where id = $1 and answer is null for update`,
    [id],
  )
  return rows[0]
}

export async function setGiven(tx: PoolClient, id: string, paymentId: string) {
  await tx.query(`update advance_requests set answer = 'given', payment_id = $2 where id = $1`, [id, paymentId])
}

/** False when it is no longer waiting. */
export async function declineAdvance(db: BusinessDb, id: string) {
  const { rowCount } = await db.query(
    `update advance_requests set answer = 'declined' where id = $1 and answer is null`,
    [id],
  )
  return rowCount === 1
}
