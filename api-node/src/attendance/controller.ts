import type { FastifyInstance } from 'fastify'
import { date, id, money, object, uuid } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import { listAttendance, saveAttendance, type Entry } from './service.ts'

export function attendanceRoutes(app: FastifyInstance, db: Db) {
  app.get<{ Querystring: { date: string } }>(
    '/attendance',
    { schema: { querystring: object(['date'], { date }) } },
    (req) => listAttendance(db, req.query.date),
  )

  app.put<{ Body: { date: string; entries: Entry[] } }>(
    '/attendance',
    {
      schema: {
        body: object(['date', 'entries'], {
          date,
          entries: {
            type: 'array',
            minItems: 1,
            maxItems: 500,
            items: object(['employeeId', 'hours'], {
              employeeId: id,
              hours: { type: 'number', minimum: 0, maximum: 24, multipleOf: 0.5 },
              projectId: { ...uuid, nullable: true },
              advance: object(['id', 'amount'], { id: uuid, amount: money }),
            }),
          },
        }),
      },
    },
    async (req, reply) => {
      const error = await saveAttendance(db, req.body.date, req.body.entries)
      return error ? reply.code(400).send({ error }) : { saved: req.body.entries.length }
    },
  )
}
