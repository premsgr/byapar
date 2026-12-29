import type { FastifyInstance } from 'fastify'
import { date, idParam, money, object, uuid } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import {
  createProduct,
  getProduct,
  listProducts,
  recordMove,
  updateProduct,
  voidMove,
  type Move,
  type ProductDetails,
} from './service.ts'

const body = object(['name'], {
  name: { type: 'string', pattern: '\\S', maxLength: 100 },
  price: { ...money, minimum: 0 },
  // The kind, size and colour. The colour is required, so that the size and the count cannot run together.
  codePrefix: { type: 'string', pattern: '^[A-Z]{2,3}[0-9]{0,3}[A-Z]{1,2}$' },
})

export function productRoutes(app: FastifyInstance, db: Db) {
  app.get('/products', () => listProducts(db))

  app.get<{ Params: { id: string } }>(
    '/products/:id',
    { schema: { params: idParam } },
    async (req, reply) => (await getProduct(db, req.params.id)) ?? reply.code(404).send({ error: 'not_found' }),
  )

  app.post<{ Body: ProductDetails }>('/products', { schema: { body } }, async (req, reply) => {
    const product = await createProduct(db, req.body)
    return product ? reply.code(201).send(product) : reply.code(409).send({ error: 'item_taken' })
  })

  app.patch<{ Params: { id: string }; Body: ProductDetails }>(
    '/products/:id',
    { schema: { params: idParam, body } },
    async (req, reply) => {
      const error = await updateProduct(db, req.params.id, req.body)
      if (error) return reply.code(error === 'not_found' ? 404 : 409).send({ error })
      return getProduct(db, req.params.id)
    },
  )

  app.post<{ Params: { id: string }; Body: Move }>(
    '/products/:id/moves',
    {
      schema: {
        params: idParam,
        body: object(['id', 'from', 'to', 'quantity', 'date'], {
          id: uuid,
          from: { enum: ['parts', 'joined', 'painted', null] },
          to: { enum: ['parts', 'joined', 'painted', 'delivered', null] },
          quantity: { type: 'integer', minimum: 1, maximum: 99_999 },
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
    '/product-moves/:id/void',
    { schema: { params: object(['id'], { id: uuid }) } },
    async (req, reply) => {
      const error = await voidMove(db, req.params.id)
      return error ? reply.code(error === 'not_found' ? 404 : 400).send({ error }) : { id: req.params.id }
    },
  )
}
