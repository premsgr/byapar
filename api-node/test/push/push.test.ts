import assert from 'node:assert/strict'
import { createVerify, generateKeyPairSync, randomUUID } from 'node:crypto'
import { mock, test } from 'node:test'
import { setTimeout as wait } from 'node:timers/promises'
import { connectPush } from '../../src/push/firebase.ts'
import { notifyAttendance, untilReminder } from '../../src/push/service.ts'
import {
  addEmployee,
  app,
  business,
  call,
  google,
  month,
  nepalToday,
  owner,
  pay,
  push,
  pushed,
  token,
  work,
} from '../helpers.ts'

test('phones are notified of requests and answers, until the sign-in on them ends', async () => {
  const id = await addEmployee()
  const setLogin = () => call('PUT', `/employees/${id}/login`, { phone: '9866666666', pin: '111111' })
  const enter = async (phone: string, pin: string): Promise<string> =>
    (await app.inject({ method: 'POST', url: '/login', payload: { phone, pin } })).json().token
  const as = async (who: string, method: 'POST' | 'PUT', url: string, payload?: object) =>
    (await app.inject({ method, url, payload, headers: { authorization: `Bearer ${who}`, 'x-business': String(business.businessId) } })).statusCode
  await setLogin()
  const [ram, boss] = [await enter('9866666666', '111111'), await enter(owner.phone, owner.pin)]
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

  assert.equal((await app.inject({ method: 'PUT', url: '/me/push', payload: { id: 'ram-phone-1', english: false } })).statusCode, 401)
  assert.equal(await as(ram, 'PUT', '/me/push', { id: 'no spaces allowed', english: false }), 400)
  assert.equal(await as(ram, 'PUT', '/me/push', { id: 'ram-phone-1', english: false }), 200)
  assert.equal(await as(boss, 'PUT', '/me/push', { id: 'owner-phone', english: false }), 200)
  assert.equal(await as(token, 'PUT', '/me/push', { id: 'gone-phone-1', english: false }), 200)

  let request = await ask()
  assert.deepEqual(await news(), ['gone-phone-1 पेस्कीको माग', 'owner-phone पेस्कीको माग'])
  assert.equal((await call('POST', `/advance-requests/${request}/give`, { amount: 100 })).status, 200)
  assert.deepEqual(await news(), ['ram-phone-1 पेस्कीको जवाफ'])

  // Salary is told to that employee only, with the month to open. Other payments and refused ones are not.
  await work(id, '2026-10-01', 8)
  await pay(id, 'advance', 50, nepalToday)
  assert.equal((await pay(id, 'salary', 5000, nepalToday, { month })).body.error, 'more_than_due')
  assert.deepEqual(await news(), [])
  assert.equal((await pay(id, 'salary', 1000, nepalToday, { month })).status, 201)
  assert.deepEqual(await news(), ['ram-phone-1 तलब 2026-10-01'])

  // A phone without the app is dropped, and Google being down does not stop the request or the answer.
  request = await ask()
  assert.deepEqual(await news(), ['owner-phone पेस्कीको माग'])
  await decline(request)
  assert.deepEqual(await news(), ['ram-phone-1 पेस्कीको जवाफ'])
  google.down = true
  assert.equal((await decline(await ask())).status, 200)
  await wait(100)
  google.down = false

  // The owner signs in on that phone: it no longer gets the employee's.
  assert.equal(await as(boss, 'PUT', '/me/push', { id: 'ram-phone-1', english: false }), 200)
  request = await ask()
  assert.deepEqual(await news(), ['ram-phone-1 पेस्कीको माग'])
  await decline(request)
  assert.deepEqual(await news(), [])

  // Signing out, or a new login from the owner, stops them.
  await as(boss, 'PUT', '/me/push', { id: null, english: false })
  await as(ram, 'PUT', '/me/push', { id: 'ram-phone-1', english: false })
  request = await ask()
  assert.deepEqual(await news(), [])
  await setLogin()
  await decline(request)
  assert.deepEqual(await news(), [])
})

test('a notification is signed for Google, sent without details, and reports a phone that is gone', async () => {
  const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 })
  const file = { project_id: 'p1', client_email: 'a@b', private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }) }
  const news = { title: 'T', body: 'B', data: { open: 'salary', business: '1', from: '2026-10-01' } } as const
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

test('the owner is reminded at 18:00 in Nepal only while attendance is missing', async () => {
  const at = (time: string) => untilReminder(18, Date.parse(`2026-10-05T${time}+05:45`)) / 60_000
  assert.deepEqual([at('17:00:00'), at('18:00:00'), at('18:01:00'), at('00:00:00')], [60, 1440, 1439, 1080])
  assert.equal(at('17:59:59.900').toFixed(2), '1440.00') // Fired a little early.
  const morning = (time: string) => untilReminder(9, Date.parse(`2026-10-05T${time}+05:45`)) / 60_000
  assert.deepEqual([morning('08:00:00'), morning('10:00:00'), morning('00:00:00')], [60, 1380, 540])

  const id = await addEmployee()
  await call('PUT', '/me/push', { id: 'owner-remind', english: true })
  pushed.length = 0
  await business.query('delete from attendance where work_date = $1', [nepalToday])
  await notifyAttendance(business, push)
  assert.deepEqual(pushed.splice(0), ['owner-remind Attendance not marked'])
  await work(id, nepalToday, 0)
  await notifyAttendance(business, push)
  assert.deepEqual(pushed, [])
})
