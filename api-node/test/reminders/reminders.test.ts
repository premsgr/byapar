import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'
import type { Push } from '../../src/push/firebase.ts'
import { notifyDue } from '../../src/push/service.ts'
import { addParty, balance, business, call, enter, nepalToday } from '../helpers.ts'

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
  await notifyDue(business, listen)
  assert.deepEqual(news, [])
  await plan(hari, 'pay', 10, on(0))
  await notifyDue(business, listen)
  await plan(hari, 'receive', 10, on(0))
  await plan(other, 'receive', 10, on(0))
  await notifyDue(business, listen)
  await call('PUT', '/me/push', { id: 'owner-dues', english: false })
  await notifyDue(business, listen)
  assert.deepEqual(news, [
    { body: '1 to pay. Tap to see.', data: { open: 'pay', business: String(business.businessId) } },
    { body: '2 to ask for, 1 to pay. Tap to see.', data: { open: 'receive', business: String(business.businessId) } },
    { body: '२ ठाउँबाट माग्ने, १ ठाउँमा दिने। हेर्न थिच्नुहोस्।', data: { open: 'receive', business: String(business.businessId) } },
  ])
})

test('cancelling money plans it again, in any order and only once', async () => {
  const partyId = await addParty()
  const open = async () =>
    (await call('GET', '/reminders')).body.filter((r: { partyId: number }) => r.partyId === partyId).map((r: { amount: number }) => r.amount)
  const plan = async (amount: number) => {
    const id = randomUUID()
    await call('POST', '/reminders', { id, partyId, kind: 'receive', amount, date: nepalToday })
    return id
  }
  const pay = async (reminderId: string, amount: number) => {
    const { status, body } = await enter(partyId, 'received', amount, { reminderId })
    assert.equal(status, 201)
    return body.id as string
  }
  const cancel = (id: string) => call('POST', `/entries/${id}/void`)

  // The last payment is more than the 60.5 that was left: only that comes back.
  const reminderId = await plan(100.5)
  const first = await pay(reminderId, 40)
  const last = await pay(reminderId, 75)
  assert.deepEqual(await open(), [])
  const results = await Promise.all([1, 2].map(() => cancel(first)))
  assert.deepEqual(results.map((r) => r.status), [200, 200])
  assert.deepEqual(await open(), [40])
  await cancel(last)
  assert.deepEqual(await open(), [100.5])
  assert.equal(await balance(partyId), 0)

  // Paid again, it closes again. Cancelling the old money once more changes nothing.
  await pay(reminderId, 100.5)
  await cancel(last)
  assert.deepEqual(await open(), [])

  // The rest he removed himself stays removed.
  const other = await plan(100)
  const part = await pay(other, 30)
  await call('POST', `/reminders/${other}/close`)
  await cancel(part)
  assert.deepEqual(await open(), [30])
})
