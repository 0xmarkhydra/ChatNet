import assert from 'node:assert/strict';
import test from 'node:test';
import { APP_LINE_LIMIT, AUX_LINE_LIMIT, BYTE_LIMIT, countNonBlank, judge, lineLimit } from './source-size-check.mjs';

test('countNonBlank ignores whitespace-only lines', () => {
  assert.equal(countNonBlank('a\n\n  \nb\n'), 2);
});

test('tests and scripts get the larger limit', () => {
  assert.equal(lineLimit('mobile/lib/chat_screen.dart'), APP_LINE_LIMIT);
  assert.equal(lineLimit('mobile/test/chat_test.dart'), AUX_LINE_LIMIT);
  assert.equal(lineLimit('backend/cmd/chat/main_test.go'), AUX_LINE_LIMIT);
  assert.equal(lineLimit('frontend/src/a.test.tsx'), AUX_LINE_LIMIT);
  assert.equal(lineLimit('frontend/scripts/check.mjs'), AUX_LINE_LIMIT);
});

test('new oversized source file fails, small one passes', () => {
  assert.equal(judge('a.ts', null, { bytes: 10, lines: APP_LINE_LIMIT + 1 }).length, 1);
  assert.equal(judge('a.ts', null, { bytes: 10, lines: APP_LINE_LIMIT }).length, 0);
});

test('legacy oversized file may shrink or stay, not grow', () => {
  const before = { bytes: 10, lines: 4000 };
  assert.equal(judge('chat.dart', before, { bytes: 9, lines: 3900 }).length, 0);
  assert.equal(judge('chat.dart', before, { bytes: 10, lines: 4000 }).length, 0);
  assert.deepEqual(judge('chat.dart', before, { bytes: 11, lines: 4001 })[0].rule, 'lines');
});

test('file crossing the limit fails', () => {
  assert.equal(judge('x.go', { bytes: 1, lines: 700 }, { bytes: 2, lines: 801 }).length, 1);
});

test('byte limit applies to any file type', () => {
  assert.equal(judge('a.png', null, { bytes: BYTE_LIMIT + 1, lines: null })[0].rule, 'bytes');
  assert.equal(judge('a.png', { bytes: BYTE_LIMIT + 5, lines: null }, { bytes: BYTE_LIMIT + 5, lines: null }).length, 0);
});

test('generated and non-source files skip the line rule', () => {
  assert.equal(judge('a.g.dart', null, { bytes: 1, lines: 9999 }).length, 0);
  assert.equal(judge('a.json', null, { bytes: 1, lines: null }).length, 0);
});
