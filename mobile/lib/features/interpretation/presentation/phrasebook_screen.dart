import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';

typedef PhraseEntry = ({
  String id,
  String category,
  String vi,
  String en,
  String ja,
  String ko,
  String zh,
});

const _phrasebookItems = <PhraseEntry>[
  (
    id: 'greet_hello',
    category: 'greeting',
    vi: 'Xin chào, rất vui được gặp bạn!',
    en: 'Hello, nice to meet you!',
    ja: 'こんにちは、はじめまして！',
    ko: '안녕하세요, 만나서 반갑습니다!',
    zh: '你好，很高兴认识你！',
  ),
  (
    id: 'greet_thanks',
    category: 'greeting',
    vi: 'Cảm ơn bạn rất nhiều!',
    en: 'Thank you very much!',
    ja: 'どうもありがとうございます！',
    ko: '정말 감사합니다!',
    zh: '非常感谢你！',
  ),
  (
    id: 'travel_station',
    category: 'travel',
    vi: 'Nhà ga gần nhất ở đâu vậy?',
    en: 'Where is the nearest station?',
    ja: '一番近い駅はどこですか？',
    ko: '가장 가까운 역이 어디인가요?',
    zh: '最近的车站在哪里？',
  ),
  (
    id: 'travel_checkin',
    category: 'travel',
    vi: 'Tôi muốn làm thủ tục nhận phòng.',
    en: 'I would like to check in.',
    ja: 'チェックインをお願いします。',
    ko: '체크인하고 싶습니다.',
    zh: '我想办理入住。',
  ),
  (
    id: 'food_menu',
    category: 'food',
    vi: 'Cho tôi xem thực đơn nhé.',
    en: 'Could I see the menu, please?',
    ja: 'メニューを見せていただけますか？',
    ko: '메뉴판 좀 볼 수 있을까요?',
    zh: '请给我看一下菜单。',
  ),
  (
    id: 'food_bill',
    category: 'food',
    vi: 'Làm ơn tính tiền giúp tôi.',
    en: 'Check, please.',
    ja: 'お会計をお願いします。',
    ko: '계산해 주세요.',
    zh: '请结账。',
  ),
  (
    id: 'shop_price',
    category: 'shopping',
    vi: 'Món này giá bao nhiêu?',
    en: 'How much is this?',
    ja: 'これはいくらですか？',
    ko: '이거 얼마예요?',
    zh: '这个多少钱？',
  ),
  (
    id: 'help_emergency',
    category: 'emergency',
    vi: 'Làm ơn giúp tôi, đây là trường hợp khẩn cấp!',
    en: 'Please help me, this is an emergency!',
    ja: '助けてください、緊急です！',
    ko: '도와주세요, 응급 상황입니다!',
    zh: '请帮帮我，情况紧急！',
  ),
];

/// AI-08: offline multilingual phrasebook with favorites and copy.
class PhrasebookScreen extends StatefulWidget {
  const PhrasebookScreen({super.key, required this.api});

  final Api api;

  @override
  State<PhrasebookScreen> createState() => _PhrasebookScreenState();
}

class _PhrasebookScreenState extends State<PhrasebookScreen> {
  static const _favKey = 'soco.phrasebook.favs';
  String _category = 'all';
  String _targetLang = 'ja';
  String _query = '';
  Set<String> _favorites = {};

  @override
  void initState() {
    super.initState();
    _loadFavs();
  }

  Future<void> _loadFavs() async {
    try {
      final raw = await widget.api.storage.read(key: _favKey);
      if (raw == null || raw.isEmpty) return;
      final list = (jsonDecode(raw) as List).map((e) => e.toString()).toSet();
      if (mounted) setState(() => _favorites = list);
    } catch (_) {
      /* Start with empty favorites. */
    }
  }

  Future<void> _toggleFav(String id) async {
    final next = Set<String>.from(_favorites);
    if (!next.add(id)) next.remove(id);
    setState(() => _favorites = next);
    try {
      await widget.api.storage.write(
        key: _favKey,
        value: jsonEncode(next.toList()),
      );
    } catch (_) {
      /* Keep in memory for this session. */
    }
  }

  String _targetText(PhraseEntry item) => switch (_targetLang) {
    'en' => item.en,
    'ko' => item.ko,
    'zh' => item.zh,
    _ => item.ja,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final needle = _query.trim().toLowerCase();
    final items = _phrasebookItems.where((item) {
      if (_category == 'fav' && !_favorites.contains(item.id)) return false;
      if (_category != 'all' &&
          _category != 'fav' &&
          item.category != _category) {
        return false;
      }
      if (needle.isEmpty) return true;
      return item.vi.toLowerCase().contains(needle) ||
          _targetText(item).toLowerCase().contains(needle);
    }).toList();

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(
                horizontal: SocoTokens.space2,
                vertical: SocoTokens.space1,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(
                  bottom: BorderSide(color: colors.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr(context, 'common.back'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    style: IconButton.styleFrom(
                      backgroundColor: dark
                          ? colors.surfaceContainer
                          : theme.scaffoldBackgroundColor,
                      foregroundColor: colors.onSurface,
                      minimumSize: const Size.square(SocoTokens.touch),
                      shape: const CircleBorder(),
                    ),
                    icon: const AppIcon(LucideIcons.arrowLeft, size: 18),
                  ),
                  const SizedBox(width: SocoTokens.space2),
                  Expanded(
                    child: Text(
                      tr(context, 'phrasebook.title'),
                      style: TextStyle(
                        fontSize: SocoTokens.subtitle,
                        fontWeight: FontWeight.w800,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  for (final lang in const ['ja', 'ko', 'zh', 'en'])
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: ChoiceChip(
                        key: ValueKey('phrasebook-lang-$lang'),
                        label: Text(lang.toUpperCase()),
                        selected: _targetLang == lang,
                        onSelected: (_) => setState(() => _targetLang = lang),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                key: const ValueKey('phrasebook-search'),
                decoration: InputDecoration(
                  hintText: tr(context, 'phrasebook.search'),
                  prefixIcon: const AppIcon(LucideIcons.search, size: 18),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final cat in const [
                    'all',
                    'fav',
                    'travel',
                    'food',
                    'shopping',
                    'emergency',
                    'greeting',
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: ValueKey('phrasebook-cat-$cat'),
                        label: Text(tr(context, 'phrasebook.cat.$cat')),
                        selected: _category == cat,
                        onSelected: (_) => setState(() => _category = cat),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        tr(context, 'phrasebook.empty'),
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(SocoTokens.space4),
                      itemCount: items.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: SocoTokens.space2),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final fav = _favorites.contains(item.id);
                        final translated = _targetText(item);
                        return Material(
                          key: ValueKey('phrase-${item.id}'),
                          color: colors.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              SocoTokens.radiusLg,
                            ),
                            side: BorderSide(color: colors.outlineVariant),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(SocoTokens.space3),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.vi,
                                  style: TextStyle(
                                    fontSize: SocoTokens.label,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  translated,
                                  style: TextStyle(
                                    fontSize: SocoTokens.subtitle,
                                    fontWeight: FontWeight.w700,
                                    color: colors.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    IconButton(
                                      tooltip: tr(context, 'phrasebook.copy'),
                                      style: IconButton.styleFrom(
                                        minimumSize: const Size.square(
                                          SocoTokens.touch,
                                        ),
                                      ),
                                      onPressed: () async {
                                        await Clipboard.setData(
                                          ClipboardData(text: translated),
                                        );
                                        if (context.mounted) {
                                          ScaffoldMessenger.maybeOf(
                                            context,
                                          )?.showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                tr(context, 'common.saved'),
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                      icon: const AppIcon(
                                        LucideIcons.copy,
                                        size: 18,
                                      ),
                                    ),
                                    IconButton(
                                      key: ValueKey('phrase-fav-${item.id}'),
                                      tooltip: tr(context, 'phrasebook.fav'),
                                      style: IconButton.styleFrom(
                                        foregroundColor: fav
                                            ? const Color(0xFFF59E0B)
                                            : colors.onSurfaceVariant,
                                        minimumSize: const Size.square(
                                          SocoTokens.touch,
                                        ),
                                      ),
                                      onPressed: () => _toggleFav(item.id),
                                      icon: const AppIcon(
                                        LucideIcons.star,
                                        size: 18,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
