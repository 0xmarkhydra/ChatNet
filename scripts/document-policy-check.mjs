import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { posix } from 'node:path';
import { pathToFileURL } from 'node:url';

const registerPath = 'docs/00-governance/APPROVAL_REGISTER.md';
const controlledPath = /^docs\/0[0-9]-[^/]+\/.*\.md$/;
const required = ['document_id', 'title', 'version', 'status', 'owner', 'baseline_commit', 'last_updated', 'normative_basis'];
const statuses = new Set(['Draft', 'In Review', 'Approved', 'Superseded', 'Archived']);
const idPattern = /^[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)+$/;
const versionPattern = /^\d+\.\d+\.\d+$/;

function validDate(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value ?? '')) return false;
  const date = new Date(value + 'T00:00:00Z');
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

function metadata(source, report) {
  const header = source.match(/^---\r?\n([\s\S]*?)\r?\n---(?:\r?\n|$)/)?.[1];
  if (header === undefined) {
    report('missing-front-matter');
    return null;
  }
  const fields = new Map();
  for (const line of header.split(/\r?\n/)) {
    const match = /^([a-z_]+):\s*(.*)$/.exec(line);
    if (!match) continue;
    const [, key, value] = match;
    if (fields.has(key)) report('duplicate-field', key);
    fields.set(key, value.trim());
  }
  for (const field of required) {
    if (!fields.get(field)) report('missing-field', field);
  }
  return Object.fromEntries(fields);
}

function registerEntries(source) {
  const entries = new Map();
  for (const line of source.split(/\r?\n/)) {
    if (!line.startsWith('|') || !line.endsWith('|')) continue;
    const [id, document, version, owner, reviewer, date, decision] = line.split('|').slice(1, -1).map(cell => cell.trim());
    if (!idPattern.test(id ?? '') || !versionPattern.test(version ?? '')) continue;
    const key = id + '\0' + version;
    const rows = entries.get(key) ?? [];
    rows.push({ document, owner, reviewer, date, decision });
    entries.set(key, rows);
  }
  return entries;
}

// Only the numbered controlled collection is mandatory. Archive contents,
// proposal notes and engineering guidance are not read; a numbered README
// without front matter is allowed as a navigation index.
export function documentPolicyFindings(sources, registerSource) {
  const findings = [];
  const rows = registerEntries(registerSource);
  const ids = new Map();
  for (const [path, source] of Object.entries(sources).sort(([a], [b]) => a.localeCompare(b))) {
    if (!controlledPath.test(path)) continue;
    if (posix.basename(path) === 'README.md' && !source.startsWith('---')) continue;
    const report = (rule, field = '') => findings.push({ path, rule, field });
    const m = metadata(source, report);
    if (!m) continue;
    if (!idPattern.test(m.document_id ?? '')) report('invalid-document-id');
    if (!versionPattern.test(m.version ?? '')) report('invalid-version');
    if (!statuses.has(m.status)) report('invalid-status');
    if (!/^[a-f0-9]{40}$/.test(m.baseline_commit ?? '')) report('invalid-baseline-sha');
    if (!validDate(m.last_updated)) report('invalid-date');
    if (ids.has(m.document_id)) report('duplicate-document-id', m.document_id);
    ids.set(m.document_id, path);
    const matches = rows.get(m.document_id + '\0' + m.version) ?? [];
    if (matches.length !== 1) {
      report(matches.length ? 'duplicate-register-entry' : 'missing-register-entry');
      continue;
    }
    const row = matches[0];
    const reference = row.document?.match(/\]\(([^)]+)\)$/)?.[1];
    if (!reference || posix.normalize(posix.join(posix.dirname(registerPath), reference)) !== path) report('register-path-mismatch');
    if (row.owner !== m.owner) report('register-owner-mismatch');
    if (m.status === 'Approved' || m.status === 'In Review') {
      if (!row.reviewer || !validDate(row.date) || !row.decision) report('missing-review-record');
    }
    // Historical ADR records use "Accepted decision". A valid record is
    // necessary metadata, not proof of authority or permission to approve.
    if (m.status === 'Approved' && !/^Approved(?:\b|$)/.test(row.decision ?? '') &&
        !(m.document_id?.startsWith('ADR-') && row.decision === 'Accepted decision')) {
      report('missing-approved-decision');
    }
  }
  if (!ids.size) findings.push({ path: 'docs/', rule: 'empty-controlled-collection', field: '' });
  return findings;
}

function run() {
  const git = (...args) => execFileSync('git', args, { encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 });
  process.chdir(git('rev-parse', '--show-toplevel').trim());
  const paths = new Set(git('ls-files', '-c', '-o', '--exclude-standard', '-z', '--', 'docs').split('\0')
    .filter(path => controlledPath.test(path) && existsSync(path)));
  const sources = Object.fromEntries([...paths].map(path => [path, readFileSync(path, 'utf8')]));
  const findings = documentPolicyFindings(sources, sources[registerPath] ?? '');
  for (const { path, rule, field } of findings) console.error(path + ' [' + rule + ']' + (field ? ' ' + field : ''));
  console.log('Document policy: ' + paths.size + ' controlled Markdown files, ' + findings.length + ' findings.');
  if (findings.length) process.exitCode = 1;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) run();