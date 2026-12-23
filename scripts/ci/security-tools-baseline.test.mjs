import assert from 'node:assert/strict';
import test from 'node:test';
import { classify } from './security-tools-baseline.mjs';

test('classifies findings without exposing report contents', () => {
  assert.deepEqual(classify('gitleaks', 1, [{ Secret: 'fixture' }]), { state: 'FINDINGS', count: 1 });
  assert.deepEqual(classify('osv-scanner', 1, { results: [{ packages: [{ vulnerabilities: [{}] }] }] }),
    { state: 'FINDINGS', count: 1 });
  assert.deepEqual(classify('gosec', 1, { Stats: {}, Issues: [{}], Errors: {} }),
    { state: 'FINDINGS', count: 1 });
  assert.deepEqual(classify('govulncheck', 3), { state: 'FINDINGS' });
});

test('requires complete reports and successful scanner execution', () => {
  assert.deepEqual(classify('gitleaks', 0, []), { state: 'PASS', count: 0 });
  assert.deepEqual(classify('osv-scanner', 0, { results: [] }), { state: 'BLOCKED' });
  assert.deepEqual(classify('gosec', 0, { Stats: {}, Issues: [], Errors: { file: ['error'] } }),
    { state: 'BLOCKED' });
  assert.deepEqual(classify('semgrep', 0, { results: [], errors: [{}], paths: { scanned: ['file'] } }),
    { state: 'BLOCKED' });
  assert.deepEqual(classify('semgrep', 0, { results: [], errors: [], paths: { scanned: ['file'] } }),
    { state: 'PASS', count: 0 });
  assert.deepEqual(classify('govulncheck', null), { state: 'BLOCKED' });
  assert.deepEqual(classify('gitleaks', 2, [{}]), { state: 'BLOCKED' });
});
