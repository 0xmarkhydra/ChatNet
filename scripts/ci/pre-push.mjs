#!/usr/bin/env node
// SOCCO-226: fast gate run by the pre-push hook, a few seconds per push.
//
// Enable once per clone:   git config core.hooksPath .githooks
// Skip one push on purpose: git push --no-verify
//
// For every ref being pushed it checks, against the merge base with the
// target (PRE_PUSH_TARGET, default origin/main):
//   - git diff --check: no whitespace errors or conflict markers
//   - scripts/ci/security-scan.mjs: no high-confidence secrets in added lines
//   - scripts/api-contract-check.mjs: client /api paths match backend routes
// Slow lanes (tests, size gate, dependency audit) stay in stage1-runner and CI.
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const ZERO = /^0+$/;

/** Parses git's pre-push stdin into the commits that are being pushed. */
export function pushedShas(stdin) {
  return stdin
    .split('\n')
    .map((line) => line.trim().split(/\s+/))
    .filter((parts) => parts.length === 4 && !ZERO.test(parts[1]))
    .map((parts) => parts[1]);
}

/** The commands the gate runs for one pushed commit. */
export function gatePlan(target, sha) {
  return [
    { id: 'diff-check', exe: 'git', args: ['diff', '--check', `${target}...${sha}`] },
    { id: 'secrets', exe: process.execPath, args: ['scripts/ci/security-scan.mjs', target, sha] },
    { id: 'api-contract', exe: process.execPath, args: ['scripts/api-contract-check.mjs'] },
  ];
}

export function runGate(shas, { target, run }) {
  const failures = [];
  const seen = new Set();
  for (const sha of shas) {
    for (const step of gatePlan(target, sha)) {
      // The contract check reads the working tree, so it only needs one run.
      const key = step.id === 'api-contract' ? step.id : `${step.id}:${sha}`;
      if (seen.has(key)) continue;
      seen.add(key);
      if (run(step) !== 0) failures.push(`${step.id} (${sha.slice(0, 8)})`);
    }
  }
  return failures;
}

function main() {
  const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
  const target = process.env.PRE_PUSH_TARGET || 'origin/main';
  const shas = pushedShas(readFileSync(0, 'utf8'));
  if (!shas.length) return;
  const known = spawnSync('git', ['rev-parse', '--verify', '--quiet', `${target}^{commit}`], { cwd: root });
  if (known.status !== 0) {
    process.stderr.write(`pre-push: ${target} is unknown here; run git fetch, or set PRE_PUSH_TARGET.\n`);
    process.exitCode = 1;
    return;
  }
  const failures = runGate(shas, {
    target,
    run: (step) => {
      process.stderr.write(`pre-push: ${step.id}\n`);
      const r = spawnSync(step.exe, step.args, { cwd: root, stdio: ['ignore', 'ignore', 'inherit'] });
      return r.status ?? 1;
    },
  });
  if (failures.length) {
    process.stderr.write(`pre-push: blocked by ${failures.join(', ')}. Fix them, or push with --no-verify on purpose.\n`);
    process.exitCode = 1;
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) main();
