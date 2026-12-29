import { fileURLToPath } from 'node:url'
import { createServer } from 'node:http'
import sirv from 'sirv'

const serve = sirv(fileURLToPath(new URL('./public/', import.meta.url)), {
  etag: true,
  maxAge: 0,
  gzip: true,
  setHeaders(response, path) {
    if (path.endsWith('.pck')) response.setHeader('Content-Type', 'application/octet-stream')
  }
})

createServer((request, response) => {
  if (request.url.split('?')[0] === '/docs') {
    response.writeHead(308, { Location: request.url.replace('/docs', '/docs/') })
    return response.end()
  }
  serve(request, response)
}).listen(Number(process.env.PORT || 8147), process.env.RENDOT_BIND || '0.0.0.0')
