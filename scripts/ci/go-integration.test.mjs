import assert from 'node:assert/strict';
import test from 'node:test';
import { parseArgs, summarizeGoJson, verdict, validateExternalFixtures, createFixtureDatabases, missingFixtureTools } from './go-integration.mjs';

const line = (o) => JSON.stringify(o);

test('parseArgs requires both service flags together', () => {
  assert.deepEqual(parseArgs([]).opts, { race: false, postgresUrl: null, redisAddr: null });
  assert.equal(parseArgs(['--race']).opts.race, true);
  assert.ok(parseArgs(['--postgres-url', 'postgres://x']).error);
  assert.ok(parseArgs(['--bogus']).error);
  const both = parseArgs(['--postgres-url', 'postgres://x', '--redis-addr', '127.0.0.1:1']);
  assert.equal(both.opts.redisAddr, '127.0.0.1:1');
});

test('external fixture validation uses explicit loopback and a disposable base name', () => {
  const opts = (postgresUrl, redisAddr = '127.0.0.1:6379') => ({ postgresUrl, redisAddr });
  assert.equal(validateExternalFixtures({ postgresUrl: null, redisAddr: null }), null);
  assert.equal(validateExternalFixtures(opts('postgres://fixture@127.0.0.1:5432/test_local?sslmode=disable')), null);
  assert.ok(validateExternalFixtures(opts('postgres://fixture@[::1]:5432/test_local', '[::1]:6379')));
  assert.ok(validateExternalFixtures(opts('postgres://fixture@127.0.0.1:5432/chatnet')));
  assert.equal(validateExternalFixtures(opts('postgres://fixture@127.0.0.1:5432/chatnet?sslmode=disable'), true), null);
  assert.ok(validateExternalFixtures(opts('postgres://fixture@example.invalid/test_local')));
  assert.ok(validateExternalFixtures(opts('postgres://fixture@127.0.0.1/test_local', 'example.invalid:6379')));
  assert.ok(validateExternalFixtures(opts('postgres://fixture@127.0.0.1/test_local', '127.0.0.1:65536')));
  assert.ok(validateExternalFixtures(opts('postgres://fixture@127.0.0.1/test_local?application_name=unknown')));
  assert.ok(validateExternalFixtures(opts('not a URL')));
});

test('fixture readiness checks only required tools and records missing commands', () => {
  const calls = [];
  const probe = (command, args, opts) => {
    calls.push([command.split(/[\\/]/).at(-1), args, opts.stdio, opts.timeout]);
    return { status: 0 };
  };
  assert.deepEqual(missingFixtureTools({ postgresUrl: 'postgres://fixture@127.0.0.1/test_local' }, probe), []);
  assert.deepEqual(calls.map(([tool]) => tool), ['go', 'gofmt', 'psql']);
  calls.length = 0;
  assert.deepEqual(missingFixtureTools({ postgresUrl: null }, probe), []);
  assert.deepEqual(calls.map(([tool]) => tool), ['go', 'gofmt', 'psql', 'initdb', 'pg_ctl', 'redis-server']);
  assert.ok(calls.every(([, , stdio, timeout]) => stdio === 'ignore' && timeout === 5000));
  assert.deepEqual(missingFixtureTools({ postgresUrl: null }, (command) => {
    if (command.endsWith('initdb')) return { status: null, error: new Error('missing') };
    if (command === 'redis-server') return { status: 1 };
    return { status: 0 };
  }), ['initdb', 'redis-server']);
});

test('fixture creation never drops databases and aborts on an existing name', () => {
  const commands = [];
  const url = 'postgres://fixture@127.0.0.1/test_local';
  createFixtureDatabases(url, (program, args) => commands.push([program, args.at(-1)]));
  assert.deepEqual(commands, [
    ['psql', 'CREATE DATABASE chatnet_it'],
    ['psql', 'CREATE DATABASE chatnet_auth_upgrade'],
  ]);
  const attempted = [];
  assert.throws(() => createFixtureDatabases(url, (program, args) => {
    attempted.push(args.at(-1));
    throw new Error('fixture already exists');
  }), /Existing databases were not removed/);
  assert.deepEqual(attempted, ['CREATE DATABASE chatnet_it']);
  const partial = [];
  assert.throws(() => createFixtureDatabases(url, (program, args) => {
    partial.push(args.at(-1));
    if (partial.length === 2) throw new Error('fixture already exists');
  }), /Existing databases were not removed/);
  assert.deepEqual(partial, ['CREATE DATABASE chatnet_it', 'CREATE DATABASE chatnet_auth_upgrade']);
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
