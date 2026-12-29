import type { FastifyInstance } from 'fastify'
import { date, id, money, object, uuid } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import {
  listEntries,
  recordEntry,
  setBillNumber,
  voidEntry,
  type Entry,
  type EntryQuery,
} from './service.ts'

const params = object(['id'], { id: uuid })
const billNumber = { type: 'string', maxLength: 50 }

export function entryRoutes(app: FastifyInstance, db: Db) {
  app.post<{ Body: Entry }>(
    '/entries',
    {
      schema: {
        body: object(['id', 'partyId', 'kind', 'amount', 'date'], {
          id: uuid,
          partyId: id,
          kind: { enum: ['sale', 'purchase', 'received', 'paid', 'discount'] },
          amount: money,
          settled: { ...money, minimum: 0 },
          date,
          projectId: uuid,
          reminderId: uuid,
          billNumber,
          note: { type: 'string', maxLength: 500 },
        }),
      },
    },
    async (req, reply) => {
      const error = await recordEntry(db, req.body)
      return error ? reply.code(400).send({ error }) : reply.code(201).send({ id: req.body.id })
    },
  )

  app.get<{ Querystring: EntryQuery }>(
    '/entries',
    {
      schema: {
        querystring: object(['kind', 'from', 'to'], { kind: { enum: ['sale', 'purchase'] }, from: date, to: date }),
      },
    },
    (req) => listEntries(db, req.query),
  )

  app.patch<{ Params: { id: string }; Body: { billNumber: string } }>(
    '/entries/:id',
    { schema: { params, body: object(['billNumber'], { billNumber }) } },
    async (req, reply) => {
      const error = await setBillNumber(db, req.params.id, req.body.billNumber)
      return error ? reply.code(error === 'not_found' ? 404 : 400).send({ error }) : { id: req.params.id }
    },
  )

  app.post<{ Params: { id: string } }>('/entries/:id/void', { schema: { params } }, async (req, reply) => {
    const error = await voidEntry(db, req.params.id)
    return error ? reply.code(error === 'not_found' ? 404 : 400).send({ error }) : { id: req.params.id }
  })
}
