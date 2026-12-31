import { createReadStream } from 'node:fs';
import { createInterface } from 'node:readline';
import { pathToFileURL } from 'node:url';

const terminal = new Set(['pass', 'fail', 'skip']);
const counts = () => ({ pass: 0, fail: 0, skip: 0 });

/** Shared accumulator for a Go test JSON stream; repeated terminal events are separate runs. */
export function createGoTestSummary() {
  const tests = counts();
  const topLevelTests = counts();
  const packages = counts();
  const activeTests = new Set();
  const activePackages = new Set();
  const failedTests = new Set();
  const failedPackages = new Set();
  const buildFailures = new Set();
  const skipReasons = new Map();
  const skippedTopLevel = [];
  const skippedSubtests = [];
  let invalidLines = 0;
  let unmatchedTerminals = 0;

  function consume(raw) {
    const line = String(raw).replace(/^\uFEFF/, '').trim();
    if (!line) return;
    let event;
    try {
      event = JSON.parse(line);
    } catch {
      invalidLines++;
      return;
    }
    if (!event || typeof event.Action !== 'string') {
      invalidLines++;
      return;
    }
    const { Action: action, Package: pkg, Test: test } = event;
    if (action === 'build-fail') {
      buildFailures.add(event.ImportPath ?? pkg ?? '(unknown package)');
      return;
    }
    if (typeof pkg !== 'string') return; // build output is not a test event
    if (test) {
      const key = pkg + '::' + test;
      if (action === 'run') {
        activeTests.add(key);
        skipReasons.delete(key);
      }
      if (action === 'output' && !test.includes('/') && !skipReasons.has(key)) {
        const reason = String(event.Output ?? '').split('\n').map(s => s.trim())
          .find(s => /_test\.go:\d+:/.test(s));
        if (reason) skipReasons.set(key, reason.replace(/^.*?_test\.go:\d+:\s*/, ''));
      }
      if (!terminal.has(action)) return;
      if (!activeTests.delete(key)) unmatchedTerminals++;
      tests[action]++;
      if (!test.includes('/')) {
        topLevelTests[action]++;
        if (action === 'skip') skippedTopLevel.push({ pkg, test, reason: skipReasons.get(key) ?? '' });
        skipReasons.delete(key);
      } else if (action === 'skip') {
        skippedSubtests.push({ pkg, test });
      }
      if (action === 'fail') failedTests.add(key);
    } else {
      if (action === 'start') activePackages.add(pkg);
      if (!terminal.has(action)) return;
      if (!activePackages.delete(pkg) && action !== 'fail') unmatchedTerminals++;
      packages[action]++;
      if (action === 'fail') failedPackages.add(pkg);
    }
  }
  function result() {
    const incompleteTests = activeTests.size;
    const incompletePackages = activePackages.size;
    const complete = invalidLines === 0 && unmatchedTerminals === 0 &&
      incompleteTests === 0 && incompletePackages === 0 &&
      packages.pass + packages.fail + packages.skip > 0;
    const ok = complete && tests.fail === 0 && packages.fail === 0 && buildFailures.size === 0;
    // ok describes command completeness/no failures, not test coverage.
    const allTestsPassed = ok && tests.pass > 0 && tests.skip === 0;
    return {
      complete, ok, allTestsPassed, tests, topLevelTests, packages,
      invalidLines, unmatchedTerminals, incompleteTests, incompletePackages,
      failedTests: [...failedTests].sort(), failedPackages: [...failedPackages].sort(),
      buildFailures: [...buildFailures].sort(), skippedTopLevel, skippedSubtests,
    };
  }
  return { consume, result };
}

/** Stream Go test JSON events without treating skipped or interrupted tests as passes. */
export async function summarizeGoTestLines(lines) {
  const summary = createGoTestSummary();
  for await (const line of lines) summary.consume(line);
  return summary.result();
}

async function run() {
  const input = process.argv[2] ? createReadStream(process.argv[2], { encoding: 'utf8' }) : process.stdin;
  const lines = createInterface({ input, crlfDelay: Infinity });
  const result = await summarizeGoTestLines(lines);
  const { skippedTopLevel, ...publicSummary } = result;
  console.log(JSON.stringify(publicSummary, null, 2));
  process.exitCode = result.ok ? 0 : 1;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  run().catch(error => {
    console.error('Unable to summarize Go test output: ' + error.message);
    process.exitCode = 1;
  });
}
