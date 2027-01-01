import type { FastifyInstance } from 'fastify'
import { object } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import { setPushId } from './service.ts'

/** For both roles, before a business is chosen. */
export function pushRoutes(app: FastifyInstance, db: Db) {
  const id = { type: 'string', nullable: true, pattern: '^[A-Za-z0-9_-]{10,200}$' }
  app.put<{ Body: { id: string | null; english: boolean } }>('/me/push', { schema: { body: object(['id', 'english'], { id, english: { type: 'boolean' } }) } }, async (req) => {
    await setPushId(db, req.body.id, req.body.english, req.headers.authorization)
    return { ok: true }
  })
}
