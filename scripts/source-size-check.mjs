#!/usr/bin/env node
// SOCCO-223: stop new oversized files from entering the repository.
//
// Usage: node scripts/source-size-check.mjs <target-ref> [<candidate-ref>]
//   candidate defaults to HEAD. Compares every file changed between the merge
//   base of the two refs and the candidate.
//
// Rules (no editable baseline; the target branch is the baseline):
//   - A source file (.go .dart .ts .tsx .js .mjs .cjs) may not end above its
//     line limit unless it was already above it on the base, and then it may
//     not grow. Limits count non-blank lines: 800 for app code (upper end of
//     the 500–800 guidance in FLUTTER_STRUCTURE.md), 1500 for tests/scripts.
//   - Any file may not end above 2 MiB unless it already was and did not grow.
//   - Generated files (*.g.dart, *.freezed.dart, *.pb.go, *.gen.ts) are skipped.
//
// Prints one JSON report on stdout. Exit 0 PASS, 1 FAIL, 2 BLOCKED.

import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const SOURCE_EXT = new Set(['.go', '.dart', '.ts', '.tsx', '.js', '.mjs', '.cjs']);
export const APP_LINE_LIMIT = 800;
export const AUX_LINE_LIMIT = 1500;
export const BYTE_LIMIT = 2 * 1024 * 1024;
const GENERATED = /(\.g\.dart|\.freezed\.dart|\.pb\.go|\.gen\.ts|\.d\.ts)$/;
const AUX = /(^|\/)(test|tests|__tests__|scripts|testdata|e2e)\/|[._-](test|spec|selfcheck)\.[a-z]+$|_test\.go$/;

export function lineLimit(file) {
  return AUX.test(file) ? AUX_LINE_LIMIT : APP_LINE_LIMIT;
}

export function countNonBlank(text) {
  let n = 0;
  for (const line of text.split('\n')) if (line.trim() !== '') n += 1;
  return n;
}

// before/after: { lines, bytes } or null when the file is absent.
export function judge(file, before, after) {
  const problems = [];
  if (!after) return problems;
  if (after.bytes > BYTE_LIMIT && (!before || after.bytes > before.bytes)) {
    problems.push({ file, rule: 'bytes', limit: BYTE_LIMIT, before: before?.bytes ?? null, after: after.bytes });
  }
  const ext = path.extname(file);
  if (SOURCE_EXT.has(ext) && !GENERATED.test(file) && after.lines !== null) {
    const limit = lineLimit(file);
    if (after.lines > limit && (!before || before.lines === null || after.lines > Math.max(before.lines, limit))) {
      problems.push({ file, rule: 'lines', limit, before: before?.lines ?? null, after: after.lines });
    }
  }
  return problems;
}

function git(args, opts = {}) {
  return execFileSync('git', args, { encoding: 'utf8', maxBuffer: 512 * 1024 * 1024, stdio: ['ignore', 'pipe', 'ignore'], ...opts });
}

function stat(ref, file) {
  let bytes;
  try {
    bytes = Number(git(['cat-file', '-s', `${ref}:${file}`]).trim());
  } catch {
    return null;
  }
  const ext = path.extname(file);
  if (!SOURCE_EXT.has(ext) || bytes > BYTE_LIMIT * 4) return { bytes, lines: null };
  return { bytes, lines: countNonBlank(git(['cat-file', '-p', `${ref}:${file}`])) };
}

function main(argv) {
  const [target, candidate = 'HEAD'] = argv;
  if (!target) return { report: { status: 'BLOCKED', reason: 'usage: source-size-check.mjs <target> [candidate]' }, code: 2 };
  let base;
  try {
    git(['rev-parse', '--verify', `${candidate}^{commit}`]);
    base = git(['merge-base', target, candidate]).trim();
  } catch {
    return { report: { status: 'BLOCKED', reason: 'refs-unresolved' }, code: 2 };
  }
  const changed = git(['diff', '--name-only', '--diff-filter=AMR', '-z', base, candidate]).split('\0').filter(Boolean);
  const problems = [];
  for (const file of changed) problems.push(...judge(file, stat(base, file), stat(candidate, file)));
  const status = problems.length ? 'FAIL' : 'PASS';
  return { report: { task: 'SOCCO-223', status, base, checked: changed.length, problems }, code: status === 'PASS' ? 0 : 1 };
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const { report, code } = main(process.argv.slice(2));
  process.stdout.write(`${JSON.stringify(report, null, 2)}\n`);
  process.exitCode = code;
}
