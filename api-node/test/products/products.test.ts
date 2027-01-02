import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { before, test } from 'node:test'
import { addParty, addProduct, app, call, counts, directBill, move, newProduct, seller, signedIn } from '../helpers.ts'

// Without the business details there are no bills.
before(() => call('PUT', '/business', seller))

test('a product has its own photo, and a replaced one is told apart', async () => {
  const id = await addProduct()
  const url = `/products/${id}/photo`
  const headers = { ...signedIn(), 'content-type': 'image/jpeg' }
  const jpeg = (fill: number) => Buffer.concat([Buffer.from('ffd8ff', 'hex'), Buffer.alloc(1000, fill)])
  const put = (url: string, payload: Buffer) => app.inject({ method: 'PUT', url, payload, headers })
  const photo = async () => (await call('GET', `/products/${id}`)).body.photo

  assert.equal(await photo(), null)
  assert.equal((await call('GET', url)).status, 404)
  assert.equal((await put(url, Buffer.from('<script>'))).json().error, 'bad_photo')
  assert.equal((await put('/products/999999/photo', jpeg(1))).statusCode, 404)
  assert.equal((await put(url, jpeg(1))).statusCode, 200)
  const first = await photo()
  assert.ok(first)
  assert.equal((await put(url, jpeg(2))).statusCode, 200)
  assert.notEqual(await photo(), first)
  assert.ok((await app.inject({ url, headers })).rawPayload.equals(jpeg(2)))
  assert.equal((await app.inject(url)).statusCode, 401)
})

test('furniture moves between stages and never goes below zero', async () => {
  const id = await addProduct()
  assert.deepEqual(await counts(id), [0, 0, 0])
  const made = (await move(id, null, 'parts', 10)).body.id
  await move(id, 'parts', 'joined', 6)
  const painted = (await move(id, 'joined', 'painted', 5)).body.id
  const sent = (await move(id, 'painted', 'delivered', 5)).body.id
  assert.deepEqual(await counts(id), [4, 1, 0])
  const delivered = async () => (await call('GET', `/products/${id}`)).body.delivered
  assert.equal(await delivered(), 5)
  assert.equal((await move(id, 'parts', 'joined', 5)).body.error, 'not_enough')

  assert.equal((await call('POST', `/product-moves/${made}/void`)).body.error, 'moved_on')
  assert.equal((await call('POST', `/product-moves/${painted}/void`)).body.error, 'moved_on')
  assert.equal((await call('POST', `/product-moves/${sent}/void`)).status, 200)
  assert.equal((await call('POST', `/product-moves/${sent}/void`)).status, 200)
  assert.equal((await call('POST', `/product-moves/${painted}/void`)).status, 200)
  assert.deepEqual(await counts(id), [4, 6, 0])
  assert.equal(await delivered(), 0)

  await move(id, 'joined', null, 2) // two were missing when he counted
  assert.deepEqual(await counts(id), [4, 4, 0])
  const listed = (await call('GET', '/products')).body.find((p: { id: number }) => p.id === id)
  assert.equal(listed.joined, 4)
})

test('two moves at once cannot take the same pieces, and a retry counts once', async () => {
  const id = await addProduct()
  await move(id, null, 'parts', 5)
  const results = await Promise.all([1, 2].map(() => move(id, 'parts', 'joined', 5)))
  assert.deepEqual(results.map((r) => r.status).sort(), [201, 400])
  const body = { id: randomUUID(), from: 'joined', to: 'delivered', quantity: 5, date: '2026-10-05' }
  for (let i = 0; i < 2; i++) assert.equal((await call('POST', `/products/${id}/moves`, body)).status, 201)
  assert.equal((await call('POST', `/products/${id}/moves`, { ...body, quantity: 1 })).body.error, 'already_saved')
  assert.deepEqual(await counts(id), [0, 0, 0])
})

test('a new product gets the next code of its kind, and keeps it once billed', async () => {
  const add = (codePrefix: string) => newProduct(codePrefix, { price: 25000 })
  const sofas = await Promise.all([1, 2, 3].map(() => add('SO3W')))
  assert.deepEqual(sofas.map((r) => r.body.code).sort(), ['SO3W1', 'SO3W2', 'SO3W3'])
  assert.equal(sofas[0].body.price, 25000)
  assert.equal((await add('SO3B')).body.code, 'SO3B1')
  assert.equal((await add('SOW')).body.code, 'SOW1')
  assert.equal((await call('POST', '/products', { requestId: randomUUID(), name: 'Sofa' })).status, 400)
  for (const bad of ['SO3', 'so3w', 'S3W', 'SO3W1']) assert.equal((await add(bad)).status, 400)

  // What is not sent stays.
  const { id, code } = sofas[0].body
  const patch = (body: object) => call('PATCH', `/products/${id}`, { name: 'Sofa', ...body })
  assert.deepEqual([(await patch({})).body.code, (await patch({})).body.price], [code, 25000])
  assert.equal((await patch({ codePrefix: 'SO3W' })).body.code, code)
  assert.equal((await patch({ codePrefix: 'SO2W' })).body.code, 'SO2W1')

  const items = [{ productId: id, quantity: 1, price: 1 }]
  assert.equal((await directBill(await addParty(), items)).status, 201)
  assert.equal((await patch({ codePrefix: 'SO4W' })).body.error, 'code_used')
  assert.equal((await patch({ price: 5 })).body.price, 5)
})

test('designs share a name, and keep the code and size they already had', async () => {
  const add = (extra: object) => newProduct('SO3G', { name: 'Sofa', ...extra })
  const first = (await add({ designNo: 53, size: ' 7x4 ' })).body
  assert.deepEqual([first.code, first.size], ['SO3G53', '7x4'])
  assert.equal((await add({ designNo: 53 })).body.error, 'code_taken')

  // A retry corrects the product it already saved, instead of adding another.
  const requestId = randomUUID()
  const next = (await add({ requestId })).body
  assert.equal(next.code, 'SO3G54')
  const retried = await add({ requestId, size: '6x3' })
  assert.deepEqual([retried.status, retried.body.id, retried.body.code, retried.body.size], [201, next.id, 'SO3G54', '6x3'])

  const patch = (body: object) => call('PATCH', `/products/${next.id}`, { name: 'Sofa', ...body })
  assert.equal((await patch({})).body.size, '6x3')
  assert.equal((await patch({ codePrefix: 'SO3G', designNo: 53 })).body.error, 'code_taken')
  assert.equal((await patch({ codePrefix: 'SO3G', designNo: 60, size: '' })).body.code, 'SO3G60')
  assert.equal((await patch({})).body.size, '')
  assert.equal((await patch({ designNo: 61 })).status, 400)
  assert.equal((await add({ designNo: 0 })).status, 400)
})

test('a product names the colour in its code, and the projects it is in', async () => {
  await call('POST', '/product-options', { type: 'colour', name: 'Gold', letters: 'G' })
  const add = async (codePrefix: string, designNo: number) => (await newProduct(codePrefix, { designNo })).body
  const table = await add('CT22G', 907)
  assert.equal(table.colour, 'Gold')
  assert.deepEqual(table.projects, [])
  assert.equal((await add('SOG', 908)).colour, 'Gold') // no size, but SO is a kind
  assert.equal((await add('SO3BR', 909)).colour, 'खैरो (Brown)') // not B
  assert.equal((await add('CT42GM', 910)).colour, null)
  assert.equal((await add('ENG', 911)).colour, null) // EN is not a kind

  const partyId = await addParty()
  const line = { name: 'Table', quantity: 2, price: 21390.5, size: '2x2', note: '2079-02-14', productId: table.id }
  const project = { name: 'Hotel', partyId, note: '', items: [line] }
  assert.equal((await call('PUT', `/projects/${randomUUID()}`, project)).status, 200)
  const [use, ...more] = (await call('GET', `/products/${table.id}`)).body.projects
  const { partyName, ...rest } = use
  assert.deepEqual([rest, more], [{ projectName: 'Hotel', quantity: 2, price: 21390.5, size: '2x2', note: '2079-02-14' }, []])
  assert.equal(typeof partyName, 'string')
})
