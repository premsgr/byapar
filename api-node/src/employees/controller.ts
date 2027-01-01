import type { FastifyInstance } from 'fastify'
import { removeEmployeeLogin, setEmployeeLogin } from '../auth/service.ts'
import { date, idParam, loginPhone, money, newPin, object, uuid } from '../common/schemas.ts'
import { createEmployee, listEmployees, updateEmployee, type EmployeeChanges, type NewEmployee } from './service.ts'

const employeeFields = {
  name: { type: 'string', pattern: '\\S', maxLength: 100 },
  phone: { type: 'string', maxLength: 20 },
  dailyRate: money,
  openingBalance: { type: 'number', minimum: -99_999_999, maximum: 99_999_999 },
}

export function employeeRoutes(app: FastifyInstance) {
  app.get('/employees', (req) => listEmployees(req.db))

  app.post<{ Body: NewEmployee & { pin?: string } }>(
    '/employees',
    {
      schema: {
        body: {
          ...object(['requestId', 'name', 'dailyRate'], { requestId: uuid, ...employeeFields, pin: newPin }),
          if: { required: ['pin'] },
          then: { required: ['phone'], properties: { phone: loginPhone } },
        },
      },
    },
    async (req, reply) => {
      const employee = await createEmployee(req.db, req.body, req.body.pin)
      return typeof employee === 'string'
        ? reply.code(409).send({ error: employee })
        : reply.code(201).send(employee)
    },
  )

  app.patch<{ Params: { id: string }; Body: EmployeeChanges }>(
    '/employees/:id',
    {
      schema: {
        params: idParam,
        body: object([], { ...employeeFields, active: { type: 'boolean' }, rateFrom: date }),
      },
    },
    async (req, reply) =>
      (await updateEmployee(req.db, req.params.id, req.body)) ?? reply.code(404).send({ error: 'not_found' }),
  )

  app.put<{ Params: { id: string }; Body: { phone: string; pin: string } }>(
    '/employees/:id/login',
    {
      schema: {
        params: idParam,
        body: object(['phone', 'pin'], { phone: loginPhone, pin: newPin }),
      },
    },
    async (req, reply) => {
      const error = await setEmployeeLogin(req.db, req.params.id, req.body.phone, req.body.pin)
      return error ? reply.code(error === 'not_found' ? 404 : 409).send({ error }) : { id: req.params.id }
    },
  )

  app.post<{ Params: { id: string } }>(
    '/employees/:id/login/remove',
    { schema: { params: idParam } },
    async (req) => {
      await removeEmployeeLogin(req.db, req.params.id)
      return { id: req.params.id }
    },
  )
}
