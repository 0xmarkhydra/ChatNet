import assert from 'node:assert/strict';
import test from 'node:test';

import { LANES, aggregate, classifyBackendDiagnostic, parseArgs, run } from './stage1-runner.mjs';

const SHA_A = 'a'.repeat(40);
const SHA_B = 'b'.repeat(40);
const ROOT = 'fixture-root';

// Pure fake dependencies: no process, no repo, no filesystem.
function makeDeps(overrides = {}) {
  const state = {
    head: SHA_A,
    refs: { HEAD: SHA_A, main: SHA_A, 'origin/main': SHA_A, other: SHA_B },
    status: '',
    sizeExists: true,
    gate: { status: 0, signal: null, error: undefined },
    gateCalls: [],
    gitCalls: [],
    ...overrides,
  };
  return {
    state,
    rootDir: ROOT,
    nodeVersion: 'v99.0.0',
    samePath: (a, b) => a === b,
    fileExists: (rel) => rel === 'scripts/source-size-check.mjs' && state.sizeExists,
    git: (args) => {
      state.gitCalls.push(args);
      if (args[0] === 'rev-parse' && args[1] === '--show-toplevel') return `${state.topLevel ?? ROOT}\n`;
      if (args[0] === 'rev-parse') {
        const ref = args[args.length - 1].replace(/\^\{commit\}$/, '');
        const key = ref === 'HEAD' ? 'HEAD' : ref;
        const sha = key === 'HEAD' ? state.head : state.refs[key];
        if (!sha) throw new Error('bad ref');
        return `${sha}\n`;
      }
      if (args[0] === 'status') return state.status;
      throw new Error('unexpected git call');
    },
    hasCommittedFile: () => state.committedSize !== false,
    runGate: (rel, args) => {
      state.gateCalls.push([rel, ...args]);
      if (typeof state.onGate === 'function') state.onGate(state);
      return state.gate;
    },
  };
}

const laneOf = (report, name) => report.lanes.find((l) => l.lane === name);

test('declares exactly six lanes', () => {
  assert.deepEqual(LANES, ['backend', 'web', 'mobile', 'desktop', 'security', 'size']);
  const { report } = run([], makeDeps());
  assert.deepEqual(report.lanes.map((l) => l.lane), LANES);
});

test('unwired lanes are BLOCKED not-wired and never claim a command', () => {
  const { report } = run([], makeDeps());
  for (const name of LANES.filter((n) => n !== 'size')) {
    const lane = laneOf(report, name);
    assert.equal(lane.state, 'BLOCKED');
    assert.equal(lane.reason, 'not-wired');
    assert.deepEqual(lane.commands, []);
  }
});

test('clean size PASS still yields BLOCKED aggregate while lanes are unwired', () => {
  const deps = makeDeps();
  const { report, exitCode } = run([], deps);
  assert.equal(laneOf(report, 'size').state, 'PASS');
  assert.equal(report.aggregate, 'BLOCKED');
  assert.equal(exitCode, 2);
  assert.deepEqual(deps.state.gateCalls, [['scripts/source-size-check.mjs', SHA_A, SHA_A]]);
});

test('records sha, target sha, clean state and node version', () => {
  const { report } = run(['--target', 'main'], makeDeps());
  assert.equal(report.sha, SHA_A);
  assert.equal(report.targetSha, SHA_A);
  assert.equal(report.clean, true);
  assert.equal(report.node, 'v99.0.0');
});

test('size command record has id and result only', () => {
  const { report } = run([], makeDeps());
  assert.deepEqual(laneOf(report, 'size').commands, [
    { command: 'source-size-check', args: [SHA_A, SHA_A], exitCode: 0, result: 'PASS' },
  ]);
});

test('size policy exit 1 is FAIL and aggregate FAIL', () => {
  const deps = makeDeps({ gate: { status: 1, signal: null, error: undefined } });
  const { report, exitCode } = run([], deps);
  assert.equal(laneOf(report, 'size').state, 'FAIL');
  assert.equal(report.aggregate, 'FAIL');
  assert.equal(exitCode, 1);
});

test('missing size script is BLOCKED adapter-missing and runs nothing', () => {
  const deps = makeDeps({ sizeExists: false });
  const { report } = run([], deps);
  const lane = laneOf(report, 'size');
  assert.equal(lane.state, 'BLOCKED');
  assert.equal(lane.reason, 'adapter-missing');
  assert.equal(deps.state.gateCalls.length, 0);
});

test('spawn error, signal or missing status is BLOCKED', () => {
  for (const gate of [
    { status: null, signal: null, error: new Error('x') },
    { status: null, signal: 'SIGTERM', error: undefined },
    { status: null, signal: null, error: undefined },
  ]) {
    const { report } = run([], makeDeps({ gate }));
    assert.equal(laneOf(report, 'size').state, 'BLOCKED');
    assert.equal(laneOf(report, 'size').reason, 'command-not-completed');
  }
});

test('size result BLOCKED when HEAD moves during run', () => {
  const deps = makeDeps({ onGate: (s) => { s.head = SHA_B; } });
  const { report } = run([], deps);
  assert.equal(laneOf(report, 'size').state, 'BLOCKED');
  assert.equal(laneOf(report, 'size').reason, 'state-changed-during-run');
});

test('size result BLOCKED when gate dirties the checkout', () => {
  const deps = makeDeps({ onGate: (s) => { s.status = ' M file\n'; } });
  const { report } = run([], deps);
  assert.equal(laneOf(report, 'size').reason, 'state-changed-during-run');
});

test('dirty checkout blocks by default and runs no gate', () => {
  const deps = makeDeps({ status: '?? new\n' });
  const { report, exitCode } = run([], deps);
  assert.equal(report.clean, false);
  assert.ok(report.preflight.includes('checkout-dirty'));
  assert.equal(laneOf(report, 'size').reason, 'preflight-failed');
  assert.equal(report.aggregate, 'BLOCKED');
  assert.equal(exitCode, 2);
  assert.equal(deps.state.gateCalls.length, 0);
});

test('size infrastructure exit 2 is BLOCKED', () => {
  const { report } = run([], makeDeps({ gate: { status: 2 } }));
  assert.equal(laneOf(report, 'size').state, 'BLOCKED');
});

test('uncommitted or ignored size adapter cannot be executed', () => {
  const deps = makeDeps({ committedSize: false });
  const { report } = run([], deps);
  assert.equal(laneOf(report, 'size').reason, 'adapter-missing');
  assert.equal(deps.state.gateCalls.length, 0);
});

test('missing target ref is BLOCKED and runs no gate', () => {
  const deps = makeDeps();
  const { report } = run(['--target', 'nope'], deps);
  assert.equal(report.targetSha, null);
  assert.ok(report.preflight.includes('target-unresolved'));
  assert.equal(report.aggregate, 'BLOCKED');
  assert.equal(deps.state.gateCalls.length, 0);
});

test('comparison target differing from HEAD is passed as a pinned argument', () => {
  const deps = makeDeps();
  const { report } = run(['--target', 'other'], deps);
  assert.equal(report.targetSha, SHA_B);
  assert.deepEqual(report.preflight, []);
  assert.deepEqual(deps.state.gateCalls, [['scripts/source-size-check.mjs', SHA_B, SHA_A]]);
});

test('repo root mismatch is BLOCKED', () => {
  const deps = makeDeps({ topLevel: 'elsewhere' });
  const { report } = run([], deps);
  assert.ok(report.preflight.includes('repo-root-invalid'));
  assert.equal(report.aggregate, 'BLOCKED');
  assert.equal(deps.state.gateCalls.length, 0);
});

test('only rev-parse and status git calls; never fetch', () => {
  const deps = makeDeps();
  run([], deps);
  for (const args of deps.state.gitCalls) {
    assert.ok(['rev-parse', 'status'].includes(args[0]), args[0]);
  }
});

test('ref resolution passes caller ref only as a rev-parse argument after --end-of-options', () => {
  const deps = makeDeps();
  run(['--target', 'main'], deps);
  const call = deps.state.gitCalls.find((a) => a.includes('main^{commit}'));
  assert.deepEqual(call, ['rev-parse', '--verify', '--end-of-options', 'main^{commit}']);
});

test('parseArgs rejects option-like, whitespace, control and unknown input', () => {
  for (const bad of [
    ['--target', '--upload-pack=x'],
    ['--target', 'a b'],
    ['--target', 'a\nb'],
    ['--target', ''],
    ['--target'],
    ['--bogus'],
    ['--allow-dirty'],
    ['stray'],
  ]) {
    assert.ok(parseArgs(bad).error, JSON.stringify(bad));
  }
  assert.deepEqual(parseArgs(['--target=main']).options, { target: 'main' });
});

test('invalid args are BLOCKED without touching git or gates', () => {
  const deps = makeDeps();
  const { report, exitCode } = run(['--target', '--evil'], deps);
  assert.equal(report.aggregate, 'BLOCKED');
  assert.equal(exitCode, 2);
  assert.equal(deps.state.gitCalls.length, 0);
  assert.equal(deps.state.gateCalls.length, 0);
});

test('aggregate: no PASS without executed gate, FAIL beats BLOCKED', () => {
  assert.equal(aggregate([]), 'BLOCKED');
  assert.equal(aggregate([{ state: 'BLOCKED' }]), 'BLOCKED');
  assert.equal(aggregate([{ state: 'PASS' }]), 'PASS');
  assert.equal(aggregate([{ state: 'PASS' }, { state: 'BLOCKED' }]), 'BLOCKED');
  assert.equal(aggregate([{ state: 'BLOCKED' }, { state: 'FAIL' }]), 'FAIL');
});

test('report carries no raw output or filesystem path', () => {
  const deps = makeDeps();
  const text = JSON.stringify(run([], deps).report);
  assert.ok(!text.includes(ROOT));
  assert.ok(!/[\\/]Users[\\/]|[A-Za-z]:\\\\/.test(text));
});


const backendEvidence = (overrides = {}) => ({
  task: 'SOCCO-224', candidate: SHA_A, evidence: 'diagnostic-committed-source-export',
  sourceTransport: 'git-archive-tar-docker-cp',
  status: 'PASS', cleanup: 'ok', goVersion: 'go version go1.23.12 linux/amd64',
  testExit: 0, pass: 576, fail: 0, skip: 0, integrationSkip: 0,
  coverage: Object.fromEntries(
    ['presence', 'scheduled', 'legacyAuthUpgrade', 'messageReactions', 'postReactions', 'mediaLocalE2E']
      .map((name) => [name, 'PASS'])
  ),
  ...overrides,
});
const backendExpected = { sha: SHA_A, exitCode: 0, hasLegacyAuth: true };

test('GO diagnostic passes without upgrading an unwired CI lane', () => {
  assert.deepEqual(classifyBackendDiagnostic(backendEvidence(), backendExpected),
    { state: 'PASS', reason: 'backend-diagnostic-only' });
  assert.equal(laneOf(run([], makeDeps()).report, 'backend').state, 'BLOCKED');
});

test('exact main may mark legacy upgrade not applicable only with explicit provenance', () => {
  const result = backendEvidence();
  result.coverage.legacyAuthUpgrade = 'NOT APPLICABLE';
  assert.equal(classifyBackendDiagnostic(result, { ...backendExpected, hasLegacyAuth: false }).state, 'PASS');
  assert.equal(classifyBackendDiagnostic(result, backendExpected).state, 'BLOCKED');
  assert.equal(classifyBackendDiagnostic(result, { sha: SHA_A, exitCode: 0 }).state, 'BLOCKED');
});

test('rejects stale SHA, wrong transport, failed cleanup, incompatible Go or inconsistent exit', () => {
  for (const override of [
    { candidate: SHA_B }, { sourceTransport: 'bind-mount' }, { cleanup: 'failed' },
    { goVersion: 'go version go1.27 linux/amd64' }, { status: 'FAIL' },
    { pass: 0 }, { fail: -1 }, { skip: 1 }, { integrationSkip: 1 }, { testExit: 1 },
  ]) {
    assert.equal(classifyBackendDiagnostic(backendEvidence(override), backendExpected).state, 'BLOCKED');
  }
});

test('required coverage is not inferred from process exit or test counts', () => {
  const result = backendEvidence();
  for (const value of ['SKIP', 'NOT RUN', 'NOT APPLICABLE', true, 'FAIL', undefined]) {
    result.coverage.mediaLocalE2E = value;
    assert.equal(classifyBackendDiagnostic(result, backendExpected).state, 'BLOCKED');
  }
});

test('separates verified test FAIL from diagnosis BLOCKED and missing test evidence', () => {
  const failed = backendEvidence({ status: 'FAIL', testExit: 1, fail: 1, pass: 575 });
  assert.equal(classifyBackendDiagnostic(failed, { ...backendExpected, exitCode: 1 }).state, 'FAIL');
  assert.equal(classifyBackendDiagnostic({ ...failed, fail: 0 }, { ...backendExpected, exitCode: 1 }).state, 'BLOCKED');
  assert.equal(classifyBackendDiagnostic(
    backendEvidence({ status: 'BLOCKED', testExit: null, pass: 0, goVersion: null }),
    { ...backendExpected, exitCode: 2 }
  ).reason, 'backend-prerequisite-blocked');
});

