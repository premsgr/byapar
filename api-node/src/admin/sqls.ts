import type { PoolClient } from 'pg'
import type { Db } from '../database/db.ts'

// The admin only creates businesses. Nothing here may read a business's own schema.

export async function listBusinesses(db: Db) {
  return (
    await db.query(
      `select b.id, b.name, b.created_at as "createdAt", u.id as "ownerId", u.name as "ownerName", u.phone as "ownerPhone"
       from public.business b join public.users u on u.id = b.owner_id order by b.created_at desc, b.id desc`,
    )
  ).rows
}

/** Everyone who can be given a business: the owners, and the admins, who may own one too. */
export async function listOwners(db: Db) {
  return (await db.query('select id, name, phone from public.users where employee_id is null order by name, phone')).rows
}

export async function findByRequest(tx: PoolClient, requestId: string) {
  const { rows } = await tx.query('select id from public.business where request_id = $1', [requestId])
  return rows[0]
}

export async function findOwner(tx: PoolClient, id: number) {
  const { rows } = await tx.query('select id from public.users where id = $1 and employee_id is null', [id])
  return rows[0]
}

export async function insertOwner(tx: PoolClient, name: string, phone: string, pinHash: string) {
  const { rows } = await tx.query('insert into public.users (name, phone, pin_hash) values ($1, $2, $3) returning id', [
    name,
    phone,
    pinHash,
  ])
  return rows[0]
}

export async function insertBusiness(tx: PoolClient, ownerId: number, name: string, requestId: string) {
  const { rows } = await tx.query(
    'insert into public.business (owner_id, name, request_id) values ($1, $2, $3) returning id',
    [ownerId, name, requestId],
  )
  return rows[0]
}

export async function setOwnerPin(db: Db, ownerId: string, pinHash: string) {
  const { rowCount } = await db.query(
    `update public.users set pin_hash = $2, failed_attempts = 0, locked_until = null
     where id = $1 and exists (select 1 from public.business where owner_id = users.id)`,
    [ownerId, pinHash],
  )
  return rowCount !== 0
}
