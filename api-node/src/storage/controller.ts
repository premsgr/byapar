import type { FastifyInstance, FastifyRequest } from 'fastify'
import { object } from '../common/schemas.ts'
import type { Files } from './files.ts'
import { getPhoto, savePhoto } from './service.ts'
import type { Table } from './sqls.ts'

/** Lets the routes registered on app receive photos. */
export function acceptPhotos(app: FastifyInstance) {
  app.addContentTypeParser(
    ['image/jpeg', 'image/png'],
    { parseAs: 'buffer', bodyLimit: 10 * 1024 * 1024 },
    (_req, body, done) => done(null, body),
  )
}

function routes(app: FastifyInstance, files: Files, table: Table, url: string, schema: object, idOf: (req: FastifyRequest) => string | number) {
  app.put<{ Body: Buffer<ArrayBuffer> }>(url, { schema }, async (req, reply) => {
    const id = idOf(req)
    const error = await savePhoto(req.db, files, table, id, req.body)
    return error ? reply.code(error === 'not_found' ? 404 : 400).send({ error }) : { id }
  })

  app.get(url, { schema }, async (req, reply) => {
    const found = await getPhoto(req.db, files, table, idOf(req))
    if (!found) return reply.code(404).send({ error: 'not_found' })
    return reply.type(found.type).header('x-content-type-options', 'nosniff').send(found.photo)
  })
}

/** Saves and returns the photo of one row. idSchema is the type of the table's id. */
export function photoRoutes(app: FastifyInstance, files: Files, table: 'entries' | 'products' | 'employees', idSchema: object) {
  const schema = { params: object(['id'], { id: idSchema }) }
  routes(app, files, table, `/${table}/:id/photo`, schema, (req) => (req.params as { id: string }).id)
}

/** The logo and the owner's own photo. These tables hold every business, so the id never comes from the request. */
export function ownPhotoRoutes(app: FastifyInstance, files: Files) {
  routes(app, files, 'public.business', '/business/photo', {}, (req) => req.db.businessId)
  routes(app, files, 'public.users', '/me/profile/photo', {}, (req) => req.userId)
}
