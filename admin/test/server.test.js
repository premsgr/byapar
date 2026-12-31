import assert from 'node:assert/strict'
import { once } from 'node:events'
import http from 'node:http'
import { after, test } from 'node:test'
import { createServer } from '../server.js'

const listen = async (server) => {
  server.listen(0, '127.0.0.1')
  await once(server, 'listening')
  after(() => server.close())
  return server.address().port
}
const send = async (port, path, options = {}) => {
  const req = http.request({ port, host: '127.0.0.1', path, ...options }).end(options.body)
  const [res] = await once(req, 'response')
  let body = ''
  for await (const chunk of res) body += chunk
  return { status: res.statusCode, headers: res.headers, body }
}

test('serves its own files only, and passes only admin requests to the API', async () => {
  const asked = []
  const api = await listen(http.createServer(async (req, res) => {
    let body = ''
    for await (const chunk of req) body += chunk
    asked.push(`${req.method} ${req.url} ${req.headers.authorization} ${body}`)
    res.writeHead(201, { 'content-type': 'application/json' }).end('{"id":1}')
  }))
  const port = await listen(createServer(`http://127.0.0.1:${api}`))

  const page = await send(port, '/')
  assert.match(page.body, /Byapar admin/)
  assert.match(page.headers['content-security-policy'], /default-src 'none'/)
  assert.match((await send(port, '/features/businesses.js')).headers['content-type'], /javascript/)
  for (const path of ['/server.js', '/../server.js', '/%2e%2e/server.js', '/..%2fserver.js', '/lib', '/employees', '/login', '/admin/../employees']) {
    assert.equal((await send(port, path)).status, 404, path)
  }
  assert.deepEqual(asked, [])

  const saved = await send(port, '/admin/businesses', { method: 'POST', headers: { authorization: 'Bearer t' }, body: '{"a":1}' })
  assert.deepEqual([saved.status, saved.body], [201, '{"id":1}'])
  assert.deepEqual(asked, ['POST /admin/businesses Bearer t {"a":1}'])

  const lost = await listen(createServer('http://127.0.0.1:1'))
  assert.equal((await send(lost, '/admin/owners')).status, 502)
})
