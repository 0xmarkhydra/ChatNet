import test from 'node:test'
import assert from 'node:assert/strict'
import { catalogLocationMatches, compareRoutes, openApiOperations, parseCatalog, parseRoutes } from './check-openapi-routes.mjs'

test('reads literal, loop and constant route registrations', () => {
  const source = `
    mux.Handle("GET /api/example", handler)
    for _, action := range []string{"unread", "hide"} {
      mux.Handle("POST /api/items/{id}/" + action, handler)
    }
    const queue = "/api/queue"
    "PATCH " + queue + "/{id}":
    add("DELETE", "/api/example", handler)
  `
  assert.deepEqual(parseRoutes(source, 'fixture'), [
    ['GET', '/api/example'], ['POST', '/api/items/{id}/unread'],
    ['POST', '/api/items/{id}/hide'], ['DELETE', '/api/example'], ['PATCH', '/api/queue/{id}'],
  ])
  assert.throws(() => parseRoutes('"GET " + unknown', 'fixture'), /Unrecognized route constant/)
})

test('expands nested method and base loops, including path parameters', () => {
  const source = `
    for _, base := range []string{"/api/trips/{id}", "/api/shared/{username}/{id}"} {
      mux.Handle("GET "+base+"/documents", handler)
      for _, method := range []string{"GET", "PUT", "DELETE"} {
        mux.Handle(method+" "+base+"/expenses/{expenseId}", handler)
      }
    }
    order("POST", "/api/marketplace/orders", handler)
  `
  assert.deepEqual(parseRoutes(source, 'fixture'), [
    ['POST', '/api/marketplace/orders'],
    ['GET', '/api/trips/{id}/documents'], ['GET', '/api/shared/{username}/{id}/documents'],
    ...['GET', 'PUT', 'DELETE'].flatMap(method => ['/api/trips/{id}', '/api/shared/{username}/{id}'].map(base => [method, base + '/expenses/{expenseId}'])),
  ])
  assert.throws(() => parseRoutes('for _, base := range []string{"/api/x"} {} mux.Handle("GET "+base+"/y", h)', 'fixture'), /Unrecognized route constant/)
  assert.throws(() => parseRoutes('for _, base := range []string{"/api/x"} { mux.Handle(verb+" "+base+"/y", h) }', 'fixture'), /Unrecognized nested route/)
})

test('reports missing and stale operations', () => {
  const routes = new Map([['GET /api/a', 'source'], ['POST /api/b', 'source']])
  assert.deepEqual(compareRoutes(routes, { '/api/a': { get: {} }, '/api/c': { delete: {} } }), {
    missing: ['POST /api/b'], extra: ['DELETE /api/c'],
  })
})

test('OpenAPI path-level metadata is not counted as HTTP operations', () => {
  const get = { operationId: 'getExample' }, head = { operationId: 'headExample' }
  const paths = { '/api/example': { summary: 'Example', parameters: [], get, head, 'x-note': {} } }
  assert.deepEqual([...openApiOperations(paths)], [['GET /api/example', get], ['HEAD /api/example', head]])
  assert.deepEqual(compareRoutes(new Map([['GET /api/example', 'source'], ['HEAD /api/example', 'source']]), paths), { missing: [], extra: [] })
})

const catalogRow = (method, route, file, line) => '| ' + method + ' | ' + route + ' | [source](../../' + file + '#L' + line + ') |'

test('catalog locations must match their own operation, not a different row', () => {
  const source = [
    catalogRow('GET', '/api/example/a', 'backend/cmd/example/main.go', 11),
    catalogRow('GET', '/api/example/b', 'backend/cmd/example/main.go', 22),
  ].join('\n')
  const { entries, duplicates } = parseCatalog(source)
  const location = (line) => ({ 'x-source': 'backend/cmd/example/main.go', 'x-source-line': line })
  assert.deepEqual(duplicates, [])
  assert.ok(catalogLocationMatches(entries, 'GET /api/example/a', location(11)))
  assert.ok(catalogLocationMatches(entries, 'GET /api/example/b', location(22)))
  assert.equal(catalogLocationMatches(entries, 'GET /api/example/a', location(22)), false)
  assert.equal(catalogLocationMatches(entries, 'GET /api/example/b', location(11)), false)
  assert.equal(catalogLocationMatches(entries, 'GET /api/example/a', { ...location(11), 'x-source': 'backend/cmd/example/other.go' }), false)
  assert.equal(catalogLocationMatches(entries, 'GET /api/example/missing', location(11)), false)
})

test('catalog recognizes all explicit HTTP methods and detects duplicate operations', () => {
  const methods = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD', 'OPTIONS']
  const rows = methods.map(method => catalogRow(method, '/api/example', 'backend/cmd/example/main.go', 1))
  const duplicate = catalogRow('GET', '/api/example', 'backend/cmd/example/main.go', 2)
  const malformed = catalogRow('GET', '/api/invalid', 'backend/cmd/example/main.go', 'not-a-line')
  const { entries, duplicates } = parseCatalog([...rows, duplicate, malformed].join('\r\n'))
  assert.deepEqual([...entries.keys()], methods.map(method => method + ' /api/example'))
  assert.deepEqual(duplicates, ['GET /api/example'])
  assert.equal(entries.get('GET /api/example').line, 1)
})
