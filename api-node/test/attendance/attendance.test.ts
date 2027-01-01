import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { test } from 'node:test'
import { addEmployee, addParty, addProject, call, pay, project, salary, work } from '../helpers.ts'

test('bad input is rejected', async () => {
  const id = await addEmployee()
  assert.equal((await work(id, '2026-10-01', 25)).status, 400)
  assert.equal((await work(id, '2999-01-01', 8)).body.error, 'future_date')
  assert.equal((await work(999999, '2026-10-01', 8)).status, 400)
  assert.equal((await call('PUT', '/attendance', { date: '2026-10-01', entries: [{ employeeId: id, hours: null, projectId: null }] })).status, 400)
  assert.equal((await pay(id, 'advance', -5, '2026-10-01')).status, 400)
  assert.equal((await pay(id, 'salary', 5, '2026-10-01')).status, 400)
})

test('attendance suggests the last open project', async () => {
  const id = await addProject(await addParty())
  const worker = await addEmployee()
  const mark = (date: string, hours: number, extra = {}) =>
    call('PUT', '/attendance', { date, entries: [{ employeeId: worker, hours, ...extra }] })
  const day = async (date: string) =>
    (await call('GET', `/attendance?date=${date}`)).body.find((r: { employeeId: number }) => r.employeeId === worker)

  await mark('2026-10-01', 8, { projectId: id })
  await mark('2026-10-02', 0, { projectId: null })
  assert.equal((await day('2026-10-02')).projectId, null)
  assert.deepEqual(await day('2026-10-03'), {
    employeeId: worker, name: 'Ram', hours: null, projectId: id, projectName: 'Hotel', photo: null, advanceToday: 0,
  })
  await mark('2026-10-01', 4, { projectId: id })
  assert.equal((await project(id)).labour, 600)
  await call('PATCH', `/projects/${id}`, { done: true })
  assert.equal((await day('2026-10-03')).projectId, null)
  assert.equal((await day('2026-10-01')).projectName, 'Hotel')
  await mark('2026-10-01', 4, { projectId: null })
  assert.equal((await project(id)).labour, 0)
  assert.equal((await mark('2026-10-01', 4, { projectId: randomUUID() })).body.error, 'unknown_project')
  assert.equal((await day('2026-10-01')).projectId, null)
})

test('an advance given with the attendance is stored once, or not at all with a day that fails', async () => {
  const [ram, sita] = [await addEmployee(), await addEmployee()]
  const save = (entries: object[], date = '2026-10-05') =>
    call('PUT', '/attendance', { date, entries: entries.map((e) => ({ projectId: null, ...e })) })
  const day = async (id: number) =>
    (await call('GET', '/attendance?date=2026-10-05')).body.find((r: { employeeId: number }) => r.employeeId === id)
  const advance = { id: randomUUID(), amount: 500 }
  const body = [{ employeeId: sita, hours: 8 }, { employeeId: ram, hours: 0, advance }]

  // Also for someone absent. Two at once and a later retry count once.
  assert.deepEqual((await Promise.all([save(body), save(body)])).map((r) => r.status), [200, 200])
  assert.equal((await save(body)).status, 200)
  assert.deepEqual([(await day(ram)).advanceToday, (await day(sita)).advanceToday], [500, 0])
  assert.equal((await salary(ram)).due, -500)

  // Another one is added to the first, and saving the day again adds none.
  await save([{ employeeId: ram, hours: 8, advance: { id: randomUUID(), amount: 300 } }])
  await save([{ employeeId: ram, hours: 8 }])
  assert.equal((await day(ram)).advanceToday, 800)

  // One advance that cannot be saved undoes the whole day.
  const failed = await save([
    { employeeId: ram, hours: 4, advance: { id: randomUUID(), amount: 100 } },
    { employeeId: sita, hours: 4, advance },
  ])
  assert.deepEqual([failed.status, failed.body.error], [400, 'already_saved'])
  assert.deepEqual([(await day(ram)).hours, (await day(ram)).advanceToday, (await day(sita)).hours], [8, 800, 8])
  assert.equal((await save([{ employeeId: ram, hours: 4, advance: { id: randomUUID(), amount: 0 } }])).status, 400)
  assert.equal((await save([{ employeeId: ram, hours: 4, advance: { id: randomUUID(), amount: 9 } }], '2099-01-01')).body.error, 'future_date')
  assert.equal((await day(ram)).advanceToday, 800)
})
