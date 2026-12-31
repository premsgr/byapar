import type { PoolClient } from 'pg'
import type { BusinessDb } from '../database/db.ts'
import type { NewParty } from './service.ts'

// A positive balance is money to receive, a negative one is money to pay.
const partySql = `
  select p.id, p.name, p.phone, p.pan, p.opening_balance::float8 as "openingBalance",
    (p.opening_balance + coalesce(
      (select sum(effect) from entries where party_id = p.id and voided_at is null), 0
    ))::float8 as balance
  from parties p`

export async function listParties(db: BusinessDb) {
  return (await db.query(`${partySql} order by p.name, p.id`)).rows
}

export async function findParty(db: BusinessDb, id: string | number) {
  const { rows } = await db.query(`${partySql} where p.id = $1`, [id])
  return rows[0]
}

export async function listPartyEntries(db: BusinessDb, id: string | number) {
  const { rows } = await db.query(
    `select e.id, e.kind, e.amount::float8 as amount, e.settled::float8 as settled, e.entry_date as date, e.note,
       e.photo_key is not null as "hasPhoto", e.voided_at is not null as voided,
       e.bill_number as "billNumber", p.name as "projectName"
     from entries e left join projects p on p.id = e.project_id
     where e.party_id = $1 order by e.entry_date desc, e.created_at desc`,
    [id],
  )
  return rows
}

/** Undefined when the name is already used. */
export async function insertParty(db: BusinessDb, { name, phone, pan, openingBalance }: Required<NewParty>) {
  const { rows } = await db.query(
    `insert into parties (name, phone, opening_balance, pan) values ($1, $2, $3, $4)
     on conflict (lower(name)) do nothing returning id`,
    [name.trim(), phone, openingBalance, pan],
  )
  return rows[0]
}

export async function updateParty(db: BusinessDb, id: string, { name, phone, pan, openingBalance }: Partial<NewParty>) {
  await db.query(
    `update parties set name = coalesce($2, name), phone = coalesce($3, phone),
       opening_balance = coalesce($4, opening_balance), pan = coalesce($5, pan)
     where id = $1`,
    [id, name?.trim(), phone, openingBalance, pan],
  )
}

/** Holds the party until the transaction ends. False when there is no such party. */
export async function lockParty(tx: PoolClient, id: number) {
  const { rowCount } = await tx.query('select 1 from parties where id = $1 for update', [id])
  return rowCount !== 0
}
