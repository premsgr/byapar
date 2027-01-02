import type { PoolClient } from 'pg'
import type { BusinessDb } from '../database/db.ts'
import { projectSql } from '../projects/sqls.ts'
import type { Entry, EntryQuery } from './service.ts'

/** Undefined when nothing has this id yet. same is false when it is a different one. */
export async function findSaved(
  tx: PoolClient,
  { id, partyId, kind, amount, settled, date, projectId, billNumber }: Entry & { billNumber: string },
) {
  const { rows } = await tx.query(
    `select (party_id, kind, amount, settled, entry_date, project_id, bill_number) is not distinct from
       ($2::int, $3::text, round($4::numeric, 2), round($5::numeric, 2), $6::date, $7::uuid, $8::text) as same
     from entries where id = $1`,
    [id, partyId, kind, amount, settled, date, projectId, billNumber.trim()],
  )
  return rows[0]
}

export async function holdProject(tx: PoolClient, id: string) {
  const { rows } = await tx.query('select party_id from projects where id = $1 for share', [id])
  return rows[0]
}

/** Whether the amount is more than the customer has still to pay for the project. */
export async function isOverDue(tx: PoolClient, projectId: string, amount: number) {
  const { rows } = await tx.query(
    `select round($2::numeric, 2) > p.due as over from (${projectSql} where p.id = $1) p`,
    [projectId, amount],
  )
  return rows[0].over as boolean
}

export async function insertEntry(
  tx: PoolClient,
  { id, partyId, kind, amount, settled, date, note, projectId, billNumber, reminderId, reminderAmount }: Entry & {
    billNumber: string
    /** How much of the reminder this pays. */
    reminderAmount?: number
  },
) {
  await tx.query(
    `insert into entries (id, party_id, kind, amount, settled, entry_date, note, project_id, bill_number, reminder_id, reminder_amount)
     values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`,
    [id, partyId, kind, amount, settled, date, note, projectId, billNumber.trim(), reminderId, reminderAmount],
  )
}

export async function findKind(db: BusinessDb, id: string) {
  const { rows } = await db.query('select kind from entries where id = $1', [id])
  return rows[0]
}

export async function setBillNumber(db: BusinessDb, id: string, billNumber: string) {
  await db.query('update entries set bill_number = $2 where id = $1', [id, billNumber.trim()])
}

export async function findEntry(tx: PoolClient, id: string) {
  const { rows } = await tx.query('select kind, project_id, voided_at from entries where id = $1', [id])
  return rows[0]
}

export async function hasOwnBill(tx: PoolClient, id: string) {
  const { rowCount } = await tx.query('select 1 from bills where entry_id = $1 and voided_at is null', [id])
  return rowCount !== 0
}

/** Returns the reminder it paid, or undefined when it was already cancelled, also by a request at the same moment. */
export async function voidEntry(tx: PoolClient, id: string) {
  const { rows } = await tx.query(
    `update entries set voided_at = now() where id = $1 and voided_at is null
     returning reminder_id as "reminderId", reminder_amount::float8 as "reminderAmount"`,
    [id],
  )
  return rows[0] as { reminderId: string | null; reminderAmount: number } | undefined
}

export async function sumEntries(db: BusinessDb, { kind, from, to }: EntryQuery) {
  const { rows } = await db.query(
    `select count(*)::int as count, coalesce(sum(amount), 0)::float8 as total
     from entries where kind = $3 and entry_date between $1 and $2 and voided_at is null`,
    [from, to, kind],
  )
  return rows[0]
}

export async function listEntries(db: BusinessDb, { kind, from, to }: EntryQuery) {
  const { rows } = await db.query(
    `select e.id, e.entry_date as date, e.party_id as "partyId", c.name as "partyName", c.pan, e.note,
       p.name as "projectName", e.amount::float8 as amount, e.settled::float8 as settled,
       e.photo_key is not null as "hasPhoto", e.voided_at is not null as voided,
       coalesce(nullif(e.bill_number, ''), b.fiscal_year || '-' || b.number) as "billNumber"
     from entries e join parties c on c.id = e.party_id left join projects p on p.id = e.project_id
     -- The bill made with the sale, or the project's bill when the sale was recorded before it.
     left join bills b on e.kind = 'sale' and (
       b.entry_id = e.id or (b.project_id = e.project_id and b.voided_at is null and e.voided_at is null)
     )
     where e.kind = $3 and e.entry_date between $1 and $2
     order by e.entry_date desc, e.created_at desc`,
    [from, to, kind],
  )
  return rows
}
