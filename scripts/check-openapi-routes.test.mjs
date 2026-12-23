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
