#!/usr/bin/env node
// SOCCO-224: gofmt, go vet and every Go test, integration tests included, against
// disposable PostgreSQL and Redis instances.
//
// Usage (from the repository root):
//   node scripts/ci/go-integration.mjs [--race] [--postgres-url <url>] [--redis-addr <host:port>]
//
// Without --postgres-url/--redis-addr the script starts its own throwaway
// PostgreSQL (initdb + pg_ctl, must not run as root) and redis-server on free
// loopback ports and deletes them afterwards. With the flags it reuses CI
// service containers, creating the extra databases it needs.
//
// Prints one JSON summary on stdout. Exit 0 PASS, 1 FAIL, 2 BLOCKED.

import { execFileSync, spawn, spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { existsSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createGoTestSummary } from '../go-test-summary.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const BACKEND = path.join(ROOT, 'backend');
const PG_BIN_CANDIDATES = ['/usr/lib/postgresql/16/bin', '/usr/lib/postgresql/17/bin', '/usr/local/pgsql/bin'];

// Skips we accept: they need assets or simulators that CI does not provide.
export const KNOWN_SKIPS = new Map([
  ['TestInterpretationLiveSamples', 'needs synthetic audio samples'],
  ['TestInterpretationLiveAccuracy', 'needs synthetic audio samples'],
  ['TestTravelRealDataScaleIntegration', 'timing budget does not hold under -race'],
  ['TestDeclineReplyIntegration', 'needs a running chat service'],
]);

export function parseArgs(argv) {
  const opts = { race: false, postgresUrl: null, redisAddr: null };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === '--race') opts.race = true;
    else if (a === '--postgres-url' && argv[i + 1]) opts.postgresUrl = argv[++i];
    else if (a === '--redis-addr' && argv[i + 1]) opts.redisAddr = argv[++i];
    else return { error: `unknown or incomplete argument: ${a}` };
  }
  if ((opts.postgresUrl === null) !== (opts.redisAddr === null)) {
    return { error: '--postgres-url and --redis-addr must be given together' };
  }
  return { opts };
}

// Explicit service flags are for disposable loopback fixtures, not shared or
// development databases. GitHub Actions' checked-in service uses chatnet;
// local callers must identify a dedicated test_* base database.
export function validateExternalFixtures(opts, hostedCI = false) {
  if (!opts.postgresUrl && !opts.redisAddr) return null;
  let pg;
  try { pg = new URL(opts.postgresUrl); } catch { return 'Invalid PostgreSQL fixture URL'; }
  const name = pg.pathname.slice(1);
  if (!['postgres:', 'postgresql:'].includes(pg.protocol) || pg.hostname !== '127.0.0.1' ||
      pg.hash || [...pg.searchParams.keys()].some(key => key !== 'sslmode') ||
      pg.searchParams.getAll('sslmode').length > 1 ||
      !(/^test_[a-zA-Z0-9_]+$/.test(name) || (hostedCI && name === 'chatnet'))) {
    return 'PostgreSQL must name a dedicated loopback test fixture, not a shared database';
  }
  const redis = /^127\.0\.0\.1:([1-9][0-9]{0,4})$/.exec(opts.redisAddr ?? '');
  if (!redis || Number(redis[1]) > 65535) return 'Redis fixture must use an explicit loopback host and port';
  return null;
}

// Reduce the shared Go JSON summary to the integration acceptance contract.
// Preserve top-level counts and the existing known-skip policy.
export function summarizeGoJson(text) {
  const accumulator = createGoTestSummary();
  for (const line of text.split('\n')) accumulator.consume(line);
  const summary = accumulator.result();
  return {
    ...summary.topLevelTests,
    complete: summary.complete,
    incomplete: {
      tests: summary.incompleteTests, packages: summary.incompletePackages,
      invalidLines: summary.invalidLines, unmatchedTerminals: summary.unmatchedTerminals,
    },
    allCases: summary.tests,
    allTestsPassed: summary.allTestsPassed,
    failedTests: summary.failedTests
      .filter(key => !key.split('::')[1].includes('/'))
      .map(key => key.replace('::', ' ')),
    failedPackages: summary.failedPackages,
    buildFailures: summary.buildFailures,
    skippedSubtests: summary.skippedSubtests,
    skipped: summary.skippedTopLevel.map(({ test, reason }) => ({
      test, known: KNOWN_SKIPS.has(test), reason
    })),
  };
}

export function verdict(summary, testExit) {
  if (testExit !== 0 || summary.fail > 0 || summary.allCases?.fail > 0 ||
      summary.failedPackages.length > 0 || summary.buildFailures?.length > 0) return 'FAIL';
  if (!summary.complete || summary.pass === 0) return 'BLOCKED';
  if (summary.skipped.some((s) => !s.known)) return 'BLOCKED';
  if ((summary.allCases?.skip ?? summary.skip) > summary.skip) return 'BLOCKED';
  return 'PASS';
}

function freePort() {
  return new Promise((resolve, reject) => {
    const srv = createServer();
    srv.on('error', reject);
    srv.listen(0, '127.0.0.1', () => {
      const { port } = srv.address();
      srv.close(() => resolve(port));
    });
  });
}

function pgBin(name) {
  for (const dir of PG_BIN_CANDIDATES) {
    if (existsSync(path.join(dir, name))) return path.join(dir, name);
  }
  return name;
}

// Version/format probes do not connect to a database or start services.
// Fail before creating anything when a required executable is unavailable.
export function missingFixtureTools(opts, probe = spawnSync) {
  const required = [
    ['go', 'go', ['version']],
    ['gofmt', 'gofmt', ['-l']],
    ['psql', 'psql', ['--version']],
  ];
  if (!opts.postgresUrl) {
    required.push(
      ['initdb', pgBin('initdb'), ['--version']],
      ['pg_ctl', pgBin('pg_ctl'), ['--version']],
      ['redis-server', 'redis-server', ['--version']],
    );
  }
  return required.filter(([, command, args]) => {
    try {
      const result = probe(command, args, { stdio: 'ignore', timeout: 5000, windowsHide: true });
      return result.error || result.status !== 0;
    } catch {
      return true;
    }
  }).map(([name]) => name);
}

async function startDisposable(cleanups) {
  if (process.getuid && process.getuid() === 0) {
    throw new Error('initdb refuses root; run as a normal user or pass --postgres-url/--redis-addr');
  }
  const temp = mkdtempSync(path.join(tmpdir(), 'chatnet-go-it-'));
  cleanups.push(() => rmSync(temp, { recursive: true, force: true }));
  const pgPort = await freePort();
  const redisPort = await freePort();
  const secret = randomBytes(24).toString('hex');
  const pwfile = path.join(temp, 'pw');
  writeFileSync(pwfile, secret, { mode: 0o600 });
  const quiet = { stdio: ['ignore', 'ignore', 'inherit'] };
  execFileSync(pgBin('initdb'), ['-D', path.join(temp, 'data'), '-U', 'chatnet', '-A', 'scram-sha-256',
    `--pwfile=${pwfile}`, '--encoding=UTF8', '--locale=C', '--no-sync'], quiet);
  execFileSync(pgBin('pg_ctl'), ['-D', path.join(temp, 'data'), '-l', path.join(temp, 'pg.log'), '-w', '-o',
    `-h 127.0.0.1 -p ${pgPort} -k ${temp} -c fsync=off -c max_connections=200`, 'start'], quiet);
  cleanups.push(() => spawnSync(pgBin('pg_ctl'), ['-D', path.join(temp, 'data'), '-m', 'fast', '-w', 'stop'], quiet));
  const redis = spawn('redis-server', ['--port', String(redisPort), '--bind', '127.0.0.1', '--save', '', '--appendonly', 'no'],
    { stdio: 'ignore' });
  cleanups.push(() => redis.kill('SIGTERM'));
  await new Promise((r) => setTimeout(r, 300));
  return {
    postgresUrl: `postgres://chatnet:${secret}@127.0.0.1:${pgPort}/postgres?sslmode=disable`,
    redisAddr: `127.0.0.1:${redisPort}`,
  };
}

function withDatabase(url, name) {
  const u = new URL(url);
  u.pathname = `/${name}`;
  return u.toString();
}

// Never delete pre-existing databases. Existing fixture names block the run;
// restart the dedicated disposable cluster before retrying.
export function createFixtureDatabases(adminUrl, execute = execFileSync) {
  for (const name of ['test_d', 'chatnet_auth_upgrade']) {
    try {
      execute('psql', [adminUrl, '-v', 'ON_ERROR_STOP=1', '-qc', `CREATE DATABASE ${name}`],
        { stdio: ['ignore', 'ignore', 'inherit'] });
    } catch {
      throw new Error('Cannot create fresh fixture databases; use a fresh disposable cluster. Existing databases were not removed.');
    }
  }
}

export function fixtureEnvironment(svc, baseEnv = process.env) {
  return {
    ...baseEnv,
    CHATNET_TEST_DATABASE_URL: withDatabase(svc.postgresUrl, 'test_d'),
    CHATNET_SCHEDULED_TEST_DATABASE_URL: withDatabase(svc.postgresUrl, 'test_d'),
    CHATNET_TEST_AUTH_UPGRADE_DATABASE_URL: withDatabase(svc.postgresUrl, 'chatnet_auth_upgrade'),
    CHATNET_TEST_REDIS_ADDR: svc.redisAddr,
    CHATNET_TEST_REDIS_URL: `redis://${svc.redisAddr}/0`,
    CHATNET_REACTIONS_LOCAL_TEST: '1',
    // Both P0-08 tests create their own loopback object-store mock.
    CHATNET_P008_LOCAL_E2E: '1',
    // This runner provisions data stores, not native application services.
    CHATNET_SAMPLE_AUTH_URL: '',
    CHATNET_SAMPLE_CHAT_URL: '',
    CHATNET_SAMPLE_FEED_URL: '',
    CHATNET_SAMPLE_PASSWORD: '',
  };
}

async function main() {
  const parsed = parseArgs(process.argv.slice(2));
  if (parsed.error) {
    process.stdout.write(`${JSON.stringify({ status: 'BLOCKED', reason: parsed.error })}\n`);
    process.exitCode = 2;
    return;
  }
  const { opts } = parsed;
  const fixtureError = validateExternalFixtures(opts, process.env.GITHUB_ACTIONS === 'true');
  if (fixtureError) {
    process.stdout.write(`${JSON.stringify({ status: 'BLOCKED', reason: fixtureError })}\n`);
    process.exitCode = 2;
    return;
  }
  const missing = missingFixtureTools(opts);
  if (missing.length) {
    process.stdout.write(`${JSON.stringify({ status: 'BLOCKED', reason: 'Required test tools unavailable', missing })}\n`);
    process.exitCode = 2;
    return;
  }
  const cleanups = [];
  let report;
  try {
    const svc = opts.postgresUrl ? { postgresUrl: opts.postgresUrl, redisAddr: opts.redisAddr } : await startDisposable(cleanups);
    createFixtureDatabases(svc.postgresUrl);
    const env = fixtureEnvironment(svc);
    const vet = spawnSync('go', ['vet', './...'], { cwd: BACKEND, env, encoding: 'utf8' });
    const fmt = spawnSync('gofmt', ['-l', '.'], { cwd: BACKEND, encoding: 'utf8' });
    const unformatted = (fmt.stdout ?? '').split('\n').filter(Boolean);
    const args = ['test', '-p', '1', '-count=1', '-json', ...(opts.race ? ['-race'] : []), './...'];
    const test = spawnSync('go', args, { cwd: BACKEND, env, encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 });
    const summary = summarizeGoJson(test.stdout ?? '');
    let status = verdict(summary, test.status);
    if (vet.status !== 0 || fmt.status !== 0 || unformatted.length) status = 'FAIL';
    report = {
      task: 'SOCCO-224',
      status,
      race: opts.race,
      goVersion: execFileSync('go', ['version'], { encoding: 'utf8' }).trim(),
      vet: vet.status === 0 ? 'PASS' : 'FAIL',
      gofmt: unformatted.length === 0 && fmt.status === 0 ? 'PASS' : 'FAIL',
      unformatted,
      ...summary,
    };
  } catch (err) {
    report = { task: 'SOCCO-224', status: 'BLOCKED', reason: String(err.message ?? err).split('\n')[0] };
  } finally {
    for (const fn of cleanups.reverse()) {
      try { fn(); } catch { /* best effort */ }
    }
  }
  process.stdout.write(`${JSON.stringify(report, null, 2)}\n`);
  process.exitCode = { PASS: 0, FAIL: 1, BLOCKED: 2 }[report.status];
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) await main();
