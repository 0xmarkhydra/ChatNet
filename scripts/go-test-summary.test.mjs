import test from 'node:test';
import assert from 'node:assert/strict';
import { reconcileGoTestCoverage, summarizeGoTestLines } from './go-test-summary.mjs';

const pkg = 'chatnet/example';
const event = (Action, Test, Package = pkg) => ({ Action, Package, ...(Test ? { Test } : {}) });
const analyze = (...events) => summarizeGoTestLines(events.map(value => JSON.stringify(value)));

test('counts pass, fail and skip independently across repeated runs', async () => {
  const result = await analyze(
    event('start'), event('run', 'TestA'), event('pass', 'TestA'),
    event('run', 'TestA'), event('pass', 'TestA'),
    event('run', 'TestB'), event('run', 'TestB/child'), event('skip', 'TestB/child'),
    event('pass', 'TestB'), event('pass'),
    event('start', null, 'chatnet/empty'), event('skip', null, 'chatnet/empty'),
  );
  assert.deepEqual(result.tests, { pass: 3, fail: 0, skip: 1 });
  assert.deepEqual(result.topLevelTests, { pass: 3, fail: 0, skip: 0 });
  assert.deepEqual(result.packages, { pass: 1, fail: 0, skip: 1 });
  assert.deepEqual(result.skippedSubtests, [{ pkg, test: 'TestB/child' }]);
  assert.equal(result.ok, true);
});

test('an all-skipped run is complete but never all tests passed', async () => {
  const result = await analyze(event('start'), event('run', 'TestIntegration'), event('skip', 'TestIntegration'), event('pass'));
  assert.equal(result.ok, true);
  assert.equal(result.allTestsPassed, false);
  assert.deepEqual(result.tests, { pass: 0, fail: 0, skip: 1 });
});

test('counts a failed test and failed package rather than hiding a failure', async () => {
  const result = await analyze(event('start'), event('run', 'TestA'), event('fail', 'TestA'), event('fail'));
  assert.equal(result.complete, true);
  assert.equal(result.ok, false);
  assert.deepEqual(result.failedTests, [pkg + '::TestA']);
  assert.deepEqual(result.failedPackages, [pkg]);
});

test('build failures cannot be reported as a pass', async () => {
  const result = await analyze({ Action: 'build-fail', ImportPath: pkg }, event('fail'));
  assert.equal(result.ok, false);
  assert.deepEqual(result.buildFailures, [pkg]);
});

test('an interrupted package and test are not complete', async () => {
  const result = await analyze(event('start'), event('run', 'TestA'));
  assert.equal(result.complete, false);
  assert.equal(result.incompleteTests, 1);
  assert.equal(result.incompletePackages, 1);
});

test('terminal-only fragments are not a complete run', async () => {
  const result = await analyze(event('pass', 'TestA'), event('pass'));
  assert.equal(result.ok, false);
  assert.equal(result.unmatchedTerminals, 2);
});

test('malformed or empty input cannot be a successful completed run', async () => {
  assert.equal((await summarizeGoTestLines([])).ok, false);
  const result = await summarizeGoTestLines([JSON.stringify(event('start')), '{broken', JSON.stringify(event('pass'))]);
  assert.equal(result.invalidLines, 1);
  assert.equal(result.ok, false);
});

test('interleaving packages and BOM do not change test counts', async () => {
  const other = 'chatnet/other';
  const result = await summarizeGoTestLines([
    '\uFEFF' + JSON.stringify(event('start')),
    ...[event('start', null, other), event('run', 'TestA'), event('run', 'TestA', other),
      event('skip', 'TestA'), event('pass'), event('pass', 'TestA', other), event('pass', null, other)].map(value => JSON.stringify(value)),
  ]);
  assert.equal(result.ok, true);
  assert.deepEqual(result.tests, { pass: 1, fail: 0, skip: 1 });
  assert.deepEqual(result.packages, { pass: 2, fail: 0, skip: 0 });
});

const coverage = (names, ...runs) => reconcileGoTestCoverage({ [pkg]: names }, runs.map(run => run.map(value => JSON.stringify(value))));

test('coverage resumes timed-out inventories without counting duplicates as additional tests', async () => {
  const result = await coverage(['TestA', 'TestB', 'TestC'],
    [event('start'), event('run','TestA'), event('pass','TestA'), event('run','TestB'), event('fail')],
    [event('start'), event('run','TestB'), event('pass','TestB'), event('run','TestC'), event('pass','TestC'), event('pass')]);
  assert.deepEqual(result.outcomes, { pass: 3, fail: 0, skip: 0, incomplete: 0, notRun: 0 });
  assert.equal(result.attempts, 4);
  assert.equal(result.allExpectedTestsPassed, true);
  assert.deepEqual(result.historicalFailedPackages, [pkg]);
});

test('coverage exposes unrun, failed, skipped and interrupted tests independently', async () => {
  const result = await coverage(['TestA','TestB','TestC','TestD','TestE'],
    [event('run','TestA'), event('pass','TestA'), event('run','TestB'), event('fail','TestB'),
      event('run','TestC'), event('skip','TestC'), event('run','TestD')]);
  assert.deepEqual(result.outcomes, { pass: 1, fail: 1, skip: 1, incomplete: 1, notRun: 1 });
  assert.equal(result.complete, false);
  assert.equal(result.allExpectedTestsPassed, false);
});

test('latest incomplete retry and latest skipped subtest never produce a complete green result', async () => {
  const result = await coverage(['TestA','TestB'],
    [event('run','TestA'), event('pass','TestA'), event('run','TestB'), event('pass','TestB')],
    [event('run','TestA'), event('run','TestB'), event('run','TestB/child'), event('skip','TestB/child'), event('pass','TestB')]);
  assert.equal(result.outcomes.incomplete, 1);
  assert.equal(result.skippedSubtests, 1);
  assert.equal(result.allExpectedTestsPassed, false);
});

test('coverage rejects terminal fragments and unknown tests, ignores nonselected packages', async () => {
  const result = await coverage(['TestA'], [event('pass','TestA'), event('run','TestOther'), event('pass','TestOther'), event('run','TestX','other'), event('pass','TestX','other')]);
  assert.equal(result.unmatchedTerminals, 1);
  assert.deepEqual(result.unexpectedTests, [pkg+'::TestOther']);
  assert.equal(result.outcomes.notRun, 1);
  assert.equal(result.complete, false);
});

test('coverage distinguishes top-level passes and skipped subcases', async () => {
  const result = await coverage(['TestA'], [event('run','TestA'), event('run','TestA/child'), event('skip','TestA/child'), event('pass','TestA')]);
  assert.equal(result.allExpectedTopLevelPassed, true);
  assert.equal(result.allExpectedTestsPassed, false);
});

test('coverage never treats a parent terminal with unfinished subcases as complete', async () => {
  const result = await coverage(['TestA'], [event('run','TestA'), event('run','TestA/child'), event('pass','TestA')]);
  assert.equal(result.incompleteSubtests, 1);
  assert.equal(result.complete, false);
  assert.equal(result.allExpectedTestsPassed, false);
});

test('coverage reports active subcases in interrupted streams per package', async () => {
  const other = 'chatnet/other';
  const result = await reconcileGoTestCoverage({ [pkg]: ['TestA', 'TestB'], [other]: ['TestA'] }, [
    [event('run', 'TestA'), event('run', 'TestA/child'), event('run', 'TestA/child/grandchild'),
      event('run', 'TestA', other), event('pass', 'TestA', other)].map(value => JSON.stringify(value)),
  ]);
  assert.equal(result.incompleteSubtests, 2);
  assert.deepEqual(result.byPackage[pkg], { expected: 2, pass: 0, fail: 0, skip: 0, incomplete: 1, notRun: 1 });
  assert.deepEqual(result.byPackage[other], { expected: 1, pass: 1, fail: 0, skip: 0, incomplete: 0, notRun: 0 });
});

test('a subsequent complete retry clears the previous active subcase count', async () => {
  const result = await coverage(['TestA'],
    [event('run','TestA'), event('run','TestA/child')],
    [event('run','TestA'), event('run','TestA/child'), event('pass','TestA/child'), event('pass','TestA')]);
  assert.equal(result.incompleteSubtests, 0);
  assert.equal(result.allExpectedTestsPassed, true);
});
