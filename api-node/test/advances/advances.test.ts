import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'
import { addEmployee, app, business, call, nepalToday, pay, salary } from '../helpers.ts'

test('an employee asks for an advance, which counts only once the owner gives it', async () => {
  const [ram, sita] = [await addEmployee(), await addEmployee()]
  const enterAs = async (employeeId: number, phone: string) => {
    await call('PUT', `/employees/${employeeId}/login`, { phone, pin: '111111' })
    const { token } = (await app.inject({ method: 'POST', url: '/login', payload: { phone, pin: '111111' } })).json()
    return async (method: 'GET' | 'POST', url: string, payload?: object) => {
      const res = await app.inject({ method, url, payload, headers: { authorization: `Bearer ${token}`, 'x-business': String(business.businessId) } })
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
  await pay(ram, 'expense', 50, nepalToday) // older apps: the same thing
  assert.deepEqual([(await listed(first.id)).name, (await listed(first.id)).givenSince], ['Ram', 750])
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
