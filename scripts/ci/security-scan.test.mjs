import assert from 'node:assert/strict';
import test from 'node:test';
import { addedLines, findSecrets, npmAuditVerdict, scanLine } from './security-scan.mjs';

// Fake tokens are assembled at runtime so the repository never holds a literal.
const fake = (...parts) => parts.join('');

test('detects high-confidence token formats', () => {
  assert.deepEqual(scanLine(fake('-----BEGIN ', 'PRIVATE KEY-----')), ['private-key']);
  assert.deepEqual(scanLine(fake('key = "AKIA', 'ABCDEFGHIJKLMNOP"')), ['aws-access-key']);
  assert.deepEqual(scanLine(fake('ghp_', 'a'.repeat(36))), ['github-token']);
  assert.deepEqual(scanLine(fake('AIza', 'B'.repeat(35))), ['google-api-key']);
  assert.deepEqual(scanLine(fake('plane_api_', 'c'.repeat(32))), ['plane-api-key']);
  assert.deepEqual(scanLine(fake('postgres://app:', 'S3cretValue9', '@db.example.com:5432/x')), ['database-url-password']);
});

test('ignores local and placeholder database URLs', () => {
  assert.deepEqual(scanLine('postgres://chatnet:chatnet@127.0.0.1:5432/chatnet'), []);
  assert.deepEqual(scanLine('postgres://u:longpassword1@localhost/x'), []);
  assert.deepEqual(scanLine('postgres://chatnet:${PASSWORD}@db.example.com/x'), []);
  assert.deepEqual(scanLine('postgres://fixture:fixturepass1@chatnet-test-db:5432/x'), []);
  assert.deepEqual(scanLine('const label = "Secret key"'), []);
});

test('addedLines tracks file and line numbers of added lines only', () => {
  const diff = [
    'diff --git a/a.ts b/a.ts',
    '+++ b/a.ts',
    '@@ -1,0 +5,2 @@',
    '+one',
    '+two',
    '-gone',
    '+++ /dev/null',
    '+ignored',
  ].join('\n');
  assert.deepEqual(addedLines(diff), [
    { file: 'a.ts', line: 5, text: 'one' },
    { file: 'a.ts', line: 6, text: 'two' },
  ]);
});

test('findSecrets reports location and rule, never the value', () => {
  const token = fake('ghp_', 'z'.repeat(40));
  const found = findSecrets([{ file: 'src/a.ts', line: 3, text: `t=${token}` }]);
  assert.deepEqual(found, [{ file: 'src/a.ts', line: 3, rule: 'github-token' }]);
  assert.ok(!JSON.stringify(found).includes(token));
  assert.deepEqual(findSecrets([{ file: 'backend/testdata/x.txt', line: 1, text: token }]), []);
});

test('npm audit: high or critical production advisories fail', () => {
  assert.equal(npmAuditVerdict({}).state, 'NOT RUN');
  assert.equal(npmAuditVerdict({ metadata: { vulnerabilities: { high: 0, critical: 0 } }, vulnerabilities: {} }).state, 'PASS');
  const bad = npmAuditVerdict({ metadata: { vulnerabilities: { high: 0, critical: 1 } }, vulnerabilities: { vite: { severity: 'critical' } } });
  assert.equal(bad.state, 'FAIL');
  assert.deepEqual(bad.packages, ['vite (critical)']);
});
