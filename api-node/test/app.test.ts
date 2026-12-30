// Needs an empty throwaway database and a MinIO: TEST_DATABASE_URL, MINIO_URL, MINIO_PASSWORD.
import assert from 'node:assert/strict'
import { createVerify, generateKeyPairSync, randomUUID } from 'node:crypto'
import { after, before, mock, test } from 'node:test'
import { setTimeout as wait } from 'node:timers/promises'
import { buildApp } from '../src/app.ts'
import { setOwner } from '../src/auth/service.ts'
import { connect, migrate } from '../src/database/db.ts'
import { connectPush, type Push } from '../src/push/firebase.ts'
import { notifyAttendance, notifyDue, untilReminder } from '../src/push/service.ts'
import { connectFiles } from '../src/storage/files.ts'

const db = connect(process.env.TEST_DATABASE_URL)
const pushed: string[] = []
let pushFails = false
const push: Push = async (id, { title, data }) => {
  if (pushFails) throw new Error('Google is down')
  pushed.push([id, title, data.from].filter(Boolean).join(' '))
  return !id.startsWith('gone')
}
const app = buildApp(db, connectFiles(), push)
let token = ''

async function call(method: 'GET' | 'POST' | 'PUT' | 'PATCH', url: string, payload?: object) {
  const res = await app.inject({ method, url, payload, headers: { authorization: `Bearer ${token}` } })
  return { status: res.statusCode, body: res.json() }
}
const login = async (pin: string) =>
  (await app.inject({ method: 'POST', url: '/login', payload: { phone: '9800000000', pin } })).statusCode

async function addEmployee(dailyRate = 1200, openingBalance = 0) {
  return (await call('POST', '/employees', { name: 'Ram', dailyRate, openingBalance })).body.id as number
}
const work = (employeeId: number, date: string, hours: number) =>
  call('PUT', '/attendance', { date, entries: [{ employeeId, hours }] })
const pay = (employeeId: number, kind: string, amount: number, paidOn: string, extra = {}) =>
  call('POST', '/payments', { id: randomUUID(), employeeId, kind, amount, paidOn, ...extra })

const month = { from: '2026-10-01', to: '2026-10-31' }
const next = { from: '2026-11-01', to: '2026-11-30' }
const salary = async (employeeId: number, m = month) =>
  (await call('GET', `/employees/${employeeId}/month?from=${m.from}&to=${m.to}`)).body.salary

before(async () => {
  await migrate(db)
  await setOwner(db, '9800000000', '123456')
  const res = await app.inject({
    method: 'POST',
    url: '/login',
    payload: { phone: '9800000000', pin: '123456' },
  })
  token = res.json().token
})
after(async () => {
  await app.close()
  await db.end()
})

test('26 days, 20 overtime hours and 8,000 taken leaves 26,200', async () => {
  const id = await addEmployee()
  for (let d = 1; d <= 26; d++) await work(id, `2026-10-${String(d).padStart(2, '0')}`, d <= 5 ? 12 : 8)
  await pay(id, 'advance', 5000, '2026-10-10')
  await pay(id, 'expense', 3000, '2026-10-12')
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

test('bad input is rejected', async () => {
  const id = await addEmployee()
  assert.equal((await work(id, '2026-10-01', 25)).status, 400)
  assert.equal((await work(id, '2999-01-01', 8)).body.error, 'future_date')
  assert.equal((await work(999999, '2026-10-01', 8)).status, 400)
  assert.equal((await call('PUT', '/attendance', { date: '2026-10-01', entries: [{ employeeId: id, hours: null }] })).status, 400)
  assert.equal((await pay(id, 'advance', -5, '2026-10-01')).status, 400)
  assert.equal((await pay(id, 'salary', 5, '2026-10-01')).status, 400)
})

let partyCount = 0
const addParty = async (openingBalance = 0) =>
  (await call('POST', '/parties', { name: `Party ${++partyCount}`, openingBalance })).body.id as number
const enter = (partyId: number, kind: string, amount: number, extra = {}) =>
  call('POST', '/entries', { id: randomUUID(), partyId, kind, amount, date: '2026-10-05', ...extra })
const balance = async (partyId: number) => (await call('GET', `/parties/${partyId}`)).body.balance

test('sales and purchases move the balance, less what was paid on the spot', async () => {
  const id = await addParty(1000)
  await enter(id, 'sale', 50000, { settled: 20000 })
  assert.equal(await balance(id), 31000)
  await enter(id, 'received', 31000)
  assert.equal(await balance(id), 0)
  await enter(id, 'purchase', 12000.5, { settled: 2000 })
  assert.equal(await balance(id), -10000.5)
  const paid = await enter(id, 'paid', 10000.5)
  assert.equal(await balance(id), 0)
  await call('POST', `/entries/${paid.body.id}/void`)
  assert.equal(await balance(id), -10000.5)
  const listed = (await call('GET', '/parties')).body.find((p: { id: number }) => p.id === id)
  assert.equal(listed.balance, -10000.5)
})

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
  const headers = { authorization: `Bearer ${token}`, 'content-type': 'image/jpeg' }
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

async function addProject(partyId: number, extra = {}) {
  const id = randomUUID()
  const items = [
    { name: 'Chair', quantity: 12, price: 4500 },
    { name: 'Table', quantity: 1, price: 16000 },
  ]
  const res = await call('PUT', `/projects/${id}`, { name: 'Hotel', partyId, items, ...extra })
  assert.equal(res.status, 200)
  return id
}
const project = async (id: string) => (await call('GET', `/projects/${id}`)).body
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

test('attendance suggests the last open project, and an older app does not erase it', async () => {
  const id = await addProject(await addParty())
  const worker = await addEmployee()
  const mark = (date: string, hours: number, extra = {}) =>
    call('PUT', '/attendance', { date, entries: [{ employeeId: worker, hours, ...extra }] })
  const day = async (date: string) =>
    (await call('GET', `/attendance?date=${date}`)).body.find((r: { employeeId: number }) => r.employeeId === worker)

  await mark('2026-10-01', 8, { projectId: id })
  await mark('2026-10-02', 0, { projectId: null })
  assert.equal((await day('2026-10-02')).projectId, null)
  assert.deepEqual(await day('2026-10-03'), {
    employeeId: worker, name: 'Ram', hours: null, projectId: id, projectName: 'Hotel', photo: null, advanceToday: 0,
  })
  await mark('2026-10-01', 4)
  assert.equal((await project(id)).labour, 600)
  await call('PATCH', `/projects/${id}`, { done: true })
  assert.equal((await day('2026-10-03')).projectId, null)
  assert.equal((await day('2026-10-01')).projectName, 'Hotel')
  await mark('2026-10-01', 4, { projectId: null })
  assert.equal((await project(id)).labour, 0)
  assert.equal((await mark('2026-10-01', 4, { projectId: randomUUID() })).body.error, 'unknown_project')
  assert.equal((await day('2026-10-01')).projectId, null)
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

const addProduct = async (name: string = randomUUID()) => (await call('POST', '/products', { name })).body.id as number
const move = (productId: number, from: string | null, to: string | null, quantity: number, extra = {}) =>
  call('POST', `/products/${productId}/moves`, { id: randomUUID(), from, to, quantity, date: '2026-10-05', ...extra })
const counts = async (id: number) => {
  const { parts, joined, painted } = (await call('GET', `/products/${id}`)).body
  return [parts, joined, painted]
}

test('a product has its own photo, and a replaced one is told apart', async () => {
  const id = await addProduct()
  const url = `/products/${id}/photo`
  const headers = { authorization: `Bearer ${token}`, 'content-type': 'image/jpeg' }
  const jpeg = (fill: number) => Buffer.concat([Buffer.from('ffd8ff', 'hex'), Buffer.alloc(1000, fill)])
  const put = (url: string, payload: Buffer) => app.inject({ method: 'PUT', url, payload, headers })
  const photo = async () => (await call('GET', `/products/${id}`)).body.photo

  assert.equal(await photo(), null)
  assert.equal((await call('GET', url)).status, 404)
  assert.equal((await put(url, Buffer.from('<script>'))).json().error, 'bad_photo')
  assert.equal((await put('/products/999999/photo', jpeg(1))).statusCode, 404)
  assert.equal((await put(url, jpeg(1))).statusCode, 200)
  const first = await photo()
  assert.ok(first)
  assert.equal((await put(url, jpeg(2))).statusCode, 200)
  assert.notEqual(await photo(), first)
  assert.ok((await app.inject({ url, headers })).rawPayload.equals(jpeg(2)))
  assert.equal((await app.inject(url)).statusCode, 401)
})

test('furniture moves between stages and never goes below zero', async () => {
  const id = await addProduct()
  assert.deepEqual(await counts(id), [0, 0, 0])
  const made = (await move(id, null, 'parts', 10)).body.id
  await move(id, 'parts', 'joined', 6)
  const painted = (await move(id, 'joined', 'painted', 5)).body.id
  const sent = (await move(id, 'painted', 'delivered', 5)).body.id
  assert.deepEqual(await counts(id), [4, 1, 0])
  assert.equal((await move(id, 'parts', 'joined', 5)).body.error, 'not_enough')

  assert.equal((await call('POST', `/product-moves/${made}/void`)).body.error, 'moved_on')
  assert.equal((await call('POST', `/product-moves/${painted}/void`)).body.error, 'moved_on')
  assert.equal((await call('POST', `/product-moves/${sent}/void`)).status, 200)
  assert.equal((await call('POST', `/product-moves/${sent}/void`)).status, 200)
  assert.equal((await call('POST', `/product-moves/${painted}/void`)).status, 200)
  assert.deepEqual(await counts(id), [4, 6, 0])

  await move(id, 'joined', null, 2) // two were missing when he counted
  assert.deepEqual(await counts(id), [4, 4, 0])
  const listed = (await call('GET', '/products')).body.find((p: { id: number }) => p.id === id)
  assert.equal(listed.joined, 4)
})

test('two moves at once cannot take the same pieces, and a retry counts once', async () => {
  const id = await addProduct()
  await move(id, null, 'parts', 5)
  const results = await Promise.all([1, 2].map(() => move(id, 'parts', 'joined', 5)))
  assert.deepEqual(results.map((r) => r.status).sort(), [201, 400])
  const body = { id: randomUUID(), from: 'joined', to: 'delivered', quantity: 5, date: '2026-10-05' }
  for (let i = 0; i < 2; i++) assert.equal((await call('POST', `/products/${id}/moves`, body)).status, 201)
  assert.equal((await call('POST', `/products/${id}/moves`, { ...body, quantity: 1 })).body.error, 'already_saved')
  assert.deepEqual(await counts(id), [0, 0, 0])
})

const addMaterial = async () =>
  (await call('POST', '/materials', { name: randomUUID(), unit: 'kg' })).body.id as number
const moveMaterial = (id: number, kind: string, quantity: number, extra = {}) =>
  call('POST', `/materials/${id}/moves`, { id: randomUUID(), kind, quantity, date: '2026-10-05', ...extra })
const material = async (id: number) => (await call('GET', `/materials/${id}`)).body

test('material used for a project becomes its cost, and stock never goes below zero', async () => {
  const id = await addMaterial()
  const projectId = await addProject(await addParty())
  assert.equal((await material(id)).price, null)
  const first = (await moveMaterial(id, 'in', 0.1, { price: 100 })).body.id
  await moveMaterial(id, 'in', 0.2, { price: 120.5, date: '2026-10-06' })
  assert.equal((await material(id)).quantity, 0.3)
  assert.equal((await material(id)).price, 120.5)
  const body = { id: randomUUID(), kind: 'used', quantity: 0.3, price: 120.5, projectId, date: '2026-10-07' }
  for (let i = 0; i < 2; i++) assert.equal((await call('POST', `/materials/${id}/moves`, body)).status, 201)
  assert.equal((await material(id)).quantity, 0)
  let p = await project(projectId)
  assert.deepEqual([p.material, p.cost, p.profit], [36.15, 36.15, 70000 - 36.15])
  assert.equal(p.materials[0].cost, 36.15)

  assert.equal((await moveMaterial(id, 'used', 0.01)).body.error, 'not_enough')
  assert.equal((await moveMaterial(id, 'lost', 1)).body.error, 'not_enough')
  assert.equal((await call('POST', `/material-moves/${first}/void`)).body.error, 'moved_on')
  await call('POST', `/material-moves/${body.id}/void`)
  assert.equal((await call('POST', `/material-moves/${first}/void`)).status, 200)
  p = await project(projectId)
  assert.deepEqual([p.cost, p.materials.length], [0, 0])
  await moveMaterial(id, 'found', 2)
  await moveMaterial(id, 'lost', 0.5)
  assert.equal((await material(id)).quantity, 1.7)
})

test('bad stock entries are rejected', async () => {
  const [id, materialId] = [await addProduct('Sofa'), await addMaterial()]
  const projectId = await addProject(await addParty())
  assert.equal((await call('PATCH', '/products/999999', { name: 'x' })).status, 404)
  assert.equal((await move(id, null, null, 1)).body.error, 'same_stage')
  assert.equal((await move(id, null, 'parts', 1.5)).status, 400)
  assert.equal((await move(id, null, 'sold', 1)).status, 400)
  assert.equal((await move(id, null, 'parts', 1, { date: '2999-01-01' })).body.error, 'future_date')
  assert.equal((await move(999999, null, 'parts', 1)).body.error, 'unknown_product')
  assert.equal((await moveMaterial(materialId, 'in', 1, { projectId })).body.error, 'not_for_project')
  assert.equal((await moveMaterial(materialId, 'used', 1, { projectId: randomUUID() })).body.error, 'unknown_project')
  assert.equal((await moveMaterial(materialId, 'in', -1)).status, 400)
  assert.equal((await moveMaterial(999999, 'in', 1)).body.error, 'unknown_material')
  assert.equal((await call('POST', `/material-moves/${randomUUID()}/void`)).status, 404)
})

const seller = { name: 'Byapar', address: 'Butwal', phone: '', pan: '123456789', vatRegistered: false }
const nepalToday = new Date(Date.now() + 5.75 * 3600_000).toISOString().slice(0, 10)
const bsYear = Number(nepalToday.slice(0, 4)) + 57
const makeBill = (projectId: string, extra = {}) =>
  call('POST', `/projects/${projectId}/bills`, {
    id: randomUUID(), date: nepalToday, bsDate: `${bsYear}-09-13`, discount: 0, customerAddress: '', customerPan: '', ...extra,
  })
const series = (start: number) => `${start}/${String((start + 1) % 100).padStart(2, '0')}`

test('a bill needs the business details, and puts its total in the balance', async () => {
  const customer = await addParty()
  const id = await addProject(customer)
  assert.equal((await makeBill(id)).body.error, 'no_business')
  assert.equal((await call('PUT', '/business', { ...seller, pan: '12' })).status, 400)
  assert.equal((await call('PUT', '/business', seller)).body.pan, '123456789')

  await enter(customer, 'sale', 20000, { projectId: id })
  const body = { id: randomUUID(), discount: 5000, customerAddress: 'Palpa', customerPan: '987654321' }
  const results = await Promise.all([1, 2].map(() => makeBill(id, body)))
  assert.deepEqual(results.map((r) => r.status), [201, 201])
  let p = await project(id)
  assert.equal(p.bills.length, 1)
  assert.deepEqual([p.bills[0].number, p.bills[0].vat, p.bills[0].total], [`${series(bsYear)}-1`, 0, 65000])
  assert.deepEqual([p.discount, p.sold, p.profit], [5000, 65000, 65000])
  assert.deepEqual(p.customer, { address: 'Palpa', pan: '987654321' })
  assert.equal(await balance(customer), 65000)

  // Everything the bill was made from stays as it is until the bill is cancelled.
  assert.equal((await makeBill(id)).body.error, 'billed')
  assert.equal((await enter(customer, 'sale', 1, { projectId: id })).body.error, 'billed')
  const [sale] = (await call('GET', `/parties/${customer}`)).body.entries
  assert.equal((await call('POST', `/entries/${sale.id}/void`)).body.error, 'billed')
  const change = { name: 'Hotel', partyId: customer, items: [{ name: 'Bed', quantity: 1, price: 15000 }] }
  assert.equal((await call('PUT', `/projects/${id}`, change)).body.error, 'billed')

  assert.equal((await call('POST', `/bills/${body.id}/void`)).status, 200)
  assert.equal((await call('POST', `/bills/${body.id}/void`)).status, 200)
  assert.equal(await balance(customer), 20000)
  p = await project(id)
  assert.deepEqual([p.discount, p.sold, p.bills[0].voided], [0, 20000, true])
  assert.equal((await call('PUT', `/projects/${id}`, change)).status, 200)
  assert.equal((await makeBill(id)).body.error, 'sold_more')
  assert.equal((await project(id)).bills.length, 1)
})

test('bill numbers run in order in each fiscal year, and VAT is charged only when registered', async () => {
  const partyId = await addParty()
  const ids = await Promise.all([1, 2, 3].map(() => addProject(partyId)))
  assert.deepEqual((await Promise.all(ids.map((id) => makeBill(id)))).map((r) => r.status), [201, 201, 201])
  const numbers = await Promise.all(ids.map(async (id) => (await project(id)).bills[0].number))
  // Number 1 belongs to the cancelled bill of the last test, and the refused bill used none.
  assert.deepEqual(numbers.sort(), [2, 3, 4].map((n) => `${series(bsYear)}-${n}`))

  const billsOf = async (from: string, to: string) => (await call('GET', `/bills?from=${from}&to=${to}`)).body
  const { bills: listed, ...totals } = await billsOf(nepalToday, nepalToday)
  assert.deepEqual(totals, { count: 3, total: 210000, vat: 0 }) // without the cancelled one
  assert.deepEqual(await billsOf('2026-10-01', '2026-10-31'), { count: 0, total: 0, vat: 0, bills: [] })
  assert.equal((await call('GET', '/bills')).status, 400)
  assert.deepEqual(
    listed.map((b: { number: string; voided: boolean }) => [b.number, b.voided]),
    [4, 3, 2, 1].map((n) => [`${series(bsYear)}-${n}`, n === 1]),
  )
  assert.equal(listed[3].total, 65000)
  assert.equal(listed[3].projectName, 'Hotel')

  await call('PUT', '/business', { ...seller, vatRegistered: true })
  const id = await addProject(partyId)
  const bill = (await makeBill(id, { discount: 0.55, bsDate: `${bsYear}-03-31` })).body.id
  const p = await project(id)
  assert.equal(p.bills[0].number, `${series(bsYear - 1)}-1`)
  assert.deepEqual([p.bills[0].vat, p.bills[0].total, p.sold], [9099.93, 79099.38, 79099.38])
  assert.equal(p.profit, 69999.45) // the tax is not income
  const { total, vat } = await billsOf(nepalToday, nepalToday)
  assert.deepEqual([total, vat], [289099.38, 9099.93])

  const headers = { authorization: `Bearer ${token}` }
  const pdf = await app.inject({ url: `/bills/${bill}/pdf`, headers })
  assert.equal(pdf.headers['content-type'], 'application/pdf')
  assert.equal(pdf.rawPayload.subarray(0, 5).toString(), '%PDF-')
  assert.equal((await app.inject(`/bills/${bill}/pdf`)).statusCode, 401)
  await call('PUT', '/business', seller)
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

test('a new product gets the next code of its kind, and keeps it once billed', async () => {
  const add = (codePrefix?: string, extra = {}) =>
    call('POST', '/products', { name: randomUUID(), price: 25000, codePrefix, ...extra })
  const sofas = await Promise.all([1, 2, 3].map(() => add('SO3W')))
  assert.deepEqual(sofas.map((r) => r.body.code).sort(), ['SO3W1', 'SO3W2', 'SO3W3'])
  assert.equal(sofas[0].body.price, 25000)
  assert.equal((await add('SO3B')).body.code, 'SO3B1')
  assert.equal((await add('SOW')).body.code, 'SOW1')
  for (const bad of ['SO3', 'so3w', 'S3W', 'SO3W1']) assert.equal((await add(bad)).status, 400)

  // An older app sends only the name, which must not erase the price or the code.
  const { id, code } = sofas[0].body
  const patch = (body: object) => call('PATCH', `/products/${id}`, { name: 'Old app sofa', ...body })
  assert.deepEqual([(await patch({})).body.code, (await patch({})).body.price], [code, 25000])
  assert.equal((await patch({ codePrefix: 'SO3W' })).body.code, code)
  assert.equal((await patch({ codePrefix: 'SO2W' })).body.code, 'SO2W1')

  const items = [{ productId: id, quantity: 1, price: 1 }]
  assert.equal((await directBill(await addParty(), items)).status, 201)
  assert.equal((await patch({ codePrefix: 'SO4W' })).body.error, 'code_used')
  assert.equal((await patch({ price: 5 })).body.price, 5)
})

test('designs share a name, and keep the code and size they already had', async () => {
  const add = (extra: object) => call('POST', '/products', { name: 'Sofa', codePrefix: 'SO3G', ...extra })
  const first = (await add({ designNo: 53, size: ' 7x4 ' })).body
  assert.deepEqual([first.code, first.size], ['SO3G53', '7x4'])
  assert.equal((await add({ designNo: 53 })).body.error, 'code_taken')

  // A retry corrects the product it already saved, instead of adding another.
  const requestId = randomUUID()
  const next = (await add({ requestId })).body
  assert.equal(next.code, 'SO3G54')
  const retried = await add({ requestId, size: '6x3' })
  assert.deepEqual([retried.status, retried.body.id, retried.body.code, retried.body.size], [201, next.id, 'SO3G54', '6x3'])

  const patch = (body: object) => call('PATCH', `/products/${next.id}`, { name: 'Sofa', ...body })
  assert.equal((await patch({})).body.size, '6x3') // an older app does not send the size
  assert.equal((await patch({ codePrefix: 'SO3G', designNo: 53 })).body.error, 'code_taken')
  assert.equal((await patch({ codePrefix: 'SO3G', designNo: 60, size: '' })).body.code, 'SO3G60')
  assert.equal((await patch({})).body.size, '')
  assert.equal((await patch({ designNo: 61 })).status, 400)
  assert.equal((await add({ designNo: 0 })).status, 400)
})

const directBill = (partyId: number, items: object[], extra = {}) =>
  call('POST', '/bills', {
    id: randomUUID(), date: nepalToday, bsDate: `${bsYear}-09-13`, discount: 0, customerAddress: '', customerPan: '',
    partyId, items, settled: 0, ...extra,
  })
const getBill = async (id: string) => (await call('GET', `/bills/${id}`)).body
const count = (number: string) => Number(number.split('-')[1])

test('a bill without a project adds the sale and takes the pieces out of stock', async () => {
  const customer = await addParty()
  const add = async (codePrefix: string) =>
    (await call('POST', '/products', { name: randomUUID(), codePrefix })).body as { id: number; code: string }
  const [sofa, chair, table] = [await add('SOW'), await add('CHW'), await add('TAW')]
  await move(sofa.id, null, 'painted', 5)
  await move(chair.id, null, 'painted', 1)
  await move(table.id, null, 'parts', 4)
  const items = [
    { productId: sofa.id, quantity: 2, price: 25000 },
    { productId: chair.id, quantity: 4, price: 3000.5 }, // more than there are
    { name: ' Repair ', quantity: 1, price: 500 },
    { productId: sofa.id, quantity: 1, price: 24000 },
    { productId: table.id, quantity: 1, price: 10000 }, // none painted yet
  ]
  const body = { id: randomUUID(), discount: 2, settled: 6500, customerAddress: 'Palpa', customerPan: '987654321' }
  const results = await Promise.all([1, 2].map(() => directBill(customer, items, body)))
  assert.deepEqual(results.map((r) => r.status), [201, 201])
  const bill = await getBill(body.id)
  assert.equal(bill.total, 96500)
  assert.deepEqual(bill.items[0].code, sofa.code)
  assert.deepEqual(bill.items[2], { name: 'Repair', quantity: 1, price: 500, amount: 500 })
  assert.equal(await balance(customer), 90000)
  assert.deepEqual([await counts(sofa.id), await counts(chair.id), await counts(table.id)], [[0, 0, 2], [0, 0, 0], [4, 0, 0]])
  assert.deepEqual((await call('GET', `/parties/${customer}`)).body.customer, { address: 'Palpa', pan: '987654321' })
  assert.equal((await directBill(customer, items, { ...body, settled: 0 })).body.error, 'already_saved')
  assert.equal((await directBill(customer, items.slice(1), body)).body.error, 'already_saved')

  // Project bills carry on from the same count, and the list shows both kinds.
  const projectId = await addProject(customer)
  await makeBill(projectId)
  assert.equal(count((await project(projectId)).bills[0].number), count(bill.number) + 1)
  const listed = (await call('GET', `/bills?from=${nepalToday}&to=${nepalToday}`)).body.bills
  assert.equal(listed.find((b: { id: string }) => b.id === body.id).projectId, null)

  // Its sale and its stock go only with the bill.
  const sale = (await call('GET', `/parties/${customer}`)).body.entries
    .find((e: { note: string }) => e.note.endsWith(bill.number))
  assert.equal((await call('POST', `/entries/${sale.id}/void`)).body.error, 'billed')
  const [sent] = (await call('GET', `/products/${sofa.id}`)).body.moves
  assert.deepEqual([sent.to, sent.quantity], ['delivered', 3])
  assert.equal((await call('POST', `/product-moves/${sent.id}/void`)).body.error, 'billed')
  const headers = { authorization: `Bearer ${token}` }
  assert.equal((await app.inject({ url: `/bills/${body.id}/pdf`, headers })).statusCode, 200)

  for (let i = 0; i < 2; i++) assert.equal((await call('POST', `/bills/${body.id}/void`)).status, 200)
  assert.deepEqual([await counts(sofa.id), await counts(chair.id)], [[0, 0, 5], [0, 0, 1]])
  assert.equal(await balance(customer), 70000) // the project's bill
})

test('a bill prints the product photo it was made with, and a damaged one does not stop it', async () => {
  const customer = await addParty()
  const { id } = (await call('POST', '/products', { name: randomUUID(), codePrefix: 'SOB' })).body
  const headers = { authorization: `Bearer ${token}` }
  const setPhoto = (payload: Buffer) =>
    app.inject({ method: 'PUT', url: `/products/${id}/photo`, payload, headers: { ...headers, 'content-type': 'image/png' } })
  const makePdf = async () => {
    const bill = (await directBill(customer, [{ productId: id, quantity: 1, price: 5 }, { name: 'Repair', quantity: 1, price: 5 }])).body.id
    return () => app.inject({ url: `/bills/${bill}/pdf`, headers })
  }
  const pictures = async (pdf: () => ReturnType<Awaited<ReturnType<typeof makePdf>>>) => {
    const res = await pdf()
    assert.equal(res.statusCode, 200)
    return res.rawPayload.toString('latin1').match(/\/Subtype \/Image/g)?.length ?? 0
  }
  const without = await makePdf()
  await setPhoto(Buffer.from(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR42mP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC', 'base64',
  ))
  const withPhoto = await makePdf()
  await setPhoto(Buffer.concat([Buffer.from('ffd8ff', 'hex'), Buffer.alloc(100)]))
  const damaged = await makePdf()
  assert.deepEqual([await pictures(without), await pictures(withPhoto), await pictures(damaged)], [0, 1, 0])
})

test('a project item can be a product, whose code and photo go on the bill', async () => {
  const customer = await addParty()
  const { id: productId, code } = (await call('POST', '/products', { name: randomUUID(), codePrefix: 'CUW' })).body
  await move(productId, null, 'painted', 5)
  const headers = { authorization: `Bearer ${token}` }
  await app.inject({
    method: 'PUT', url: `/products/${productId}/photo`, headers: { ...headers, 'content-type': 'image/jpeg' },
    payload: Buffer.from('ffd8ff00', 'hex'),
  })
  const { photo } = (await call('GET', `/products/${productId}`)).body
  const items = [
    { name: 'Big cupboard', quantity: 2, price: 9000, productId },
    { name: 'Repair', quantity: 1.5, price: 100, productId: null },
  ]
  const id = await addProject(customer, { items })
  const links = async () =>
    (await project(id)).items.map((i: { productId: number; code: string; photo: string }) => [i.productId, i.code, i.photo])
  const linked = [[productId, code, photo], [null, null, null]]
  assert.deepEqual(await links(), linked)
  const save = (items: object[]) => call('PUT', `/projects/${id}`, { name: 'Hotel', partyId: customer, items })
  assert.equal((await save([{ ...items[0], productId: 999999 }])).body.error, 'unknown_product')

  // An older app sends no product, and must not erase it.
  await save(items.map(({ productId: _, ...item }) => item))
  assert.deepEqual(await links(), linked)
  await save([{ ...items[0], productId: null }, items[1]])
  assert.deepEqual((await links())[0], [null, null, null])
  await save(items)

  const bill = await getBill((await makeBill(id)).body.id)
  assert.deepEqual([bill.items[0].name, bill.items[0].code], ['Big cupboard', code])
  assert.ok(bill.items[0].photoKey.endsWith(photo))
  assert.deepEqual(bill.items[1], { name: 'Repair', quantity: 1.5, price: 100, amount: 150 })
  assert.equal((await call('PATCH', `/products/${productId}`, { name: 'x', codePrefix: 'CUB' })).body.error, 'code_used')
  assert.deepEqual(await counts(productId), [0, 0, 5]) // deliveries for a project are recorded in stock
})

test('a bill keeps the size it was made with, and the size on a project item comes first', async () => {
  const customer = await addParty()
  const { id: productId } = (await call('POST', '/products', { name: 'Table', codePrefix: 'TAB', size: '7x4' })).body
  const line = { productId, quantity: 1, price: 100 }
  const direct = (await directBill(customer, [line])).body.id
  const items = [{ ...line, name: 'Table', size: '6x4' }, { ...line, name: 'Table' }]
  const ofProject = (await makeBill(await addProject(customer, { items }))).body.id
  await call('PATCH', `/products/${productId}`, { name: 'Table', size: '1x1' })
  const sizes = async (id: string) => (await getBill(id)).items.map((i: { size: string }) => i.size)
  assert.deepEqual([await sizes(direct), await sizes(ofProject)], [['7x4'], ['6x4', '7x4']])
  const headers = { authorization: `Bearer ${token}` }
  assert.equal((await app.inject({ url: `/bills/${direct}/pdf`, headers })).statusCode, 200)
})

test('two bills at once cannot take the same pieces, and bad ones change nothing', async () => {
  const customer = await addParty()
  const { id } = (await call('POST', '/products', { name: randomUUID(), codePrefix: 'BEW' })).body
  await move(id, null, 'painted', 3)
  const items = [{ productId: id, quantity: 2, price: 100 }]
  const results = await Promise.all([1, 2].map(() => directBill(customer, items)))
  assert.deepEqual(results.map((r) => r.status), [201, 201])
  assert.deepEqual(await counts(id), [0, 0, 0])

  const last = Math.max(...(await Promise.all(results.map((r) => getBill(r.body.id)))).map((b) => count(b.number)))
  const codeless = await addProduct()
  assert.equal((await directBill(customer, [{ productId: codeless, quantity: 1, price: 1 }])).body.error, 'no_code')
  assert.equal((await directBill(customer, [{ productId: 999999, quantity: 1, price: 1 }])).body.error, 'unknown_product')
  assert.equal((await directBill(customer, items, { settled: 201 })).body.error, 'settled_too_much')
  assert.equal((await directBill(customer, items, { discount: 200 })).body.error, 'discount_too_much')
  assert.equal((await directBill(999999, items)).body.error, 'unknown_party')
  for (const bad of [
    [],
    [{ quantity: 1, price: 1 }],
    [{ productId: id, name: 'Both', quantity: 1, price: 1 }],
    [{ productId: id, quantity: 1.5, price: 1 }],
    [{ productId: id, quantity: 1, price: 0 }],
  ]) assert.equal((await directBill(customer, bad)).status, 400)
  assert.equal(await balance(customer), 400)
  const next = (await directBill(customer, [{ name: 'Repair', quantity: 1, price: 5 }])).body.id
  // The refused bills used no number.
  assert.equal(count((await getBill(next)).number), last + 1)
  assert.equal((await call('GET', `/bills/${randomUUID()}`)).status, 404)
})

test('bad bills are rejected', async () => {
  const id = await addProject(await addParty())
  assert.equal((await makeBill(id, { discount: 70000 })).body.error, 'discount_too_much')
  assert.equal((await makeBill(id, { discount: -1 })).status, 400)
  assert.equal((await makeBill(id, { date: '2026-10-05' })).body.error, 'wrong_day')
  assert.equal((await makeBill(id, { bsDate: '2050-01-01' })).body.error, 'wrong_day')
  assert.equal((await makeBill(id, { customerPan: '12' })).status, 400)
  assert.equal((await makeBill(randomUUID())).body.error, 'unknown_project')
  assert.equal((await call('GET', `/bills/${randomUUID()}/pdf`)).status, 404)
  assert.equal((await project(id)).bills.length, 0)
})

test('sign-in is required and locks after five wrong PINs', async () => {
  assert.equal((await app.inject('/employees')).statusCode, 401)
  for (let i = 0; i < 5; i++) assert.equal(await login('000000'), 401)
  assert.equal(await login('123456'), 401)
  await db.query(`update users set locked_until = now() - interval '1 second'`)
  assert.equal(await login('123456'), 200)
})

test('an employee sees only their own pay, and projects without money', async () => {
  const [ram, sita] = [await addEmployee(1200, 500), await addEmployee()]
  await work(ram, '2026-10-01', 12)
  await pay(ram, 'advance', 300, '2026-10-02')
  const partyId = await addParty()
  const product = (await call('POST', '/products', { name: randomUUID(), codePrefix: 'TAB', price: 7 })).body
  const projectId = await addProject(partyId, {
    note: 'Palpa', items: [{ name: 'Table', quantity: 2, price: 9000, productId: product.id, size: '6 x 4 ft', note: 'Round corners' }],
  })
  await enter(partyId, 'sale', 100, { projectId })
  const setLogin = (id: number, phone: string, pin = '654321') => call('PUT', `/employees/${id}/login`, { phone, pin })
  const listed = async () =>
    (await call('GET', '/employees')).body.find((e: { id: number }) => e.id === ram).loginPhone

  assert.equal(await listed(), null)
  assert.equal((await setLogin(ram, '9800000000')).body.error, 'phone_taken') // the owner's
  assert.equal((await setLogin(999999, '9811111111')).status, 404)
  assert.equal((await setLogin(ram, '98111')).status, 400)
  assert.equal((await setLogin(ram, '9811111111', '1234')).status, 400)
  assert.equal((await setLogin(ram, '9811111111')).status, 200)
  assert.equal((await setLogin(sita, '9811111111')).body.error, 'phone_taken')
  assert.equal(await listed(), '9811111111')

  const enterAs = async (pin = '654321', phone = '9811111111') =>
    (await app.inject({ method: 'POST', url: '/login', payload: { phone, pin } })).json()
  let { token: mine, role } = await enterAs()
  assert.equal(role, 'employee')
  assert.equal((await enterAs('123456', '9800000000')).role, 'owner')
  type Method = 'GET' | 'POST' | 'PUT' | 'PATCH'
  const asRam = async (url: string, method: Method = 'GET', payload?: object) => {
    const res = await app.inject({ method, url, payload, headers: { authorization: `Bearer ${mine}` } })
    return { status: res.statusCode, body: res.headers['content-type']?.toString().includes('json') ? res.json() : null }
  }

  const days = `from=${month.from}&to=${month.to}`
  const { body: own } = await asRam(`/me/month?${days}`)
  assert.deepEqual(own, (await call('GET', `/employees/${ram}/month?${days}`)).body)
  assert.deepEqual([own.salary.employeeId, own.salary.due, own.days.length, own.payments.length], [ram, 2000, 1, 1])
  assert.equal((await asRam(`/me/month?${days}&employeeId=${sita}`)).status, 400)

  // The exact fields, so that a new one cannot slip through.
  const coworkers = (await asRam('/me/coworkers')).body
  assert.deepEqual(coworkers.find((e: { id: number }) => e.id === sita), { id: sita, name: 'Ram', phone: '', photo: null })
  for (const e of coworkers) assert.deepEqual(Object.keys(e), ['id', 'name', 'phone', 'photo'])
  const { body: seen } = await asRam(`/me/projects/${projectId}`)
  const { partyName, ...rest } = seen
  assert.equal(typeof partyName, 'string')
  assert.deepEqual(rest, {
    id: projectId, name: 'Hotel', note: 'Palpa', done: false,
    items: [{
      name: 'Table', quantity: 2, size: '6 x 4 ft', note: 'Round corners',
      productId: product.id, code: product.code, photo: null,
    }],
  })
  for (const p of (await asRam('/me/projects')).body) {
    assert.deepEqual(Object.keys(p), ['id', 'name', 'note', 'done', 'partyName'])
  }
  assert.equal((await asRam(`/me/projects/${randomUUID()}`)).status, 404)

  // Everything of the owner's is closed, even their own page under it. Only some photos are open: these have none.
  const id = randomUUID()
  const closed: [Method, string][] = [
    ['GET', '/me/profile'], ['PUT', '/me/profile'], ['PUT', `/employees/${ram}/photo`], ['PUT', '/business/true/photo'],
    ['GET', '/users/1/photo'], ['PUT', '/users/1/photo'],
    ['GET', '/product-options'], ['POST', '/product-options'], ['PUT', '/product-options/1'],
    ['GET', '/employees'], ['POST', '/employees'], ['PATCH', `/employees/${ram}`],
    ['PUT', `/employees/${ram}/login`], ['POST', `/employees/${ram}/login/remove`],
    ['GET', `/employees/${ram}/month?${days}`], ['GET', `/employees/${sita}/month?${days}`], ['GET', `/salary?${days}`],
    ['GET', '/attendance?date=2026-10-01'], ['PUT', '/attendance'], ['POST', '/payments'], ['POST', `/payments/${id}/void`],
    ['GET', '/advance-requests'], ['POST', `/advance-requests/${id}/give`], ['POST', `/advance-requests/${id}/decline`],
    ['GET', '/parties'], ['POST', '/parties'], ['GET', `/parties/${partyId}`], ['PATCH', `/parties/${partyId}`],
    ['GET', `/entries?kind=sale&${days}`], ['POST', '/entries'], ['PATCH', `/entries/${id}`], ['POST', `/entries/${id}/void`],
    ['GET', `/entries/${id}/photo`], ['PUT', `/entries/${id}/photo`],
    ['GET', '/reminders'], ['POST', '/reminders'], ['PATCH', `/reminders/${id}`], ['POST', `/reminders/${id}/close`],
    ['GET', '/projects'], ['GET', `/projects/${projectId}`], ['PUT', `/projects/${projectId}`], ['PATCH', `/projects/${projectId}`],
    ['POST', `/projects/${projectId}/costs`], ['POST', `/project-costs/${id}/void`], ['POST', `/projects/${projectId}/bills`],
    ['GET', '/products'], ['POST', '/products'], ['GET', `/products/${product.id}`], ['PATCH', `/products/${product.id}`],
    ['PUT', `/products/${product.id}/photo`], ['POST', `/products/${product.id}/moves`], ['POST', `/product-moves/${id}/void`],
    ['GET', '/materials'], ['POST', '/materials'], ['GET', '/materials/1'], ['PATCH', '/materials/1'],
    ['POST', '/materials/1/moves'], ['POST', `/material-moves/${id}/void`],
    ['GET', '/business'], ['PUT', '/business'], ['POST', '/bills'], ['GET', `/bills?${days}`], ['GET', `/bills/${id}`],
    ['GET', `/bills/${id}/pdf`], ['POST', `/bills/${id}/void`],
  ]
  for (const [method, url] of closed) {
    assert.deepEqual(await asRam(url, method, method === 'GET' ? undefined : {}), { status: 403, body: { error: 'owner_only' } }, `${method} ${url}`)
  }
  assert.equal((await asRam(`/products/${product.id}/photo`)).status, 404)
  assert.equal((await asRam(`/employees/${sita}/photo`)).status, 404)
  assert.deepEqual(Object.keys((await asRam('/me/business')).body), ['name', 'photo'])
  assert.equal((await call('GET', `/me/month?${days}`)).status, 403)
  assert.equal((await app.inject(`/me/month?${days}`)).statusCode, 401)

  // The owner's new PIN leaves this session alone; a new PIN, leaving work and losing the login end it.
  const status = async () => (await asRam('/me/coworkers')).status
  await setOwner(db, '9800000000', '123456')
  token = (await enterAs('123456', '9800000000')).token
  assert.equal(await status(), 200)
  await setLogin(ram, '9811111111', '111111')
  assert.equal(await status(), 401)
  assert.equal((await enterAs()).error, 'wrong_login')
  mine = (await enterAs('111111')).token
  assert.equal(await status(), 200)
  await call('PATCH', `/employees/${ram}`, { active: false })
  assert.equal(await status(), 401)
  assert.equal((await enterAs('111111')).error, 'wrong_login')
  await call('PATCH', `/employees/${ram}`, { active: true })
  for (let i = 0; i < 5; i++) await enterAs('000000')
  assert.equal((await enterAs('111111')).error, 'wrong_login')
  await setLogin(ram, '9811111111', '111111') // also unlocks
  mine = (await enterAs('111111')).token
  assert.equal(await status(), 200)
  await call('POST', `/employees/${ram}/login/remove`)
  assert.equal(await status(), 401)
  assert.equal(await listed(), null)
})

test('an employee asks for an advance, which counts only once the owner gives it', async () => {
  const [ram, sita] = [await addEmployee(), await addEmployee()]
  const enterAs = async (employeeId: number, phone: string) => {
    await call('PUT', `/employees/${employeeId}/login`, { phone, pin: '111111' })
    const { token } = (await app.inject({ method: 'POST', url: '/login', payload: { phone, pin: '111111' } })).json()
    return async (method: 'GET' | 'POST', url: string, payload?: object) => {
      const res = await app.inject({ method, url, payload, headers: { authorization: `Bearer ${token}` } })
      return { status: res.statusCode, body: res.json() }
    }
  }
  const [asRam, asSita] = [await enterAs(ram, '9844444444'), await enterAs(sita, '9855555555')]
  const today = { from: nepalToday, to: nepalToday }
  const taken = async () => (await salary(ram, today)).advance
  const mine = async () => (await asRam('GET', '/me/advances')).body
  const listed = async (id: string) =>
    (await call('GET', '/advance-requests')).body.find((r: { id: string }) => r.id === id)
  const answer = (id: string, how: string, body?: object) => call('POST', `/advance-requests/${id}/${how}`, body)

  // Asking is stored once, one at a time, and moves no money.
  const first = { id: randomUUID(), amount: 5000, note: 'Doctor' }
  const both = await Promise.all([asRam('POST', '/me/advances', first), asRam('POST', '/me/advances', first)])
  assert.deepEqual(both.map((r) => r.status), [201, 201])
  assert.equal((await asRam('POST', '/me/advances', { ...first, amount: 6000 })).body.error, 'already_asked')
  assert.equal((await asRam('POST', '/me/advances', { id: randomUUID(), amount: 1 })).body.error, 'already_asked')
  assert.equal((await asRam('POST', '/me/advances', { id: randomUUID(), amount: 0 })).status, 400)
  assert.equal((await asRam('POST', '/me/advances', { id: randomUUID(), amount: 5, employeeId: sita })).status, 400)
  assert.deepEqual(await mine(), [{ ...first, askedOn: nepalToday, answer: null, given: null }])
  assert.equal(await taken(), 0)

  // Nobody else sees it or can take it back.
  assert.deepEqual((await asSita('GET', '/me/advances')).body, [])
  assert.equal((await asSita('POST', `/me/advances/${first.id}/withdraw`)).status, 400)
  assert.equal((await asSita('POST', '/me/advances', first)).body.error, 'already_asked')

  // An advance given the usual way meanwhile is pointed out. Giving twice at once records one, for what was really given.
  await pay(ram, 'advance', 700, nepalToday)
  assert.deepEqual([(await listed(first.id)).name, (await listed(first.id)).givenSince], ['Ram', 700])
  assert.equal((await answer(first.id, 'give', { amount: 0 })).status, 400)
  const given = await Promise.all([1, 2].map(() => answer(first.id, 'give', { amount: 3000 })))
  assert.deepEqual(given.map((r) => r.status).sort(), [200, 400])
  assert.equal(await taken(), 3700)
  assert.deepEqual([(await mine())[0].answer, (await mine())[0].given], ['given', 3000])
  assert.equal((await answer(first.id, 'decline')).body.error, 'already_answered')
  assert.equal((await asRam('POST', `/me/advances/${first.id}/withdraw`)).body.error, 'already_answered')

  // Cancelling the payment shows on the request too.
  const { payments } = (await call('GET', `/employees/${ram}/month?from=${nepalToday}&to=${nepalToday}`)).body
  const payment = payments.find((p: { amount: number }) => p.amount === 3000)
  assert.equal(payment.note, 'Doctor')
  await call('POST', `/payments/${payment.id}/void`)
  assert.equal((await mine())[0].answer, 'cancelled')

  // After an answer they can ask again. Refused and withdrawn ones move no money.
  const [second, third] = [randomUUID(), randomUUID()]
  assert.equal((await asRam('POST', '/me/advances', { id: second, amount: 100 })).status, 201)
  assert.equal((await answer(second, 'decline')).status, 200)
  assert.equal((await answer(second, 'give', { amount: 100 })).body.error, 'already_answered')
  assert.equal((await asRam('POST', '/me/advances', { id: third, amount: 100 })).status, 201)
  assert.equal((await asRam('POST', `/me/advances/${third}/withdraw`)).status, 200)
  assert.equal((await answer(third, 'give', { amount: 100 })).body.error, 'already_answered')
  assert.equal(await listed(third), undefined)
  assert.deepEqual((await mine()).map((r: { answer: string }) => r.answer), ['withdrawn', 'declined', 'cancelled'])
  assert.equal(await taken(), 700)
})

test('phones are notified of requests and answers, until the sign-in on them ends', async () => {
  const id = await addEmployee()
  const setLogin = () => call('PUT', `/employees/${id}/login`, { phone: '9866666666', pin: '111111' })
  const enter = async (phone: string, pin: string): Promise<string> =>
    (await app.inject({ method: 'POST', url: '/login', payload: { phone, pin } })).json().token
  const as = async (who: string, method: 'POST' | 'PUT', url: string, payload?: object) =>
    (await app.inject({ method, url, payload, headers: { authorization: `Bearer ${who}` } })).statusCode
  await setLogin()
  const [ram, owner] = [await enter('9866666666', '111111'), await enter('9800000000', '123456')]
  const news = async () => {
    await wait(100) // Sent after the reply.
    return pushed.splice(0).sort()
  }
  const ask = async () => {
    const requestId = randomUUID()
    assert.equal(await as(ram, 'POST', '/me/advances', { id: requestId, amount: 100 }), 201)
    return requestId
  }
  const decline = (requestId: string) => call('POST', `/advance-requests/${requestId}/decline`)

  assert.equal((await app.inject({ method: 'PUT', url: '/me/push', payload: { id: 'ram-phone-1' } })).statusCode, 401)
  assert.equal(await as(ram, 'PUT', '/me/push', { id: 'no spaces allowed' }), 400)
  assert.equal(await as(ram, 'PUT', '/me/push', { id: 'ram-phone-1' }), 200)
  assert.equal(await as(owner, 'PUT', '/me/push', { id: 'owner-phone' }), 200)
  assert.equal(await as(token, 'PUT', '/me/push', { id: 'gone-phone-1' }), 200)

  let request = await ask()
  assert.deepEqual(await news(), ['gone-phone-1 पेस्कीको माग', 'owner-phone पेस्कीको माग'])
  assert.equal((await call('POST', `/advance-requests/${request}/give`, { amount: 100 })).status, 200)
  assert.deepEqual(await news(), ['ram-phone-1 पेस्कीको जवाफ'])

  // Salary is told to that employee only, with the month to open. Other payments and refused ones are not.
  await work(id, '2026-10-01', 8)
  await pay(id, 'expense', 50, nepalToday)
  assert.equal((await pay(id, 'salary', 5000, nepalToday, { month })).body.error, 'more_than_due')
  assert.deepEqual(await news(), [])
  assert.equal((await pay(id, 'salary', 1000, nepalToday, { month })).status, 201)
  assert.deepEqual(await news(), ['ram-phone-1 तलब 2026-10-01'])

  // A phone without the app is dropped, and Google being down does not stop the request or the answer.
  request = await ask()
  assert.deepEqual(await news(), ['owner-phone पेस्कीको माग'])
  await decline(request)
  assert.deepEqual(await news(), ['ram-phone-1 पेस्कीको जवाफ'])
  pushFails = true
  assert.equal((await decline(await ask())).status, 200)
  await wait(100)
  pushFails = false

  // The owner signs in on that phone: it no longer gets the employee's.
  assert.equal(await as(owner, 'PUT', '/me/push', { id: 'ram-phone-1' }), 200)
  request = await ask()
  assert.deepEqual(await news(), ['ram-phone-1 पेस्कीको माग'])
  await decline(request)
  assert.deepEqual(await news(), [])

  // Signing out, or a new login from the owner, stops them.
  await as(owner, 'PUT', '/me/push', { id: null })
  await as(ram, 'PUT', '/me/push', { id: 'ram-phone-1' })
  request = await ask()
  assert.deepEqual(await news(), [])
  await setLogin()
  await decline(request)
  assert.deepEqual(await news(), [])
})

test('a notification is signed for Google, sent without details, and reports a phone that is gone', async () => {
  const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 })
  const file = { project_id: 'p1', client_email: 'a@b', private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }) }
  const news = { title: 'T', body: 'B', data: { open: 'salary', from: '2026-10-01' } } as const
  const calls: [string, RequestInit][] = []
  let reply = new Response('{}')
  mock.method(globalThis, 'fetch', async (url: string, init: RequestInit) => {
    calls.push([url, init])
    return url.includes('oauth2') ? Response.json({ access_token: 'secret', expires_in: 3600 }) : reply
  })
  try {
    const push = connectPush(Buffer.from(JSON.stringify(file)).toString('base64'))
    assert.equal(await push('phone', news), true)
    const assertion = (calls[0][1].body as URLSearchParams).get('assertion')!
    const [header, claims, signature] = assertion.split('.')
    assert.ok(createVerify('RSA-SHA256').update(`${header}.${claims}`).verify(publicKey, signature, 'base64url'))
    assert.equal(calls[1][0], 'https://fcm.googleapis.com/v1/projects/p1/messages:send')
    assert.equal((calls[1][1].headers as Record<string, string>).authorization, 'Bearer secret')
    const { fid, data } = JSON.parse(String(calls[1][1].body)).message
    assert.deepEqual([fid, data], ['phone', news.data])

    reply = new Response('{"error":{"details":[{"errorCode":"UNREGISTERED"}]}}', { status: 404 })
    assert.equal(await push('phone', news), false)
    reply = new Response('{}', { status: 503 })
    await assert.rejects(push('phone', news), /503/)
    assert.equal(calls.length, 4) // Google's access token was reused.
  } finally {
    mock.restoreAll()
  }
  assert.throws(() => connectPush('nonsense'), /FIREBASE_KEY/)
  assert.equal(await connectPush('')('phone', news), true)
})

test('everyone changes their own PIN with the old one, which locks after five wrong tries', async () => {
  const id = await addEmployee()
  const phone = '9833333333'
  await call('PUT', `/employees/${id}/login`, { phone, pin: '111111' })
  const enterAs = async (pin: string) =>
    (await app.inject({ method: 'POST', url: '/login', payload: { phone, pin } })).json().token as string | undefined
  const [here, other] = [await enterAs('111111'), await enterAs('111111')]
  const as = async (who: string | undefined, method: 'GET' | 'PUT', url: string, payload?: object) => {
    const res = await app.inject({ method, url, payload, headers: { authorization: `Bearer ${who}` } })
    return { status: res.statusCode, error: res.json().error }
  }
  const change = (oldPin: string, pin: string) => as(here, 'PUT', '/me/pin', { oldPin, pin })

  assert.deepEqual(await change('222222', '333333'), { status: 400, error: 'wrong_pin' })
  assert.equal((await change('111111', '12345')).status, 400)
  assert.equal((await change('111111', '222222')).status, 200)
  assert.equal((await as(here, 'GET', '/me/coworkers')).status, 200)
  assert.equal((await as(other, 'GET', '/me/coworkers')).status, 401)
  assert.equal(await enterAs('111111'), undefined)
  assert.ok(await enterAs('222222'))

  // The owner too, without touching the employee's.
  assert.equal((await call('PUT', '/me/pin', { oldPin: '222222', pin: '777777' })).body.error, 'wrong_pin')
  assert.equal((await call('PUT', '/me/pin', { oldPin: '123456', pin: '777777' })).status, 200)
  assert.equal((await call('GET', '/employees')).status, 200)
  assert.deepEqual([await login('123456'), await login('777777')], [401, 200])
  assert.ok(await enterAs('222222'))
  assert.equal((await app.inject({ method: 'PUT', url: '/me/pin', payload: {} })).statusCode, 401)

  for (let i = 0; i < 5; i++) assert.equal((await change('000000', '333333')).error, 'wrong_pin')
  assert.equal((await change('222222', '333333')).error, 'wrong_pin')
  assert.equal(await enterAs('222222'), undefined)
})

test('an advance given with the attendance is stored once, or not at all with a day that fails', async () => {
  const [ram, sita] = [await addEmployee(), await addEmployee()]
  const save = (entries: object[], date = '2026-10-05') => call('PUT', '/attendance', { date, entries })
  const day = async (id: number) =>
    (await call('GET', '/attendance?date=2026-10-05')).body.find((r: { employeeId: number }) => r.employeeId === id)
  const advance = { id: randomUUID(), amount: 500 }
  const body = [{ employeeId: sita, hours: 8 }, { employeeId: ram, hours: 0, advance }]

  // Also for someone absent. Two at once and a later retry count once.
  assert.deepEqual((await Promise.all([save(body), save(body)])).map((r) => r.status), [200, 200])
  assert.equal((await save(body)).status, 200)
  assert.deepEqual([(await day(ram)).advanceToday, (await day(sita)).advanceToday], [500, 0])
  assert.equal((await salary(ram)).due, -500)

  // Another one is added to the first, and an older app sends none.
  await save([{ employeeId: ram, hours: 8, advance: { id: randomUUID(), amount: 300 } }])
  await save([{ employeeId: ram, hours: 8 }])
  assert.equal((await day(ram)).advanceToday, 800)

  // One advance that cannot be saved undoes the whole day.
  const failed = await save([
    { employeeId: ram, hours: 4, advance: { id: randomUUID(), amount: 100 } },
    { employeeId: sita, hours: 4, advance },
  ])
  assert.deepEqual([failed.status, failed.body.error], [400, 'already_saved'])
  assert.deepEqual([(await day(ram)).hours, (await day(ram)).advanceToday, (await day(sita)).hours], [8, 800, 8])
  assert.equal((await save([{ employeeId: ram, hours: 4, advance: { id: randomUUID(), amount: 0 } }])).status, 400)
  assert.equal((await save([{ employeeId: ram, hours: 4, advance: { id: randomUUID(), amount: 9 } }], '2099-01-01')).body.error, 'future_date')
  assert.equal((await day(ram)).advanceToday, 800)
})

test('an employee is added with a login, or not at all when the phone is taken', async () => {
  const count = async () => (await call('GET', '/employees')).body.length
  const add = (extra: object) => call('POST', '/employees', { name: 'Gita', dailyRate: 900, ...extra })
  const added = await add({ phone: '9877777777', pin: '111111' })
  assert.deepEqual([added.status, added.body.loginPhone], [201, '9877777777'])
  const { role } = (await app.inject({ method: 'POST', url: '/login', payload: { phone: '9877777777', pin: '111111' } })).json()
  assert.equal(role, 'employee')

  const before = await count()
  const taken = await add({ phone: '9877777777', pin: '222222' })
  assert.deepEqual([taken.status, taken.body.error], [409, 'phone_taken'])
  for (const bad of [{ pin: '111111' }, { phone: '98', pin: '111111' }, { phone: '9877777778', pin: '1' }]) {
    assert.equal((await add(bad)).status, 400)
  }
  assert.equal(await count(), before)
})

test('employees change only their own photo, and the logo is for everyone', async () => {
  const id = (await call('POST', '/employees', { name: 'Hari', dailyRate: 900, phone: '9888888888', pin: '111111' })).body.id
  const enter = { method: 'POST', url: '/login', payload: { phone: '9888888888', pin: '111111' } } as const
  const mine = (await app.inject(enter)).json().token
  const png = Buffer.from('89504e470d0a1a0a00', 'hex')
  const send = (who: string, method: 'GET' | 'PUT', url: string, payload = png, type = 'image/png') =>
    app.inject({
      method, url, ...(method === 'PUT' && { payload }),
      headers: { authorization: `Bearer ${who}`, ...(method === 'PUT' && { 'content-type': type }) },
    })

  assert.equal((await send(mine, 'PUT', '/me/photo')).statusCode, 200)
  assert.equal((await send(mine, 'PUT', '/me/photo', Buffer.from('nonsense'))).statusCode, 400)
  assert.equal((await send(mine, 'PUT', '/me/photo', Buffer.from('{}'), 'application/json')).statusCode, 400)
  assert.equal((await send(mine, 'PUT', `/employees/${id}/photo`)).statusCode, 403)
  assert.equal((await send(mine, 'PUT', '/business/true/photo')).statusCode, 403)
  const { photo } = (await call('GET', '/employees')).body.find((e: { id: number }) => e.id === id)
  assert.match(photo, /^[0-9a-f-]{36}$/)
  assert.deepEqual((await send(mine, 'GET', `/employees/${id}/photo`)).rawPayload, png)

  assert.equal((await send(token, 'PUT', '/business/true/photo')).statusCode, 200)
  assert.equal((await send(token, 'PUT', '/business/false/photo')).statusCode, 400)
  assert.deepEqual((await send(mine, 'GET', '/business/true/photo')).rawPayload, png)
  assert.equal((await call('GET', '/business')).body.photo, (await send(mine, 'GET', '/me/business')).json().photo)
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

test('the owner adds and changes kinds and colours, each with its own letters', async () => {
  const add = (type: string, name: string, letters: string) => call('POST', '/product-options', { type, name, letters })
  const { status, body: rack } = await add('kind', 'Rack', 'RA')
  assert.equal(status, 201)
  assert.equal((await add('kind', 'rack', 'RK')).body.error, 'option_taken')
  assert.equal((await add('kind', 'Radio', 'RA')).body.error, 'option_taken')
  assert.equal((await add('colour', 'Rack', 'RA')).status, 201)
  for (const [type, letters] of [['kind', 'R'], ['colour', 'RED'], ['kind', 'ra'], ['wood', 'RA']]) {
    assert.equal((await add(type, 'Bad', letters)).status, 400)
  }
  const change = (id: number, body: object) => call('PUT', `/product-options/${id}`, body)
  assert.equal((await change(rack.id, { type: 'kind', name: 'Rack', letters: 'RCK' })).body.letters, 'RCK')
  assert.equal((await change(rack.id, { type: 'kind', name: 'Rack', letters: 'SO' })).status, 409)
  assert.equal((await change(rack.id, { type: 'colour', name: 'Rack', letters: 'R' })).status, 404)
  const names = (await call('GET', '/product-options')).body.map((o: { name: string }) => o.name)
  assert.ok(names.includes('सोफा (Sofa)'))
})

test('the owner is reminded at 18:00 in Nepal only while attendance is missing', async () => {
  const at = (time: string) => untilReminder(18, Date.parse(`2026-10-05T${time}+05:45`)) / 60_000
  assert.deepEqual([at('17:00:00'), at('18:00:00'), at('18:01:00'), at('00:00:00')], [60, 1440, 1439, 1080])
  assert.equal(at('17:59:59.900').toFixed(2), '1440.00') // Fired a little early.
  const morning = (time: string) => untilReminder(9, Date.parse(`2026-10-05T${time}+05:45`)) / 60_000
  assert.deepEqual([morning('08:00:00'), morning('10:00:00'), morning('00:00:00')], [60, 1380, 540])

  const id = await addEmployee()
  await call('PUT', '/me/push', { id: 'owner-remind', english: true })
  pushed.length = 0
  await db.query('delete from attendance where work_date = $1', [nepalToday])
  await notifyAttendance(db, push)
  assert.deepEqual(pushed.splice(0), ['owner-remind Attendance not marked'])
  await work(id, nepalToday, 0)
  await notifyAttendance(db, push)
  assert.deepEqual(pushed, [])
})

test('the owner changes their name, and their login phone only with the PIN', async () => {
  const phone = '9800000000'
  const save = (body: object) => call('PUT', '/me/profile', body)
  const { id, ...saved } = (await save({ name: 'Prem', phone })).body
  assert.deepEqual(saved, { name: 'Prem', phone, photo: null })
  const photo = Buffer.from('ffd8ff00', 'hex')
  const headers = { authorization: `Bearer ${token}`, 'content-type': 'image/jpeg' }
  const url = `/users/${id}/photo`
  assert.equal((await app.inject({ method: 'PUT', url, payload: photo, headers })).statusCode, 200)
  assert.ok((await app.inject({ url, headers })).rawPayload.equals(photo))
  assert.equal((await save({ name: 'Prem', phone: '9800000001' })).body.error, 'wrong_pin')
  assert.equal((await save({ name: 'Prem', phone: '9800000001', pin: '000000' })).body.error, 'wrong_pin')
  assert.equal((await save({ name: 'Prem', phone: '9888888888', pin: '777777' })).body.error, 'phone_taken')
  assert.equal((await save({ name: 'Prem', phone: '98', pin: '777777' })).status, 400)
  assert.equal((await save({ name: 'Prem', phone: '9800000001', pin: '777777' })).status, 200)
  assert.equal(await login('777777'), 401) // The old phone.
  const changed = (await call('GET', '/me/profile')).body
  assert.deepEqual([changed.name, changed.phone, typeof changed.photo], ['Prem', '9800000001', 'string'])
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

test('money can be planned for a day, and recording it closes the plan or leaves the rest', async () => {
  const [hari, other] = [await addParty(), await addParty()]
  const on = (days: number) => new Date(Date.parse(nepalToday) + days * 86_400_000).toISOString().slice(0, 10)
  const plan = (partyId: number, kind: string, amount: number, date: string, extra = {}) =>
    call('POST', '/reminders', { id: randomUUID(), partyId, kind, amount, date, ...extra })
  const mine = async () => (await call('GET', '/reminders')).body.filter((r: { partyId: number }) => r.partyId === hari)

  const body = { id: randomUUID(), partyId: hari, kind: 'receive', amount: 50000, date: on(3), note: 'After Tihar' }
  const results = await Promise.all([1, 2].map(() => call('POST', '/reminders', body)))
  assert.deepEqual(results.map((r) => r.status), [201, 201])
  assert.equal((await call('POST', '/reminders', { ...body, amount: 1 })).body.error, 'already_saved')
  assert.equal((await plan(hari, 'receive', 5, on(-1))).body.error, 'past_date')
  assert.equal((await plan(999999, 'receive', 5, on(1))).body.error, 'unknown_party')
  const second = (await plan(hari, 'receive', 700, on(1))).body.id
  const [first, last] = await mine()
  assert.equal(first.id, second) // the earliest first
  const { partyName, phone, ...rest } = last
  assert.deepEqual(rest, body)
  assert.deepEqual([typeof partyName, typeof phone], ['string', 'string'])
  assert.equal(await balance(hari), 0)

  // Only money from the same person, in the same direction, can settle it.
  const reminderId = body.id
  assert.equal((await enter(other, 'received', 5, { reminderId })).body.error, 'unknown_reminder')
  assert.equal((await enter(hari, 'paid', 5, { reminderId })).body.error, 'unknown_reminder')
  assert.equal((await enter(hari, 'sale', 5, { reminderId })).body.error, 'unknown_reminder')
  assert.equal(await balance(hari), 0)
  const part = { id: randomUUID(), partyId: hari, kind: 'received', amount: 20000.5, date: nepalToday, reminderId }
  await Promise.all([1, 2].map(() => call('POST', '/entries', part)))
  assert.equal((await mine())[1].amount, 29999.5)
  assert.equal((await call('PATCH', `/reminders/${reminderId}`, { date: on(-1) })).body.error, 'past_date')
  assert.equal((await call('PATCH', `/reminders/${reminderId}`, { date: on(0) })).status, 200)
  assert.equal((await mine())[0].date, on(0))
  assert.equal((await enter(hari, 'received', 30000, { reminderId })).status, 201)
  assert.equal((await enter(hari, 'received', 1, { reminderId })).body.error, 'unknown_reminder')
  assert.equal((await call('PATCH', `/reminders/${reminderId}`, { date: on(1) })).status, 404)
  assert.equal(await balance(hari), -50000.5)

  assert.equal((await call('POST', `/reminders/${second}/close`)).status, 200)
  assert.equal((await call('POST', `/reminders/${randomUUID()}/close`)).status, 404)
  assert.deepEqual(await mine(), [])

  // The phone hears of today's only, and never who or how much.
  const news: object[] = []
  const listen: Push = async (id, { body, data }) => {
    if (id === 'owner-dues') news.push({ body, data })
    return true
  }
  await call('PUT', '/me/push', { id: 'owner-dues', english: true })
  await plan(hari, 'receive', 10, on(1))
  await notifyDue(db, listen)
  assert.deepEqual(news, [])
  await plan(hari, 'pay', 10, on(0))
  await notifyDue(db, listen)
  await plan(hari, 'receive', 10, on(0))
  await plan(other, 'receive', 10, on(0))
  await notifyDue(db, listen)
  await call('PUT', '/me/push', { id: 'owner-dues' })
  await notifyDue(db, listen)
  assert.deepEqual(news, [
    { body: '1 to pay. Tap to see.', data: { open: 'pay' } },
    { body: '2 to ask for, 1 to pay. Tap to see.', data: { open: 'receive' } },
    { body: '२ ठाउँबाट माग्ने, १ ठाउँमा दिने। हेर्न थिच्नुहोस्।', data: { open: 'receive' } },
  ])
})
