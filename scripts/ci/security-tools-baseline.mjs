import { spawnSync } from 'node:child_process';
import { closeSync, mkdtempSync, openSync, readFileSync, rmSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');

export function classify(tool, status, report) {
  const blocked = { state: 'BLOCKED' };
  if (tool === 'govulncheck') {
    return status === 0 ? { state: 'PASS' } : status === 3 ? { state: 'FINDINGS' } : blocked;
  }
  let count;
  if (tool === 'gitleaks' && Array.isArray(report)) count = report.length;
  if (tool === 'osv-scanner' && Array.isArray(report?.results) && report.results.length) {
    count = report.results.reduce((total, result) => total + (result.packages ?? [])
      .reduce((sum, pkg) => sum + (pkg.vulnerabilities ?? []).length, 0), 0);
  }
  if (tool === 'gosec' && report?.Stats && !Object.keys(report.Errors ?? {}).length) {
    if (Array.isArray(report.Issues) || report.Issues === null) count = (report.Issues ?? []).length;
  }
  if (tool === 'semgrep' && Array.isArray(report?.results) && Array.isArray(report.errors)
      && !report.errors.length && report.paths?.scanned?.length) count = report.results.length;
  if (count === undefined || (status !== 0 && !(status === 1 && count > 0))) return blocked;
  return { state: count ? 'FINDINGS' : 'PASS', count };
}

function main() {
  const temp = mkdtempSync(path.join(os.tmpdir(), 'chatnet-security-'));
  const output = path.join(temp, 'output.json');
  const leaks = path.join(temp, 'leaks.json');
  const commands = [
    ['gitleaks', ['dir', '.', '--redact=100', '--no-banner', '--report-format=json', `--report-path=${leaks}`], root],
    ['osv-scanner', ['scan', 'source', '-r', '--format=json', '.'], root],
    ['gosec', ['-fmt=json', './...'], path.join(root, 'backend')],
    ['semgrep', ['scan', '--config=p/default', '--metrics=off', '--disable-version-check', '--json', '.'], root],
    ['govulncheck', ['./...'], path.join(root, 'backend')],
  ];
  try {
    const sha = spawnSync('git', ['rev-parse', 'HEAD'], { cwd: root, encoding: 'utf8' });
    const checkout = spawnSync('git', ['status', '--porcelain', '--untracked-files=normal'], { cwd: root, encoding: 'utf8' });
    if (sha.status !== 0 || checkout.status !== 0 || checkout.stdout.trim()) {
      console.log(JSON.stringify({ status: 'BLOCKED', reason: 'clean-git-checkout-required' }));
      return 2;
    }
    const tools = {};
    for (const [tool, args, cwd] of commands) {
      const fd = openSync(output, 'w');
      let result;
      try {
        result = spawnSync(tool, args, { cwd, stdio: ['ignore', fd, 'ignore'], timeout: 600_000 });
      } finally {
        closeSync(fd);
      }
      let report;
      try {
        if (tool !== 'govulncheck') report = JSON.parse(readFileSync(tool === 'gitleaks' ? leaks : output, 'utf8'));
        tools[tool] = classify(tool, result.status, report);
      } catch {
        tools[tool] = { state: 'BLOCKED' };
      }
    }
    const states = Object.values(tools).map((tool) => tool.state);
    const status = states.includes('BLOCKED') ? 'BLOCKED' : states.includes('FINDINGS') ? 'FINDINGS' : 'PASS';
    console.log(JSON.stringify({ sha: sha.stdout.trim(), status, tools }));
    return status === 'BLOCKED' ? 2 : status === 'FINDINGS' ? 1 : 0;
  } finally {
    rmSync(temp, { recursive: true, force: true });
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exitCode = main();
}
