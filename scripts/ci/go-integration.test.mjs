import assert from 'node:assert/strict';
import test from 'node:test';
import { parseArgs, summarizeGoJson, verdict, validateExternalFixtures, createFixtureDatabases, missingFixtureTools, fixtureEnvironment } from './go-integration.mjs';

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
    ['psql', 'CREATE DATABASE test_d'],
    ['psql', 'CREATE DATABASE chatnet_auth_upgrade'],
  ]);
  const attempted = [];
  assert.throws(() => createFixtureDatabases(url, (program, args) => {
    attempted.push(args.at(-1));
    throw new Error('fixture already exists');
  }), /Existing databases were not removed/);
  assert.deepEqual(attempted, ['CREATE DATABASE test_d']);
  const partial = [];
  assert.throws(() => createFixtureDatabases(url, (program, args) => {
    partial.push(args.at(-1));
    if (partial.length === 2) throw new Error('fixture already exists');
  }), /Existing databases were not removed/);
  assert.deepEqual(partial, ['CREATE DATABASE test_d', 'CREATE DATABASE chatnet_auth_upgrade']);
});

test('fixture environment matches strict database and mock storage tests', () => {
  const env = fixtureEnvironment({
    postgresUrl: 'postgres://fixture@127.0.0.1:5432/test_local?sslmode=disable',
    redisAddr: '127.0.0.1:6380',
  }, { PATH: 'fixture-path', CHATNET_P008_LOCAL_E2E: '0', CHATNET_SAMPLE_AUTH_URL: 'http://127.0.0.1:9000', CHATNET_SAMPLE_PASSWORD: 'fixture-only' });
  assert.equal(env.CHATNET_TEST_DATABASE_URL, 'postgres://fixture@127.0.0.1:5432/test_d?sslmode=disable');
  assert.equal(env.CHATNET_SCHEDULED_TEST_DATABASE_URL, env.CHATNET_TEST_DATABASE_URL);
  assert.equal(env.CHATNET_TEST_AUTH_UPGRADE_DATABASE_URL, 'postgres://fixture@127.0.0.1:5432/chatnet_auth_upgrade?sslmode=disable');
  assert.equal(env.CHATNET_TEST_REDIS_ADDR, '127.0.0.1:6380');
  assert.equal(env.CHATNET_TEST_REDIS_URL, 'redis://127.0.0.1:6380/0');
  assert.equal(env.CHATNET_P008_LOCAL_E2E, '1');
  assert.equal(env.CHATNET_SAMPLE_AUTH_URL, '');
  assert.equal(env.CHATNET_SAMPLE_CHAT_URL, '');
  assert.equal(env.CHATNET_SAMPLE_FEED_URL, '');
  assert.equal(env.CHATNET_SAMPLE_PASSWORD, '');
  assert.equal(env.PATH, 'fixture-path');
});

test('required mock media and sample data skips are no longer accepted', () => {
  for (const name of ['TestP008LocalIntegration', 'TestOrphanChatMediaRecoveryIntegration', 'TestSampleDataIntegration']) {
    const out = [
      { Action: 'start', Package: 'p' },
      { Action: 'run', Package: 'p', Test: 'TestA' },
      { Action: 'pass', Package: 'p', Test: 'TestA' },
      { Action: 'run', Package: 'p', Test: name },
      { Action: 'skip', Package: 'p', Test: name },
      { Action: 'pass', Package: 'p' },
    ].map(line).join('\n');
    const summary = summarizeGoJson(out);
    assert.equal(summary.skipped[0].known, false);
    assert.equal(verdict(summary, 0), 'BLOCKED');
  }
});

test('summarizeGoJson counts top-level tests and keeps skip reasons', () => {
  const out = [
    line({ Action: 'pass', Package: 'p', Test: 'TestA' }),
    line({ Action: 'pass', Package: 'p', Test: 'TestA/sub' }),
    line({ Action: 'output', Package: 'p', Test: 'TestB', Output: '    x_test.go:12: needs db\n' }),
    line({ Action: 'skip', Package: 'p', Test: 'TestB' }),
    line({ Action: 'skip', Package: 'p', Test: 'TestDeclineReplyIntegration' }),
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
    { Action: 'run', Package: 'p', Test: 'TestDeclineReplyIntegration' },
    { Action: 'output', Package: 'p', Test: 'TestDeclineReplyIntegration', Output: '    x_test.go:12: needs simulator\n' },
    { Action: 'skip', Package: 'p', Test: 'TestDeclineReplyIntegration' },
    { Action: 'pass', Package: 'p' },
  ].map(line).join('\n');
  const s = summarizeGoJson(out);
  assert.equal(s.complete, true);
  assert.equal(s.allTestsPassed, false);
  assert.deepEqual(s.skipped, [{ test: 'TestDeclineReplyIntegration', known: true, reason: 'needs simulator' }]);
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
