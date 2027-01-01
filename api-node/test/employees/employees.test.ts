import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'
import { app, business, call, token } from '../helpers.ts'

test('an employee is added with a login, or not at all when the phone is taken', async () => {
  const count = async () => (await call('GET', '/employees')).body.length
  const add = (extra: object) => call('POST', '/employees', { requestId: randomUUID(), name: 'Gita', dailyRate: 900, ...extra })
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

test('a retried employee is added once, as it was sent last', async () => {
  const listed = async () =>
    (await call('GET', '/employees')).body.filter((e: { name: string }) => e.name.startsWith('Maya'))
  const body = { requestId: randomUUID(), name: 'Maya', dailyRate: 900, openingBalance: 5000, phone: '9822222223', pin: '111111' }
  const both = await Promise.all([1, 2].map(() => call('POST', '/employees', body)))
  assert.deepEqual(both.map((r) => r.status), [201, 201])
  const again = await call('POST', '/employees', { ...body, name: 'Maya Rai', dailyRate: 950 })
  assert.deepEqual([again.status, again.body.id, again.body.loginPhone], [201, both[0].body.id, '9822222223'])
  assert.deepEqual(await listed(), [{ ...both[0].body, name: 'Maya Rai', dailyRate: 950 }])
  assert.equal((await call('POST', '/employees', { name: 'Maya', dailyRate: 900 })).status, 400)
})

test('employees change only their own photo, and the logo is for everyone', async () => {
  const id = (await call('POST', '/employees', { requestId: randomUUID(), name: 'Hari', dailyRate: 900, phone: '9888888888', pin: '111111' })).body.id
  const enter = { method: 'POST', url: '/login', payload: { phone: '9888888888', pin: '111111' } } as const
  const mine = (await app.inject(enter)).json().token
  const png = Buffer.from('89504e470d0a1a0a00', 'hex')
  const send = (who: string, method: 'GET' | 'PUT', url: string, payload = png, type = 'image/png') =>
    app.inject({
      method, url, ...(method === 'PUT' && { payload }),
      headers: { authorization: `Bearer ${who}`, 'x-business': String(business.businessId), ...(method === 'PUT' && { 'content-type': type }) },
    })

  assert.equal((await send(mine, 'PUT', '/me/photo')).statusCode, 200)
  assert.equal((await send(mine, 'PUT', '/me/photo', Buffer.from('nonsense'))).statusCode, 400)
  assert.equal((await send(mine, 'PUT', '/me/photo', Buffer.from('{}'), 'application/json')).statusCode, 400)
  assert.equal((await send(mine, 'PUT', `/employees/${id}/photo`)).statusCode, 403)
  assert.equal((await send(mine, 'PUT', '/business/photo')).statusCode, 403)
  const { photo } = (await call('GET', '/employees')).body.find((e: { id: number }) => e.id === id)
  assert.match(photo, /^[0-9a-f-]{36}$/)
  assert.deepEqual((await send(mine, 'GET', `/employees/${id}/photo`)).rawPayload, png)

  assert.equal((await send(token, 'PUT', '/business/photo')).statusCode, 200)
  assert.deepEqual((await send(mine, 'GET', '/business/photo')).rawPayload, png)
  assert.equal((await call('GET', '/business')).body.photo, (await send(mine, 'GET', '/me/business')).json().photo)
})
