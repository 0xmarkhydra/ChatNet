#!/usr/bin/env node
// SOCCO-227 / SOCCO-247: security scan for CI and for a full-repo baseline.
//
// Usage (from the repository root):
//   node scripts/ci/security-scan.mjs <target-ref> [<candidate-ref>]   scan lines added since the merge base
//   node scripts/ci/security-scan.mjs --all                            scan every tracked file (baseline)
//   add --deps to also run npm audit (frontend, desktop) and govulncheck (backend)
//
// Secrets: high-confidence token formats only, so a hit is worth stopping for.
// Values are never printed; a finding names the file, line and rule.
// Dependencies: high/critical npm advisories in production dependencies and
// reachable Go vulnerabilities fail the scan; a tool that cannot reach its
// advisory database is reported as NOT RUN, never as PASS.
//
// Prints one JSON report on stdout. Exit 0 PASS, 1 FAIL, 2 BLOCKED.

import { execFileSync, spawnSync } from 'node:child_process';
import { existsSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');

export const RULES = [
  ['private-key', /-----BEGIN (?:RSA |EC |DSA |OPENSSH |PGP |ENCRYPTED )?PRIVATE KEY-----/],
  ['aws-access-key', /\b(?:AKIA|ASIA)[0-9A-Z]{16}\b/],
  ['github-token', /\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{60,})\b/],
  ['slack-token', /\bxox[abposr]-[A-Za-z0-9-]{10,}\b/],
  ['google-api-key', /\bAIza[0-9A-Za-z_-]{35}\b/],
  ['stripe-live-key', /\b[sr]k_live_[0-9a-zA-Z]{24,}\b/],
  ['openai-key', /\bsk-(?:proj-)?[A-Za-z0-9_-]{40,}\b/],
  ['anthropic-key', /\bsk-ant-[A-Za-z0-9_-]{40,}\b/],
  ['plane-api-key', /\bplane_api_[A-Za-z0-9]{24,}\b/],
  // Credentials in a URL that points at a real (dotted, non-loopback) host.
  // Docker service names and localhost are local fixtures.
  ['database-url-password', /\b(?:postgres(?:ql)?|mysql|redis|mongodb(?:\+srv)?):\/\/[^:\s/'"@]+:(?!\$\{)[^@\s'"]{8,}@(?!127\.0\.0\.1|localhost)[A-Za-z0-9-]+\.[A-Za-z0-9.-]+/],
];

// Paths where fake keys are expected (fixtures and this scanner's own tests).
const ALLOW_PATH = /(^|\/)(testdata|fixtures?)\/|security-scan(\.test)?\.mjs$|\.lock$|package-lock\.json$|go\.sum$/;

export function scanLine(text) {
  return RULES.filter(([, re]) => re.test(text)).map(([rule]) => rule);
}

// Parse `git diff -U0` output into { file, line, text } for added lines.
export function addedLines(diff) {
  const out = [];
  let file = null;
  let line = 0;
  for (const raw of diff.split('\n')) {
    if (raw.startsWith('+++ ')) {
      file = raw === '+++ /dev/null' ? null : raw.slice(6);
    } else if (raw.startsWith('@@')) {
      const m = /\+(\d+)/.exec(raw);
      line = m ? Number(m[1]) : 0;
    } else if (raw.startsWith('+') && file) {
      out.push({ file, line, text: raw.slice(1) });
      line += 1;
    }
  }
  return out;
}

export function findSecrets(lines) {
  const findings = [];
  for (const { file, line, text } of lines) {
    if (ALLOW_PATH.test(file) || text.length > 4000) continue;
    for (const rule of scanLine(text)) findings.push({ file, line, rule });
  }
  return findings;
}

function git(args) {
  return execFileSync('git', args, { cwd: ROOT, encoding: 'utf8', maxBuffer: 1024 * 1024 * 1024, stdio: ['ignore', 'pipe', 'ignore'] });
}

function allTrackedLines() {
  // Reads the working tree; callers run this on a clean checkout of HEAD.
  const files = git(['ls-files', '-z']).split('\0').filter(Boolean);
  const lines = [];
  for (const file of files) {
    if (ALLOW_PATH.test(file)) continue;
    const full = path.join(ROOT, file);
    let text;
    try {
      const st = statSync(full);
      if (!st.isFile() || st.size > 2 * 1024 * 1024) continue;
      text = readFileSync(full, 'utf8');
    } catch {
      continue;
    }
    if (text.includes('\0')) continue; // binary
    text.split('\n').forEach((t, i) => lines.push({ file, line: i + 1, text: t }));
  }
  return lines;
}

export function npmAuditVerdict(json) {
  const v = json?.metadata?.vulnerabilities;
  if (!v) return { state: 'NOT RUN' };
  const names = Object.entries(json.vulnerabilities ?? {})
    .filter(([, x]) => ['high', 'critical'].includes(x.severity))
    .map(([name, x]) => `${name} (${x.severity})`);
  return { state: names.length ? 'FAIL' : 'PASS', high: v.high ?? 0, critical: v.critical ?? 0, packages: names };
}

function npmAudit(dir) {
  if (!existsSync(path.join(ROOT, dir, 'package-lock.json'))) return { state: 'NOT RUN', reason: 'no lockfile' };
  const r = spawnSync('npm', ['audit', '--omit=dev', '--json'], { cwd: path.join(ROOT, dir), encoding: 'utf8', timeout: 180_000 });
  try {
    return npmAuditVerdict(JSON.parse(r.stdout));
  } catch {
    return { state: 'NOT RUN', reason: 'advisory database unreachable' };
  }
}

function govulncheck() {
  const r = spawnSync('go', ['run', 'golang.org/x/vuln/cmd/govulncheck@v1.1.4', './...'],
    { cwd: path.join(ROOT, 'backend'), encoding: 'utf8', timeout: 600_000 });
  // govulncheck exits 3 when reachable vulnerabilities are found.
  if (r.status === 0) return { state: 'PASS' };
  if (r.status === 3) {
    const ids = [...new Set((r.stdout.match(/GO-\d{4}-\d{4,}/g) ?? []))];
    return { state: 'FAIL', vulnerabilities: ids };
  }
  return { state: 'NOT RUN', reason: 'advisory database unreachable or tool failed' };
}

function main(argv) {
  const deps = argv.includes('--deps');
  const args = argv.filter((a) => a !== '--deps');
  let lines;
  let mode;
  if (args[0] === '--all') {
    mode = 'all';
    lines = allTrackedLines();
  } else if (args[0]) {
    mode = 'diff';
    try {
      const candidate = args[1] ?? 'HEAD';
      const base = git(['merge-base', args[0], candidate]).trim();
      lines = addedLines(git(['diff', '-U0', '--no-color', '--diff-filter=AMR', base, candidate]));
    } catch {
      return { report: { status: 'BLOCKED', reason: 'refs-unresolved' }, code: 2 };
    }
  } else {
    return { report: { status: 'BLOCKED', reason: 'usage: security-scan.mjs <target> [candidate] | --all [--deps]' }, code: 2 };
  }
  const secrets = findSecrets(lines);
  const report = { task: 'SOCCO-227', mode, scannedLines: lines.length, secrets };
  const states = [secrets.length ? 'FAIL' : 'PASS'];
  if (deps) {
    report.dependencies = { frontend: npmAudit('frontend'), desktop: npmAudit('desktop'), backend: govulncheck() };
    states.push(...Object.values(report.dependencies).map((d) => d.state));
  }
  report.status = states.includes('FAIL') ? 'FAIL' : states.includes('NOT RUN') ? 'BLOCKED' : 'PASS';
  return { report, code: { PASS: 0, FAIL: 1, BLOCKED: 2 }[report.status] };
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const { report, code } = main(process.argv.slice(2));
  process.stdout.write(`${JSON.stringify(report, null, 2)}\n`);
  process.exitCode = code;
}
