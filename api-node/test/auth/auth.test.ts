import assert from 'node:assert/strict'
import { test } from 'node:test'
import { addEmployee, app, business, call, db, login, owner, signedIn } from '../helpers.ts'

test('sign-in is required and locks after five wrong PINs', async () => {
  assert.equal((await app.inject('/employees')).statusCode, 401)
  for (let i = 0; i < 5; i++) assert.equal(await login('000000'), 401)
  assert.equal(await login('123456'), 401)
  await db.query(`update public.users set locked_until = now() - interval '1 second'`)
  // The next lock lasts twice as long, up to a day, until the right PIN starts it over.
  const lockedFor = async () => {
    for (let i = 0; i < 5; i++) assert.equal(await login('000000'), 401)
    const { rows } = await db.query(
      'select round(extract(epoch from locked_until - now()) / 60)::int as minutes from public.users where phone = $1', [owner.phone],
    )
    await db.query(`update public.users set locked_until = now() - interval '1 second'`)
    return rows[0].minutes
  }
  assert.deepEqual([await lockedFor(), await lockedFor()], [30, 60])
  await db.query('update public.users set failed_attempts = 5000 where phone = $1', [owner.phone])
  assert.equal(await lockedFor(), 1440)
  assert.equal(await login('123456'), 200)
  assert.equal(await lockedFor(), 15)
  assert.equal(await login('123456'), 200)
})

test('everyone changes their own PIN with the old one, which locks after five wrong tries', async () => {
  const id = await addEmployee()
  const phone = '9833333333'
  await call('PUT', `/employees/${id}/login`, { phone, pin: '111111' })
  const enterAs = async (pin: string) =>
    (await app.inject({ method: 'POST', url: '/login', payload: { phone, pin } })).json().token as string | undefined
  const [here, other] = [await enterAs('111111'), await enterAs('111111')]
  const as = async (who: string | undefined, method: 'GET' | 'PUT', url: string, payload?: object) => {
    const res = await app.inject({ method, url, payload, headers: { authorization: `Bearer ${who}`, 'x-business': String(business.businessId) } })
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

test('signing out ends that session only', async () => {
  const signIn = async () =>
    (await app.inject({ method: 'POST', url: '/login', payload: { phone: owner.phone, pin: '777777' } })).json().token as string
  const as = async (token: string, method: 'GET' | 'POST', url: string) =>
    (await app.inject({ method, url, headers: { authorization: `Bearer ${token}` } })).statusCode
  const [here, other] = [await signIn(), await signIn()]
  assert.equal(await as(here, 'POST', '/logout'), 200)
  assert.equal(await as(here, 'GET', '/me/businesses'), 401)
  assert.equal(await as(here, 'POST', '/logout'), 401)
  assert.equal(await as(other, 'GET', '/me/businesses'), 200)
})

test('the owner changes their name, and their login phone only with the PIN', async () => {
  const { phone } = owner
  const save = (body: object) => call('PUT', '/me/profile', body)
  const { id, ...saved } = (await save({ name: 'Prem', phone })).body
  assert.deepEqual(saved, { name: 'Prem', phone, photo: null })
  const photo = Buffer.from('ffd8ff00', 'hex')
  const headers = { ...signedIn(), 'content-type': 'image/jpeg' }
  const url = '/me/profile/photo'
  assert.equal((await app.inject({ method: 'PUT', url, payload: photo, headers })).statusCode, 200)
  assert.ok((await app.inject({ url, headers })).rawPayload.equals(photo))
  assert.equal((await save({ name: 'Prem', phone: '9800000001' })).body.error, 'wrong_pin')
  assert.equal((await save({ name: 'Prem', phone: '9800000001', pin: '000000' })).body.error, 'wrong_pin')
  assert.equal((await save({ name: 'Prem', phone: '9833333333', pin: '777777' })).body.error, 'phone_taken')
  assert.equal((await save({ name: 'Prem', phone: '98', pin: '777777' })).status, 400)
  assert.equal((await save({ name: 'Prem', phone: '9800000001', pin: '777777' })).status, 200)
  assert.equal(await login('777777'), 401) // The old phone.
  const changed = (await call('GET', '/me/profile')).body
  assert.deepEqual([changed.name, changed.phone, typeof changed.photo], ['Prem', '9800000001', 'string'])
})
