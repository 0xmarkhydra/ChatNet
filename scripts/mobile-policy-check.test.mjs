import assert from 'node:assert/strict';
import test from 'node:test';
import { newFindings } from './mobile-policy-check.mjs';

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
test('reuse stickers, i18n and no lint bypass', () => {
  assert.deepEqual(rules(ui, '', "final host = 'api.giphy.com';"), ['sticker-provider']);
  assert.deepEqual(rules('mobile/lib/presentation/chat_rich_media.dart', '', "final host = 'api.giphy.com';"), []);
  assert.deepEqual(rules(ui, '', "Text('Phát');"), ['literal-ui-copy']);
  assert.deepEqual(rules(ui, '', "Text(tr(context, 'feed.play'));"), []);
  assert.deepEqual(rules(ui, '', '// ignore: use_build_context_synchronously'), ['lint-suppression']);
});
