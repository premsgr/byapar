import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { before, test } from 'node:test'
import {
  addParty,
  addProject,
  app,
  balance,
  call,
  enter,
  makeBill,
  nepalToday,
  partyCount,
  project,
  seller,
  signedIn,
} from '../helpers.ts'

// Without the business details there are no bills.
before(() => call('PUT', '/business', seller))

test('a retried entry is stored once, even when both arrive together', async () => {
  const partyId = await addParty()
  const body = { id: randomUUID(), partyId, kind: 'sale', amount: 500, date: '2026-10-05' }
  const results = await Promise.all([1, 2].map(() => call('POST', '/entries', body)))
  assert.deepEqual(results.map((r) => r.status), [201, 201])
  assert.equal((await call('POST', '/entries', { ...body, amount: 900 })).body.error, 'already_saved')
  assert.equal(await balance(partyId), 500)
})

test('bad entries and repeated names are rejected', async () => {
  const id = await addParty()
  assert.equal((await enter(id, 'sale', 100, { settled: 101 })).body.error, 'settled_too_much')
  assert.equal((await enter(id, 'paid', 100, { settled: 50 })).body.error, 'settled_too_much')
  assert.equal((await enter(id, 'sale', 100, { date: '2999-01-01' })).body.error, 'future_date')
  assert.equal((await enter(999999, 'sale', 100)).body.error, 'unknown_party')
  assert.equal((await enter(id, 'gift', 100)).status, 400)
  assert.equal((await enter(id, 'sale', 0)).status, 400)
  assert.equal((await call('POST', '/parties', { name: ` party ${partyCount} ` })).body.error, 'name_taken')
  await addParty()
  assert.equal((await call('PATCH', `/parties/${id}`, { name: `Party ${partyCount}` })).body.error, 'name_taken')
  assert.equal((await call('PATCH', `/parties/${id}`, { openingBalance: -5 })).body.balance, -5)
  assert.equal((await call('GET', '/parties/999999')).status, 404)
})

test('a bill photo comes back unchanged, and only to the owner', async () => {
  const partyId = await addParty()
  const { id } = (await enter(partyId, 'purchase', 100)).body
  const url = `/entries/${id}/photo`
  const photo = Buffer.concat([Buffer.from('ffd8ff', 'hex'), Buffer.alloc(2_000_000, 7)])
  const headers = { ...signedIn(), 'content-type': 'image/jpeg' }
  const put = (url: string, payload: Buffer) => app.inject({ method: 'PUT', url, payload, headers })

  assert.equal((await call('GET', url)).status, 404)
  assert.equal((await put(url, Buffer.from('<script>'))).json().error, 'bad_photo')
  assert.equal((await put(`/entries/${randomUUID()}/photo`, photo)).statusCode, 404)
  assert.equal((await put(url, Buffer.alloc(11 * 1024 * 1024))).statusCode, 413)
  assert.equal((await put(url, photo)).statusCode, 200)

  const res = await app.inject({ url, headers })
  assert.equal(res.headers['content-type'], 'image/jpeg')
  assert.ok(res.rawPayload.equals(photo))
  assert.equal((await app.inject(url)).statusCode, 401)
  assert.equal((await call('GET', `/parties/${partyId}`)).body.entries[0].hasPhoto, true)
})

test('sales and purchases are listed by date, with a total that leaves out cancelled ones', async () => {
  const [supplier, customer] = [await addParty(), await addParty()]
  const projectId = await addProject(customer)
  const on = (date: string, extra = {}) => ({ date, note: 'Ply', ...extra })
  await enter(supplier, 'purchase', 100.1, on('2025-05-01', { settled: 50, projectId }))
  const wrong = (await enter(supplier, 'purchase', 900, on('2025-05-02'))).body.id
  await enter(supplier, 'purchase', 200.2, on('2025-05-31'))
  await enter(supplier, 'purchase', 5, on('2025-06-01'))
  await enter(customer, 'sale', 7, on('2025-05-05', { projectId }))
  await enter(supplier, 'paid', 8, on('2025-05-05'))
  await call('POST', `/entries/${wrong}/void`)
  const may = async (kind: string) => (await call('GET', `/entries?kind=${kind}&from=2025-05-01&to=2025-05-31`)).body
  const { entries: purchases, ...totals } = await may('purchase')
  assert.deepEqual(totals, { count: 2, total: 300.3 })
  assert.deepEqual(purchases.map((p: { amount: number }) => p.amount), [200.2, 900, 100.1])
  assert.equal(purchases[1].voided, true)
  const { settled, projectName, partyId, hasPhoto } = purchases[2]
  assert.deepEqual([settled, projectName, partyId, hasPhoto], [50, 'Hotel', supplier, false])

  assert.equal((await may('sale')).entries[0].billNumber, null)
  const bill = (await makeBill(projectId)).body.id
  const { number } = (await project(projectId)).bills[0]
  const sales = await may('sale')
  assert.deepEqual([sales.count, sales.total, sales.entries.length], [1, 7, 1])
  assert.equal(sales.entries[0].billNumber, number) // sold before the bill was made
  const today = async () =>
    (await call('GET', `/entries?kind=sale&from=${nepalToday}&to=${nepalToday}`)).body.entries
      .filter((e: { partyId: number }) => e.partyId === customer)
      .map((e: { amount: number; billNumber: string; voided: boolean }) => [e.amount, e.billNumber, e.voided])
  assert.deepEqual(await today(), [[69993, number, false]])
  await call('POST', `/bills/${bill}/void`)
  await makeBill(projectId)
  const second = (await project(projectId)).bills[0].number
  assert.deepEqual(await today(), [[69993, second, false], [69993, number, true]])

  assert.equal((await call('GET', '/entries?kind=paid&from=2025-05-01&to=2025-05-31')).status, 400)
})

test('a purchase keeps the supplier bill number, and the PAN comes from the supplier', async () => {
  const { id: supplier } = (await call('POST', '/parties', { name: 'Ply house', pan: '123123123' })).body
  const body = { id: randomUUID(), partyId: supplier, kind: 'purchase', amount: 50, date: '2025-07-01', billNumber: ' 0012-5 ' }
  for (let i = 0; i < 2; i++) assert.equal((await call('POST', '/entries', body)).status, 201)
  assert.equal((await call('POST', '/entries', { ...body, billNumber: '9' })).body.error, 'already_saved')
  const july = async () => (await call('GET', '/entries?kind=purchase&from=2025-07-01&to=2025-07-31')).body.entries[0]
  assert.deepEqual([(await july()).billNumber, (await july()).pan], ['0012-5', '123123123'])
  assert.equal((await call('GET', `/parties/${supplier}`)).body.entries[0].billNumber, '0012-5')
  assert.equal((await enter(supplier, 'sale', 5, { billNumber: '1' })).body.error, 'not_a_purchase')

  // The number can be filled in or corrected later; nothing else about the entry changes.
  assert.equal((await call('PATCH', `/entries/${body.id}`, { billNumber: ' 77 ' })).status, 200)
  const { billNumber, amount } = await july()
  assert.deepEqual([billNumber, amount], ['77', 50])
  assert.equal((await call('PATCH', `/entries/${body.id}`, { billNumber: '1', amount: 9 })).status, 400)
  assert.equal((await call('PATCH', `/entries/${randomUUID()}`, { billNumber: '1' })).status, 404)
  const sale = (await enter(supplier, 'sale', 5)).body.id
  assert.equal((await call('PATCH', `/entries/${sale}`, { billNumber: '1' })).body.error, 'not_a_purchase')

  // An older app does not send the PAN, so it stays.
  assert.equal((await call('PATCH', `/parties/${supplier}`, { phone: '98' })).body.pan, '123123123')
  assert.equal((await call('PATCH', `/parties/${supplier}`, { pan: '12' })).status, 400)
  assert.deepEqual((await project(await addProject(supplier))).customer, { address: '', pan: '123123123' })
  assert.equal((await call('PATCH', `/parties/${supplier}`, { pan: '' })).body.pan, '')
})
