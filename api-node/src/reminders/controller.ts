import type { FastifyInstance } from 'fastify'
import { date, id, money, object, uuid } from '../common/schemas.ts'
import { closeReminder, listReminders, moveReminder, recordReminder, type Reminder } from './service.ts'

const params = object(['id'], { id: uuid })

export function reminderRoutes(app: FastifyInstance) {
  app.get('/reminders', (req) => listReminders(req.db))

  app.post<{ Body: Reminder }>(
    '/reminders',
    {
      schema: {
        body: object(['id', 'partyId', 'kind', 'amount', 'date'], {
          id: uuid,
          partyId: id,
          kind: { enum: ['receive', 'pay'] },
          amount: money,
          date,
          note: { type: 'string', maxLength: 500 },
        }),
      },
    },
    async (req, reply) => {
      const error = await recordReminder(req.db, req.body)
      return error ? reply.code(400).send({ error }) : reply.code(201).send({ id: req.body.id })
    },
  )

  app.patch<{ Params: { id: string }; Body: { date: string } }>(
    '/reminders/:id',
    { schema: { params, body: object(['date'], { date }) } },
    async (req, reply) => {
      const error = await moveReminder(req.db, req.params.id, req.body.date)
      return error ? reply.code(error === 'unknown_reminder' ? 404 : 400).send({ error }) : { id: req.params.id }
    },
  )

  app.post<{ Params: { id: string } }>('/reminders/:id/close', { schema: { params } }, async (req, reply) =>
    (await closeReminder(req.db, req.params.id)) ? { id: req.params.id } : reply.code(404).send({ error: 'not_found' }),
  )
}
