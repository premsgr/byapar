import { createHash, randomBytes, scrypt, timingSafeEqual } from 'node:crypto'
import { promisify } from 'node:util'
import type { PoolClient } from 'pg'
import { photoNameSql } from '../common/sql.ts'
import { transaction, type Db } from '../database/db.ts'

const derive = promisify(scrypt) as (pin: string, salt: string, length: number) => Promise<Buffer>
const hashToken = (token: string) => createHash('sha256').update(token).digest('hex')
export const hashHeader = (authorization: string) => hashToken(authorization.replace(/^Bearer /, ''))

export async function hashPin(pin: string) {
  const salt = randomBytes(16).toString('hex')
  return `${salt}:${(await derive(pin, salt, 32)).toString('hex')}`
}

async function pinMatches(pin: string, stored: string) {
  const [salt, hash] = stored.split(':')
  return timingSafeEqual(await derive(pin, salt, 32), Buffer.from(hash, 'hex'))
}

export type Role = 'owner' | 'employee'

/** An employee who has stopped working cannot get in. */
const mayEnterSql = `(users.employee_id is null
  or exists (select 1 from employees e where e.id = users.employee_id and e.active))`

/** Sets the owner's login, replacing any earlier one, and signs the owner out. Employees keep theirs. */
export async function setOwner(db: Db, phone: string, pin: string) {
  if (!/^\d{10}$/.test(phone)) throw new Error('Phone must be 10 digits')
  if (!/^\d{6}$/.test(pin)) throw new Error('PIN must be 6 digits')
  await db.query('delete from users where employee_id is null and phone <> $1', [phone])
  const { rows } = await db.query(
    `insert into users (phone, pin_hash) values ($1, $2)
     on conflict (phone) do update
       set pin_hash = excluded.pin_hash, failed_attempts = 0, locked_until = null, employee_id = null
     returning id`,
    [phone, await hashPin(pin)],
  )
  await db.query('delete from sessions where user_id = $1', [rows[0].id])
}

/** Gives an employee a login or replaces it, and signs them out. Part of a larger transaction. */
export async function saveLogin(tx: PoolClient, employeeId: string | number, phone: string, pinHash: string) {
  const { rows } = await tx.query(
    `insert into users (phone, pin_hash, employee_id) values ($1, $2, $3)
     on conflict (employee_id) do update set phone = excluded.phone, pin_hash = excluded.pin_hash,
       failed_attempts = 0, locked_until = null
     returning id`,
    [phone, pinHash, employeeId],
  )
  await tx.query('delete from sessions where user_id = $1', [rows[0].id])
}

/** The error code for a login that could not be saved. */
export function loginError(err: unknown) {
  const { code } = err as { code?: string }
  if (code === '23505') return 'phone_taken' // unique_violation
  if (code === '23503') return 'not_found' // foreign_key_violation
  throw err
}

/** The same on its own. Returns an error code, or null when saved. */
export async function setEmployeeLogin(db: Db, employeeId: string, phone: string, pin: string) {
  const pinHash = await hashPin(pin)
  try {
    await transaction(db, (tx) => saveLogin(tx, employeeId, phone, pinHash))
    return null
  } catch (err) {
    return loginError(err)
  }
}

/** Also signs them out. */
export async function removeEmployeeLogin(db: Db, employeeId: string) {
  await db.query('delete from users where employee_id = $1', [employeeId])
}

/** The user when the PIN is right, or null when it is wrong or the account is locked. */
async function checkPin(db: Db, column: 'phone' | 'id', value: string | number, pin: string) {
  // Count the attempt before checking the PIN, so parallel guesses cannot get past the limit.
  const { rows } = await db.query(
    `update users set
       failed_attempts = case when failed_attempts >= 5 then 1 else failed_attempts + 1 end,
       locked_until = case when failed_attempts = 4 then now() + interval '15 minutes' end
     where ${column} = $1 and (locked_until is null or locked_until < now()) and ${mayEnterSql}
     returning id, pin_hash, employee_id`,
    [value],
  )
  if (!rows[0] || !(await pinMatches(pin, rows[0].pin_hash))) return null
  await db.query('update users set failed_attempts = 0, locked_until = null where id = $1', [rows[0].id])
  return rows[0] as { id: number; employee_id: number | null }
}

/** The user's own change. It signs out their other phones, not this one. False when the old PIN is wrong or locked. */
export async function changePin(db: Db, userId: number, oldPin: string, pin: string, header = '') {
  const user = await checkPin(db, 'id', userId, oldPin)
  if (!user) return false
  await db.query('update users set pin_hash = $2 where id = $1', [user.id, await hashPin(pin)])
  await db.query('delete from sessions where user_id = $1 and token_hash <> $2', [user.id, hashHeader(header)])
  return true
}

export type Profile = { name: string; phone: string }

export async function getProfile(db: Db, userId: number): Promise<Profile & { id: number; photo: string | null }> {
  return (await db.query(`select id, name, phone, ${photoNameSql('users')} as photo from users where id = $1`, [userId])).rows[0]
}

/** A new phone is a new way in, so it needs the PIN. Returns an error code, or null when saved. */
export async function saveProfile(db: Db, userId: number, { name, phone }: Profile, pin = '') {
  if ((await getProfile(db, userId)).phone !== phone && !(await checkPin(db, 'id', userId, pin))) return 'wrong_pin'
  try {
    await db.query('update users set name = $2, phone = $3 where id = $1', [userId, name.trim(), phone])
    return null
  } catch (err) {
    return loginError(err)
  }
}

/** Returns a session token and the role, or null when the phone or PIN is wrong or the account is locked. */
export async function login(db: Db, phone: string, pin: string): Promise<{ token: string; role: Role } | null> {
  const user = await checkPin(db, 'phone', phone, pin)
  if (!user) return null

  const token = randomBytes(32).toString('hex')
  await db.query('delete from sessions where expires_at < now()')
  await db.query(`insert into sessions values ($1, $2, now() + interval '180 days')`, [
    hashToken(token),
    user.id,
  ])
  return { token, role: user.employee_id === null ? 'owner' : 'employee' }
}

/** Whose session it is; employeeId is null for the owner. Null when not signed in. */
export async function signedInUser(db: Db, header = ''): Promise<{ id: number; employeeId: number | null } | null> {
  const { rows } = await db.query(
    `select users.id, users.employee_id as "employeeId" from sessions s join users on users.id = s.user_id
     where s.token_hash = $1 and s.expires_at > now() and ${mayEnterSql}`,
    [hashHeader(header)],
  )
  return rows[0] ?? null
}
