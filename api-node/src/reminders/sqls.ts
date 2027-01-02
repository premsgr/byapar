import type { PoolClient } from 'pg'
import type { BusinessDb, Queryable } from '../database/db.ts'
import type { Reminder } from './service.ts'

/** Those still open, the earliest first. */
export async function listReminders(db: BusinessDb) {
  return (
    await db.query(
      `select r.id, r.kind, r.amount::float8 as amount, r.due_date as date, r.note,
         r.party_id as "partyId", p.name as "partyName", p.phone
       from reminders r join parties p on p.id = r.party_id
       where r.closed_at is null order by r.due_date, r.created_at`,
    )
  ).rows
}

/** Undefined when nothing has this id yet. same is false when it is a different one. */
export async function findSaved(tx: PoolClient, { id, partyId, kind, amount, date, note }: Required<Reminder>) {
  const { rows } = await tx.query(
    `select (party_id, kind, amount, due_date, note) = ($2::int, $3::text, round($4::numeric, 2), $5::date, $6::text) as same
     from reminders where id = $1`,
    [id, partyId, kind, amount, date, note],
  )
  return rows[0]
}

/** Whether the date is before today in Nepal. */
export async function isPast(db: Queryable, date: string) {
  const { rows } = await db.query(`select $1::date < (now() at time zone 'Asia/Kathmandu')::date as past`, [date])
  return rows[0].past as boolean
}

export async function insertReminder(tx: PoolClient, { id, partyId, kind, amount, date, note }: Required<Reminder>) {
  await tx.query(
    'insert into reminders (id, party_id, kind, amount, due_date, note) values ($1, $2, $3, $4, $5, $6)',
    [id, partyId, kind, amount, date, note],
  )
}

export async function setDate(db: BusinessDb, id: string, date: string) {
  const { rowCount } = await db.query('update reminders set due_date = $2 where id = $1 and closed_at is null', [
    id,
    date,
  ])
  return rowCount !== 0
}

/** False when there is no such reminder. */
export async function closeReminder(db: BusinessDb, id: string) {
  const { rowCount } = await db.query('update reminders set closed_at = coalesce(closed_at, now()) where id = $1', [id])
  return rowCount === 1
}

/**
 * Closes the reminder a payment is for, or leaves the rest of its amount. Returns how much of it was paid,
 * or undefined when there is no such open one.
 */
export async function settleReminder(
  tx: PoolClient,
  id: string,
  { partyId, kind, amount }: Pick<Reminder, 'partyId' | 'kind' | 'amount'>,
) {
  const { rows } = await tx.query(
    `update reminders set
       closed_at = case when round($4::numeric, 2) >= amount then now() end,
       amount = case when round($4::numeric, 2) >= amount then amount else amount - round($4::numeric, 2) end
     where id = $1 and party_id = $2 and kind = $3 and closed_at is null
     returning least(old.amount, round($4::numeric, 2))::float8 as paid`,
    [id, partyId, kind, amount],
  )
  return rows[0]?.paid as number | undefined
}

/** Plans the amount again that a cancelled payment had taken off. */
export async function reopenReminder(tx: PoolClient, id: string, amount: number) {
  await tx.query(
    // The amount of a closed one is what its last payment took, or what the owner removed: neither is still planned.
    `update reminders set amount = case when closed_at is null then amount else 0 end + $2::numeric, closed_at = null
     where id = $1`,
    [id, amount],
  )
}
