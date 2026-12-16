import '../models/json_readers.dart';
import '../models/navigation_models.dart';

// Abbreviated calendar labels for the app's language catalog. Generated from
// locale-aware short date patterns (Gregorian calendar); Vietnamese uses the
// requested compact chat convention.
const _inboxWeekdays = <String, List<String>>{
  'vi': ['Th 2', 'Th 3', 'Th 4', 'Th 5', 'Th 6', 'Th 7', 'CN'],
  'en': ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
  'zh': ['周一', '周二', '周三', '周四', '周五', '周六', '周日'],
  'ja': ['月', '火', '水', '木', '金', '土', '日'],
  'ko': ['월', '화', '수', '목', '금', '토', '일'],
  'th': ['จันทร์', 'อังคาร', 'พุธ', 'พฤหัส', 'ศุกร์', 'เสาร์', 'อาทิตย์'],
  'id': ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'],
  'ms': ['Isn', 'Sel', 'Rab', 'Kha', 'Jum', 'Sab', 'Ahd'],
  'fil': ['Lun', 'Mar', 'Miy', 'Huw', 'Biy', 'Sab', 'Lin'],
  'fr': ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'],
  'de': ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'],
  'es': ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'],
  'pt': ['seg.', 'ter.', 'qua.', 'qui.', 'sex.', 'sáb.', 'dom.'],
  'it': ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'],
  'nl': ['ma', 'di', 'wo', 'do', 'vr', 'za', 'zo'],
  'pl': ['pon.', 'wt.', 'śr.', 'czw.', 'pt.', 'sob.', 'niedz.'],
  'ru': ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'вс'],
  'uk': ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'нд'],
  'tr': ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'],
  'ar': [
    'الاثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ],
  'hi': ['सोम', 'मंगल', 'बुध', 'गुरु', 'शुक्र', 'शनि', 'रवि'],
  'bn': ['সোম', 'মঙ্গল', 'বুধ', 'বৃহস্পতি', 'শুক্র', 'শনি', 'রবি'],
  'ur': ['پیر', 'منگل', 'بدھ', 'جمعرات', 'جمعہ', 'ہفتہ', 'اتوار'],
  'fa': ['دوشنبه', 'سه‌شنبه', 'چهارشنبه', 'پنجشنبه', 'جمعه', 'شنبه', 'یکشنبه'],
  'he': ['יום ב׳', 'יום ג׳', 'יום ד׳', 'יום ה׳', 'יום ו׳', 'שבת', 'יום א׳'],
  'sv': ['mån', 'tis', 'ons', 'tors', 'fre', 'lör', 'sön'],
  'da': ['man.', 'tirs.', 'ons.', 'tors.', 'fre.', 'lør.', 'søn.'],
  'no': ['man.', 'tir.', 'ons.', 'tor.', 'fre.', 'lør.', 'søn.'],
  'fi': ['ma', 'ti', 'ke', 'to', 'pe', 'la', 'su'],
  'cs': ['po', 'út', 'st', 'čt', 'pá', 'so', 'ne'],
  'hu': ['H', 'K', 'Sze', 'Cs', 'P', 'Szo', 'V'],
  'ro': ['lun.', 'mar.', 'mie.', 'joi', 'vin.', 'sâm.', 'dum.'],
  'el': ['Δευ', 'Τρί', 'Τετ', 'Πέμ', 'Παρ', 'Σάβ', 'Κυρ'],
};
const _inboxDates = <String, (String, String, List<String>)>{
  'vi': (
    '{day} thg {month}',
    '{day} thg {month}, {year}',
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12'],
  ),
  'en': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sept',
      'Oct',
      'Nov',
      'Dec',
    ],
  ),
  'zh': (
    '{month}月{day}日',
    '{year}年{month}月{day}日',
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12'],
  ),
  'ja': (
    '{month}月{day}日',
    '{year}年{month}月{day}日',
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12'],
  ),
  'ko': (
    '{month} {day}일',
    '{year}년 {month} {day}일',
    ['1월', '2월', '3월', '4월', '5월', '6월', '7월', '8월', '9월', '10월', '11월', '12월'],
  ),
  'th': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'ม.ค.',
      'ก.พ.',
      'มี.ค.',
      'เม.ย.',
      'พ.ค.',
      'มิ.ย.',
      'ก.ค.',
      'ส.ค.',
      'ก.ย.',
      'ต.ค.',
      'พ.ย.',
      'ธ.ค.',
    ],
  ),
  'id': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ],
  ),
  'ms': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'Jan',
      'Feb',
      'Mac',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Ogo',
      'Sep',
      'Okt',
      'Nov',
      'Dis',
    ],
  ),
  'fil': (
    '{month} {day}',
    '{month} {day}, {year}',
    [
      'Ene',
      'Peb',
      'Mar',
      'Abr',
      'May',
      'Hun',
      'Hul',
      'Ago',
      'Set',
      'Okt',
      'Nob',
      'Dis',
    ],
  ),
  'fr': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'janv.',
      'févr.',
      'mars',
      'avr.',
      'mai',
      'juin',
      'juil.',
      'août',
      'sept.',
      'oct.',
      'nov.',
      'déc.',
    ],
  ),
  'de': (
    '{day}. {month}',
    '{day}. {month} {year}',
    [
      'Jan.',
      'Feb.',
      'März',
      'Apr.',
      'Mai',
      'Juni',
      'Juli',
      'Aug.',
      'Sept.',
      'Okt.',
      'Nov.',
      'Dez.',
    ],
  ),
  'es': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'ene',
      'feb',
      'mar',
      'abr',
      'may',
      'jun',
      'jul',
      'ago',
      'sept',
      'oct',
      'nov',
      'dic',
    ],
  ),
  'pt': (
    '{day} de {month}',
    '{day} de {month} de {year}',
    [
      'jan.',
      'fev.',
      'mar.',
      'abr.',
      'mai.',
      'jun.',
      'jul.',
      'ago.',
      'set.',
      'out.',
      'nov.',
      'dez.',
    ],
  ),
  'it': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'gen',
      'feb',
      'mar',
      'apr',
      'mag',
      'giu',
      'lug',
      'ago',
      'set',
      'ott',
      'nov',
      'dic',
    ],
  ),
  'nl': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'jan',
      'feb',
      'mrt',
      'apr',
      'mei',
      'jun',
      'jul',
      'aug',
      'sep',
      'okt',
      'nov',
      'dec',
    ],
  ),
  'pl': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'sty',
      'lut',
      'mar',
      'kwi',
      'maj',
      'cze',
      'lip',
      'sie',
      'wrz',
      'paź',
      'lis',
      'gru',
    ],
  ),
  'ru': (
    '{day} {month}',
    '{day} {month} {year} г.',
    [
      'янв.',
      'февр.',
      'мар.',
      'апр.',
      'мая',
      'июн.',
      'июл.',
      'авг.',
      'сент.',
      'окт.',
      'нояб.',
      'дек.',
    ],
  ),
  'uk': (
    '{day} {month}',
    '{day} {month} {year} р.',
    [
      'січ.',
      'лют.',
      'бер.',
      'квіт.',
      'трав.',
      'черв.',
      'лип.',
      'серп.',
      'вер.',
      'жовт.',
      'лист.',
      'груд.',
    ],
  ),
  'tr': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'Oca',
      'Şub',
      'Mar',
      'Nis',
      'May',
      'Haz',
      'Tem',
      'Ağu',
      'Eyl',
      'Eki',
      'Kas',
      'Ara',
    ],
  ),
  'ar': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'يناير',
      'فبراير',
      'مارس',
      'أبريل',
      'مايو',
      'يونيو',
      'يوليو',
      'أغسطس',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر',
    ],
  ),
  'hi': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'जन॰',
      'फ़र॰',
      'मार्च',
      'अप्रैल',
      'मई',
      'जून',
      'जुल॰',
      'अग॰',
      'सित॰',
      'अक्टू॰',
      'नव॰',
      'दिस॰',
    ],
  ),
  'bn': (
    '{day} {month}',
    '{day} {month}, {year}',
    [
      'জানু',
      'ফেব',
      'মার্চ',
      'এপ্রি',
      'মে',
      'জুন',
      'জুল',
      'আগ',
      'সেপ',
      'অক্টো',
      'নভে',
      'ডিসে',
    ],
  ),
  'ur': (
    '{day} {month}',
    '{day} {month}، {year}',
    [
      'جنوری',
      'فروری',
      'مارچ',
      'اپریل',
      'مئی',
      'جون',
      'جولائی',
      'اگست',
      'ستمبر',
      'اکتوبر',
      'نومبر',
      'دسمبر',
    ],
  ),
  'fa': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'ژانویه',
      'فوریه',
      'مارس',
      'آوریل',
      'مه',
      'ژوئن',
      'ژوئیه',
      'اوت',
      'سپتامبر',
      'اکتبر',
      'نوامبر',
      'دسامبر',
    ],
  ),
  'he': (
    '{day} ב{month}',
    '{day} ב{month} {year}',
    [
      'ינו׳',
      'פבר׳',
      'מרץ',
      'אפר׳',
      'מאי',
      'יוני',
      'יולי',
      'אוג׳',
      'ספט׳',
      'אוק׳',
      'נוב׳',
      'דצמ׳',
    ],
  ),
  'sv': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'jan.',
      'feb.',
      'mars',
      'apr.',
      'maj',
      'juni',
      'juli',
      'aug.',
      'sep.',
      'okt.',
      'nov.',
      'dec.',
    ],
  ),
  'da': (
    '{day}. {month}',
    '{day}. {month} {year}',
    [
      'jan.',
      'feb.',
      'mar.',
      'apr.',
      'maj',
      'jun.',
      'jul.',
      'aug.',
      'sep.',
      'okt.',
      'nov.',
      'dec.',
    ],
  ),
  'no': (
    '{day}. {month}',
    '{day}. {month} {year}',
    [
      'jan.',
      'feb.',
      'mars',
      'apr.',
      'mai',
      'juni',
      'juli',
      'aug.',
      'sep.',
      'okt.',
      'nov.',
      'des.',
    ],
  ),
  'fi': (
    '{day}.{month}.',
    '{day}.{month}.{year}',
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12'],
  ),
  'cs': (
    '{day}. {month}.',
    '{day}. {month}. {year}',
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12'],
  ),
  'hu': (
    '{month} {day}.',
    '{year}. {month} {day}.',
    [
      'jan.',
      'febr.',
      'márc.',
      'ápr.',
      'máj.',
      'jún.',
      'júl.',
      'aug.',
      'szept.',
      'okt.',
      'nov.',
      'dec.',
    ],
  ),
  'ro': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'ian.',
      'feb.',
      'mar.',
      'apr.',
      'mai',
      'iun.',
      'iul.',
      'aug.',
      'sept.',
      'oct.',
      'nov.',
      'dec.',
    ],
  ),
  'el': (
    '{day} {month}',
    '{day} {month} {year}',
    [
      'Ιαν',
      'Φεβ',
      'Μαρ',
      'Απρ',
      'Μαΐ',
      'Ιουν',
      'Ιουλ',
      'Αυγ',
      'Σεπ',
      'Οκτ',
      'Νοε',
      'Δεκ',
    ],
  ),
};

String conversationPreviewTime(
  dynamic value, {
  String locale = 'vi',
  DateTime? now,
}) {
  final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (date == null) return '';
  final current = (now ?? DateTime.now()).toLocal();
  final language = locale.toLowerCase().split(RegExp('[-_]')).first;
  final age = DateTime.utc(
    current.year,
    current.month,
    current.day,
  ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
  String two(int value) => value.toString().padLeft(2, '0');
  if (age == 0) return '${two(date.hour)}:${two(date.minute)}';
  if (age > 0 && age < 7) {
    return (_inboxWeekdays[language] ?? _inboxWeekdays['vi']!)[date.weekday -
        1];
  }
  final formats = _inboxDates[language] ?? _inboxDates['vi']!;
  final pattern = date.year == current.year ? formats.$1 : formats.$2;
  return pattern
      .replaceAll('{day}', date.day.toString())
      .replaceAll('{month}', formats.$3[date.month - 1])
      .replaceAll('{year}', date.year.toString());
}

/// Lightweight, immutable projection of conversation wire data for the
/// presentation layer. The original record stays available for mutations
/// (channel settings, room actions) that need server fields beyond this view.
class ConversationPreview {
  const ConversationPreview({
    required this.name,
    required this.isGroup,
    required this.unreadCount,
    this.manualUnread = false,
    required this.pinned,
    required this.lastMessageAt,
  });

  final String name;
  final bool isGroup;
  final int unreadCount;
  final bool manualUnread;
  final bool pinned;
  final String lastMessageAt;

  factory ConversationPreview.fromJson(JsonMap json) => ConversationPreview(
    name: json['name'] is String ? json['name'] as String : '',
    isGroup: json['type'] == 'group',
    manualUnread: json['manualUnread'] == true,
    unreadCount: json['unreadCount'] is num
        ? (json['unreadCount'] as num).toInt()
        : 0,
    pinned: json['pinnedAt']?.toString().isNotEmpty == true,
    lastMessageAt: json['lastMessageAt']?.toString() ?? '',
  );
}

/// Returns the compact fallback shown when a room has no recent message.
String conversationListPreview(JsonMap room) {
  final lastMessage = room['lastMessage'];
  if (lastMessage is String && lastMessage.isNotEmpty) return lastMessage;
  if (room['type'] == 'group') {
    final memberCount = room['memberCount'];
    if (memberCount is num) return '${memberCount.toInt()} thành viên';
    return 'Nhóm hội thoại';
  }
  return 'Bắt đầu trò chuyện';
}

/// The same name-only search is applied on web and mobile. Sender and
/// message-content search belong to the active conversation, not this list.
List<JsonMap> filterConversations(
  Iterable<JsonMap> conversations, {
  String query = '',
  ChatListFilter filter = ChatListFilter.all,
}) {
  final needle = query.trim().toLowerCase();
  return [
    for (final room in conversations)
      if (_matches(ConversationPreview.fromJson(room), needle, filter)) room,
  ];
}

bool _matches(ConversationPreview item, String needle, ChatListFilter filter) {
  if (needle.isNotEmpty && !item.name.toLowerCase().contains(needle)) {
    return false;
  }
  return switch (filter) {
    ChatListFilter.all => true,
    ChatListFilter.unread => item.unreadCount > 0 || item.manualUnread,
    ChatListFilter.groups => item.isGroup,
  };
}

/// Refresh replaces matching cached rows and retains the previously read pages.
List<JsonMap> mergeInboxRefresh(List<JsonMap> cached, List<JsonMap> fresh) {
  final sorted = [...fresh]..sort(compareConversationRows);
  final freshIds = sorted.map((item) => item['id']).toSet();
  return [
    ...sorted,
    for (final item in cached)
      if (!freshIds.contains(item['id'])) item,
  ]..sort(compareConversationRows);
}

/// Next-page overlaps keep the fresher rows already shown in the inbox.
List<JsonMap> appendInboxPage(List<JsonMap> cached, List<JsonMap> page) {
  final cachedIds = cached.map((item) => item['id']).toSet();
  return [
    ...cached,
    for (final item in page)
      if (!cachedIds.contains(item['id'])) item,
  ]..sort(compareConversationRows);
}

/// Pins always lead. For equal pin state, most recently active rooms lead.
int compareConversationRows(JsonMap left, JsonMap right) {
  final a = ConversationPreview.fromJson(left);
  final b = ConversationPreview.fromJson(right);
  if (a.pinned != b.pinned) return b.pinned ? 1 : -1;
  return b.lastMessageAt.compareTo(a.lastMessageAt);
}
