import assert from 'node:assert/strict';
import test from 'node:test';
import { extractClientPaths, matchPrefix, matchRoute, normalizeClientPath } from './api-contract-check.mjs';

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
