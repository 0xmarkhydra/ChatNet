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

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const BACKEND = path.join(ROOT, 'backend');
const PG_BIN_CANDIDATES = ['/usr/lib/postgresql/16/bin', '/usr/lib/postgresql/17/bin', '/usr/local/pgsql/bin'];

// Skips we accept: they need assets or simulators that CI does not provide.
export const KNOWN_SKIPS = new Map([
  ['TestInterpretationLiveSamples', 'needs synthetic audio samples'],
  ['TestInterpretationLiveAccuracy', 'needs synthetic audio samples'],
  ['TestP008LocalIntegration', 'needs the local S3 simulator'],
  ['TestSampleDataIntegration', 'requires a database name starting with test_'],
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

// Reduce `go test -json` output to counts and the list of skipped tests.
export function summarizeGoJson(text) {
  const tests = new Map();
  const failedPackages = new Set();
  const output = new Map();
  for (const line of text.split('\n')) {
    if (!line.startsWith('{')) continue;
    let ev;
    try { ev = JSON.parse(line); } catch { continue; }
    if (!ev.Test) {
      if (ev.Action === 'fail') failedPackages.add(ev.Package);
      continue;
    }
    if (ev.Test.includes('/')) continue; // count top-level tests only
    const key = `${ev.Package} ${ev.Test}`;
    if (ev.Action === 'output') {
      output.set(key, (output.get(key) ?? '') + ev.Output);
    } else if (['pass', 'fail', 'skip'].includes(ev.Action)) {
      tests.set(key, { pkg: ev.Package, test: ev.Test, result: ev.Action });
    }
  }
  const all = [...tests.values()];
  const skipped = all.filter((t) => t.result === 'skip').map((t) => {
    const reason = (output.get(`${t.pkg} ${t.test}`) ?? '')
      .split('\n').map((s) => s.trim()).find((s) => /_test\.go:\d+:/.test(s)) ?? '';
    return { test: t.test, known: KNOWN_SKIPS.has(t.test), reason: reason.replace(/^.*?_test\.go:\d+:\s*/, '') };
  });
  return {
    pass: all.filter((t) => t.result === 'pass').length,
    fail: all.filter((t) => t.result === 'fail').length,
    skip: skipped.length,
    failedTests: all.filter((t) => t.result === 'fail').map((t) => `${t.pkg} ${t.test}`),
    failedPackages: [...failedPackages],
    skipped,
  };
}

export function verdict(summary, testExit) {
  if (testExit !== 0 || summary.fail > 0 || summary.failedPackages.length > 0) return 'FAIL';
  if (summary.pass === 0) return 'BLOCKED';
  if (summary.skipped.some((s) => !s.known)) return 'BLOCKED';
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

function createDatabases(adminUrl, names) {
  for (const name of names) {
    spawnSync('psql', [adminUrl, '-v', 'ON_ERROR_STOP=1', '-qc', `DROP DATABASE IF EXISTS ${name}`], { stdio: 'ignore' });
    execFileSync('psql', [adminUrl, '-v', 'ON_ERROR_STOP=1', '-qc', `CREATE DATABASE ${name}`], { stdio: ['ignore', 'ignore', 'inherit'] });
  }
}

async function main() {
  const parsed = parseArgs(process.argv.slice(2));
  if (parsed.error) {
    process.stdout.write(`${JSON.stringify({ status: 'BLOCKED', reason: parsed.error })}\n`);
    process.exitCode = 2;
    return;
  }
  const { opts } = parsed;
  const cleanups = [];
  let report;
  try {
    const svc = opts.postgresUrl ? { postgresUrl: opts.postgresUrl, redisAddr: opts.redisAddr } : await startDisposable(cleanups);
    createDatabases(svc.postgresUrl, ['chatnet_it', 'chatnet_auth_upgrade']);
    const env = {
      ...process.env,
      CHATNET_TEST_DATABASE_URL: withDatabase(svc.postgresUrl, 'chatnet_it'),
      CHATNET_SCHEDULED_TEST_DATABASE_URL: withDatabase(svc.postgresUrl, 'chatnet_it'),
      CHATNET_TEST_AUTH_UPGRADE_DATABASE_URL: withDatabase(svc.postgresUrl, 'chatnet_auth_upgrade'),
      CHATNET_TEST_REDIS_ADDR: svc.redisAddr,
      CHATNET_TEST_REDIS_URL: `redis://${svc.redisAddr}/0`,
      CHATNET_REACTIONS_LOCAL_TEST: '1',
    };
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
