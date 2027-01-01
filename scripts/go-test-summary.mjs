import { createReadStream } from 'node:fs';
import { readFile } from 'node:fs/promises';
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

/**
 * Reconcile the latest attempt for each inventoried top-level test across
 * separate (possibly timed-out) runs. This is coverage, not a package/CI verdict.
 */
export async function reconcileGoTestCoverage(inventory, runs) {
  const ledger = new Map();
  const selectedPackages = new Set(Object.keys(inventory ?? {}));
  for (const [pkg, names] of Object.entries(inventory ?? {})) {
    if (!pkg || !Array.isArray(names)) throw new Error('invalid test inventory');
    for (const name of names) {
      const key = pkg + '::' + name;
      if (typeof name !== 'string' || !name || name.includes('/') || ledger.has(key)) {
        throw new Error('invalid or duplicate inventoried test');
      }
      ledger.set(key, { outcome: 'notRun', attempts: 0, skippedSubtests: 0, failedSubtests: 0, incompleteSubtests: 0 });
    }
  }
  if (!ledger.size) throw new Error('empty test inventory');

  const unexpectedTests = new Set();
  const historicalFailedPackages = new Set();
  const historicalBuildFailures = new Set();
  let invalidLines = 0;
  let unmatchedTerminals = 0;
  for await (const lines of runs) {
    const active = new Map();
    for await (const raw of lines) {
      const line = String(raw).replace(/^\uFEFF/, '').trim();
      if (!line) continue;
      let event;
      try { event = JSON.parse(line); } catch { invalidLines++; continue; }
      if (!event || typeof event.Action !== 'string') { invalidLines++; continue; }
      const { Action: action, Package: pkg, Test: test } = event;
      if (action === 'build-fail' && selectedPackages.has(event.ImportPath ?? pkg)) {
        historicalBuildFailures.add(event.ImportPath ?? pkg);
      }
      if (!selectedPackages.has(pkg)) continue;
      if (!test) {
        if (action === 'fail') historicalFailedPackages.add(pkg);
        continue;
      }
      const parent = test.split('/', 1)[0];
      const key = pkg + '::' + parent;
      const entry = ledger.get(key);
      if (!entry) {
        if (action === 'run' || terminal.has(action)) unexpectedTests.add(key);
        continue;
      }
      if (parent !== test) {
        const subtests = active.get(key);
        if (action === 'run') {
          if (!subtests || subtests.has(test)) { unmatchedTerminals++; continue; }
          subtests.add(test);
        } else if (terminal.has(action)) {
          if (!subtests?.delete(test)) { unmatchedTerminals++; continue; }
          if (action === 'skip') entry.skippedSubtests++;
          if (action === 'fail') entry.failedSubtests++;
        }
        continue;
      }
      if (action === 'run') {
        if (active.has(key)) unmatchedTerminals++;
        active.set(key, new Set());
        entry.attempts++;
        entry.outcome = 'incomplete';
        entry.skippedSubtests = 0;
        entry.failedSubtests = 0;
        entry.incompleteSubtests = 0;
      } else if (terminal.has(action)) {
        const subtests = active.get(key);
        if (!active.delete(key)) { unmatchedTerminals++; continue; }
        entry.incompleteSubtests = subtests.size;
        entry.outcome = action;
      }
    }
    for (const [key, subtests] of active) ledger.get(key).incompleteSubtests = subtests.size;
  }

  const outcomes = { pass: 0, fail: 0, skip: 0, incomplete: 0, notRun: 0 };
  const byPackage = Object.fromEntries([...selectedPackages].map(pkg => [pkg, { expected: 0, ...outcomes }]));
  const pending = [];
  let attempts = 0;
  let skippedSubtests = 0;
  let failedSubtests = 0;
  let incompleteSubtests = 0;
  for (const [test, entry] of ledger) {
    outcomes[entry.outcome]++;
    const pkg = test.split('::', 1)[0];
    byPackage[pkg].expected++;
    byPackage[pkg][entry.outcome]++;
    attempts += entry.attempts;
    skippedSubtests += entry.skippedSubtests;
    failedSubtests += entry.failedSubtests;
    incompleteSubtests += entry.incompleteSubtests;
    if (entry.outcome !== 'pass' || entry.skippedSubtests || entry.failedSubtests || entry.incompleteSubtests) pending.push({ test, ...entry });
  }
  const complete = outcomes.incomplete === 0 && outcomes.notRun === 0 && incompleteSubtests === 0 &&
    invalidLines === 0 && unmatchedTerminals === 0 && unexpectedTests.size === 0;
  return {
    expected: ledger.size, outcomes, byPackage, attempts, skippedSubtests, failedSubtests, incompleteSubtests,
    complete,
    allExpectedTopLevelPassed: complete && outcomes.pass === ledger.size,
    allExpectedTestsPassed: complete && outcomes.pass === ledger.size && skippedSubtests === 0 && failedSubtests === 0,
    invalidLines, unmatchedTerminals, unexpectedTests: [...unexpectedTests].sort(),
    historicalFailedPackages: [...historicalFailedPackages].sort(), historicalBuildFailures: [...historicalBuildFailures].sort(), pending,
  };
}

async function runCoverage(inventoryPath, paths) {
  if (!inventoryPath || paths.length === 0) throw new Error('usage: --coverage inventory.json log.jsonl ...');
  const inventory = JSON.parse(await readFile(inventoryPath, 'utf8'));
  async function* runs() {
    for (const path of paths) {
      yield createInterface({ input: createReadStream(path, { encoding: 'utf8' }), crlfDelay: Infinity });
    }
  }
  const result = await reconcileGoTestCoverage(inventory, runs());
  console.log(JSON.stringify(result, null, 2));
  process.exitCode = result.allExpectedTestsPassed ? 0 : 1;
}

async function run() {
  if (process.argv[2] === '--coverage') return runCoverage(process.argv[3], process.argv.slice(4));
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
