import { createHash, randomBytes, scrypt, timingSafeEqual } from 'node:crypto'
import { promisify } from 'node:util'
import type { PoolClient } from 'pg'
import { Refused, refusal, transaction, type BusinessDb, type Db } from '../database/db.ts'
import * as sqls from './sqls.ts'

export { getProfile, isOwnerOf, listOwnBusinesses, removeEmployeeLogin } from './sqls.ts'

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

/** businessId and employeeId are an employee's. An owner has neither: which businesses are theirs is in public.business. */
type User = { id: number } & ({ businessId: number; employeeId: number } | { businessId: null; employeeId: null })

/** An employee who has stopped working cannot get in. */
async function mayEnter(db: Db, user: User) {
  if (user.businessId === null) return true
  return sqls.isActive(db.business(user.businessId), user.employeeId)
}

/**
 * Makes this login an admin with this PIN, and signs it out everywhere. If it is an owner's, it stays one:
 * the same person can be both, with one PIN.
 */
export async function setAdmin(db: Db, phone: string, pin: string) {
  if (!/^\d{10}$/.test(phone)) throw new Error('Phone must be 10 digits')
  if (!/^\d{6}$/.test(pin)) throw new Error('PIN must be 6 digits')
  const user = await sqls.saveAdmin(db, phone, await hashPin(pin))
  if (!user) throw new Error('This phone is an employee\'s login')
  await sqls.endSessions(db, user.id)
}

/** Gives an employee a login or replaces it, and signs them out. Part of a larger transaction. */
export async function saveLogin(
  tx: PoolClient,
  businessId: number,
  employeeId: string | number,
  phone: string,
  pinHash: string,
) {
  // public.users cannot have a foreign key to an employee, who is in the business's own schema.
  if (!(await sqls.employeeExists(tx, employeeId))) throw new Refused('not_found')
  const user = await sqls.saveLogin(tx, businessId, employeeId, phone, pinHash)
  await sqls.endSessions(tx, user.id)
}

/** The error code for a login that could not be saved. */
export function loginError(err: unknown) {
  if ((err as { code?: string }).code === '23505') return 'phone_taken' // unique_violation
  return refusal(err)
}

/** The same on its own. Returns an error code, or null when saved. */
export async function setEmployeeLogin(db: BusinessDb, employeeId: string, phone: string, pin: string) {
  const pinHash = await hashPin(pin)
  try {
    await transaction(db, (tx) => saveLogin(tx, db.businessId, employeeId, phone, pinHash))
    return null
  } catch (err) {
    return loginError(err)
  }
}

/** The user when the PIN is right, or null when it is wrong or the account is locked. */
export async function checkPin(db: Db, column: 'phone' | 'id', value: string | number, pin: string) {
  // Count the attempt before checking the PIN, so parallel guesses cannot get past the limit.
  const user = await sqls.countAttempt(db, column, value)
  if (!user || !(await pinMatches(pin, user.pin_hash))) return null
  await sqls.clearAttempts(db, user.id)
  return user as User & { isAdmin: boolean }
}

/** The user's own change. It signs out their other phones, not this one. False when the old PIN is wrong or locked. */
export async function changePin(db: Db, userId: number, oldPin: string, pin: string, header = '') {
  const user = await checkPin(db, 'id', userId, oldPin)
  if (!user) return false
  await sqls.setPin(db, user.id, await hashPin(pin))
  await sqls.endOtherSessions(db, user.id, hashHeader(header))
  return true
}

export type Profile = { name: string; phone: string }

/** A new phone is a new way in, so it needs the PIN. Returns an error code, or null when saved. */
export async function saveProfile(db: Db, userId: number, { name, phone }: Profile, pin = '') {
  if ((await sqls.getProfile(db, userId)).phone !== phone && !(await checkPin(db, 'id', userId, pin))) return 'wrong_pin'
  try {
    await sqls.updateProfile(db, userId, { name, phone })
    return null
  } catch (err) {
    return loginError(err)
  }
}

/** Signs the user in and returns the token. An admin session opens only the admin page. */
export async function startSession(db: Db, userId: number, isAdmin = false) {
  const token = randomBytes(32).toString('hex')
  await sqls.deleteExpiredSessions(db)
  await sqls.insertSession(db, hashToken(token), userId, isAdmin ? '12 hours' : '180 days', isAdmin)
  return token
}

/** Returns a session token and the role, or null when the phone or PIN is wrong or the account is locked. */
export async function login(db: Db, phone: string, pin: string): Promise<{ token: string; role: Role } | null> {
  const user = await checkPin(db, 'phone', phone, pin)
  if (!user || !(await mayEnter(db, user))) return null
  const role = user.employeeId === null ? 'owner' : 'employee'
  // An admin without a business has nothing to open in the app.
  if (role === 'owner' && !(await sqls.listOwnBusinesses(db, user.id)).length) return null
  return { token: await startSession(db, user.id), role }
}

/** Whose session on the app it is. Null when not signed in. */
export async function signedInUser(db: Db, header = ''): Promise<User | null> {
  const user = await sqls.findSessionUser(db, hashHeader(header))
  return user && (await mayEnter(db, user)) ? user : null
}

/** Signs out the phone or admin page that asks. Its notifications stop with it. */
export const logout = (db: Db, header = '') => sqls.endSession(db, hashHeader(header))

export const isSignedInAdmin = (db: Db, header = '') => sqls.isAdminSession(db, hashHeader(header))
