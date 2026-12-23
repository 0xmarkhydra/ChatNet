import assert from 'node:assert/strict';
import test from 'node:test';
import { newFindings, newFindingsForChange } from './mobile-policy-check.mjs';

const ui = 'mobile/lib/features/feed/presentation/widgets/player.dart';
const rules = (file, before, after) => newFindings(file, before, after).map(x => x.rule);

test('legacy debt is not copied or expanded; AppIcon is accepted', () => {
  const legacy = 'Icon(Icons.play_arrow)';
  assert.deepEqual(rules(ui, legacy, legacy), []);
  assert.deepEqual(rules(ui, legacy, 'AppIcon(LucideIcons.play)'), []);
  assert.deepEqual(rules(ui, legacy, legacy + '\n' + legacy), ['legacy-icon', 'raw-icon']);
  assert.deepEqual(rules(ui, '', 'Icon(\n LucideIcons.play)'), ['raw-icon']);
  assert.deepEqual(rules(ui, '', 'AppIcon(CupertinoIcons.play)'), ['legacy-icon']);
  assert.deepEqual(rules(ui, '', '// Icon(Icons.play_arrow)'), []);
});
test('shared primitive can render glyphs but new legacy exceptions require review', () => {
  const file = 'mobile/lib/core/widgets/app_icon.dart';
  assert.deepEqual(rules(file, '', 'Icon(glyph)'), []);
  assert.deepEqual(rules(file, '', 'Icon(Icons.favorite)'), ['legacy-icon']);
});
test('architecture and new Dart paths', () => {
  assert.deepEqual(rules('mobile/lib/new_screen.dart', null, ''), ['new-file-structure']);
  assert.deepEqual(rules(ui, null, ''), []);
  assert.deepEqual(rules(ui, '', "import 'package:soco/features/chat/presentation/widgets/a.dart';"), ['cross-feature']);
  assert.deepEqual(rules(ui, '', "import 'package:soco/features/chat/chat.dart';"), []);
  assert.deepEqual(rules(ui, '', "import '../../../../core/api/client.dart';"), ['presentation-api']);
  assert.deepEqual(rules('mobile/lib/core/widgets/a.dart', '', "import '../../features/chat/chat.dart';"), ['core-feature']);
  assert.deepEqual(rules('mobile/lib/features/chat/models/a.dart', '', "import 'package:flutter/material.dart';"), ['model-ui']);
});
test('colours and font sizes come from Sovo tokens', () => {
  assert.deepEqual(rules(ui, '', 'color: Color(0xFF2563EB),'), ['raw-color']);
  assert.deepEqual(rules(ui, '', 'color: Color.fromARGB(255, 1, 2, 3),'), ['raw-color']);
  assert.deepEqual(rules(ui, '', 'color: Colors.white,'), ['raw-color']);
  assert.deepEqual(rules(ui, '', 'color: Colors.black.withValues(alpha: .4),'), ['raw-color']);
  assert.deepEqual(rules(ui, '', 'color: Colors.grey[300],'), ['raw-color']);
  assert.deepEqual(rules(ui, '', 'color: Colors.transparent,'), []);
  assert.deepEqual(rules(ui, '', 'color: context.sovo.surface,'), []);
  assert.deepEqual(rules(ui, '', 'style: TextStyle(fontSize: 13.5),'), ['literal-font-size']);
  assert.deepEqual(rules(ui, '', 'style: TextStyle(fontSize: SovoText.body),'), []);
  assert.deepEqual(rules(ui, '', '// Color(0xFF000000)'), []);
  const legacy = 'Color(0xFF111111) Colors.white fontSize: 12';
  assert.deepEqual(rules(ui, legacy, legacy), []);
  assert.deepEqual(rules(ui, legacy, 'Colors.white'), []);
  assert.deepEqual(rules(ui, legacy, legacy + ' Colors.white'), ['raw-color']);
  const theme = 'mobile/lib/core/theme/sovo_colors.dart';
  assert.deepEqual(rules(theme, '', 'static const bg = Color(0xFFF4F6FB); fontSize: 14'), []);
});
test('code moved between changed files is not new debt', () => {
  const screen = 'mobile/lib/chat_screen.dart';
  const part = 'mobile/lib/features/chat/presentation/chat_screen/chat_screen_bubble.dart';
  const legacy = "Icon(Icons.send) Colors.white Text('Gửi')";
  const moved = newFindingsForChange([
    {file: screen, before: legacy + ' keep', after: 'keep'},
    {file: part, before: null, after: legacy},
  ]);
  assert.deepEqual(moved.flatMap(x => x.added.map(y => y.rule)), []);
  const reformatted = newFindingsForChange([
    {file: screen, before: 'Icon(Icons.send)', after: ''},
    {file: part, before: null, after: 'Icon(\n  Icons.send)'},
  ]);
  assert.deepEqual(reformatted.flatMap(x => x.added.map(y => y.rule)), []);
  const grown = newFindingsForChange([
    {file: screen, before: legacy, after: ''},
    {file: part, before: null, after: legacy + ' Colors.white'},
  ]);
  assert.deepEqual(grown.flatMap(x => x.added.map(y => y.rule)), ['raw-color']);
  const deleted = newFindingsForChange([
    {file: screen, before: 'Colors.white', after: null},
    {file: part, before: null, after: 'Colors.white'},
  ]);
  assert.deepEqual(deleted.flatMap(x => x.added.map(y => y.rule)), []);
  const misplaced = newFindingsForChange([
    {file: screen, before: 'x', after: ''},
    {file: 'mobile/lib/new_screen.dart', before: null, after: 'x'},
  ]);
  assert.deepEqual(misplaced.flatMap(x => x.added.map(y => y.rule)), ['new-file-structure']);
});
test('reuse stickers, i18n and no lint bypass', () => {
  assert.deepEqual(rules(ui, '', "final host = 'api.giphy.com';"), ['sticker-provider']);
  assert.deepEqual(rules('mobile/lib/presentation/chat_rich_media.dart', '', "final host = 'api.giphy.com';"), []);
  assert.deepEqual(rules(ui, '', "Text('Phát');"), ['literal-ui-copy']);
  assert.deepEqual(rules(ui, '', "Text(tr(context, 'feed.play'));"), []);
  assert.deepEqual(rules(ui, '', '// ignore: use_build_context_synchronously'), ['lint-suppression']);
});
