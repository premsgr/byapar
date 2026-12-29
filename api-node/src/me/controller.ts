import type { FastifyInstance } from 'fastify'
import { askAdvance, listMyAdvances, withdrawAdvance, type AdvanceRequest } from '../advances/service.ts'
import { money, object, range, uuid, type Range } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import type { Files } from '../storage/files.ts'
import { savePhoto } from '../storage/photos.ts'
import type { Push } from '../push/firebase.ts'
import { notifyAsked } from '../push/service.ts'
import { employeeMonth } from '../salary/service.ts'
import { getMyBusiness, getMyProject, listCoworkers, listMyProjects } from './service.ts'

/** Everything an employee may see. They can only look, ask for an advance and change their photo. */
export function meRoutes(app: FastifyInstance, db: Db, files: Files, push: Push) {
  // The employee comes from the sign-in, never from the request.
  app.get<{ Querystring: Range }>('/me/month', { schema: { querystring: range } }, (req) =>
    employeeMonth(db, String(req.employeeId), req.query),
  )

  app.get('/me/coworkers', () => listCoworkers(db))

  app.get('/me/business', () => getMyBusiness(db))

  app.put<{ Body: Buffer<ArrayBuffer> }>('/me/photo', async (req, reply) => {
    const error = await savePhoto(db, files, 'employees', String(req.employeeId), req.body)
    return error ? reply.code(400).send({ error }) : { id: req.employeeId }
  })

  app.get('/me/projects', () => listMyProjects(db))

  app.get<{ Params: { id: string } }>(
    '/me/projects/:id',
    { schema: { params: object(['id'], { id: uuid }) } },
    async (req, reply) => (await getMyProject(db, req.params.id)) ?? reply.code(404).send({ error: 'not_found' }),
  )

  app.get('/me/advances', (req) => listMyAdvances(db, req.employeeId!))

  app.post<{ Body: AdvanceRequest }>(
    '/me/advances',
    {
      schema: {
        body: object(['id', 'amount'], { id: uuid, amount: money, note: { type: 'string', maxLength: 500 } }),
      },
    },
    async (req, reply) => {
      const error = await askAdvance(db, req.employeeId!, req.body)
      if (error) return reply.code(400).send({ error })
      // Not awaited: a slow or failed notification must not hold up or undo the request.
      notifyAsked(db, push).catch((err) => req.log.error(err))
      return reply.code(201).send({ id: req.body.id })
    },
  )

  app.post<{ Params: { id: string } }>(
    '/me/advances/:id/withdraw',
    { schema: { params: object(['id'], { id: uuid }) } },
    async (req, reply) =>
      (await withdrawAdvance(db, req.employeeId!, req.params.id))
        ? { id: req.params.id }
        : reply.code(400).send({ error: 'already_answered' }),
  )
}
