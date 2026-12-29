import type { PoolClient } from 'pg'
import { transaction, type Db } from '../database/db.ts'

export type Reminder = {
  id: string
  partyId: number
  kind: 'receive' | 'pay'
  amount: number
  date: string
  note?: string
}

const isPastSql = `select $1::date < (now() at time zone 'Asia/Kathmandu')::date as past`

/** Those still open, the earliest first. */
export async function listReminders(db: Db) {
  return (
    await db.query(
      `select r.id, r.kind, r.amount::float8 as amount, r.due_date as date, r.note,
         r.party_id as "partyId", p.name as "partyName", p.phone
       from reminders r join parties p on p.id = r.party_id
       where r.closed_at is null order by r.due_date, r.created_at`,
    )
  ).rows
}

/** Returns an error code, or null when saved (now or by an earlier identical request). */
export function recordReminder(db: Db, { id, partyId, kind, amount, date, note = '' }: Reminder) {
  return transaction(db, async (tx) => {
    // The lock makes a retry wait for the first request, then see its reminder.
    const party = await tx.query('select 1 from parties where id = $1 for update', [partyId])
    if (!party.rowCount) return 'unknown_party'
    const earlier = await tx.query(
      `select (party_id, kind, amount, due_date, note) = ($2::int, $3::text, round($4::numeric, 2), $5::date, $6::text) as same
       from reminders where id = $1`,
      [id, partyId, kind, amount, date, note],
    )
    if (earlier.rows[0]) return earlier.rows[0].same ? null : 'already_saved'
    if ((await tx.query(isPastSql, [date])).rows[0].past) return 'past_date'
    await tx.query(
      'insert into reminders (id, party_id, kind, amount, due_date, note) values ($1, $2, $3, $4, $5, $6)',
      [id, partyId, kind, amount, date, note],
    )
    return null
  })
}

/** Returns an error code, or null when moved to another day. */
export async function moveReminder(db: Db, id: string, date: string) {
  if ((await db.query(isPastSql, [date])).rows[0].past) return 'past_date'
  const { rowCount } = await db.query('update reminders set due_date = $2 where id = $1 and closed_at is null', [
    id,
    date,
  ])
  return rowCount ? null : 'unknown_reminder'
}

/** False when there is no such reminder. */
export async function closeReminder(db: Db, id: string) {
  const { rowCount } = await db.query('update reminders set closed_at = coalesce(closed_at, now()) where id = $1', [id])
  return rowCount === 1
}

/** Closes the reminder a payment is for, or leaves the rest of its amount. False when there is no such open one. */
export async function settleReminder(
  tx: PoolClient,
  id: string,
  { partyId, kind, amount }: Pick<Reminder, 'partyId' | 'kind' | 'amount'>,
) {
  const { rowCount } = await tx.query(
    `update reminders set
       closed_at = case when round($4::numeric, 2) >= amount then now() end,
       amount = case when round($4::numeric, 2) >= amount then amount else amount - round($4::numeric, 2) end
     where id = $1 and party_id = $2 and kind = $3 and closed_at is null`,
    [id, partyId, kind, amount],
  )
  return rowCount === 1
}
