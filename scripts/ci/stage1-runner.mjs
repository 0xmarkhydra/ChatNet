#!/usr/bin/env node
// Stage 1 portable runner (first slice).
// Declares six lanes; only `size` is wired. Every other lane is BLOCKED.
// Emits one JSON evidence document on stdout. No raw command output, no paths.
//
// Usage: node scripts/ci/stage1-runner.mjs [--target <comparison-ref>]
// Exit code: 0 PASS, 1 FAIL, 2 BLOCKED.

import { execFileSync, spawnSync } from 'node:child_process';
import { existsSync, lstatSync, realpathSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const LANES = ['backend', 'web', 'mobile', 'desktop', 'security', 'size'];
const SIZE_SCRIPT = 'scripts/source-size-check.mjs';
const SIZE_COMMAND_ID = 'source-size-check';
const GATE_TIMEOUT_MS = 10 * 60 * 1000;
const REF_PATTERN = /^[^\s\x00-\x1f\x7f-][^\s\x00-\x1f\x7f]{0,255}$/;
const SHA_PATTERN = /^(?:[0-9a-f]{40}|[0-9a-f]{64})$/;
const EXIT_CODES = { PASS: 0, FAIL: 1, BLOCKED: 2 };

export function parseArgs(argv) {
  const options = { target: 'origin/main' };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--target') {
      i += 1;
      if (i >= argv.length) return { error: 'usage-invalid' };
      options.target = argv[i];
    } else if (arg.startsWith('--target=')) {
      options.target = arg.slice('--target='.length);
    } else {
      return { error: 'usage-invalid' };
    }
  }
  if (!REF_PATTERN.test(options.target)) return { error: 'target-ref-invalid' };
  return { options };
}

export function aggregate(lanes) {
  if (lanes.some((lane) => lane.state === 'FAIL')) return 'FAIL';
  if (lanes.some((lane) => lane.state === 'BLOCKED')) return 'BLOCKED';
  // No PASS without at least one executed gate.
  return lanes.some((lane) => lane.state === 'PASS') ? 'PASS' : 'BLOCKED';
}

function resolveCommit(deps, ref) {
  try {
    const out = deps.git(['rev-parse', '--verify', '--end-of-options', `${ref}^{commit}`]).trim();
    return SHA_PATTERN.test(out) ? out : null;
  } catch {
    return null;
  }
}

function isClean(deps) {
  try {
    return deps.git(['status', '--porcelain', '--untracked-files=all']).trim() === '';
  } catch {
    return null;
  }
}

// This classifies the backend fixture result, but does not accept it as a CI
// lane. Acceptance requires invoking a committed adapter on this clean tree.
const BACKEND_REQUIRED = ['presence', 'scheduled', 'messageReactions', 'postReactions', 'mediaLocalE2E'];
const BACKEND_STATES = ['PASS', 'FAIL', 'SKIP', 'NOT RUN', 'NOT APPLICABLE'];

export function classifyBackendDiagnostic(result, { sha, exitCode, hasLegacyAuth } = {}) {
  const blocked = (reason) => ({ state: 'BLOCKED', reason });
  if (!SHA_PATTERN.test(sha ?? '') || typeof hasLegacyAuth !== 'boolean' ||
      !result || result.task !== 'SOCCO-224' || result.candidate !== sha ||
      result.evidence !== 'diagnostic-committed-source-export' ||
      result.sourceTransport !== 'git-archive-tar-docker-cp') {
    return blocked('backend-provenance-invalid');
  }
  if (result.cleanup !== 'ok') return blocked('backend-cleanup-unverified');
  const counts = ['pass', 'fail', 'skip', 'integrationSkip'];
  if (!counts.every((key) => Number.isSafeInteger(result[key]) && result[key] >= 0) ||
      result.integrationSkip > result.skip || ![0, 1, 2].includes(exitCode) ||
      EXIT_CODES[result.status] !== exitCode) {
    return blocked('backend-result-invalid');
  }
  if (result.status === 'BLOCKED') return blocked('backend-prerequisite-blocked');
  if (typeof result.goVersion !== 'string' || !/^go version go1\.23\.\d+ linux\/amd64$/.test(result.goVersion)) {
    return blocked('backend-toolchain-invalid');
  }

  const coverage = result.coverage;
  const all = [...BACKEND_REQUIRED, 'legacyAuthUpgrade'];
  if (!coverage || !all.every((name) => Object.hasOwn(coverage, name) &&
      BACKEND_STATES.includes(coverage[name]))) {
    return blocked('backend-coverage-invalid');
  }
  if (result.status === 'FAIL') {
    return Number.isSafeInteger(result.testExit) && result.testExit > 0 && result.fail > 0
      ? { state: 'FAIL', reason: 'backend-test-failed' }
      : blocked('backend-failure-unverified');
  }
  const legacyOK = coverage.legacyAuthUpgrade === (hasLegacyAuth ? 'PASS' : 'NOT APPLICABLE');
  if (!legacyOK || !BACKEND_REQUIRED.every((name) => coverage[name] === 'PASS') ||
      result.testExit !== 0 || result.pass === 0 || result.fail !== 0 || result.skip !== 0) {
    return blocked('backend-required-test-unverified');
  }
  return { state: 'PASS', reason: 'backend-diagnostic-only' };
}

function runSizeLane(deps, expected) {
  if (!deps.fileExists(SIZE_SCRIPT) || !deps.hasCommittedFile(SIZE_SCRIPT, expected.sha)) {
    return { lane: 'size', state: 'BLOCKED', reason: 'adapter-missing', commands: [] };
  }
  const args = [expected.targetSha, expected.sha];
  const outcome = deps.runGate(SIZE_SCRIPT, args);
  const command = { command: SIZE_COMMAND_ID, args, exitCode: outcome.status ?? null };
  if (outcome.error || outcome.signal || typeof outcome.status !== 'number') {
    return {
      lane: 'size',
      state: 'BLOCKED',
      reason: 'command-not-completed',
      commands: [{ ...command, result: 'BLOCKED' }],
    };
  }
  // Result must stay bound to the same clean commit it started on.
  const afterSha = resolveCommit(deps, 'HEAD');
  const afterClean = isClean(deps);
  if (afterSha !== expected.sha || afterClean !== expected.clean) {
    return {
      lane: 'size',
      state: 'BLOCKED',
      reason: 'state-changed-during-run',
      commands: [{ ...command, result: 'BLOCKED' }],
    };
  }
  const result = EXIT_CODES.PASS === outcome.status ? 'PASS' :
    EXIT_CODES.FAIL === outcome.status ? 'FAIL' : 'BLOCKED';
  return { lane: 'size', state: result, commands: [{ ...command, result }] };
}

export function run(argv, deps) {
  const preflight = [];
  const parsed = parseArgs(argv);
  const options = parsed.options ?? { target: 'origin/main' };
  if (parsed.error) preflight.push(parsed.error);

  let sha = null;
  let targetSha = null;
  let clean = null;

  if (!parsed.error) {
    let topLevel = null;
    try {
      topLevel = deps.git(['rev-parse', '--show-toplevel']).trim();
    } catch {
      topLevel = null;
    }
    if (!topLevel || !deps.samePath(topLevel, deps.rootDir)) {
      preflight.push('repo-root-invalid');
    } else {
      sha = resolveCommit(deps, 'HEAD');
      targetSha = resolveCommit(deps, options.target);
      clean = isClean(deps);
      if (!sha) preflight.push('head-unresolved');
      if (!targetSha) preflight.push('target-unresolved');
      if (clean === null) preflight.push('clean-state-unknown');
      if (clean === false) preflight.push('checkout-dirty');
    }
  }

  const blockedByPreflight = preflight.length > 0;
  const lanes = LANES.map((lane) => {
    if (lane !== 'size') {
      return { lane, state: 'BLOCKED', reason: 'not-wired', commands: [] };
    }
    if (blockedByPreflight) {
      return { lane, state: 'BLOCKED', reason: 'preflight-failed', commands: [] };
    }
    return runSizeLane(deps, { sha, targetSha, clean });
  });

  const status = aggregate(lanes);

  const report = {
    schema: 1,
    sha,
    targetSha,
    clean,
    node: deps.nodeVersion,
    preflight,
    lanes,
    aggregate: status,
  };
  return { report, exitCode: EXIT_CODES[status] };
}

// ---- real dependencies (only used when executed as a script) ----

function minimalEnv() {
  const env = { GIT_OPTIONAL_LOCKS: '0' };
  for (const key of ['PATH', 'Path', 'SystemRoot']) {
    if (process.env[key] !== undefined) env[key] = process.env[key];
  }
  return env;
}

export function createDeps(rootDir) {
  const fold = (p) => {
    const resolved = realpathSync(p);
    return process.platform === 'win32' ? resolved.toLowerCase() : resolved;
  };
  return {
    rootDir,
    nodeVersion: process.version,
    git: (args) =>
      execFileSync('git', args, {
        cwd: rootDir,
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'ignore'],
        env: minimalEnv(),
        timeout: 60_000,
        windowsHide: true,
      }),
    samePath: (a, b) => {
      try {
        return fold(a) === fold(b);
      } catch {
        return false;
      }
    },
    fileExists: (rel) => {
      const full = path.join(rootDir, rel);
      return existsSync(full) && lstatSync(full).isFile();
    },
    hasCommittedFile(rel, sha) {
      try {
        this.git(['cat-file', '-e', sha + ':' + rel]);
        return true;
      } catch {
        return false;
      }
    },
    runGate: (rel, args) => {
      const result = spawnSync(process.execPath, [rel, ...args], {
        cwd: rootDir,
        stdio: 'ignore',
        env: minimalEnv(),
        timeout: GATE_TIMEOUT_MS,
        windowsHide: true,
      });
      return { status: result.status, signal: result.signal, error: result.error };
    },
  };
}

const isMain =
  process.argv[1] && existsSync(process.argv[1]) && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url));

if (isMain) {
  const rootDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
  const { report, exitCode } = run(process.argv.slice(2), createDeps(rootDir));
  process.stdout.write(`${JSON.stringify(report, null, 2)}\n`);
  process.exitCode = exitCode;
}
