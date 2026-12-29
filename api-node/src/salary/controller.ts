import type { FastifyInstance } from 'fastify'
import { idParam, range, type Range } from '../common/schemas.ts'
import type { Db } from '../database/db.ts'
import { employeeMonth, listSalary } from './service.ts'

export function salaryRoutes(app: FastifyInstance, db: Db) {
  app.get<{ Querystring: Range }>('/salary', { schema: { querystring: range } }, (req) => listSalary(db, req.query))

  app.get<{ Params: { id: string }; Querystring: Range }>(
    '/employees/:id/month',
    { schema: { params: idParam, querystring: range } },
    async (req, reply) =>
      (await employeeMonth(db, req.params.id, req.query)) ?? reply.code(404).send({ error: 'not_found' }),
  )
}
