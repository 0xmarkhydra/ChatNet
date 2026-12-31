import assert from 'node:assert/strict';
import test from 'node:test';

import { LANES, aggregate, lanePlan, parseArgs, run } from './stage1-runner.mjs';

const SHA_A = 'a'.repeat(40);
const SHA_B = 'b'.repeat(40);
const ROOT = 'fixture-root';

// Pure fake dependencies: no process, no repo, no filesystem.
function makeDeps(overrides = {}) {
  const state = {
    head: SHA_A,
    refs: { HEAD: SHA_A, main: SHA_A, 'origin/main': SHA_A, other: SHA_B },
    status: '',
    missingPaths: [],
    missingTools: [],
    uncommitted: [],
    exits: {}, // step id -> outcome
    calls: [],
    gitCalls: [],
    env: {},
    ...overrides,
  };
  return {
    state,
    rootDir: ROOT,
    env: state.env,
    nodeVersion: 'v99.0.0',
    samePath: (a, b) => a === b,
    pathExists: (rel) => !state.missingPaths.includes(rel),
    fileExists: (rel) => !state.missingPaths.includes(rel),
    hasTool: (tool) => !state.missingTools.includes(tool),
    hasCommittedFile: (rel) => !state.uncommitted.includes(rel),
    git: (args) => {
      state.gitCalls.push(args);
      if (args[0] === 'rev-parse' && args[1] === '--show-toplevel') return `${state.topLevel ?? ROOT}\n`;
      if (args[0] === 'rev-parse') {
        const ref = args[args.length - 1].replace(/\^\{commit\}$/, '');
        const sha = ref === 'HEAD' ? state.head : state.refs[ref];
        if (!sha) throw new Error('bad ref');
        return `${sha}\n`;
      }
      if (args[0] === 'status') return state.status;
      throw new Error('unexpected git call');
    },
    runCommand: (exe, args, cwd) => {
      state.calls.push([exe, ...args]);
      const key = exe === 'node' ? args[0] : `${exe} ${args.join(' ')}`;
      if (typeof state.onRun === 'function') state.onRun(state, key);
      return state.exits[key] ?? { status: 0, signal: null, error: undefined };
    },
  };
}

const laneOf = (report, name) => report.lanes.find((l) => l.lane === name);
const SIZE = 'scripts/source-size-check.mjs';

test('declares exactly six lanes, each with a plan', () => {
  assert.deepEqual(LANES, ['backend', 'web', 'mobile', 'desktop', 'security', 'size']);
  for (const lane of LANES) assert.ok(lanePlan(lane, { sha: SHA_A, targetSha: SHA_B }).steps.length > 0, lane);
  const { report } = run([], makeDeps());
  assert.deepEqual(report.lanes.map((l) => l.lane), LANES);
});

test('all lanes passing gives aggregate PASS and exit 0', () => {
  const { report, exitCode } = run([], makeDeps());
  for (const lane of report.lanes) assert.equal(lane.state, 'PASS', lane.lane);
  assert.equal(report.aggregate, 'PASS');
  assert.equal(exitCode, 0);
});

test('subset run marks other lanes NOT RUN and cannot PASS overall', () => {
  const deps = makeDeps();
  const { report, exitCode } = run(['--lanes', 'size'], deps);
  assert.equal(laneOf(report, 'size').state, 'PASS');
  assert.equal(laneOf(report, 'web').state, 'NOT RUN');
  assert.equal(report.aggregate, 'BLOCKED');
  assert.equal(exitCode, 2);
  assert.deepEqual(deps.state.calls, [['node', SIZE, SHA_A, SHA_A]]);
});

test('size command record has id, pinned args and result', () => {
  const { report } = run(['--lanes', 'size'], makeDeps());
  assert.deepEqual(laneOf(report, 'size').commands, [
    { command: 'source-size-check', args: [SHA_A, SHA_A], exitCode: 0, result: 'PASS' },
  ]);
});

test('policy exit 1 is FAIL and aggregate FAIL', () => {
  const deps = makeDeps({ exits: { [SIZE]: { status: 1 } } });
  const { report, exitCode } = run([], deps);
  assert.equal(laneOf(report, 'size').state, 'FAIL');
  assert.equal(report.aggregate, 'FAIL');
  assert.equal(exitCode, 1);
});

test('adapter exit 2 is BLOCKED, plain command exit 2 is FAIL', () => {
  const blocked = run(['--lanes', 'size'], makeDeps({ exits: { [SIZE]: { status: 2 } } })).report;
  assert.equal(laneOf(blocked, 'size').state, 'BLOCKED');
  assert.equal(laneOf(blocked, 'size').reason, 'adapter-blocked');
  const web = run(['--lanes', 'web'], makeDeps({ exits: { 'npm --prefix frontend run -s lint': { status: 2 } } })).report;
  assert.equal(laneOf(web, 'web').state, 'FAIL');
});

test('a failed step stops the lane', () => {
  const deps = makeDeps({ exits: { 'npm --prefix frontend run -s lint': { status: 1 } } });
  const lane = laneOf(run(['--lanes', 'web'], deps).report, 'web');
  assert.equal(lane.state, 'FAIL');
  assert.deepEqual(lane.commands.map((c) => c.command), ['document-policy', 'frontend:check:i18n', 'frontend:lint']);
});

test('document policy failure stops the web lane before expensive checks', () => {
  const deps = makeDeps({ exits: { 'scripts/document-policy-check.mjs': { status: 1 } } });
  const lane = laneOf(run(['--lanes', 'web'], deps).report, 'web');
  assert.equal(lane.state, 'FAIL');
  assert.deepEqual(deps.state.calls, [['node', 'scripts/document-policy-check.mjs']]);
});

test('missing dependencies or tools block without running anything', () => {
  const deps = makeDeps({ missingPaths: ['frontend/node_modules'], missingTools: ['flutter'] });
  const { report } = run(['--lanes', 'web,mobile'], deps);
  assert.equal(laneOf(report, 'web').reason, 'dependencies-missing');
  assert.equal(laneOf(report, 'mobile').reason, 'tool-missing');
  assert.equal(deps.state.calls.length, 0);
});

test('spawn ENOENT is tool-missing; signal or missing status is command-not-completed', () => {
  const enoent = Object.assign(new Error('x'), { code: 'ENOENT' });
  const r1 = run(['--lanes', 'desktop'], makeDeps({ exits: { 'npm --prefix desktop test': { status: null, error: enoent } } })).report;
  assert.equal(laneOf(r1, 'desktop').reason, 'tool-missing');
  for (const outcome of [{ status: null, signal: 'SIGTERM' }, { status: null }, { status: null, error: new Error('t') }]) {
    const r = run(['--lanes', 'size'], makeDeps({ exits: { [SIZE]: outcome } })).report;
    assert.equal(laneOf(r, 'size').state, 'BLOCKED');
    assert.equal(laneOf(r, 'size').reason, 'command-not-completed');
  }
});

test('uncommitted adapter script cannot be executed', () => {
  const deps = makeDeps({ uncommitted: [SIZE] });
  const { report } = run(['--lanes', 'size'], deps);
  assert.equal(laneOf(report, 'size').reason, 'adapter-missing');
  assert.equal(deps.state.calls.length, 0);
});

test('result BLOCKED when HEAD moves or the checkout gets dirty during a lane', () => {
  const moved = run(['--lanes', 'size'], makeDeps({ onRun: (s) => { s.head = SHA_B; } })).report;
  assert.equal(laneOf(moved, 'size').reason, 'state-changed-during-run');
  const dirty = run(['--lanes', 'size'], makeDeps({ onRun: (s) => { s.status = ' M file\n'; } })).report;
  assert.equal(laneOf(dirty, 'size').reason, 'state-changed-during-run');
  assert.equal(laneOf(dirty, 'size').commands[0].result, 'BLOCKED');
});

test('dirty checkout blocks every lane and runs nothing', () => {
  const deps = makeDeps({ status: '?? new\n' });
  const { report, exitCode } = run([], deps);
  assert.equal(report.clean, false);
  assert.ok(report.preflight.includes('checkout-dirty'));
  for (const lane of report.lanes) assert.equal(lane.reason, 'preflight-failed');
  assert.equal(exitCode, 2);
  assert.equal(deps.state.calls.length, 0);
});

test('missing target ref is BLOCKED and runs nothing', () => {
  const deps = makeDeps();
  const { report } = run(['--target', 'nope'], deps);
  assert.equal(report.targetSha, null);
  assert.ok(report.preflight.includes('target-unresolved'));
  assert.equal(deps.state.calls.length, 0);
});

test('comparison target is passed to adapters as a pinned sha', () => {
  const deps = makeDeps();
  run(['--target', 'other', '--lanes', 'size,security,mobile'], deps);
  assert.deepEqual(deps.state.calls[0], ['node', 'scripts/mobile-policy-check.mjs', SHA_B]);
  assert.ok(deps.state.calls.some((c) => c.join(' ') === `node scripts/ci/security-scan.mjs ${SHA_B} ${SHA_A} --deps`));
  assert.ok(deps.state.calls.some((c) => c.join(' ') === `node ${SIZE} ${SHA_B} ${SHA_A}`));
});

test('backend reuses CI services only when both are set, and never reports the URL', () => {
  const plain = makeDeps();
  run(['--lanes', 'backend'], plain);
  assert.deepEqual(plain.state.calls, [['node', 'scripts/ci/go-integration.mjs'], ['node', 'scripts/api-contract-check.mjs']]);
  const svc = makeDeps({ env: { CI_POSTGRES_URL: 'postgres://u:p@127.0.0.1/db', CI_REDIS_ADDR: '127.0.0.1:6379' } });
  const { report } = run(['--lanes', 'backend'], svc);
  assert.ok(svc.state.calls[0].includes('--postgres-url'));
  assert.ok(!JSON.stringify(report).includes('postgres://'));
});

test('repo root mismatch is BLOCKED', () => {
  const deps = makeDeps({ topLevel: 'elsewhere' });
  const { report } = run([], deps);
  assert.ok(report.preflight.includes('repo-root-invalid'));
  assert.equal(deps.state.calls.length, 0);
});

test('only rev-parse and status git calls; never fetch', () => {
  const deps = makeDeps();
  run([], deps);
  for (const args of deps.state.gitCalls) assert.ok(['rev-parse', 'status'].includes(args[0]), args[0]);
});

test('ref resolution passes caller ref only after --end-of-options', () => {
  const deps = makeDeps();
  run(['--target', 'main'], deps);
  const call = deps.state.gitCalls.find((a) => a.includes('main^{commit}'));
  assert.deepEqual(call, ['rev-parse', '--verify', '--end-of-options', 'main^{commit}']);
});

test('parseArgs rejects option-like, whitespace, control, unknown lanes and input', () => {
  for (const bad of [
    ['--target', '--upload-pack=x'], ['--target', 'a b'], ['--target', 'a\nb'], ['--target', ''],
    ['--target'], ['--bogus'], ['--allow-dirty'], ['stray'], ['--lanes', 'web,nope'], ['--lanes', ''],
  ]) {
    assert.ok(parseArgs(bad).error, JSON.stringify(bad));
  }
  assert.deepEqual(parseArgs(['--target=main']).options, { target: 'main', lanes: LANES });
  assert.deepEqual(parseArgs(['--lanes=size,web']).options.lanes, ['size', 'web']);
});

test('invalid args are BLOCKED without touching git or commands', () => {
  const deps = makeDeps();
  const { report, exitCode } = run(['--target', '--evil'], deps);
  assert.equal(report.aggregate, 'BLOCKED');
  assert.equal(exitCode, 2);
  assert.equal(deps.state.gitCalls.length, 0);
  assert.equal(deps.state.calls.length, 0);
});

test('aggregate: PASS needs every lane PASS, FAIL beats BLOCKED and NOT RUN', () => {
  assert.equal(aggregate([]), 'BLOCKED');
  assert.equal(aggregate([{ state: 'PASS' }]), 'PASS');
  assert.equal(aggregate([{ state: 'PASS' }, { state: 'NOT RUN' }]), 'BLOCKED');
  assert.equal(aggregate([{ state: 'PASS' }, { state: 'BLOCKED' }]), 'BLOCKED');
  assert.equal(aggregate([{ state: 'BLOCKED' }, { state: 'FAIL' }]), 'FAIL');
});

test('report carries no raw output or filesystem path', () => {
  const text = JSON.stringify(run([], makeDeps()).report);
  assert.ok(!text.includes(ROOT));
  assert.ok(!/[\\/]Users[\\/]|[A-Za-z]:\\\\/.test(text));
});
