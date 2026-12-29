import type { FastifyInstance, FastifyRequest } from 'fastify'
import { money, object, uuid } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import type { Push } from '../push/firebase.ts'
import { notifyAnswered } from '../push/service.ts'
import { declineAdvance, giveAdvance, listAdvances } from './service.ts'

/** The owner's side. Employees ask under /me. */
export function advanceRoutes(app: FastifyInstance, db: Db, push: Push) {
  const params = object(['id'], { id: uuid })
  // Not awaited: a slow or failed notification must not hold up or undo the answer.
  const answered = (req: FastifyRequest, id: string) => {
    notifyAnswered(db, push, id).catch((err) => req.log.error(err))
    return { id }
  }

  app.get('/advance-requests', () => listAdvances(db))

  app.post<{ Params: { id: string }; Body: { amount: number } }>(
    '/advance-requests/:id/give',
    { schema: { params, body: object(['amount'], { amount: money }) } },
    async (req, reply) => {
      const error = await giveAdvance(db, req.params.id, req.body.amount)
      return error ? reply.code(400).send({ error }) : answered(req, req.params.id)
    },
  )

  app.post<{ Params: { id: string } }>('/advance-requests/:id/decline', { schema: { params } }, async (req, reply) =>
    (await declineAdvance(db, req.params.id))
      ? answered(req, req.params.id)
      : reply.code(400).send({ error: 'already_answered' }),
  )
}
