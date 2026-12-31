import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'
import { addParty, addProduct, addProject, call, move, project } from '../helpers.ts'

const addMaterial = async () =>
  (await call('POST', '/materials', { name: randomUUID(), unit: 'kg' })).body.id as number
const moveMaterial = (id: number, kind: string, quantity: number, extra = {}) =>
  call('POST', `/materials/${id}/moves`, { id: randomUUID(), kind, quantity, date: '2026-10-05', ...extra })
const material = async (id: number) => (await call('GET', `/materials/${id}`)).body

test('material used for a project becomes its cost, and stock never goes below zero', async () => {
  const id = await addMaterial()
  const projectId = await addProject(await addParty())
  assert.equal((await material(id)).price, null)
  const first = (await moveMaterial(id, 'in', 0.1, { price: 100 })).body.id
  await moveMaterial(id, 'in', 0.2, { price: 120.5, date: '2026-10-06' })
  assert.equal((await material(id)).quantity, 0.3)
  assert.equal((await material(id)).price, 120.5)
  const body = { id: randomUUID(), kind: 'used', quantity: 0.3, price: 120.5, projectId, date: '2026-10-07' }
  for (let i = 0; i < 2; i++) assert.equal((await call('POST', `/materials/${id}/moves`, body)).status, 201)
  assert.equal((await material(id)).quantity, 0)
  let p = await project(projectId)
  assert.deepEqual([p.material, p.cost, p.profit], [36.15, 36.15, 70000 - 36.15])
  assert.equal(p.materials[0].cost, 36.15)

  assert.equal((await moveMaterial(id, 'used', 0.01)).body.error, 'not_enough')
  assert.equal((await moveMaterial(id, 'lost', 1)).body.error, 'not_enough')
  assert.equal((await call('POST', `/material-moves/${first}/void`)).body.error, 'moved_on')
  await call('POST', `/material-moves/${body.id}/void`)
  assert.equal((await call('POST', `/material-moves/${first}/void`)).status, 200)
  p = await project(projectId)
  assert.deepEqual([p.cost, p.materials.length], [0, 0])
  await moveMaterial(id, 'found', 2)
  await moveMaterial(id, 'lost', 0.5)
  assert.equal((await material(id)).quantity, 1.7)
})

test('bad stock entries are rejected', async () => {
  const [id, materialId] = [await addProduct('Sofa'), await addMaterial()]
  const projectId = await addProject(await addParty())
  assert.equal((await call('PATCH', '/products/999999', { name: 'x' })).status, 404)
  assert.equal((await move(id, null, null, 1)).body.error, 'same_stage')
  assert.equal((await move(id, null, 'parts', 1.5)).status, 400)
  assert.equal((await move(id, null, 'sold', 1)).status, 400)
  assert.equal((await move(id, null, 'parts', 1, { date: '2999-01-01' })).body.error, 'future_date')
  assert.equal((await move(999999, null, 'parts', 1)).body.error, 'unknown_product')
  assert.equal((await moveMaterial(materialId, 'in', 1, { projectId })).body.error, 'not_for_project')
  assert.equal((await moveMaterial(materialId, 'used', 1, { projectId: randomUUID() })).body.error, 'unknown_project')
  assert.equal((await moveMaterial(materialId, 'in', -1)).status, 400)
  assert.equal((await moveMaterial(999999, 'in', 1)).body.error, 'unknown_material')
  assert.equal((await call('POST', `/material-moves/${randomUUID()}/void`)).status, 404)
})
