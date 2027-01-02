import type { PoolClient } from 'pg'
import { photoNameSql } from '../common/sqls.ts'
import type { BusinessDb, Db, Queryable } from '../database/db.ts'
import type { Profile } from './service.ts'

export async function isActive(db: BusinessDb, employeeId: number) {
  const { rows } = await db.query('select active from employees where id = $1', [employeeId])
  return rows[0]?.active === true
}

/** Undefined when this phone is an employee's login. */
export async function saveAdmin(db: Db, phone: string, pinHash: string) {
  const { rows } = await db.query(
    `insert into public.users (phone, pin_hash, is_admin) values ($1, $2, true)
     on conflict (phone) do update
       set pin_hash = excluded.pin_hash, failed_attempts = 0, locked_until = null, is_admin = true
       where users.employee_id is null
     returning id`,
    [phone, pinHash],
  )
  return rows[0]
}

export async function endSessions(db: Queryable, userId: string | number) {
  await db.query('delete from public.sessions where user_id = $1', [userId])
}

export async function endSession(db: Db, tokenHash: string) {
  await db.query('delete from public.sessions where token_hash = $1', [tokenHash])
}

export async function endOtherSessions(db: Db, userId: number, tokenHash: string) {
  await db.query('delete from public.sessions where user_id = $1 and token_hash <> $2', [userId, tokenHash])
}

export async function employeeExists(tx: PoolClient, id: string | number) {
  const { rowCount } = await tx.query('select 1 from employees where id = $1', [id])
  return rowCount !== 0
}

export async function saveLogin(
  tx: PoolClient,
  businessId: number,
  employeeId: string | number,
  phone: string,
  pinHash: string,
) {
  const { rows } = await tx.query(
    `insert into public.users (phone, pin_hash, business_id, employee_id) values ($1, $2, $3, $4)
     on conflict (business_id, employee_id) do update set phone = excluded.phone, pin_hash = excluded.pin_hash,
       failed_attempts = 0, locked_until = null
     returning id`,
    [phone, pinHash, businessId, employeeId],
  )
  return rows[0]
}

/** Also signs them out. */
export async function removeEmployeeLogin(db: BusinessDb, employeeId: string) {
  await db.query('delete from public.users where business_id = $1 and employee_id = $2', [db.businessId, employeeId])
}

/**
 * Undefined when there is no such user or the account is locked. Every fifth wrong PIN in a row locks it,
 * each time for twice as long, up to a day: a PIN is short enough to be guessed by a patient program.
 */
export async function countAttempt(db: Db, column: 'phone' | 'id', value: string | number) {
  const { rows } = await db.query(
    `update public.users set
       failed_attempts = failed_attempts + 1,
       locked_until = case when failed_attempts % 5 = 4
         then now() + least(interval '15 minutes' * power(2, least(failed_attempts / 5, 7)), interval '1 day') end
     where ${column} = $1 and (locked_until is null or locked_until < now())
     returning id, pin_hash, is_admin as "isAdmin", business_id as "businessId", employee_id as "employeeId"`,
    [value],
  )
  return rows[0]
}

export async function clearAttempts(db: Db, userId: number) {
  await db.query('update public.users set failed_attempts = 0, locked_until = null where id = $1', [userId])
}

export async function setPin(db: Db, userId: number, pinHash: string) {
  await db.query('update public.users set pin_hash = $2 where id = $1', [userId, pinHash])
}

export async function getProfile(db: Db, userId: number): Promise<Profile & { id: number; photo: string | null }> {
  return (await db.query(`select id, name, phone, ${photoNameSql('users')} as photo from public.users where id = $1`, [userId])).rows[0]
}

export async function updateProfile(db: Db, userId: number, { name, phone }: Profile) {
  await db.query('update public.users set name = $2, phone = $3 where id = $1', [userId, name.trim(), phone])
}

export async function deleteExpiredSessions(db: Db) {
  await db.query('delete from public.sessions where expires_at < now()')
}

export async function insertSession(db: Db, tokenHash: string, userId: number, lasts: string, isAdmin: boolean) {
  await db.query(
    `insert into public.sessions (token_hash, user_id, expires_at, is_admin) values ($1, $2, now() + $3::interval, $4)`,
    [tokenHash, userId, lasts, isAdmin],
  )
}

export async function findSessionUser(db: Db, tokenHash: string) {
  const { rows } = await db.query(
    `select u.id, u.business_id as "businessId", u.employee_id as "employeeId"
     from public.sessions s join public.users u on u.id = s.user_id
     where s.token_hash = $1 and s.expires_at > now() and not s.is_admin`,
    [tokenHash],
  )
  return rows[0]
}

export async function isAdminSession(db: Db, tokenHash: string) {
  const { rowCount } = await db.query(
    `select 1 from public.sessions s join public.users u on u.id = s.user_id
     where s.token_hash = $1 and s.expires_at > now() and s.is_admin and u.is_admin`,
    [tokenHash],
  )
  return rowCount !== 0
}

/** The businesses of this owner. Empty for an employee. */
export async function listOwnBusinesses(db: Db, userId: number) {
  return (await db.query('select id, name from public.business where owner_id = $1 order by name, id', [userId])).rows as {
    id: number
    name: string
  }[]
}

export async function isOwnerOf(db: Db, userId: number, businessId: number) {
  const { rowCount } = await db.query('select 1 from public.business where id = $1 and owner_id = $2', [businessId, userId])
  return rowCount === 1
}
