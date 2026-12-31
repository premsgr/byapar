import assert from 'node:assert/strict'
import { test } from 'node:test'
import { addParty, balance, call, enter } from '../helpers.ts'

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
