import test from 'node:test';
import assert from 'node:assert/strict';
import { pushedShas, gatePlan, runGate } from './pre-push.mjs';

const A = 'a'.repeat(40);
const B = 'b'.repeat(40);
const Z = '0'.repeat(40);

test('reads pushed commits and ignores branch deletions', () => {
  const stdin = `refs/heads/x ${A} refs/heads/x ${Z}\n(delete) ${Z} refs/heads/y ${B}\n\n`;
  assert.deepEqual(pushedShas(stdin), [A]);
});

test('checks whitespace and secrets against the merge base, then the API contract', () => {
  const plan = gatePlan('origin/main', A);
  assert.deepEqual(plan.map((s) => s.id), ['diff-check', 'secrets', 'api-contract']);
  assert.deepEqual(plan[0].args, ['diff', '--check', `origin/main...${A}`]);
  assert.deepEqual(plan[1].args.slice(1), ['origin/main', A]);
});

test('reports every failing step and runs the contract check once', () => {
  const ran = [];
  const failures = runGate([A, B], {
    target: 'origin/main',
    run: (step) => {
      ran.push(step.id);
      return step.id === 'secrets' ? 1 : 0;
    },
  });
  assert.deepEqual(failures, [`secrets (${A.slice(0, 8)})`, `secrets (${B.slice(0, 8)})`]);
  assert.equal(ran.filter((id) => id === 'api-contract').length, 1);
});

test('passes when every step passes', () => {
  assert.deepEqual(runGate([A], { target: 'origin/main', run: () => 0 }), []);
});
