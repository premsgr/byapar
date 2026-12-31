import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'
import {
  addEmployee,
  addParty,
  addProject,
  balance,
  call,
  enter,
  makeBill,
  project,
  salary,
  seller,
  work,
} from '../helpers.ts'

const addCost = (projectId: string, kind: string, amount: number, extra = {}) =>
  call('POST', `/projects/${projectId}/costs`, { id: randomUUID(), kind, amount, date: '2026-10-05', ...extra })

test('profit is the item total less labour, material and other costs', async () => {
  const customer = await addParty()
  const id = await addProject(customer)
  assert.equal((await project(id)).profit, 70000)

  const worker = await addEmployee(1200)
  const entries = [{ employeeId: worker, hours: 12, projectId: id }]
  assert.equal((await call('PUT', '/attendance', { date: '2026-10-01', entries })).status, 200)
  await work(worker, '2026-10-02', 8) // for no project
  const bought = await enter(await addParty(), 'purchase', 20000, { settled: 5000, projectId: id })
  await addCost(id, 'other', 1500.5)
  await addCost(id, 'labour', 700)
  const extra = (await addCost(id, 'material', 300)).body.id

  let p = await project(id)
  assert.deepEqual([p.labour, p.material, p.other], [2500, 20300, 1500.5])
  assert.equal(p.cost, 24300.5)
  assert.equal(p.profit, 45699.5)
  assert.deepEqual(p.workers, [{ employeeId: worker, name: 'Ram', photo: null, hours: 12, earned: 1800 }])
  assert.equal((await salary(worker)).earned, 3000) // the project does not change the pay

  await call('POST', `/entries/${bought.body.id}/void`)
  await call('POST', `/project-costs/${extra}/void`)
  p = await project(id)
  assert.equal(p.material, 0)
  assert.equal(p.costs.length, 3)
  const listed = (await call('GET', '/projects')).body.find((l: { id: string }) => l.id === id)
  assert.equal(listed.profit, 70000 - 2500 - 1500.5)
  assert.equal(await balance(customer), 0) // nothing is owed until the sale is recorded
})

test('a project sale goes to its own customer, who then cannot change', async () => {
  const [customer, other] = [await addParty(), await addParty()]
  const id = await addProject(customer)
  assert.equal((await enter(other, 'sale', 70000, { projectId: id })).body.error, 'wrong_customer')
  assert.equal((await enter(customer, 'paid', 5, { projectId: id })).body.error, 'not_for_project')
  assert.equal((await enter(customer, 'sale', 5, { projectId: randomUUID() })).body.error, 'unknown_project')
  const sale = await enter(customer, 'sale', 70000, { projectId: id, settled: 10000 })
  assert.equal((await project(id)).sold, 70000)
  assert.equal(await balance(customer), 60000)
  assert.equal((await call('GET', `/parties/${customer}`)).body.entries[0].projectName, 'Hotel')

  const change = { name: 'Hotel', partyId: other, items: [{ name: 'Bed', quantity: 1.5, price: 0.33 }] }
  assert.equal((await call('PUT', `/projects/${id}`, change)).body.error, 'project_sold')
  assert.equal((await project(id)).price, 70000)
  await call('POST', `/entries/${sale.body.id}/void`)
  const changed = (await call('PUT', `/projects/${id}`, change)).body
  assert.equal(changed.partyId, other)
  assert.equal(changed.sold, 0)
  assert.equal(changed.price, 0.5)
  assert.equal(changed.items.length, 1)
})

test('a retried project or cost is stored once, and bad ones are rejected', async () => {
  const partyId = await addParty()
  const id = await addProject(partyId)
  const cost = { id: randomUUID(), kind: 'other', amount: 500, date: '2026-10-05' }
  const results = await Promise.all([1, 2].map(() => call('POST', `/projects/${id}/costs`, cost)))
  assert.deepEqual(results.map((r) => r.status), [201, 201])
  assert.equal((await call('POST', `/projects/${id}/costs`, { ...cost, amount: 9 })).body.error, 'already_saved')
  assert.equal((await project(id)).cost, 500)

  const entry = { id: randomUUID(), partyId, kind: 'purchase', amount: 50, date: '2026-10-05', projectId: id }
  assert.equal((await call('POST', '/entries', entry)).status, 201)
  assert.equal((await call('POST', '/entries', entry)).status, 201)
  assert.equal((await call('POST', '/entries', { ...entry, projectId: undefined })).body.error, 'already_saved')

  const body = { name: 'Home', partyId, items: [{ name: 'Bed', quantity: 1, price: 100 }] }
  const twice = randomUUID()
  await Promise.all([1, 2].map(() => call('PUT', `/projects/${twice}`, body)))
  assert.equal((await project(twice)).price, 100)

  assert.equal((await addCost(id, 'other', 5, { date: '2999-01-01' })).body.error, 'future_date')
  assert.equal((await addCost(randomUUID(), 'other', 5)).body.error, 'unknown_project')
  assert.equal((await addCost(id, 'gift', 5)).status, 400)
  assert.equal((await call('PUT', `/projects/${randomUUID()}`, { ...body, items: [] })).status, 400)
  assert.equal((await call('PUT', `/projects/${randomUUID()}`, { ...body, partyId: 999999 })).body.error, 'unknown_party')
  assert.equal((await call('GET', `/projects/${randomUUID()}`)).status, 404)
  assert.equal((await call('PATCH', `/projects/${randomUUID()}`, { done: true })).status, 404)
})

test('an older app does not erase the size and note of an item', async () => {
  const partyId = await addParty()
  const id = await addProject(partyId, {
    items: [
      { name: 'Table', quantity: 1, price: 5, size: '6 ft', note: 'Glass top' },
      { name: 'Table', quantity: 1, price: 5, size: '4 ft', note: '' },
    ],
  })
  const old = { name: 'Table', quantity: 2, price: 5 }
  const { body } = await call('PUT', `/projects/${id}`, { name: 'Hotel', partyId, items: [old, old, { ...old, name: 'Bed' }] })
  assert.deepEqual(
    body.items.map((i: { size: string; note: string; quantity: number }) => [i.size, i.note, i.quantity]),
    [['6 ft', 'Glass top', 2], ['4 ft', '', 2], ['', '', 2]],
  )
  const cleared = await call('PUT', `/projects/${id}`, { name: 'Hotel', partyId, items: [{ ...old, size: '', note: '' }] })
  assert.deepEqual([cleared.body.items[0].size, cleared.body.items[0].note], ['', ''])
})

test('a project is paid in parts, from an advance before the work to a discount after the bill', async () => {
  await call('PUT', '/business', seller)
  const [customer, other] = [await addParty(), await addParty()]
  const id = await addProject(customer)
  const on = { projectId: id }
  const is = async (received: number, due: number, profit: number, owed: number) => {
    const p = await project(id)
    assert.deepEqual([p.received, p.due, p.profit, await balance(customer)], [received, due, profit, owed])
  }
  assert.equal((await enter(other, 'received', 5, on)).body.error, 'wrong_customer')
  await enter(customer, 'received', 20000, on)
  await is(20000, 50000, 70000, -20000)
  const change = { name: 'Hotel', partyId: other, items: [{ name: 'Bed', quantity: 1, price: 5 }] }
  assert.equal((await call('PUT', `/projects/${id}`, change)).body.error, 'project_sold')

  await enter(customer, 'sale', 30000, { ...on, settled: 1000 })
  await is(21000, 49000, 70000, 9000)
  const bill = (await makeBill(id, { discount: 2000 })).body.id
  await call('PATCH', `/projects/${id}`, { done: true })
  await is(21000, 47000, 68000, 47000)
  await enter(customer, 'received', 30000, on)
  const wrong = (await enter(customer, 'received', 7, on)).body.id
  await call('POST', `/entries/${wrong}/void`)
  await is(51000, 17000, 68000, 17000)

  assert.equal((await enter(customer, 'discount', 5)).body.error, 'unknown_project')
  assert.equal((await enter(customer, 'discount', 17000.01, on)).body.error, 'discount_over_due')
  // The retry asks for more than remains by then, but is the same discount.
  const discount = { id: randomUUID(), partyId: customer, kind: 'discount', amount: 17000, date: '2026-10-05', ...on }
  const results = await Promise.all([1, 2].map(() => call('POST', '/entries', discount)))
  assert.deepEqual(results.map((r) => r.status), [201, 201])
  await is(51000, 0, 51000, 0)
  const p = await project(id)
  assert.equal(p.discount, 19000)
  assert.equal(p.bills[0].total, 68000)
  assert.deepEqual(
    p.payments.map((e: { kind: string; amount: number; voided: boolean }) => [e.kind, e.amount, e.voided]).sort(),
    [['discount', 17000, false], ['received', 20000, false], ['received', 30000, false], ['received', 7, true], ['sale', 1000, false]],
  )

  await call('POST', `/bills/${bill}/void`)
  await is(51000, 2000, 53000, -38000) // the price again, and only the first sale in the balance
})
