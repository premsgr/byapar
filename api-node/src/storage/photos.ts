import { randomUUID } from 'node:crypto'
import type { FastifyInstance } from 'fastify'
import { object } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import type { Files } from './files.ts'

/** The tables with a photo_key. The name goes into the SQL and the file's key, so it never comes from a request. */
type Table = 'entries' | 'products' | 'employees' | 'business' | 'users'

/** Lets the routes registered on app receive photos. */
export function acceptPhotos(app: FastifyInstance) {
  app.addContentTypeParser(
    ['image/jpeg', 'image/png'],
    { parseAs: 'buffer', bodyLimit: 10 * 1024 * 1024 },
    (_req, body, done) => done(null, body),
  )
}

/** The type comes from the file itself, never from what the sender claims. */
function imageType(photo: Buffer) {
  if (photo.subarray(0, 3).toString('hex') === 'ffd8ff') return 'image/jpeg'
  if (photo.subarray(0, 8).toString('hex') === '89504e470d0a1a0a') return 'image/png'
  return null
}

/** Returns an error code, or null when saved. A replaced photo stays in the bucket. */
export async function savePhoto(db: Db, files: Files, table: Table, id: string, photo: Buffer<ArrayBuffer>) {
  if (!Buffer.isBuffer(photo) || !imageType(photo)) return 'bad_photo'
  if (!(await db.query(`select 1 from ${table} where id = $1`, [id])).rowCount) return 'not_found'
  const key = `${table}/${id}/${randomUUID()}`
  await files.put(key, photo)
  await db.query(`update ${table} set photo_key = $2 where id = $1`, [id, key])
  return null
}

/** Undefined when there is no photo. */
async function getPhoto(db: Db, files: Files, table: Table, id: string) {
  const { rows } = await db.query(`select photo_key from ${table} where id = $1`, [id])
  if (!rows[0]?.photo_key) return undefined
  const photo = await files.get(rows[0].photo_key)
  return { photo, type: imageType(photo)! }
}

/** Saves and returns the photo of one row. idSchema is the type of the table's id. */
export function photoRoutes(app: FastifyInstance, db: Db, files: Files, table: Table, idSchema: object) {
  const schema = { params: object(['id'], { id: idSchema }) }

  app.put<{ Params: { id: string }; Body: Buffer<ArrayBuffer> }>(
    `/${table}/:id/photo`,
    { schema },
    async (req, reply) => {
      const error = await savePhoto(db, files, table, req.params.id, req.body)
      return error ? reply.code(error === 'not_found' ? 404 : 400).send({ error }) : { id: req.params.id }
    },
  )

  app.get<{ Params: { id: string } }>(`/${table}/:id/photo`, { schema }, async (req, reply) => {
    const found = await getPhoto(db, files, table, req.params.id)
    if (!found) return reply.code(404).send({ error: 'not_found' })
    return reply.type(found.type).header('x-content-type-options', 'nosniff').send(found.photo)
  })
}
