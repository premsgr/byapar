import { randomUUID } from 'node:crypto'
import type { BusinessDb } from '../database/db.ts'
import type { Files } from './files.ts'
import * as sqls from './sqls.ts'

/** The type comes from the file itself, never from what the sender claims. */
function imageType(photo: Buffer) {
  if (photo.subarray(0, 3).toString('hex') === 'ffd8ff') return 'image/jpeg'
  if (photo.subarray(0, 8).toString('hex') === '89504e470d0a1a0a') return 'image/png'
  return null
}

/** Returns an error code, or null when saved. A replaced photo stays in the bucket. */
export async function savePhoto(db: BusinessDb, files: Files, table: sqls.Table, id: string | number, photo: Buffer<ArrayBuffer>) {
  if (!Buffer.isBuffer(photo) || !imageType(photo)) return 'bad_photo'
  if (!(await sqls.rowExists(db, table, id))) return 'not_found'
  const key = `${db.businessId}/${table.replace('public.', '')}/${id}/${randomUUID()}`
  await files.put(key, photo)
  await sqls.setPhotoKey(db, table, id, key)
  return null
}

/** Undefined when there is no photo. */
export async function getPhoto(db: BusinessDb, files: Files, table: sqls.Table, id: string | number) {
  const key = await sqls.findPhotoKey(db, table, id)
  if (!key) return undefined
  const photo = await files.get(key)
  return { photo, type: imageType(photo)! }
}
