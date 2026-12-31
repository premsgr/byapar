import assert from 'node:assert/strict'
import { test } from 'node:test'
import { call } from '../helpers.ts'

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
