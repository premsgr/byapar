import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'
import { resetOwnerPin } from '../../src/admin/service.ts'
import {
  addEmployee,
  addParty,
  addProject,
  app,
  call,
  db,
  enter,
  month,
  owner,
  pay,
  signInOwner,
  work,
} from '../helpers.ts'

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
  assert.equal((await setLogin(ram, owner.phone)).body.error, 'phone_taken') // the owner's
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
  assert.equal((await enterAs('123456', owner.phone)).role, 'owner')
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
    ['GET', '/me/profile'], ['PUT', '/me/profile'], ['PUT', `/employees/${ram}/photo`], ['PUT', '/business/photo'],
    ['GET', '/me/profile/photo'], ['PUT', '/me/profile/photo'],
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

  const ownerId = (await call('GET', '/me/profile')).body.id
  // The owner's new PIN leaves this session alone; a new PIN, leaving work and losing the login end it.
  const status = async () => (await asRam('/me/coworkers')).status
  await resetOwnerPin(db, String(ownerId), '123456')
  await signInOwner()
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
