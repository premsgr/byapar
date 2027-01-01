import assert from 'node:assert/strict'
import { test } from 'node:test'
import { addEmployee, call, month, pay, salary, work } from '../helpers.ts'

const next = { from: '2026-11-01', to: '2026-11-30' }

test('26 days, 20 overtime hours and 8,000 taken leaves 26,200', async () => {
  const id = await addEmployee()
  for (let d = 1; d <= 26; d++) await work(id, `2026-10-${String(d).padStart(2, '0')}`, d <= 5 ? 12 : 8)
  await pay(id, 'advance', 5000, '2026-10-10')
  await pay(id, 'advance', 3000, '2026-10-12')
  const s = await salary(id)
  assert.equal(s.overtime, 20)
  assert.equal(s.earned, 34200)
  assert.equal(s.due, 26200)
})

test('a raise keeps old days, even when an old day is corrected', async () => {
  const id = await addEmployee(800)
  await work(id, '2026-10-01', 8)
  await call('PATCH', `/employees/${id}`, { dailyRate: 1000 })
  await work(id, '2026-10-01', 4)
  await work(id, '2026-10-02', 8)
  assert.equal((await salary(id)).earned, 1400)
  await call('PATCH', `/employees/${id}`, { rateFrom: '2026-10-01' })
  assert.equal((await salary(id)).earned, 1500)
})

test('extra advance carries over, and late salary counts for its own month', async () => {
  const id = await addEmployee(800, -500)
  await work(id, '2026-10-01', 8)
  assert.equal((await salary(id)).due, 300)
  assert.equal((await pay(id, 'salary', 301, '2026-11-02', { month })).body.error, 'more_than_due')
  assert.equal((await pay(id, 'salary', 300, '2026-11-02', { month })).status, 201)
  assert.equal((await pay(id, 'salary', 300, '2026-11-02', { month })).body.error, 'more_than_due')
  await pay(id, 'advance', 1000, '2026-11-03')
  assert.equal((await salary(id)).due, 0)
  assert.equal((await salary(id, next)).due, -1000)
  assert.equal((await salary(id, { from: '2026-12-01', to: '2026-12-31' })).carried, -1000)
})
