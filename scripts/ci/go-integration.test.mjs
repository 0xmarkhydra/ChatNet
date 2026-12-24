import assert from 'node:assert/strict';
import test from 'node:test';
import { parseArgs, summarizeGoJson, verdict } from './go-integration.mjs';

const line = (o) => JSON.stringify(o);

test('parseArgs requires both service flags together', () => {
  assert.deepEqual(parseArgs([]).opts, { race: false, postgresUrl: null, redisAddr: null });
  assert.equal(parseArgs(['--race']).opts.race, true);
  assert.ok(parseArgs(['--postgres-url', 'postgres://x']).error);
  assert.ok(parseArgs(['--bogus']).error);
  const both = parseArgs(['--postgres-url', 'postgres://x', '--redis-addr', '127.0.0.1:1']);
  assert.equal(both.opts.redisAddr, '127.0.0.1:1');
});

test('summarizeGoJson counts top-level tests and keeps skip reasons', () => {
  const out = [
    line({ Action: 'pass', Package: 'p', Test: 'TestA' }),
    line({ Action: 'pass', Package: 'p', Test: 'TestA/sub' }),
    line({ Action: 'output', Package: 'p', Test: 'TestB', Output: '    x_test.go:12: needs db\n' }),
    line({ Action: 'skip', Package: 'p', Test: 'TestB' }),
    line({ Action: 'skip', Package: 'p', Test: 'TestP008LocalIntegration' }),
    line({ Action: 'fail', Package: 'q', Test: 'TestC' }),
    line({ Action: 'fail', Package: 'q' }),
    'not json',
  ].join('\n');
  const s = summarizeGoJson(out);
  assert.equal(s.pass, 1);
  assert.equal(s.fail, 1);
  assert.equal(s.skip, 2);
  assert.deepEqual(s.failedPackages, ['q']);
  assert.deepEqual(s.skipped[0], { test: 'TestB', known: false, reason: 'needs db' });
  assert.equal(s.skipped[1].known, true);
});

test('verdict: failures fail, unknown skips block, known skips pass', () => {
  const base = { pass: 3, fail: 0, failedPackages: [], skipped: [] };
  assert.equal(verdict(base, 0), 'PASS');
  assert.equal(verdict(base, 1), 'FAIL');
  assert.equal(verdict({ ...base, fail: 1 }, 0), 'FAIL');
  assert.equal(verdict({ ...base, pass: 0 }, 0), 'BLOCKED');
  assert.equal(verdict({ ...base, skipped: [{ known: false }] }, 0), 'BLOCKED');
  assert.equal(verdict({ ...base, skipped: [{ known: true }] }, 0), 'PASS');
});
