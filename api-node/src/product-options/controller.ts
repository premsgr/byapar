import type { FastifyInstance } from 'fastify'
import { idParam, object } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import { createOption, listOptions, updateOption, type ProductOption } from './service.ts'

const body = {
  ...object(['type', 'name', 'letters'], {
    type: { enum: ['kind', 'colour'] },
    name: { type: 'string', pattern: '\\S', maxLength: 50 },
    letters: { type: 'string', pattern: '^[A-Z]{1,3}$' },
  }),
  // The lengths that a product's codePrefix accepts.
  if: { properties: { type: { const: 'kind' } } },
  then: { properties: { letters: { type: 'string', minLength: 2 } } },
  else: { properties: { letters: { type: 'string', maxLength: 2 } } },
}

export function productOptionRoutes(app: FastifyInstance, db: Db) {
  app.get('/product-options', () => listOptions(db))

  app.post<{ Body: ProductOption }>('/product-options', { schema: { body } }, async (req, reply) => {
    const option = await createOption(db, req.body)
    return typeof option === 'string' ? reply.code(409).send({ error: option }) : reply.code(201).send(option)
  })

  app.put<{ Params: { id: string }; Body: ProductOption }>(
    '/product-options/:id',
    { schema: { params: idParam, body } },
    async (req, reply) => {
      const option = await updateOption(db, req.params.id, req.body)
      return typeof option === 'string'
        ? reply.code(option === 'not_found' ? 404 : 409).send({ error: option })
        : option
    },
  )
}
