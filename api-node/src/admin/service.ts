import { hashPin } from '../auth/service.ts'
import { endSessions } from '../auth/sqls.ts'
import { createSchema, Refused, refusal, transaction, type Db } from '../database/db.ts'
import * as sqls from './sqls.ts'

export { listBusinesses, listOwners } from './sqls.ts'

/** An owner who is already there, or a new one. */
export type NewBusiness = {
  requestId: string
  name: string
  owner: { id: number } | { name: string; phone: string; pin: string }
}

/** Creates the business with its tables, and its owner when new. Returns its id, or an error code when nothing is saved. */
export async function createBusiness(db: Db, { requestId, name, owner }: NewBusiness) {
  const pinHash = 'pin' in owner ? await hashPin(owner.pin) : ''
  try {
    return await transaction(db, async (tx) => {
      const earlier = await sqls.findByRequest(tx, requestId)
      if (earlier) return earlier.id as number
      const saved =
        'id' in owner
          ? await sqls.findOwner(tx, owner.id)
          : await sqls.insertOwner(tx, owner.name.trim(), owner.phone, pinHash)
      if (!saved) throw new Refused('unknown_owner')
      const business = await sqls.insertBusiness(tx, saved.id, name.trim(), requestId)
      await createSchema(tx, business.id)
      return business.id as number
    })
  } catch (err) {
    if ((err as { constraint?: string }).constraint === 'users_phone_key') return 'phone_taken'
    return refusal(err)
  }
}

/** For an owner who has forgotten it. It also signs them out everywhere. False when there is no such owner. */
export async function resetOwnerPin(db: Db, ownerId: string, pin: string) {
  if (!(await sqls.setOwnerPin(db, ownerId, await hashPin(pin)))) return false
  await endSessions(db, ownerId)
  return true
}
