import type { FastifyInstance } from 'fastify'
import { loginBody, requireAdmin } from '../auth/controller.ts'
import { checkPin, logout, startSession } from '../auth/service.ts'
import { id, idParam, loginPhone, newPin, object, uuid } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import { createBusiness, listBusinesses, listOwners, resetOwnerPin, type NewBusiness } from './service.ts'

const name = { type: 'string', pattern: '\\S', maxLength: 100 }

/** For the admin app, in the admin folder of this repo. */
export function adminRoutes(app: FastifyInstance, db: Db) {
  app.post<{ Body: { phone: string; pin: string } }>(
    '/admin/login',
    { schema: { body: loginBody } },
    async (req, reply) => {
      const user = await checkPin(db, 'phone', req.body.phone, req.body.pin)
      if (!user?.isAdmin) return reply.code(401).send({ error: 'wrong_login' })
      return { token: await startSession(db, user.id, true) }
    },
  )

  app.register(async (app) => {
    requireAdmin(app, db)

    app.post('/admin/logout', async (req) => {
      await logout(db, req.headers.authorization)
      return { ok: true }
    })

    app.get('/admin/businesses', () => listBusinesses(db))
    app.get('/admin/owners', () => listOwners(db))

    app.post<{ Body: NewBusiness }>(
      '/admin/businesses',
      {
        schema: {
          body: object(['requestId', 'name', 'owner'], {
            requestId: uuid,
            name,
            owner: {
              oneOf: [
                object(['id'], { id }),
                object(['name', 'phone', 'pin'], { name, phone: loginPhone, pin: newPin }),
              ],
            },
          }),
        },
      },
      async (req, reply) => {
        const created = await createBusiness(db, req.body)
        return typeof created === 'string'
          ? reply.code(409).send({ error: created })
          : reply.code(201).send({ id: created })
      },
    )

    app.put<{ Params: { id: string }; Body: { pin: string } }>(
      '/admin/owners/:id/pin',
      { schema: { params: idParam, body: object(['pin'], { pin: newPin }) } },
      async (req, reply) =>
        (await resetOwnerPin(db, req.params.id, req.body.pin))
          ? { id: req.params.id }
          : reply.code(404).send({ error: 'not_found' }),
    )
  })
}
