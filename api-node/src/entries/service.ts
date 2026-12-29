import { randomUUID } from 'node:crypto'
import type { Range } from '../common/schemas.ts'
import { hasBill, isFutureSql } from '../common/sql.ts'
import { transaction, type Db } from '../database/db.ts'
import { projectSql } from '../projects/service.ts'
import { settleReminder } from '../reminders/service.ts'

/** settled is the part of a sale or purchase that was paid on the spot. */
export type Entry = {
  id: string
  partyId: number
  /** A discount is one given on a project after the price was agreed, apart from the one on its bill. */
  kind: 'sale' | 'purchase' | 'received' | 'paid' | 'discount'
  amount: number
  settled?: number
  date: string
  /** Counts a purchase as a cost of the project, and the other kinds as the project's own. */
  projectId?: string
  /** The reminder this money was planned in, which it closes or lowers. */
  reminderId?: string
  /** The number on the supplier's bill, for a purchase. */
  billNumber?: string
  note?: string
}

/** Returns an error code, or null when the entry is saved (now or by an earlier identical request). */
export function recordEntry(db: Db, { id, partyId, kind, amount, settled = 0, date, projectId, reminderId, billNumber = '', note = '' }: Entry) {
  return transaction(db, async (tx) => {
    // The lock makes a retry wait for the first request, then see its entry.
    const party = await tx.query('select 1 from parties where id = $1 for update', [partyId])
    if (!party.rowCount) return 'unknown_party'
    const earlier = await tx.query(
      `select (party_id, kind, amount, settled, entry_date, project_id, bill_number) is not distinct from
         ($2::int, $3::text, round($4::numeric, 2), round($5::numeric, 2), $6::date, $7::uuid, $8::text) as same
       from entries where id = $1`,
      [id, partyId, kind, amount, settled, date, projectId, billNumber.trim()],
    )
    if (earlier.rows[0]) return earlier.rows[0].same ? null : 'already_saved'
    if ((await tx.query(isFutureSql, [date])).rows[0].future) return 'future_date'
    if (settled > (kind === 'sale' || kind === 'purchase' ? amount : 0)) return 'settled_too_much'
    if (billNumber.trim() && kind !== 'purchase') return 'not_a_purchase'
    if (kind === 'discount' && !projectId) return 'unknown_project'
    if (projectId) {
      if (kind === 'paid') return 'not_for_project'
      // The lock keeps the customer the same until this entry is saved.
      const project = await tx.query('select party_id from projects where id = $1 for share', [projectId])
      if (!project.rowCount) return 'unknown_project'
      if (kind !== 'purchase' && project.rows[0].party_id !== partyId) return 'wrong_customer'
      if (kind === 'sale' && (await hasBill(tx, projectId))) return 'billed'
      if (kind === 'discount') {
        const { rows } = await tx.query(
          `select round($2::numeric, 2) > p.due as over from (${projectSql} where p.id = $1) p`,
          [projectId, amount],
        )
        if (rows[0].over) return 'discount_over_due'
      }
    }
    if (reminderId) {
      if (kind !== 'received' && kind !== 'paid') return 'unknown_reminder'
      const direction = kind === 'received' ? 'receive' : 'pay'
      if (!(await settleReminder(tx, reminderId, { partyId, kind: direction, amount }))) return 'unknown_reminder'
    }
    await tx.query(
      `insert into entries (id, party_id, kind, amount, settled, entry_date, note, project_id, bill_number)
       values ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
      [id, partyId, kind, amount, settled, date, note, projectId, billNumber.trim()],
    )
    return null
  })
}

/** Adds or corrects the supplier's bill number. Returns an error code, or null when saved. */
export async function setBillNumber(db: Db, id: string, billNumber: string) {
  const { rows } = await db.query('select kind from entries where id = $1', [id])
  if (!rows[0]) return 'not_found'
  if (rows[0].kind !== 'purchase') return 'not_a_purchase'
  await db.query('update entries set bill_number = $2 where id = $1', [id, billNumber.trim()])
  return null
}

/** Keeps the row but stops it counting. Returns an error code, or null when cancelled. */
export function voidEntry(db: Db, id: string) {
  return transaction(db, async (tx) => {
    const { rows } = await tx.query('select kind, project_id, voided_at from entries where id = $1', [id])
    if (!rows[0]) return 'not_found'
    const { kind, project_id, voided_at } = rows[0]
    if (voided_at) return null
    if (kind === 'sale' && project_id) {
      await tx.query('select 1 from projects where id = $1 for update', [project_id])
      // The bill's total is in the balance as long as the bill counts.
      if (await hasBill(tx, project_id)) return 'billed'
    }
    // The same for a bill without a project, whose sale is made together with it.
    if ((await tx.query('select 1 from bills where entry_id = $1 and voided_at is null', [id])).rowCount) return 'billed'
    await tx.query('update entries set voided_at = coalesce(voided_at, now()) where id = $1', [id])
    return null
  })
}

export type EntryQuery = Range & { kind: 'sale' | 'purchase' }

/** The sales or purchases between two days, the newest first. Cancelled ones are listed but not in the totals. */
export async function listEntries(db: Db, { kind, from, to }: EntryQuery) {
  const totals = await db.query(
    `select count(*)::int as count, coalesce(sum(amount), 0)::float8 as total
     from entries where kind = $3 and entry_date between $1 and $2 and voided_at is null`,
    [from, to, kind],
  )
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
  return { ...totals.rows[0], entries: rows }
}
