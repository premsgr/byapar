// Serves the admin app, and passes its requests on to the API so that the browser sees one address.
import { readFile } from 'node:fs/promises'
import http from 'node:http'
import { extname } from 'node:path'

const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css' }
const headers = {
  'content-security-policy':
    "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  'x-content-type-options': 'nosniff',
  'cache-control': 'no-cache',
}

export const createServer = (apiUrl) =>
  http.createServer(async (req, res) => {
    const { pathname } = new URL(req.url, 'http://localhost')
    // Only the admin's routes: this address must not open the rest of the API.
    if (pathname.startsWith('/admin/')) return forward(apiUrl, req, res)
    const path = pathname === '/' ? '/index.html' : pathname
    try {
      // URL has already removed every "..", and one that is encoded stays a plain name.
      const content = await readFile(new URL(`./public${path}`, import.meta.url))
      res.writeHead(200, { ...headers, 'content-type': `${types[extname(path)]}; charset=utf-8` }).end(content)
    } catch {
      res.writeHead(404, headers).end('Not found')
    }
  })

function forward(apiUrl, req, res) {
  const { host: _, ...rest } = req.headers
  const onward = http.request(new URL(req.url, apiUrl), { method: req.method, headers: rest }, (answer) => {
    res.writeHead(answer.statusCode, answer.headers)
    answer.pipe(res)
  })
  onward.on('error', () => {
    if (res.headersSent) return res.destroy()
    res.writeHead(502, { 'content-type': 'application/json' }).end('{"error":"offline"}')
  })
  req.pipe(onward)
}

if (import.meta.main) {
  const port = Number(process.env.PORT ?? 63001)
  createServer(process.env.API_URL ?? 'http://127.0.0.1:63000').listen(port, '127.0.0.1', () =>
    console.log(`Admin app: http://localhost:${port}`),
  )
}
