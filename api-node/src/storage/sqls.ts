import type { BusinessDb } from '../database/db.ts'

/** The tables with a photo_key. The name goes into the SQL and the file's key, so it never comes from a request. */
export type Table = 'entries' | 'products' | 'employees' | 'public.business' | 'public.users'

export async function rowExists(db: BusinessDb, table: Table, id: string | number) {
  const { rowCount } = await db.query(`select 1 from ${table} where id = $1`, [id])
  return rowCount !== 0
}

export async function setPhotoKey(db: BusinessDb, table: Table, id: string | number, key: string) {
  await db.query(`update ${table} set photo_key = $2 where id = $1`, [id, key])
}

/** Empty when there is no photo or no such row. */
export async function findPhotoKey(db: BusinessDb, table: Table, id: string | number) {
  const { rows } = await db.query(`select photo_key from ${table} where id = $1`, [id])
  return rows[0]?.photo_key as string | null | undefined
}
