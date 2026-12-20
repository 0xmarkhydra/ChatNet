part of 'interpretation_screen.dart';

const _languages = interpretationLanguages;

class _Segment {
  _Segment(
    this.original,
    this.source,
    this.target,
    this.self, {
    this.translation,
    this.unknown = false,
    this.byLanguage = false,
  });
  String original;
  String source, target;
  bool self, unknown;
  final bool byLanguage;
  String? translation;
  bool failed = false;
  Json toJson() => {
    'original': original,
    'source': source,
    'target': target,
    'self': self,
    'byLanguage': byLanguage,
    'translation': translation,
  };
  static _Segment? fromJson(dynamic raw) {
    if (raw is! Map ||
        raw['original'] is! String ||
        raw['translation'] is! String ||
        !_languages.containsKey(raw['source']) ||
        !_languages.containsKey(raw['target'])) {
      return null;
    }
    return _Segment(
      raw['original'] as String,
      raw['source'] as String,
      raw['target'] as String,
      raw['self'] == true,
      translation: raw['translation'] as String,
      byLanguage: raw['byLanguage'] == true,
    );
  }
}

String _historyTimestamp(Json item) => DateTime.fromMillisecondsSinceEpoch(
  item['time'] is int ? item['time'] as int : 0,
).toLocal().toString().split('.').first;

String _shortCode(String code) => switch (code) {
  'zh-hant' => 'ZH-T',
  'pt-pt' => 'PT-PT',
  'tl' => 'FIL',
  _ => code.toUpperCase(),
};

String _foldLanguage(String text) {
  const groups = [
    'àáạảãâầấậẩẫăằắặẳẵ',
    'èéẹẻẽêềếệểễ',
    'ìíịỉĩ',
    'òóọỏõôồốộổỗơờớợởỡ',
    'ùúụủũưừứựửữ',
    'ỳýỵỷỹ',
    'đ',
  ];
  const replacements = ['a', 'e', 'i', 'o', 'u', 'y', 'd'];
  var folded = text.toLowerCase();
  for (var i = 0; i < groups.length; i++) {
    folded = folded.replaceAll(RegExp('[${groups[i]}]'), replacements[i]);
  }
  return folded;
}

/// Rounded surface used by every interpreter panel.
Widget _panel(
  BuildContext context,
  Widget child, {
  EdgeInsets padding = const EdgeInsets.all(12),
}) {
  final colors = Theme.of(context).colorScheme;
  return Container(
    padding: padding,
    decoration: BoxDecoration(
      color: colors.surface,
      border: Border.all(color: colors.outlineVariant),
      borderRadius: BorderRadius.circular(20),
    ),
    child: child,
  );
}

/// Status line for each speaker calibration step.
String _calibrationKeyFor(String? calibration) => switch (calibration) {
  'self' => 'calls.ambientVoiceSelf',
  'other' => 'calls.ambientVoiceOther',
  'checking' => 'calls.ambientVoiceChecking',
  'uncertain' => 'calls.ambientVoiceUncertain',
  _ => 'calls.ambientVoiceReady',
};
