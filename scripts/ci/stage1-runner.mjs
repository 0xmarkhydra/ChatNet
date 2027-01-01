#!/usr/bin/env node
// Stage 1 portable runner (SOCCO-222).
// Runs six lanes against one clean commit and emits one JSON evidence document
// on stdout. Child command output goes to stderr; the JSON holds no raw output
// and no filesystem paths.
//
// Usage: node scripts/ci/stage1-runner.mjs [--target <comparison-ref>] [--lanes a,b,...]
//   --lanes runs a subset; lanes left out are NOT RUN and keep the aggregate
//   BLOCKED, so only a full run can report PASS.
// Backend lane: set CI_POSTGRES_URL and CI_REDIS_ADDR to reuse service
// containers; otherwise it starts disposable PostgreSQL and Redis.
// Exit code: 0 PASS, 1 FAIL, 2 BLOCKED.

import { execFileSync, spawnSync } from 'node:child_process';
import { existsSync, lstatSync, realpathSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const LANES = ['backend', 'web', 'mobile', 'desktop', 'security', 'size'];
const LANE_TIMEOUT_MS = 30 * 60 * 1000;
const REF_PATTERN = /^[^\s\x00-\x1f\x7f-][^\s\x00-\x1f\x7f]{0,255}$/;
const SHA_PATTERN = /^(?:[0-9a-f]{40}|[0-9a-f]{64})$/;
const EXIT_CODES = { PASS: 0, FAIL: 1, BLOCKED: 2 };

// Each step: id (reported), exe + args, cwd (repo-relative), and how to read
// its exit code. `tri` steps use 0/1/2 = PASS/FAIL/BLOCKED; others are 0 = PASS.
// `script` marks a repo script that must be committed at the tested SHA.
// `requires` lists repo paths that must exist (installed dependencies).
export function lanePlan(lane, { sha, targetSha, env = {} }) {
  const node = (script, args, extra = {}) => ({ exe: 'node', args: [script, ...args], script, cwd: '.', tri: true, ...extra });
  const npm = (dir, script) => ({ id: `${dir}:${script}`, exe: 'npm', args: ['--prefix', dir, 'run', '-s', script], cwd: '.' });
  switch (lane) {
    case 'backend': {
      const reuse = env.CI_POSTGRES_URL && env.CI_REDIS_ADDR
        ? ['--postgres-url', env.CI_POSTGRES_URL, '--redis-addr', env.CI_REDIS_ADDR] : [];
      return { requires: ['backend/go.mod'], steps: [
        { id: 'go-integration', ...node('scripts/ci/go-integration.mjs', reuse) },
        { id: 'api-contract', ...node('scripts/api-contract-check.mjs', []) },
      ] };
    }
    case 'web':
      return { requires: ['frontend/node_modules'], steps: [
        { id: 'document-policy', ...node('scripts/document-policy-check.mjs', [], { tri: false }) },
        npm('frontend', 'check:i18n'),
        npm('frontend', 'lint'),
        npm('frontend', 'check:architecture'),
        npm('frontend', 'check:tailwind-policy'),
        npm('frontend', 'test:unit'),
        npm('frontend', 'build'),
      ] };
    case 'mobile':
      return { requires: ['mobile/pubspec.yaml'], tools: ['flutter'], steps: [
        { id: 'mobile-policy', ...node('scripts/mobile-policy-check.mjs', [targetSha], { tri: false }) },
        { id: 'flutter:pub-get', exe: 'flutter', args: ['pub', 'get', '--enforce-lockfile'], cwd: 'mobile' },
        { id: 'flutter:analyze', exe: 'flutter', args: ['analyze', '--no-fatal-infos'], cwd: 'mobile' },
        { id: 'flutter:test', exe: 'flutter', args: ['test'], cwd: 'mobile' },
      ] };
    case 'desktop':
      return { requires: ['desktop/node_modules'], steps: [
        { id: 'desktop:test', exe: 'npm', args: ['--prefix', 'desktop', 'test'], cwd: '.' },
      ] };
    case 'security':
      return { steps: [{ id: 'security-scan', ...node('scripts/ci/security-scan.mjs', [targetSha, sha, '--deps']) }] };
    case 'size':
      return { steps: [{ id: 'source-size-check', ...node('scripts/source-size-check.mjs', [targetSha, sha]) }] };
    default:
      return null;
  }
}

export function parseArgs(argv) {
  const options = { target: 'origin/main', lanes: [...LANES] };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    let value;
    let key;
    if (arg === '--target' || arg === '--lanes') {
      key = arg.slice(2);
      i += 1;
      if (i >= argv.length) return { error: 'usage-invalid' };
      value = argv[i];
    } else if (arg.startsWith('--target=') || arg.startsWith('--lanes=')) {
      [key, value] = arg.slice(2).split(/=(.*)/s);
    } else {
      return { error: 'usage-invalid' };
    }
    if (key === 'target') options.target = value;
    else options.lanes = value.split(',').map((s) => s.trim()).filter(Boolean);
  }
  if (!REF_PATTERN.test(options.target)) return { error: 'target-ref-invalid' };
  if (!options.lanes.length || options.lanes.some((l) => !LANES.includes(l))) return { error: 'lanes-invalid' };
  return { options };
}

export function aggregate(lanes) {
  if (lanes.some((lane) => lane.state === 'FAIL')) return 'FAIL';
  if (lanes.some((lane) => lane.state !== 'PASS')) return 'BLOCKED';
  return lanes.length ? 'PASS' : 'BLOCKED';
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

function stepResult(step, outcome) {
  if (outcome.error?.code === 'ENOENT') return { result: 'BLOCKED', reason: 'tool-missing' };
  if (outcome.error || outcome.signal || typeof outcome.status !== 'number') {
    return { result: 'BLOCKED', reason: 'command-not-completed' };
  }
  if (outcome.status === 0) return { result: 'PASS' };
  if (step.tri && outcome.status === 2) return { result: 'BLOCKED', reason: 'adapter-blocked' };
  return { result: 'FAIL' };
}

export function runLane(lane, deps, expected) {
  const plan = lanePlan(lane, { ...expected, env: deps.env ?? {} });
  const blocked = (reason, commands = []) => ({ lane, state: 'BLOCKED', reason, commands });
  if (!plan) return blocked('not-wired');
  for (const rel of plan.requires ?? []) {
    if (!deps.pathExists(rel)) return blocked('dependencies-missing');
  }
  for (const tool of plan.tools ?? []) {
    if (!deps.hasTool(tool)) return blocked('tool-missing');
  }
  for (const step of plan.steps) {
    if (step.script && (!deps.fileExists(step.script) || !deps.hasCommittedFile(step.script, expected.sha))) {
      return blocked('adapter-missing');
    }
  }
  const commands = [];
  let state = 'PASS';
  let reason;
  for (const step of plan.steps) {
    const outcome = deps.runCommand(step.exe, step.args, step.cwd);
    const { result, reason: why } = stepResult(step, outcome);
    commands.push({ command: step.id, args: step.args.slice(step.script ? 1 : 0).filter((a) => SHA_PATTERN.test(a) || !a.includes('://')), exitCode: outcome.status ?? null, result });
    if (result !== 'PASS') {
      state = result;
      reason = why;
      break; // later steps of a failed lane add no evidence
    }
  }
  // Result must stay bound to the same clean commit it started on.
  if (resolveCommit(deps, 'HEAD') !== expected.sha || isClean(deps) !== expected.clean) {
    return blocked('state-changed-during-run', commands.map((c) => ({ ...c, result: 'BLOCKED' })));
  }
  return reason ? { lane, state, reason, commands } : { lane, state, commands };
}

export function run(argv, deps) {
  const preflight = [];
  const parsed = parseArgs(argv);
  const options = parsed.options ?? { target: 'origin/main', lanes: [...LANES] };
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

  const lanes = LANES.map((lane) => {
    if (preflight.length > 0) return { lane, state: 'BLOCKED', reason: 'preflight-failed', commands: [] };
    if (!options.lanes.includes(lane)) return { lane, state: 'NOT RUN', reason: 'not-selected', commands: [] };
    return runLane(lane, deps, { sha, targetSha, clean });
  });

  const status = aggregate(lanes);
  const report = { schema: 2, sha, targetSha, clean, node: deps.nodeVersion, preflight, lanes, aggregate: status };
  return { report, exitCode: EXIT_CODES[status] };
}

// ---- real dependencies (only used when executed as a script) ----

function gitEnv() {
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
    env: process.env,
    nodeVersion: process.version,
    git: (args) =>
      execFileSync('git', args, {
        cwd: rootDir,
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'ignore'],
        env: gitEnv(),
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
    pathExists: (rel) => existsSync(path.join(rootDir, rel)),
    fileExists: (rel) => {
      const full = path.join(rootDir, rel);
      return existsSync(full) && lstatSync(full).isFile();
    },
    hasTool: (tool) => spawnSync(tool, ['--version'], { stdio: 'ignore', timeout: 120_000 }).status === 0,
    hasCommittedFile(rel, sha) {
      try {
        this.git(['cat-file', '-e', `${sha}:${rel}`]);
        return true;
      } catch {
        return false;
      }
    },
    runCommand: (exe, args, cwd) => {
      // Child stdout and stderr both go to our stderr; stdout stays JSON only.
      const result = spawnSync(exe === 'node' ? process.execPath : exe, args, {
        cwd: path.join(rootDir, cwd),
        stdio: ['ignore', 2, 2],
        env: { ...process.env, CI: process.env.CI ?? 'true' },
        timeout: LANE_TIMEOUT_MS,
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
