import type { FastifyInstance } from 'fastify'
import { date, id, money, object, uuid } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import {
  getProject,
  listProjects,
  recordCost,
  saveProject,
  setDone,
  voidCost,
  type Cost,
  type Project,
} from './service.ts'

const params = object(['id'], { id: uuid })
const name = { type: 'string', pattern: '\\S', maxLength: 100 }
const note = { type: 'string', maxLength: 500 }

export function projectRoutes(app: FastifyInstance, db: Db) {
  app.get('/projects', () => listProjects(db))

  app.get<{ Params: { id: string } }>(
    '/projects/:id',
    { schema: { params } },
    async (req, reply) => (await getProject(db, req.params.id)) ?? reply.code(404).send({ error: 'not_found' }),
  )

  app.put<{ Params: { id: string }; Body: Project }>(
    '/projects/:id',
    {
      schema: {
        params,
        body: object(['name', 'partyId', 'items'], {
          name,
          partyId: id,
          note,
          items: {
            type: 'array',
            minItems: 1,
            maxItems: 100,
            items: object(['name', 'quantity', 'price'], {
              name,
              quantity: { type: 'number', minimum: 0.01, maximum: 99_999 },
              price: { ...money, minimum: 0 },
              size: { type: 'string', maxLength: 50 },
              note,
              productId: { ...id, type: ['integer', 'null'] },
            }),
          },
        }),
      },
    },
    async (req, reply) => {
      const error = await saveProject(db, req.params.id, req.body)
      return error ? reply.code(400).send({ error }) : getProject(db, req.params.id)
    },
  )

  app.patch<{ Params: { id: string }; Body: { done: boolean } }>(
    '/projects/:id',
    { schema: { params, body: object(['done'], { done: { type: 'boolean' } }) } },
    async (req, reply) =>
      (await setDone(db, req.params.id, req.body.done))
        ? { id: req.params.id }
        : reply.code(404).send({ error: 'not_found' }),
  )

  app.post<{ Params: { id: string }; Body: Cost }>(
    '/projects/:id/costs',
    {
      schema: {
        params,
        body: object(['id', 'kind', 'amount', 'date'], {
          id: uuid,
          kind: { enum: ['labour', 'material', 'other'] },
          amount: money,
          date,
          note,
        }),
      },
    },
    async (req, reply) => {
      const error = await recordCost(db, req.params.id, req.body)
      return error ? reply.code(400).send({ error }) : reply.code(201).send({ id: req.body.id })
    },
  )

  app.post<{ Params: { id: string } }>('/project-costs/:id/void', { schema: { params } }, async (req, reply) =>
    (await voidCost(db, req.params.id)) ? { id: req.params.id } : reply.code(404).send({ error: 'not_found' }),
  )
}
