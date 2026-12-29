import type { FastifyInstance } from 'fastify'
import { idParam, object, pan } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import { createParty, getParty, listParties, updateParty, type NewParty } from './service.ts'

const partyFields = {
  name: { type: 'string', pattern: '\\S', maxLength: 100 },
  phone: { type: 'string', maxLength: 20 },
  pan,
  openingBalance: { type: 'number', minimum: -99_999_999, maximum: 99_999_999 },
}

export function partyRoutes(app: FastifyInstance, db: Db) {
  app.get('/parties', () => listParties(db))

  app.get<{ Params: { id: string } }>(
    '/parties/:id',
    { schema: { params: idParam } },
    async (req, reply) => (await getParty(db, req.params.id)) ?? reply.code(404).send({ error: 'not_found' }),
  )

  app.post<{ Body: NewParty }>(
    '/parties',
    { schema: { body: object(['name'], partyFields) } },
    async (req, reply) => {
      const party = await createParty(db, req.body)
      return party ? reply.code(201).send(party) : reply.code(409).send({ error: 'name_taken' })
    },
  )

  app.patch<{ Params: { id: string }; Body: Partial<NewParty> }>(
    '/parties/:id',
    { schema: { params: idParam, body: object([], partyFields) } },
    async (req, reply) => {
      const party = await updateParty(db, req.params.id, req.body)
      if (party === null) return reply.code(409).send({ error: 'name_taken' })
      return party ?? reply.code(404).send({ error: 'not_found' })
    },
  )
}
