import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'
import { addEmployee, call, month, pay, salary, work } from '../helpers.ts'

test('two salary payments at once: only one is recorded', async () => {
  const id = await addEmployee(800)
  await work(id, '2026-10-01', 8)
  const results = await Promise.all([1, 2].map(() => pay(id, 'salary', 800, '2026-11-01', { month })))
  assert.deepEqual(results.map((r) => r.status).sort(), [201, 400])
})

test('a retried payment is stored once, and a cancelled one stops counting', async () => {
  const id = await addEmployee()
  const body = { id: randomUUID(), employeeId: id, kind: 'advance', amount: 0.29, paidOn: '2026-10-05' }
  assert.equal((await call('POST', '/payments', body)).status, 201)
  assert.equal((await call('POST', '/payments', body)).status, 201)
  assert.equal((await call('POST', '/payments', { ...body, amount: 50 })).body.error, 'already_saved')
  assert.equal((await salary(id)).advance, 0.29)
  await call('POST', `/payments/${body.id}/void`)
  assert.equal((await salary(id)).advance, 0)
})
