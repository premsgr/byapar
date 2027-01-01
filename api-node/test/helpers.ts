// Needs an empty throwaway database and a MinIO: TEST_DATABASE_URL, MINIO_URL, MINIO_PASSWORD.
// Every test file runs in its own process, so importing this gives it its own business, with a signed-in owner.
import assert from 'node:assert/strict'
import { randomInt, randomUUID } from 'node:crypto'
import { after } from 'node:test'
import { createBusiness } from '../src/admin/service.ts'
import { buildApp } from '../src/app.ts'
import { connect, migrate } from '../src/database/db.ts'
import type { Push } from '../src/push/firebase.ts'
import { connectFiles } from '../src/storage/files.ts'

export const db = connect(process.env.TEST_DATABASE_URL)
/** What the phones were sent, and whether Google is down. */
export const pushed: string[] = []
export const google = { down: false }
export const push: Push = async (id, { title, data }) => {
  if (google.down) throw new Error('Google is down')
  pushed.push([id, title, data.from].filter(Boolean).join(' '))
  return !id.startsWith('gone')
}
export const app = buildApp(db, connectFiles(), push)
after(async () => {
  await app.close()
  await db.end()
})

await migrate(db)
// The phones written in the tests start with 97 and 98.
export const owner = { name: '', phone: `96${String(randomInt(1e8)).padStart(8, '0')}`, pin: '123456' }
const businessId = await createBusiness(db, { requestId: randomUUID(), name: 'Byapar', owner })
assert.ok(typeof businessId === 'number', `no business: ${businessId}`)
export const business = db.business(businessId)

export let token = ''
export async function signInOwner() {
  const res = await app.inject({ method: 'POST', url: '/login', payload: { phone: owner.phone, pin: owner.pin } })
  token = res.json().token
}
await signInOwner()
export const signedIn = () => ({ authorization: `Bearer ${token}`, 'x-business': String(businessId) })

export async function call(method: 'GET' | 'POST' | 'PUT' | 'PATCH', url: string, payload?: object) {
  const res = await app.inject({ method, url, payload, headers: signedIn() })
  return { status: res.statusCode, body: res.json() }
}
export const login = async (pin: string) =>
  (await app.inject({ method: 'POST', url: '/login', payload: { phone: owner.phone, pin } })).statusCode

export async function addEmployee(dailyRate = 1200, openingBalance = 0) {
  return (await call('POST', '/employees', { requestId: randomUUID(), name: 'Ram', dailyRate, openingBalance })).body.id as number
}
export const work = (employeeId: number, date: string, hours: number) =>
  call('PUT', '/attendance', { date, entries: [{ employeeId, hours, projectId: null }] })
export const pay = (employeeId: number, kind: string, amount: number, paidOn: string, extra = {}) =>
  call('POST', '/payments', { id: randomUUID(), employeeId, kind, amount, paidOn, ...extra })

export const month = { from: '2026-10-01', to: '2026-10-31' }
export const salary = async (employeeId: number, m = month) =>
  (await call('GET', `/employees/${employeeId}/month?from=${m.from}&to=${m.to}`)).body.salary

export let partyCount = 0
export const addParty = async (openingBalance = 0) =>
  (await call('POST', '/parties', { name: `Party ${++partyCount}`, openingBalance })).body.id as number
export const enter = (partyId: number, kind: string, amount: number, extra = {}) =>
  call('POST', '/entries', { id: randomUUID(), partyId, kind, amount, date: '2026-10-05', ...extra })
export const balance = async (partyId: number) => (await call('GET', `/parties/${partyId}`)).body.balance

export const item = (name: string, quantity: number, price: number, extra = {}) =>
  ({ name, quantity, price, size: '', note: '', productId: null, ...extra })
export async function addProject(partyId: number, extra = {}) {
  const id = randomUUID()
  const items = [item('Chair', 12, 4500), item('Table', 1, 16000)]
  const res = await call('PUT', `/projects/${id}`, { name: 'Hotel', partyId, note: '', items, ...extra })
  assert.equal(res.status, 200)
  return id
}
export const project = async (id: string) => (await call('GET', `/projects/${id}`)).body

export const newProduct = (codePrefix: string, extra = {}) =>
  call('POST', '/products', { requestId: randomUUID(), name: randomUUID(), codePrefix, ...extra })
export const addProduct = async (name: string = randomUUID()) => (await newProduct('CHW', { name })).body.id as number
export const move = (productId: number, from: string | null, to: string | null, quantity: number, extra = {}) =>
  call('POST', `/products/${productId}/moves`, { id: randomUUID(), from, to, quantity, date: '2026-10-05', ...extra })
export const counts = async (id: number) => {
  const { parts, joined, painted } = (await call('GET', `/products/${id}`)).body
  return [parts, joined, painted]
}

export const seller = { name: 'Byapar', address: 'Butwal', phone: '', pan: '123456789', vatRegistered: false, billHides: [] as string[] }
export const nepalToday = new Date(Date.now() + 5.75 * 3600_000).toISOString().slice(0, 10)
export const bsYear = Number(nepalToday.slice(0, 4)) + 57
export const makeBill = (projectId: string, extra = {}) =>
  call('POST', `/projects/${projectId}/bills`, {
    id: randomUUID(), date: nepalToday, bsDate: `${bsYear}-09-13`, discount: 0, customerAddress: '', customerPan: '', ...extra,
  })
export const directBill = (partyId: number, items: object[], extra = {}) =>
  call('POST', '/bills', {
    id: randomUUID(), date: nepalToday, bsDate: `${bsYear}-09-13`, discount: 0, customerAddress: '', customerPan: '',
    partyId, items, settled: 0, ...extra,
  })
