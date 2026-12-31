import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'
import {
  addParty,
  addProduct,
  addProject,
  app,
  balance,
  bsYear,
  call,
  counts,
  directBill,
  enter,
  makeBill,
  move,
  nepalToday,
  project,
  seller,
  signedIn,
} from '../helpers.ts'

const series = (start: number) => `${start}/${String((start + 1) % 100).padStart(2, '0')}`
const getBill = async (id: string) => (await call('GET', `/bills/${id}`)).body
const count = (number: string) => Number(number.split('-')[1])

test('a bill needs the business details, and puts its total in the balance', async () => {
  const customer = await addParty()
  const id = await addProject(customer)
  assert.equal((await makeBill(id)).body.error, 'no_business')
  assert.equal((await call('PUT', '/business', { ...seller, pan: '12' })).status, 400)
  assert.equal((await call('PUT', '/business', seller)).body.pan, '123456789')

  await enter(customer, 'sale', 20000, { projectId: id })
  const body = { id: randomUUID(), discount: 5000, customerAddress: 'Palpa', customerPan: '987654321' }
  const results = await Promise.all([1, 2].map(() => makeBill(id, body)))
  assert.deepEqual(results.map((r) => r.status), [201, 201])
  let p = await project(id)
  assert.equal(p.bills.length, 1)
  assert.deepEqual([p.bills[0].number, p.bills[0].vat, p.bills[0].total], [`${series(bsYear)}-1`, 0, 65000])
  assert.deepEqual([p.discount, p.sold, p.profit], [5000, 65000, 65000])
  assert.deepEqual(p.customer, { address: 'Palpa', pan: '987654321' })
  assert.equal(await balance(customer), 65000)

  // Everything the bill was made from stays as it is until the bill is cancelled.
  assert.equal((await makeBill(id)).body.error, 'billed')
  assert.equal((await enter(customer, 'sale', 1, { projectId: id })).body.error, 'billed')
  const [sale] = (await call('GET', `/parties/${customer}`)).body.entries
  assert.equal((await call('POST', `/entries/${sale.id}/void`)).body.error, 'billed')
  const change = { name: 'Hotel', partyId: customer, items: [{ name: 'Bed', quantity: 1, price: 15000 }] }
  assert.equal((await call('PUT', `/projects/${id}`, change)).body.error, 'billed')

  assert.equal((await call('POST', `/bills/${body.id}/void`)).status, 200)
  assert.equal((await call('POST', `/bills/${body.id}/void`)).status, 200)
  assert.equal(await balance(customer), 20000)
  p = await project(id)
  assert.deepEqual([p.discount, p.sold, p.bills[0].voided], [0, 20000, true])
  assert.equal((await call('PUT', `/projects/${id}`, change)).status, 200)
  assert.equal((await makeBill(id)).body.error, 'sold_more')
  assert.equal((await project(id)).bills.length, 1)
})

test('bill numbers run in order in each fiscal year, and VAT is charged only when registered', async () => {
  const partyId = await addParty()
  const ids = await Promise.all([1, 2, 3].map(() => addProject(partyId)))
  assert.deepEqual((await Promise.all(ids.map((id) => makeBill(id)))).map((r) => r.status), [201, 201, 201])
  const numbers = await Promise.all(ids.map(async (id) => (await project(id)).bills[0].number))
  // Number 1 belongs to the cancelled bill of the last test, and the refused bill used none.
  assert.deepEqual(numbers.sort(), [2, 3, 4].map((n) => `${series(bsYear)}-${n}`))

  const billsOf = async (from: string, to: string) => (await call('GET', `/bills?from=${from}&to=${to}`)).body
  const { bills: listed, ...totals } = await billsOf(nepalToday, nepalToday)
  assert.deepEqual(totals, { count: 3, total: 210000, vat: 0 }) // without the cancelled one
  assert.deepEqual(await billsOf('2026-10-01', '2026-10-31'), { count: 0, total: 0, vat: 0, bills: [] })
  assert.equal((await call('GET', '/bills')).status, 400)
  assert.deepEqual(
    listed.map((b: { number: string; voided: boolean }) => [b.number, b.voided]),
    [4, 3, 2, 1].map((n) => [`${series(bsYear)}-${n}`, n === 1]),
  )
  assert.equal(listed[3].total, 65000)
  assert.equal(listed[3].projectName, 'Hotel')

  await call('PUT', '/business', { ...seller, vatRegistered: true })
  const id = await addProject(partyId)
  const bill = (await makeBill(id, { discount: 0.55, bsDate: `${bsYear}-03-31` })).body.id
  const p = await project(id)
  assert.equal(p.bills[0].number, `${series(bsYear - 1)}-1`)
  assert.deepEqual([p.bills[0].vat, p.bills[0].total, p.sold], [9099.93, 79099.38, 79099.38])
  assert.equal(p.profit, 69999.45) // the tax is not income
  const { total, vat } = await billsOf(nepalToday, nepalToday)
  assert.deepEqual([total, vat], [289099.38, 9099.93])

  const headers = signedIn()
  const pdf = await app.inject({ url: `/bills/${bill}/pdf`, headers })
  assert.equal(pdf.headers['content-type'], 'application/pdf')
  assert.equal(pdf.rawPayload.subarray(0, 5).toString(), '%PDF-')
  assert.equal((await app.inject(`/bills/${bill}/pdf`)).statusCode, 401)
  await call('PUT', '/business', seller)
})

test('a bill without a project adds the sale and takes the pieces out of stock', async () => {
  const customer = await addParty()
  const add = async (codePrefix: string) =>
    (await call('POST', '/products', { name: randomUUID(), codePrefix })).body as { id: number; code: string }
  const [sofa, chair, table] = [await add('SOW'), await add('CHW'), await add('TAW')]
  await move(sofa.id, null, 'painted', 5)
  await move(chair.id, null, 'painted', 1)
  await move(table.id, null, 'parts', 4)
  const items = [
    { productId: sofa.id, quantity: 2, price: 25000 },
    { productId: chair.id, quantity: 4, price: 3000.5 }, // more than there are
    { name: ' Repair ', quantity: 1, price: 500 },
    { productId: sofa.id, quantity: 1, price: 24000 },
    { productId: table.id, quantity: 1, price: 10000 }, // none painted yet
  ]
  const body = { id: randomUUID(), discount: 2, settled: 6500, customerAddress: 'Palpa', customerPan: '987654321' }
  const results = await Promise.all([1, 2].map(() => directBill(customer, items, body)))
  assert.deepEqual(results.map((r) => r.status), [201, 201])
  const bill = await getBill(body.id)
  assert.equal(bill.total, 96500)
  assert.deepEqual(bill.items[0].code, sofa.code)
  assert.deepEqual(bill.items[2], { name: 'Repair', quantity: 1, price: 500, amount: 500 })
  assert.equal(await balance(customer), 90000)
  assert.deepEqual([await counts(sofa.id), await counts(chair.id), await counts(table.id)], [[0, 0, 2], [0, 0, 0], [4, 0, 0]])
  assert.deepEqual((await call('GET', `/parties/${customer}`)).body.customer, { address: 'Palpa', pan: '987654321' })
  assert.equal((await directBill(customer, items, { ...body, settled: 0 })).body.error, 'already_saved')
  assert.equal((await directBill(customer, items.slice(1), body)).body.error, 'already_saved')

  // Project bills carry on from the same count, and the list shows both kinds.
  const projectId = await addProject(customer)
  await makeBill(projectId)
  assert.equal(count((await project(projectId)).bills[0].number), count(bill.number) + 1)
  const listed = (await call('GET', `/bills?from=${nepalToday}&to=${nepalToday}`)).body.bills
  assert.equal(listed.find((b: { id: string }) => b.id === body.id).projectId, null)

  // Its sale and its stock go only with the bill.
  const sale = (await call('GET', `/parties/${customer}`)).body.entries
    .find((e: { note: string }) => e.note.endsWith(bill.number))
  assert.equal((await call('POST', `/entries/${sale.id}/void`)).body.error, 'billed')
  const [sent] = (await call('GET', `/products/${sofa.id}`)).body.moves
  assert.deepEqual([sent.to, sent.quantity], ['delivered', 3])
  assert.equal((await call('POST', `/product-moves/${sent.id}/void`)).body.error, 'billed')
  const headers = signedIn()
  assert.equal((await app.inject({ url: `/bills/${body.id}/pdf`, headers })).statusCode, 200)

  for (let i = 0; i < 2; i++) assert.equal((await call('POST', `/bills/${body.id}/void`)).status, 200)
  assert.deepEqual([await counts(sofa.id), await counts(chair.id)], [[0, 0, 5], [0, 0, 1]])
  assert.equal(await balance(customer), 70000) // the project's bill
})

test('a bill prints the product photo it was made with, and a damaged one does not stop it', async () => {
  const customer = await addParty()
  const { id } = (await call('POST', '/products', { name: randomUUID(), codePrefix: 'SOB' })).body
  const headers = signedIn()
  const setPhoto = (payload: Buffer) =>
    app.inject({ method: 'PUT', url: `/products/${id}/photo`, payload, headers: { ...headers, 'content-type': 'image/png' } })
  const makePdf = async () => {
    const bill = (await directBill(customer, [{ productId: id, quantity: 1, price: 5 }, { name: 'Repair', quantity: 1, price: 5 }])).body.id
    return () => app.inject({ url: `/bills/${bill}/pdf`, headers })
  }
  const pictures = async (pdf: () => ReturnType<Awaited<ReturnType<typeof makePdf>>>) => {
    const res = await pdf()
    assert.equal(res.statusCode, 200)
    return res.rawPayload.toString('latin1').match(/\/Subtype \/Image/g)?.length ?? 0
  }
  const without = await makePdf()
  await setPhoto(Buffer.from(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR42mP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC', 'base64',
  ))
  const withPhoto = await makePdf()
  await setPhoto(Buffer.concat([Buffer.from('ffd8ff', 'hex'), Buffer.alloc(100)]))
  const damaged = await makePdf()
  assert.deepEqual([await pictures(without), await pictures(withPhoto), await pictures(damaged)], [0, 1, 0])
})

test('the owner chooses what new bills print, and those already made keep their logo and choice', async () => {
  const customer = await addParty()
  const headers = signedIn()
  const setLogo = (payload: Buffer) =>
    app.inject({ method: 'PUT', url: '/business/photo', payload, headers: { ...headers, 'content-type': 'image/png' } })
  const add = async () => (await directBill(customer, [{ name: 'Repair', quantity: 1, price: 5 }])).body.id as string
  const logos = async (id: string) => {
    const res = await app.inject({ url: `/bills/${id}/pdf`, headers })
    assert.equal(res.statusCode, 200)
    return res.rawPayload.toString('latin1').match(/\/Subtype \/Image/g)?.length ?? 0
  }
  await setLogo(Buffer.from(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR42mP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC', 'base64',
  ))
  const all = await add()
  const billHides = ['logo', 'phone', 'pan', 'photo', 'code', 'size', 'signature']
  assert.deepEqual((await call('PUT', '/business', { ...seller, billHides })).body.billHides, billHides)
  assert.equal((await call('PUT', '/business', { ...seller, billHides: ['total'] })).status, 400)
  assert.deepEqual((await call('PUT', '/business', seller)).body.billHides, billHides) // an older app
  const least = await add()
  assert.deepEqual((await getBill(least)).seller.hides, billHides)
  await call('PUT', '/business', { ...seller, billHides: [] })
  await setLogo(Buffer.concat([Buffer.from('ffd8ff', 'hex'), Buffer.alloc(100)]))
  const damaged = await add()
  assert.deepEqual([await logos(all), await logos(least), await logos(damaged)], [1, 0, 0])
})

test('a project item can be a product, whose code and photo go on the bill', async () => {
  const customer = await addParty()
  const { id: productId, code } = (await call('POST', '/products', { name: randomUUID(), codePrefix: 'CUW' })).body
  await move(productId, null, 'painted', 5)
  const headers = signedIn()
  await app.inject({
    method: 'PUT', url: `/products/${productId}/photo`, headers: { ...headers, 'content-type': 'image/jpeg' },
    payload: Buffer.from('ffd8ff00', 'hex'),
  })
  const { photo } = (await call('GET', `/products/${productId}`)).body
  const items = [
    { name: 'Big cupboard', quantity: 2, price: 9000, productId },
    { name: 'Repair', quantity: 1.5, price: 100, productId: null },
  ]
  const id = await addProject(customer, { items })
  const links = async () =>
    (await project(id)).items.map((i: { productId: number; code: string; photo: string }) => [i.productId, i.code, i.photo])
  const linked = [[productId, code, photo], [null, null, null]]
  assert.deepEqual(await links(), linked)
  const save = (items: object[]) => call('PUT', `/projects/${id}`, { name: 'Hotel', partyId: customer, items })
  assert.equal((await save([{ ...items[0], productId: 999999 }])).body.error, 'unknown_product')

  // An older app sends no product, and must not erase it.
  await save(items.map(({ productId: _, ...item }) => item))
  assert.deepEqual(await links(), linked)
  await save([{ ...items[0], productId: null }, items[1]])
  assert.deepEqual((await links())[0], [null, null, null])
  await save(items)

  const bill = await getBill((await makeBill(id)).body.id)
  assert.deepEqual([bill.items[0].name, bill.items[0].code], ['Big cupboard', code])
  assert.ok(bill.items[0].photoKey.endsWith(photo))
  assert.deepEqual(bill.items[1], { name: 'Repair', quantity: 1.5, price: 100, amount: 150 })
  assert.equal((await call('PATCH', `/products/${productId}`, { name: 'x', codePrefix: 'CUB' })).body.error, 'code_used')
  assert.deepEqual(await counts(productId), [0, 0, 5]) // deliveries for a project are recorded in stock
})

test('a bill made before the work starts begins its project and records the advance', async () => {
  const customer = await addParty()
  const { id: productId } = (await call('POST', '/products', { name: 'Bed', codePrefix: 'BDW', size: '6x7' })).body
  await move(productId, null, 'painted', 5)
  const items = [{ productId, quantity: 2, price: 20000 }, { name: 'Shelf', quantity: 3, price: 5000 }]
  const started = { id: randomUUID(), name: ' Hotel ' }
  const body = { id: randomUUID(), discount: 5000, settled: 10000, project: started }

  // Refused ones leave no project behind.
  assert.equal((await directBill(customer, items, { ...body, settled: 50001 })).body.error, 'settled_too_much')
  assert.equal((await directBill(customer, items, { ...body, discount: 55000 })).body.error, 'discount_too_much')
  assert.equal((await call('GET', `/projects/${started.id}`)).status, 404)

  const results = await Promise.all([1, 2].map(() => directBill(customer, items, body)))
  assert.deepEqual(results.map((r) => r.status), [201, 201])
  assert.equal((await directBill(customer, items, { ...body, settled: 1 })).body.error, 'already_saved')
  assert.equal((await directBill(customer, items, { ...body, project: undefined })).body.error, 'already_saved')
  assert.equal((await directBill(customer, items, { ...body, id: randomUUID() })).body.error, 'already_saved')
  let p = await project(started.id)
  assert.deepEqual([p.name, p.price, p.sold, p.received, p.due], ['Hotel', 55000, 50000, 10000, 40000])
  assert.deepEqual(
    p.items.map((i: { name: string; quantity: number; size: string; productId: number }) => [i.name, i.quantity, i.size, i.productId]),
    [['Bed', 2, '6x7', productId], ['Shelf', 3, '', null]],
  )
  assert.equal(await balance(customer), 40000)
  assert.deepEqual(await counts(productId), [0, 0, 5]) // still to be made
  assert.equal((await makeBill(started.id)).body.error, 'billed')

  // Cancelling the bill leaves the advance, and the project can be billed again.
  await call('POST', `/bills/${body.id}/void`)
  p = await project(started.id)
  assert.deepEqual([p.sold, p.received, await balance(customer)], [0, 10000, -10000])
  assert.equal((await makeBill(started.id)).status, 201)
  assert.equal(await balance(customer), 45000)
})

test('a bill keeps the size it was made with, and the size on a project item comes first', async () => {
  const customer = await addParty()
  const { id: productId } = (await call('POST', '/products', { name: 'Table', codePrefix: 'TAB', size: '7x4' })).body
  const line = { productId, quantity: 1, price: 100 }
  const direct = (await directBill(customer, [line])).body.id
  const items = [{ ...line, name: 'Table', size: '6x4' }, { ...line, name: 'Table' }]
  const ofProject = (await makeBill(await addProject(customer, { items }))).body.id
  await call('PATCH', `/products/${productId}`, { name: 'Table', size: '1x1' })
  const sizes = async (id: string) => (await getBill(id)).items.map((i: { size: string }) => i.size)
  assert.deepEqual([await sizes(direct), await sizes(ofProject)], [['7x4'], ['6x4', '7x4']])
  const headers = signedIn()
  assert.equal((await app.inject({ url: `/bills/${direct}/pdf`, headers })).statusCode, 200)
})

test('two bills at once cannot take the same pieces, and bad ones change nothing', async () => {
  const customer = await addParty()
  const { id } = (await call('POST', '/products', { name: randomUUID(), codePrefix: 'BEW' })).body
  await move(id, null, 'painted', 3)
  const items = [{ productId: id, quantity: 2, price: 100 }]
  const results = await Promise.all([1, 2].map(() => directBill(customer, items)))
  assert.deepEqual(results.map((r) => r.status), [201, 201])
  assert.deepEqual(await counts(id), [0, 0, 0])

  const last = Math.max(...(await Promise.all(results.map((r) => getBill(r.body.id)))).map((b) => count(b.number)))
  const codeless = await addProduct()
  assert.equal((await directBill(customer, [{ productId: codeless, quantity: 1, price: 1 }])).body.error, 'no_code')
  assert.equal((await directBill(customer, [{ productId: 999999, quantity: 1, price: 1 }])).body.error, 'unknown_product')
  assert.equal((await directBill(customer, items, { settled: 201 })).body.error, 'settled_too_much')
  assert.equal((await directBill(customer, items, { discount: 200 })).body.error, 'discount_too_much')
  assert.equal((await directBill(999999, items)).body.error, 'unknown_party')
  for (const bad of [
    [],
    [{ quantity: 1, price: 1 }],
    [{ productId: id, name: 'Both', quantity: 1, price: 1 }],
    [{ productId: id, quantity: 1.5, price: 1 }],
    [{ productId: id, quantity: 1, price: 0 }],
  ]) assert.equal((await directBill(customer, bad)).status, 400)
  assert.equal(await balance(customer), 400)
  const next = (await directBill(customer, [{ name: 'Repair', quantity: 1, price: 5 }])).body.id
  // The refused bills used no number.
  assert.equal(count((await getBill(next)).number), last + 1)
  assert.equal((await call('GET', `/bills/${randomUUID()}`)).status, 404)
})

test('bad bills are rejected', async () => {
  const id = await addProject(await addParty())
  assert.equal((await makeBill(id, { discount: 70000 })).body.error, 'discount_too_much')
  assert.equal((await makeBill(id, { discount: -1 })).status, 400)
  assert.equal((await makeBill(id, { date: '2026-10-05' })).body.error, 'wrong_day')
  assert.equal((await makeBill(id, { bsDate: '2050-01-01' })).body.error, 'wrong_day')
  assert.equal((await makeBill(id, { customerPan: '12' })).status, 400)
  assert.equal((await makeBill(randomUUID())).body.error, 'unknown_project')
  assert.equal((await call('GET', `/bills/${randomUUID()}/pdf`)).status, 404)
  assert.equal((await project(id)).bills.length, 0)
})
