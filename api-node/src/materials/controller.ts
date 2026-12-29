import type { FastifyInstance } from 'fastify'
import { date, idParam, money, object, uuid } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import {
  createMaterial,
  getMaterial,
  listMaterials,
  recordMove,
  updateMaterial,
  voidMove,
  type Move,
  type NewMaterial,
} from './service.ts'

const body = object(['name', 'unit'], {
  name: { type: 'string', pattern: '\\S', maxLength: 100 },
  unit: { type: 'string', pattern: '\\S', maxLength: 20 },
})

export function materialRoutes(app: FastifyInstance, db: Db) {
  app.get('/materials', () => listMaterials(db))

  app.get<{ Params: { id: string } }>(
    '/materials/:id',
    { schema: { params: idParam } },
    async (req, reply) => (await getMaterial(db, req.params.id)) ?? reply.code(404).send({ error: 'not_found' }),
  )

  app.post<{ Body: NewMaterial }>('/materials', { schema: { body } }, async (req, reply) => {
    const material = await createMaterial(db, req.body)
    return material ? reply.code(201).send(material) : reply.code(409).send({ error: 'item_taken' })
  })

  app.patch<{ Params: { id: string }; Body: NewMaterial }>(
    '/materials/:id',
    { schema: { params: idParam, body } },
    async (req, reply) => {
      const material = await updateMaterial(db, req.params.id, req.body)
      if (material === null) return reply.code(409).send({ error: 'item_taken' })
      return material ?? reply.code(404).send({ error: 'not_found' })
    },
  )

  app.post<{ Params: { id: string }; Body: Move }>(
    '/materials/:id/moves',
    {
      schema: {
        params: idParam,
        body: object(['id', 'kind', 'quantity', 'date'], {
          id: uuid,
          kind: { enum: ['in', 'used', 'found', 'lost'] },
          quantity: { type: 'number', minimum: 0.01, maximum: 9_999_999 },
          price: { ...money, minimum: 0 },
          projectId: uuid,
          date,
          note: { type: 'string', maxLength: 500 },
        }),
      },
    },
    async (req, reply) => {
      const error = await recordMove(db, Number(req.params.id), req.body)
      return error ? reply.code(400).send({ error }) : reply.code(201).send({ id: req.body.id })
    },
  )

  app.post<{ Params: { id: string } }>(
    '/material-moves/:id/void',
    { schema: { params: object(['id'], { id: uuid }) } },
    async (req, reply) => {
      const error = await voidMove(db, req.params.id)
      return error ? reply.code(error === 'not_found' ? 404 : 400).send({ error }) : { id: req.params.id }
    },
  )
}
