import test from 'node:test';
import assert from 'node:assert/strict';
import { documentPolicyFindings } from './document-policy-check.mjs';

const path = 'docs/02-architecture/example.md';
const doc = "---\ndocument_id: ARC-TEST-001\ntitle: Example\nversion: 1.0.0\nstatus: Draft\nowner: Architecture\nbaseline_commit: " + 'a'.repeat(40) + "\nlast_updated: 2026-12-31\nnormative_basis: Project policy\n---\n# Example\n";
const row = '| ARC-TEST-001 | [Example](../02-architecture/example.md) | 1.0.0 | Architecture | | | |';
const rules = (body = doc, register = row, extra = {}) =>
  documentPolicyFindings({ [path]: body, ...extra }, register).map(finding => finding.rule);

test('numbered document metadata matches one exact register row', () => {
  assert.deepEqual(rules(), []);
  assert.deepEqual(rules(doc.replaceAll('\n', '\r\n')), []);
});
test('archive, proposals and navigation-only README do not impose requirements', () => {
  assert.deepEqual(rules(doc, row, {
    'docs/archive/old.md': 'historical content',
    'docs/proposals/draft.md': 'draft proposal',
    'docs/engineering/guide.md': 'engineering guide',
    'docs/02-architecture/README.md': '# Navigation',
  }), []);
});
test('missing fields, duplicate fields, malformed metadata and dates are rejected', () => {
  assert.ok(rules(doc.replace('normative_basis: Project policy\n','')).includes('missing-field'));
  assert.ok(rules(doc.replace('title: Example','title: Example\ntitle: Other')).includes('duplicate-field'));
  assert.ok(rules(doc.replace('1.0.0','1.0')).includes('invalid-version'));
  assert.ok(rules(doc.replace('2026-12-31','2026-02-30')).includes('invalid-date'));
  assert.ok(rules(doc.replace('a'.repeat(40),'abc')).includes('invalid-baseline-sha'));
  assert.ok(rules(doc.replace('Draft','Planned')).includes('invalid-status'));
  assert.ok(rules('# No front matter').includes('missing-front-matter'));
});
test('duplicate document IDs and duplicate version rows are rejected', () => {
  assert.ok(rules(doc, row, { 'docs/02-architecture/other.md': doc }).includes('duplicate-document-id'));
  assert.ok(rules(doc, row + '\n' + row).includes('duplicate-register-entry'));
});
test('register must match current version, owner and source path', () => {
  assert.deepEqual(rules(doc, row.replace('1.0.0','0.9.0')), ['missing-register-entry']);
  assert.deepEqual(rules(doc, row.replace('example.md','other.md')), ['register-path-mismatch']);
  assert.deepEqual(rules(doc, row.replace('Architecture |','Other |')), ['register-owner-mismatch']);
});
test('Approved is not inferred from a draft row or a rejected decision', () => {
  const approved = doc.replace('Draft','Approved');
  assert.deepEqual(rules(approved), ['missing-review-record','missing-approved-decision']);
  const reviewed = row.replace('| | | |', '| Owner | 2026-12-31 | Approved |');
  assert.deepEqual(rules(approved, reviewed), []);
  assert.deepEqual(rules(approved, reviewed.replace('Approved','Rejected')), ['missing-approved-decision']);
});
test('accepted ADR decision uses existing register vocabulary', () => {
  const approved = doc.replace('Draft','Approved').replace('ARC-TEST-001','ADR-0007');
  const entry = row.replace('ARC-TEST-001','ADR-0007').replace('| | | |','| Architect | 2026-12-31 | Accepted decision |');
  assert.deepEqual(rules(approved, entry), []);
});
test('empty controlled collection fails closed', () => {
  assert.deepEqual(documentPolicyFindings({}, '').map(f => f.rule), ['empty-controlled-collection']);
});
