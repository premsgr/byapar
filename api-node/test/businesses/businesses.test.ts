// Several businesses in one database, and the admin who creates them. It makes its own, so it does not use helpers.ts.
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { after, before, test } from 'node:test'
import { buildApp } from '../../src/app.ts'
import { setAdmin } from '../../src/auth/service.ts'
import { connect, migrate } from '../../src/database/db.ts'
import { notifyAttendance, remindAll } from '../../src/push/service.ts'
import { connectFiles } from '../../src/storage/files.ts'

type Method = 'GET' | 'POST' | 'PUT' | 'PATCH'
const db = connect(process.env.TEST_DATABASE_URL)
const app = buildApp(db, connectFiles(), async () => true)
const nepalToday = new Date(Date.now() + 345 * 60_000).toISOString().slice(0, 10)

async function call(token: string, business: number | string | null, method: Method, url: string, payload?: object | Buffer) {
  const res = await app.inject({
    method, url, payload,
    headers: {
      authorization: `Bearer ${token}`,
      ...(business !== null && { 'x-business': String(business) }),
      ...(Buffer.isBuffer(payload) && { 'content-type': 'image/jpeg' }),
    },
  })
  const isJson = String(res.headers['content-type']).includes('json')
  return { status: res.statusCode, body: isJson ? res.json() : res.rawPayload }
}
const signIn = async (phone: string, pin: string, url = '/login') =>
  (await app.inject({ method: 'POST', url, payload: { phone, pin } })).json().token as string

let admin = ''
const create = (name: string, owner: object, requestId = randomUUID()) =>
  call(admin, null, 'POST', '/admin/businesses', { requestId, name, owner })
const newOwner = (phone: string) => ({ name: `Owner ${phone}`, phone, pin: '111111' })

// Asha owns A and B, and Bina owns C.
let [a, b, c] = [0, 0, 0]
let [asha, bina] = ['', '']
before(async () => {
  await migrate(db)
  await setAdmin(db, '9700000000', '999999')
  admin = await signIn('9700000000', '999999', '/admin/login')
  a = (await create('A', newOwner('9700000001'))).body.id
  const owners = (await call(admin, null, 'GET', '/admin/owners')).body
  const { id } = owners.find((o: { phone: string }) => o.phone === '9700000001')
  b = (await create('B', { id })).body.id
  c = (await create('C', newOwner('9700000002'))).body.id
  asha = await signIn('9700000001', '111111')
  bina = await signIn('9700000002', '111111')
})
after(async () => {
  await app.close()
  await db.end()
})

/** Every route of the API, with something in place of the ids. */
function allRoutes() {
  const path: string[] = []
  const found: [Method, string][] = []
  for (const line of app.printRoutes({ commonPrefix: false }).split('\n')) {
    const match = /^([│ ]*)[├└]── (\S+)(?: \((.+)\))?$/.exec(line)
    if (!match) continue
    path.length = match[1].length / 4
    path.push(match[2])
    const url = path.join('').replace(/:\w+/g, '1')
    for (const method of match[3]?.split(', ') ?? []) if (method !== 'HEAD') found.push([method as Method, url])
  }
  return found
}

test('an owner cannot use any route for a business that is not theirs', async () => {
  const open = ['/health', '/login', '/logout', '/me/businesses', '/me/pin', '/me/push']
  const closed = allRoutes().filter(([, url]) => !open.includes(url) && !url.startsWith('/admin'))
  assert.ok(closed.length > 60, `only ${closed.length} routes found`)
  assert.ok(closed.some(([method, url]) => method === 'POST' && url === '/bills/1/void'))
  for (const [method, url] of closed) {
    for (const business of [c, 999999, null, '0', `${a} `.repeat(2), `${a}; drop schema public`]) {
      const { status, body } = await call(asha, business, method, url, method === 'GET' ? undefined : {})
      assert.equal(status, 403, `${method} ${url} for ${business}`)
      assert.ok(['not_your_business', 'employee_only'].includes(body.error))
    }
  }
  assert.equal((await call(asha, a, 'GET', '/employees')).status, 200)
})

test('businesses have the same ids, codes and bill numbers, and never each other\'s records', async () => {
  const jpeg = (fill: number) => Buffer.concat([Buffer.from('ffd8ff', 'hex'), Buffer.alloc(100, fill)])
  const all: [string, number][] = [[asha, a], [asha, b], [bina, c]]
  const made = await Promise.all(all.map(async ([token, id]) => {
    const post = async (url: string, body: object) => (await call(token, id, 'POST', url, body)).body
    const name = `Of ${id}`
    await call(token, id, 'PUT', '/business', { name, address: 'Palpa', phone: '', pan: '123456789', vatRegistered: false, billHides: [] })
    await call(token, id, 'PUT', '/business/photo', jpeg(id))
    const employee = await post('/employees', { requestId: randomUUID(), name, dailyRate: 100 + id })
    const party = await post('/parties', { name })
    const product = await post('/products', { requestId: randomUUID(), name, codePrefix: 'SO3W' })
    await call(token, id, 'PUT', `/products/${product.id}/photo`, jpeg(id + 100))
    const bill = await post('/bills', {
      id: randomUUID(), date: nepalToday, bsDate: `${Number(nepalToday.slice(0, 4)) + 57}-01-13`, discount: 0,
      customerAddress: '', customerPan: '', partyId: party.id, items: [{ productId: product.id, quantity: 1, price: id }], settled: 0,
    })
    return { employee: employee.id, party: party.id, product: product.id, code: product.code, bill: bill.id as string }
  }))
  for (const { bill: _, ...ids } of made) assert.deepEqual(ids, { employee: 1, party: 1, product: 1, code: 'SO3W1' })

  for (const [i, [token, id]] of all.entries()) {
    const get = async (url: string) => (await call(token, id, 'GET', url)).body
    for (const url of ['/employees', '/parties', '/products']) {
      assert.deepEqual((await get(url)).map((row: { name: string }) => row.name), [`Of ${id}`], url)
    }
    assert.equal((await get('/business')).name, `Of ${id}`)
    assert.deepEqual(await get('/business/photo'), jpeg(id))
    assert.deepEqual(await get('/products/1/photo'), jpeg(id + 100))
    const { bills } = await get(`/bills?from=${nepalToday}&to=${nepalToday}`)
    assert.deepEqual(bills.map((x: { number: string; customerName: string }) => [x.number.split('-')[1], x.customerName]), [['1', `Of ${id}`]])
    assert.equal((await get(`/bills/${made[i].bill}`)).seller.name, `Of ${id}`)
    for (const other of made) if (other !== made[i]) assert.equal((await call(token, id, 'GET', `/bills/${other.bill}`)).status, 404)
  }

  // They share the database connections, so each request must set its own schema.
  const names = await Promise.all(Array.from({ length: 60 }, async (_, i) => {
    const [token, id] = all[i % 3]
    const { body } = await call(token, id, 'GET', '/employees')
    return body[0].name === `Of ${id}`
  }))
  assert.ok(names.every(Boolean))
})

test('an owner sees their own businesses and photo only', async () => {
  assert.deepEqual((await call(asha, null, 'GET', '/me/businesses')).body.map((x: { id: number }) => x.id).sort(), [a, b].sort())
  assert.deepEqual((await call(bina, null, 'GET', '/me/businesses')).body.map((x: { id: number }) => x.id), [c])
  const photo = Buffer.from('ffd8ff01', 'hex')
  assert.equal((await call(asha, a, 'PUT', '/me/profile/photo', photo)).status, 200)
  assert.deepEqual((await call(asha, b, 'GET', '/me/profile/photo')).body, photo)
  assert.equal((await call(bina, c, 'GET', '/me/profile/photo')).status, 404)
})

test('a login belongs to one business, and ends when the employee stops working', async () => {
  const setLogin = (token: string, business: number, phone: string, employee = 1) =>
    call(token, business, 'PUT', `/employees/${employee}/login`, { phone, pin: '222222' })
  assert.equal((await setLogin(asha, a, '9700000011')).status, 200)
  assert.equal((await setLogin(bina, c, '9700000011')).body.error, 'phone_taken')
  assert.equal((await setLogin(bina, c, '9700000001')).body.error, 'phone_taken')
  assert.equal((await setLogin(bina, c, '9700000012', 999)).body.error, 'not_found')
  assert.equal((await setLogin(bina, c, '9700000013')).status, 200)
  const phones = async (token: string, id: number) =>
    (await call(token, id, 'GET', '/employees')).body.map((e: { loginPhone: string }) => e.loginPhone)
  assert.deepEqual([await phones(asha, a), await phones(asha, b), await phones(bina, c)], [['9700000011'], [null], ['9700000013']])

  // The header cannot take an employee to another business.
  const ram = await signIn('9700000011', '222222')
  for (const business of [a, b, c, null]) {
    assert.equal((await call(ram, business, 'GET', '/me/business')).body.name, `Of ${a}`)
    assert.equal((await call(ram, business, 'GET', '/employees')).body.error, 'owner_only')
  }
  assert.deepEqual((await call(ram, null, 'GET', '/me/businesses')).body, [])

  // Employee 1 of another business is someone else.
  await call(asha, b, 'POST', '/employees/1/login/remove', {})
  await call(asha, b, 'PATCH', '/employees/1', { active: false })
  assert.equal((await call(ram, a, 'GET', '/me/business')).status, 200)
  await call(asha, a, 'PATCH', '/employees/1', { active: false })
  assert.equal((await call(ram, a, 'GET', '/me/business')).status, 401)
  assert.equal((await app.inject({ method: 'POST', url: '/login', payload: { phone: '9700000011', pin: '222222' } })).statusCode, 401)
  await call(asha, a, 'PATCH', '/employees/1', { active: true })
  await call(asha, b, 'PATCH', '/employees/1', { active: true })
})

test('a business is created once and completely, or not at all', async () => {
  const state = async () => {
    const { rows } = await db.query(`select (select count(*)::int from public.users) as users,
      (select count(*)::int from public.business) as businesses,
      (select count(*)::int from pg_namespace where nspname like 'business\\_%') as schemas`)
    return rows[0]
  }
  const start = await state()
  assert.equal(start.schemas, start.businesses)
  assert.equal((await create('X', newOwner('9700000001'))).body.error, 'phone_taken')
  assert.equal((await create('X', newOwner('9700000011'))).body.error, 'phone_taken') // an employee's
  assert.equal((await create('X', { id: 999999 })).body.error, 'unknown_owner')
  const { rows } = await db.query(`select id from public.users where phone = '9700000011'`)
  assert.equal((await create('X', { id: rows[0].id })).body.error, 'unknown_owner')
  for (const bad of [{}, newOwner('97'), { ...newOwner('9700000021'), pin: '1' }, { ...newOwner('9700000021'), id: 1 }]) {
    assert.equal((await create('X', bad)).status, 400)
  }
  assert.equal((await create(' ', newOwner('9700000021'))).status, 400)
  assert.deepEqual(await state(), start)

  const requestId = randomUUID()
  const first = await create('D', newOwner('9700000021'), requestId)
  const retried = await create('D', newOwner('9700000021'), requestId)
  assert.deepEqual([first.status, retried.status, retried.body.id], [201, 201, first.body.id])
  assert.deepEqual(await state(), { users: start.users + 1, businesses: start.businesses + 1, schemas: start.schemas + 1 })

  await migrate(db) // Starting the server again changes nothing.
  assert.equal((await call(asha, a, 'GET', '/product-options')).body.length, 9)
})

test('the admin app and the phone app do not open each other, and the admin sees no business data', async () => {
  const routes = allRoutes().filter(([, url]) => url.startsWith('/admin/') && url !== '/admin/login')
  assert.equal(routes.length, 5)
  for (const [method, url] of routes) {
    for (const token of [asha, '']) {
      assert.equal((await call(token, a, method, url, method === 'GET' ? undefined : {})).status, 401, `${method} ${url}`)
    }
  }
  assert.equal(await signIn('9700000001', '111111', '/admin/login'), undefined)
  assert.equal((await call(admin, a, 'GET', '/employees')).status, 401)
  assert.equal((await call(admin, null, 'GET', '/me/businesses')).status, 401)
  assert.equal(await signIn('9700000000', '999999'), undefined) // They own nothing yet.
  const [listed] = (await call(admin, null, 'GET', '/admin/businesses')).body
  assert.deepEqual(Object.keys(listed), ['id', 'name', 'createdAt', 'ownerId', 'ownerName', 'ownerPhone'])

  // The same person can be both, but even then a phone does not open the admin page.
  const { rows } = await db.query(`select id from public.users where phone = '9700000000'`)
  const own = (await create('Own', { id: rows[0].id })).body.id
  const phone = await signIn('9700000000', '999999')
  assert.equal((await call(phone, own, 'GET', '/employees')).status, 200)
  assert.equal((await call(phone, null, 'GET', '/admin/businesses')).status, 401)
  await assert.rejects(setAdmin(db, '9700000011', '999999'), /employee/)

  // Signing out of the admin page ends that session only.
  const page = (await signIn('9700000000', '999999', '/admin/login'))!
  assert.equal((await call(page, null, 'POST', '/admin/logout')).status, 200)
  assert.equal((await call(page, null, 'GET', '/admin/businesses')).status, 401)
  assert.equal((await call(admin, null, 'GET', '/admin/businesses')).status, 200)
})

test('a new PIN from the admin signs the owner out, and unlocks them', async () => {
  const { ownerId } = (await call(admin, null, 'GET', '/admin/businesses')).body.find((x: { id: number }) => x.id === c)
  const reset = (id: number, pin: string) => call(admin, null, 'PUT', `/admin/owners/${id}/pin`, { pin })
  for (let i = 0; i < 5; i++) await signIn('9700000002', '000000')
  assert.equal(await signIn('9700000002', '111111'), undefined)
  assert.equal((await reset(ownerId, '12')).status, 400)
  assert.equal((await reset(ownerId, '333333')).status, 200)
  assert.equal((await call(bina, c, 'GET', '/employees')).status, 401)
  bina = await signIn('9700000002', '333333')
  assert.equal((await call(bina, c, 'GET', '/employees')).status, 200)
  assert.equal((await call(asha, a, 'GET', '/employees')).status, 200)
  const { rows } = await db.query(`select id from public.users where phone = '9700000011'`)
  assert.equal((await reset(rows[0].id, '333333')).status, 404) // An employee's is the owner's to change.
})

test('reminders go to each owner for each business, also when one business fails', async () => {
  await call(asha, null, 'PUT', '/me/push', { id: 'asha-phone', english: true })
  await call(bina, null, 'PUT', '/me/push', { id: 'bina-phone', english: true })
  await call(asha, b, 'PUT', '/attendance', { date: nepalToday, entries: [{ employeeId: 1, hours: 8, projectId: null }] })
  const news: string[] = []
  const errors: unknown[] = []
  const remind = () => remindAll(db, async (id, { title, data }) => {
    if (/asha|bina/.test(id)) news.push(`${id} ${data.business} ${title}`)
    return true
  }, notifyAttendance, (err) => errors.push(err))
  await remind()
  // Asha has two businesses, so she is told which one.
  assert.deepEqual(news.splice(0), [`asha-phone ${a} Of ${a}: Attendance not marked`, `bina-phone ${c} Attendance not marked`])
  assert.deepEqual(errors, [])

  await db.query(`alter table business_${a}.attendance rename to broken`)
  await remind()
  assert.deepEqual(news, [`bina-phone ${c} Attendance not marked`])
  assert.equal(errors.length, 1)
  await db.query(`alter table business_${a}.broken rename to attendance`)
})
