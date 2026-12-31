import assert from 'node:assert/strict';
import test from 'node:test';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { backendRouteInventory, main, extractClientPaths, matchPrefix, matchRoute, normalizeClientPath } from './api-contract-check.mjs';

const routes = ['GET /api/posts/{id}', 'POST /api/posts/{id}/reactions', 'GET /api/stories/{id}/views', 'GET /api/media/{path...}', 'GET /health'];

test('normalizes interpolations and query strings', () => {
  assert.equal(normalizeClientPath('/api/posts/{}?x=1'), '/api/posts/{}');
  assert.equal(normalizeClientPath('/api/posts/$id/'), '/api/posts/{}');
  assert.equal(normalizeClientPath('/api/stories/{}/views{}'), '/api/stories/{}/views');
});

test('extracts TS template and Dart interpolated literals with nested quotes', () => {
  const ts = "fetch(`/api/posts/${encodeURIComponent(p['id'])}/reactions`); const base = '/api'";
  assert.deepEqual([...extractClientPaths(ts)], ['/api/posts/{}/reactions']);
  const dart = "api.request('GET', '/api/posts/${post[\"id\"]}')";
  assert.deepEqual([...extractClientPaths(dart)], ['/api/posts/{}']);
});

test('ignores Dart doc-comment backticks', () => {
  const dart = "/// Server filtering (`/api/chat-lock/*`) is not wired yet.\napi.request('PUT', '/api/chat-lock/pin');";
  assert.deepEqual([...extractClientPaths(dart, { dart: true })], ['/api/chat-lock/pin']);
});

test('matches wildcard segments, rest wildcards and rejects unknown paths', () => {
  assert.ok(matchRoute(routes, '/api/posts/{}'));
  assert.ok(matchRoute(routes, '/api/posts/42'));
  assert.ok(matchRoute(routes, '/api/media/a/b/c'));
  assert.ok(!matchRoute(routes, '/api/posts/{}/likes'));
  assert.ok(!matchRoute(routes, '/api/post/{}'));
});

test('base URLs match only as a whole-segment prefix', () => {
  assert.ok(matchPrefix(routes, '/api/posts'));
  assert.ok(matchPrefix(routes, '/api/stories/{}'));
  assert.ok(!matchPrefix(routes, '/api/pos'));
  assert.ok(!matchPrefix(routes, '/api/stories/{}/views'));
});

test('client gate uses the reconciled public operation inventory', () => {
  const { routes: publicRoutes, missing, extra } = backendRouteInventory();
  assert.deepEqual(missing, []);
  assert.deepEqual(extra, []);
  assert.equal(new Set(publicRoutes).size, publicRoutes.length);
  assert.ok(publicRoutes.includes('GET /api/health'));
  assert.ok(publicRoutes.every((route) => route.split(' ')[1].startsWith('/api/')));
});

function fixture(t) {
  const root = mkdtempSync(join(tmpdir(), 'chatnet-api-contract-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  for (const dir of ['backend/cmd/example', 'docs/03-interfaces', 'frontend/src', 'mobile/lib', 'desktop']) {
    mkdirSync(join(root, dir), { recursive: true });
  }
  const source = join(root, 'backend/cmd/example/main.go');
  const spec = join(root, 'docs/03-interfaces/openapi.json');
  const web = join(root, 'frontend/src/example.ts');
  writeFileSync(source, 'package main\nfunc register(){ for _, action := range []string{"detail","summary"} { mux.Handle("GET /api/example/" + action, handler) } }');
  const paths = { '/api/example/detail': { get: {} }, '/api/example/summary': { get: {} } };
  writeFileSync(spec, JSON.stringify({ paths }));
  writeFileSync(web, "fetch('/api/example/detail');");
  writeFileSync(join(root, 'mobile/lib/example.dart'), "api.request('GET', '/api/example/summary');");
  writeFileSync(join(root, 'desktop/example.js'), "fetch('/api/example/detail');");
  return { root, source, spec, web, paths };
}

test('integrated gate accepts loop routes and keeps all client checks', (t) => {
  const { root } = fixture(t);
  const { report, code } = main(root);
  assert.equal(code, 0);
  assert.equal(report.status, 'PASS');
  assert.equal(report.backendRoutes, 2);
  for (const name of ['web', 'flutter', 'desktop']) {
    assert.equal(report.clients[name].paths, 1);
    assert.deepEqual(report.clients[name].unmatched, []);
  }
});

test('integrated gate fails on missing and stale OpenAPI operations', (t) => {
  const { root, spec, paths } = fixture(t);
  delete paths['/api/example/summary'];
  paths['/api/example/stale'] = { get: {} };
  writeFileSync(spec, JSON.stringify({ paths }));
  const { report, code } = main(root);
  assert.equal(code, 1);
  assert.equal(report.status, 'FAIL');
  assert.deepEqual(report.inventory, { missing: ['GET /api/example/summary'], extra: ['GET /api/example/stale'] });
});

test('integrated gate still rejects missing client paths', (t) => {
  const { root, web } = fixture(t);
  writeFileSync(web, "fetch('/api/example/unknown');");
  const { report, code } = main(root);
  assert.equal(code, 1);
  assert.equal(report.status, 'FAIL');
  assert.equal(report.clients.web.unmatched[0].path, '/api/example/unknown');
});

test('integrated gate blocks when the inventory cannot be extracted', (t) => {
  const { root, source } = fixture(t);
  writeFileSync(source, 'package main\nfunc register(){ mux.Handle("GET /api/example/" + unknown, handler) }');
  const { report, code } = main(root);
  assert.equal(code, 2);
  assert.equal(report.status, 'BLOCKED');
});

test('integrated gate does not pass an empty source and empty spec', (t) => {
  const { root, source, spec } = fixture(t);
  writeFileSync(source, 'package main');
  writeFileSync(spec, JSON.stringify({ paths: {} }));
  const { report, code } = main(root);
  assert.equal(code, 2);
  assert.equal(report.status, 'BLOCKED');
});

test('integrated gate blocks malformed OpenAPI input', (t) => {
  const { root, spec } = fixture(t);
  writeFileSync(spec, '{');
  const { report, code } = main(root);
  assert.equal(code, 2);
  assert.equal(report.status, 'BLOCKED');
});

test('quoted braces inside Dart interpolation do not terminate the route', () => {
  const dart = "api.request('GET', '/api/example/${map['}']}/detail'); api.request('GET', '/api/example/next');";
  assert.deepEqual([...extractClientPaths(dart, { dart: true })], ['/api/example/{}/detail', '/api/example/next']);
});

test('quoted braces inside TS template interpolation do not change depth', () => {
  const ts = "fetch(`/api/example/${format({ key: '{' })}/detail`); fetch('/api/example/next');";
  assert.deepEqual([...extractClientPaths(ts)], ['/api/example/{}/detail', '/api/example/next']);
});

test('nested templates and escaped delimiters preserve the next literal', () => {
  const ts = "fetch(`/api/example/${format(`key=${map['}']}`)}/detail`); fetch('/api/example/next');";
  assert.deepEqual([...extractClientPaths(ts)], ['/api/example/{}/detail', '/api/example/next']);
  const dart = "api.request('GET', '/api/example/${map['\\'}']}/detail'); api.request('GET', '/api/example/next');";
  assert.deepEqual([...extractClientPaths(dart, { dart: true })], ['/api/example/{}/detail', '/api/example/next']);
});
