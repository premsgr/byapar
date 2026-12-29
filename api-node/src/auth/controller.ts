import type { FastifyInstance } from 'fastify'
import { loginPhone, newPin, object } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import { changePin, getProfile, login, saveProfile, signedInUser, type Profile, type Role } from './service.ts'

declare module 'fastify' {
  interface FastifyRequest {
    userId: number
    /** Null for the owner. */
    employeeId: number | null
  }
}

/** What an employee sees too: the products of a project, their coworkers and the logo. */
const employeePhotos = new Set<string | undefined>([
  '/products/:id/photo',
  '/employees/:id/photo',
  '/business/:id/photo',
])

/** Lets only this role, or everyone who is signed in, use the routes registered on app. */
export function requireRole(app: FastifyInstance, db: Db, role: Role | 'any') {
  app.decorateRequest('userId', 0)
  app.decorateRequest('employeeId', null)
  app.addHook('onRequest', async (req, reply) => {
    const user = await signedInUser(db, req.headers.authorization)
    if (!user) return reply.code(401).send({ error: 'signed_out' })
    req.userId = user.id
    req.employeeId = user.employeeId
    const isPhoto = req.method === 'GET' && employeePhotos.has(req.routeOptions.url)
    if (role === 'owner' && user.employeeId !== null && !isPhoto) return reply.code(403).send({ error: 'owner_only' })
    if (role === 'employee' && user.employeeId === null) return reply.code(403).send({ error: 'employee_only' })
  })
}

export function authRoutes(app: FastifyInstance, db: Db) {
  app.post<{ Body: { phone: string; pin: string } }>(
    '/login',
    {
      schema: {
        body: object(['phone', 'pin'], {
          phone: { type: 'string', maxLength: 20 },
          pin: { type: 'string', maxLength: 20 },
        }),
      },
    },
    async (req, reply) => {
      const session = await login(db, req.body.phone, req.body.pin)
      return session ?? reply.code(401).send({ error: 'wrong_login' })
    },
  )
}

/** The owner's own name and login phone. Their photo is under /users. */
export function profileRoutes(app: FastifyInstance, db: Db) {
  app.get('/me/profile', (req) => getProfile(db, req.userId))

  app.put<{ Body: Profile & { pin?: string } }>(
    '/me/profile',
    {
      schema: {
        body: object(['name', 'phone'], {
          name: { type: 'string', maxLength: 100 },
          phone: loginPhone,
          pin: { type: 'string', maxLength: 20 },
        }),
      },
    },
    async (req, reply) => {
      const error = await saveProfile(db, req.userId, req.body, req.body.pin)
      return error ? reply.code(error === 'phone_taken' ? 409 : 400).send({ error }) : getProfile(db, req.userId)
    },
  )
}

/** For both roles. */
export function pinRoutes(app: FastifyInstance, db: Db) {
  app.put<{ Body: { oldPin: string; pin: string } }>(
    '/me/pin',
    { schema: { body: object(['oldPin', 'pin'], { oldPin: { type: 'string', maxLength: 20 }, pin: newPin }) } },
    async (req, reply) =>
      (await changePin(db, req.userId, req.body.oldPin, req.body.pin, req.headers.authorization))
        ? { ok: true }
        : reply.code(400).send({ error: 'wrong_pin' }),
  )
}
