import type { FastifyInstance } from 'fastify'
import { date, idParam, money, object, uuid } from '../common/schemas.ts'
import {
  createProduct,
  getProduct,
  listProducts,
  recordMove,
  updateProduct,
  voidMove,
  type Move,
  type NewProduct,
  type ProductDetails,
} from './service.ts'

const details = {
  name: { type: 'string', pattern: '\\S', maxLength: 100 },
  size: { type: 'string', maxLength: 50 },
  price: { ...money, minimum: 0 },
  // The kind, size and colour. The colour is required, so that the size and the count cannot run together.
  codePrefix: { type: 'string', pattern: '^[A-Z]{2,3}[0-9]{0,3}[A-Z]{1,2}$' },
  // The number on furniture that already has a code. Without it the next one is given.
  designNo: { type: 'integer', minimum: 1, maximum: 99_999 },
}
const body = (required: string[], properties: object) => ({
  ...object(required, properties),
  dependencies: { designNo: ['codePrefix'] },
})

export function productRoutes(app: FastifyInstance) {
  app.get('/products', (req) => listProducts(req.db))

  app.get<{ Params: { id: string } }>(
    '/products/:id',
    { schema: { params: idParam } },
    async (req, reply) => (await getProduct(req.db, req.params.id)) ?? reply.code(404).send({ error: 'not_found' }),
  )

  const newProduct = body(['requestId', 'name', 'codePrefix'], { ...details, requestId: uuid })
  app.post<{ Body: NewProduct }>('/products', { schema: { body: newProduct } }, async (req, reply) => {
    const product = await createProduct(req.db, req.body)
    return typeof product === 'string'
      ? reply.code(409).send({ error: product })
      : reply.code(201).send(product)
  })

  app.patch<{ Params: { id: string }; Body: ProductDetails }>(
    '/products/:id',
    { schema: { params: idParam, body: body(['name'], details) } },
    async (req, reply) => {
      const error = await updateProduct(req.db, req.params.id, req.body)
      if (error) return reply.code(error === 'not_found' ? 404 : 409).send({ error })
      return getProduct(req.db, req.params.id)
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
      const error = await recordMove(req.db, Number(req.params.id), req.body)
      return error ? reply.code(400).send({ error }) : reply.code(201).send({ id: req.body.id })
    },
  )

  app.post<{ Params: { id: string } }>(
    '/product-moves/:id/void',
    { schema: { params: object(['id'], { id: uuid }) } },
    async (req, reply) => {
      const error = await voidMove(req.db, req.params.id)
      return error ? reply.code(error === 'not_found' ? 404 : 400).send({ error }) : { id: req.params.id }
    },
  )
}
