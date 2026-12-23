import test from 'node:test'
import assert from 'node:assert/strict'
import { compareRoutes, parseRoutes } from './check-openapi-routes.mjs'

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

test('reports missing and stale operations', () => {
  const routes = new Map([['GET /api/a', 'source'], ['POST /api/b', 'source']])
  assert.deepEqual(compareRoutes(routes, { '/api/a': { get: {} }, '/api/c': { delete: {} } }), {
    missing: ['POST /api/b'], extra: ['DELETE /api/c'],
  })
})
