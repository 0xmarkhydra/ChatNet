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
  assert.equal(s.complete, false);
  assert.deepEqual(s.allCases, { pass: 2, fail: 1, skip: 2 });
});

test('complete integration summary preserves known skip reason and never labels all cases passed', () => {
  const out = [
    { Action: 'start', Package: 'p' },
    { Action: 'run', Package: 'p', Test: 'TestA' },
    { Action: 'pass', Package: 'p', Test: 'TestA' },
    { Action: 'run', Package: 'p', Test: 'TestP008LocalIntegration' },
    { Action: 'output', Package: 'p', Test: 'TestP008LocalIntegration', Output: '    x_test.go:12: needs simulator\n' },
    { Action: 'skip', Package: 'p', Test: 'TestP008LocalIntegration' },
    { Action: 'pass', Package: 'p' },
  ].map(line).join('\n');
  const s = summarizeGoJson(out);
  assert.equal(s.complete, true);
  assert.equal(s.allTestsPassed, false);
  assert.deepEqual(s.skipped, [{ test: 'TestP008LocalIntegration', known: true, reason: 'needs simulator' }]);
  assert.equal(verdict(s, 0), 'PASS');
});

test('verdict: failures fail, unknown skips block, known skips pass', () => {
  const base = { pass: 3, fail: 0, failedPackages: [], skipped: [], complete: true };
  assert.equal(verdict(base, 0), 'PASS');
  assert.equal(verdict(base, 1), 'FAIL');
  assert.equal(verdict({ ...base, fail: 1 }, 0), 'FAIL');
  assert.equal(verdict({ ...base, pass: 0 }, 0), 'BLOCKED');
  assert.equal(verdict({ ...base, complete: false }, 0), 'BLOCKED');
  assert.equal(verdict({ ...base, allCases: { pass: 3, fail: 1, skip: 0 } }, 0), 'FAIL');
  assert.equal(verdict({ ...base, skip: 0, allCases: { pass: 3, fail: 0, skip: 1 } }, 0), 'BLOCKED');
  assert.equal(verdict({ ...base, buildFailures: ['p'] }, 0), 'FAIL');
  assert.equal(verdict({ ...base, skipped: [{ known: false }] }, 0), 'BLOCKED');
  assert.equal(verdict({ ...base, skipped: [{ known: true }] }, 0), 'PASS');
});
