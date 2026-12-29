import type { FastifyInstance } from 'fastify'
import { date, id, money, object, range, uuid } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import type { Push } from '../push/firebase.ts'
import { notifySalary } from '../push/service.ts'
import { recordPayment, voidPayment, type Payment } from './service.ts'

export function paymentRoutes(app: FastifyInstance, db: Db, push: Push) {
  app.post<{ Body: Payment }>(
    '/payments',
    {
      schema: {
        body: {
          ...object(['id', 'employeeId', 'kind', 'amount', 'paidOn'], {
            id: uuid,
            employeeId: id,
            kind: { enum: ['advance', 'expense', 'salary'] },
            amount: money,
            paidOn: date,
            month: range,
            note: { type: 'string', maxLength: 500 },
          }),
          if: { properties: { kind: { const: 'salary' } } },
          then: { required: ['month'] },
        },
      },
    },
    async (req, reply) => {
      const error = await recordPayment(db, req.body)
      if (error) return reply.code(400).send({ error })
      const { id, employeeId, kind, month } = req.body
      // Not awaited: a slow or failed notification must not hold up or undo the payment.
      if (kind === 'salary') notifySalary(db, push, employeeId, month!.from).catch((err) => req.log.error(err))
      return reply.code(201).send({ id })
    },
  )

  app.post<{ Params: { id: string } }>(
    '/payments/:id/void',
    { schema: { params: object(['id'], { id: uuid }) } },
    async (req, reply) =>
      (await voidPayment(db, req.params.id)) ? { id: req.params.id } : reply.code(404).send({ error: 'not_found' }),
  )
}
