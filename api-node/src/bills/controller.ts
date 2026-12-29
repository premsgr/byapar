import type { FastifyInstance } from 'fastify'
import { date, id, money, object, pan, range, uuid, type Range } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import type { Files } from '../storage/files.ts'
import { billPdf } from './pdf.ts'
import {
  createBill,
  createDirectBill,
  getBill,
  getBusiness,
  listBills,
  saveBusiness,
  voidBill,
  type Business,
  type DirectBill,
  type NewBill,
} from './service.ts'

const params = object(['id'], { id: uuid })
const filled = { type: 'string', pattern: '\\S', maxLength: 200 }
const billFields = {
  id: uuid,
  date,
  bsDate: { type: 'string', pattern: '^2[0-9]{3}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[0-2])$' },
  discount: { ...money, minimum: 0 },
  customerAddress: { type: 'string', maxLength: 200 },
  customerPan: pan,
}
const line = {
  ...object(['quantity', 'price'], {
    productId: id,
    name: { type: 'string', pattern: '\\S', maxLength: 100 },
    quantity: { type: 'integer', minimum: 1, maximum: 99_999 },
    price: money,
  }),
  oneOf: [{ required: ['productId'] }, { required: ['name'] }],
}

export function billRoutes(app: FastifyInstance, db: Db, files: Files) {
  app.get('/business', () => getBusiness(db))

  app.put<{ Body: Business }>(
    '/business',
    {
      schema: {
        body: object(['name', 'address', 'phone', 'pan', 'vatRegistered'], {
          name: filled,
          address: filled,
          phone: { type: 'string', maxLength: 50 },
          pan: { type: 'string', pattern: '^[0-9]{9}$' },
          vatRegistered: { type: 'boolean' },
        }),
      },
    },
    (req) => saveBusiness(db, req.body),
  )

  app.post<{ Params: { id: string }; Body: NewBill }>(
    '/projects/:id/bills',
    {
      schema: {
        params,
        body: object(Object.keys(billFields), billFields),
      },
    },
    async (req, reply) => {
      const error = await createBill(db, req.params.id, req.body)
      return error ? reply.code(400).send({ error }) : reply.code(201).send({ id: req.body.id })
    },
  )

  app.post<{ Body: DirectBill }>(
    '/bills',
    {
      schema: {
        body: object([...Object.keys(billFields), 'partyId', 'items', 'settled'], {
          ...billFields,
          partyId: id,
          items: { type: 'array', minItems: 1, maxItems: 100, items: line },
          settled: { ...money, minimum: 0 },
        }),
      },
    },
    async (req, reply) => {
      const error = await createDirectBill(db, req.body)
      return error ? reply.code(400).send({ error }) : reply.code(201).send({ id: req.body.id })
    },
  )

  app.get<{ Querystring: Range }>('/bills', { schema: { querystring: range } }, (req) => listBills(db, req.query))

  app.get<{ Params: { id: string } }>(
    '/bills/:id',
    { schema: { params } },
    async (req, reply) => (await getBill(db, req.params.id)) ?? reply.code(404).send({ error: 'not_found' }),
  )

  app.get<{ Params: { id: string } }>('/bills/:id/pdf', { schema: { params } }, async (req, reply) => {
    const bill = await getBill(db, req.params.id)
    if (!bill) return reply.code(404).send({ error: 'not_found' })
    const photos = new Map<string, Buffer>()
    await Promise.all(
      [...new Set(bill.items.flatMap((i) => i.photoKey ?? []))].map(async (key) => {
        try {
          photos.set(key, await files.get(key))
        } catch (err) {
          req.log.error(err, 'printing a bill without a photo') // The customer still needs the bill.
        }
      }),
    )
    return reply.type('application/pdf').send(await billPdf(bill, photos))
  })

  app.post<{ Params: { id: string } }>('/bills/:id/void', { schema: { params } }, async (req, reply) =>
    (await voidBill(db, req.params.id)) ? { id: req.params.id } : reply.code(404).send({ error: 'not_found' }),
  )
}
