import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/sovo_hues.dart';

/// Visual theme for the Travel Passport card (default Obsidian Booklet or any
/// of Vietnam's 34 provinces per Decision 19/2025/QD-TTg).
class TravelPassportTheme {
  const TravelPassportTheme({
    required this.id,
    required this.name,
    required this.landmark,
    required this.code,
    required this.accent,
    this.region = 'all',
  });

  final String id;
  final String name;
  final String landmark;
  final String code;
  final Color accent;
  final String region;

  /// Colour of the covers, the spine and the board edges.
  Color get coverColor => assetPath == null
      ? SovoHues.blue700
      : Color.lerp(accent, SovoHues.nightInk, .6)!;

  String? get assetPath =>
      id == 'obsidian' ? null : 'assets/travel/provinces/$id.jpg';

  String? get stampPath =>
      id == 'obsidian' ? null : 'assets/travel/stamps/$id.svg';
}

const kTravelPassportThemes = <TravelPassportTheme>[
  TravelPassportTheme(
    id: 'obsidian',
    name: 'Obsidian Booklet',
    landmark: 'VN Edition · Mặc định',
    code: 'VN',
    accent: SovoHues.sky300,
    region: 'default',
  ),
  // Bắc Bộ & Tây Bắc
  TravelPassportTheme(
    id: '01',
    name: 'Hà Nội',
    landmark: 'Hồ Hoàn Kiếm · Tháp Rùa',
    code: 'HAN',
    accent: SovoHues.amber300,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '04',
    name: 'Cao Bằng',
    landmark: 'Thác Bản Giốc',
    code: 'CBG',
    accent: SovoHues.cyan300,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '08',
    name: 'Tuyên Quang',
    landmark: 'Hồ Na Hang',
    code: 'TQG',
    accent: SovoHues.teal300,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '11',
    name: 'Điện Biên',
    landmark: 'Đèo Pha Đin',
    code: 'DIN',
    accent: SovoHues.orange300,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '12',
    name: 'Lai Châu',
    landmark: 'Đèo Ô Quy Hồ',
    code: 'LCH',
    accent: SovoHues.violet300,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '14',
    name: 'Sơn La',
    landmark: 'Đồi chè Mộc Châu',
    code: 'SLA',
    accent: SovoHues.emerald300,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '15',
    name: 'Lào Cai',
    landmark: 'Đỉnh Fansipan · Sa Pa',
    code: 'SAP',
    accent: SovoHues.amber200,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '19',
    name: 'Thái Nguyên',
    landmark: 'Hồ Núi Cốc',
    code: 'TNG',
    accent: SovoHues.indigo300,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '20',
    name: 'Lạng Sơn',
    landmark: 'Đỉnh Mẫu Sơn',
    code: 'LSN',
    accent: SovoHues.violet200,
    region: 'north',
  ),
  // Đông Bắc & Đồng bằng Sông Hồng
  TravelPassportTheme(
    id: '22',
    name: 'Quảng Ninh',
    landmark: 'Vịnh Hạ Long',
    code: 'VDO',
    accent: SovoHues.teal400,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '24',
    name: 'Bắc Ninh',
    landmark: 'Thuyền đèn Quan họ',
    code: 'BNH',
    accent: SovoHues.amber300,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '25',
    name: 'Phú Thọ',
    landmark: 'Đền Hùng',
    code: 'PTH',
    accent: SovoHues.amber400,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '31',
    name: 'Hải Phòng',
    landmark: 'Vịnh Cát Bà',
    code: 'HPH',
    accent: SovoHues.cyan400,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '33',
    name: 'Hưng Yên',
    landmark: 'Đầm sen cổ tự',
    code: 'HYN',
    accent: SovoHues.pink300,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '37',
    name: 'Ninh Bình',
    landmark: 'Tràng An',
    code: 'NBH',
    accent: SovoHues.teal300,
    region: 'north',
  ),
  TravelPassportTheme(
    id: '38',
    name: 'Thanh Hóa',
    landmark: 'Ruộng bậc thang Pù Luông',
    code: 'THD',
    accent: SovoHues.yellow300,
    region: 'central',
  ),
  TravelPassportTheme(
    id: '40',
    name: 'Nghệ An',
    landmark: 'Làng Sen hoàng hôn',
    code: 'VII',
    accent: SovoHues.pink300,
    region: 'central',
  ),
  TravelPassportTheme(
    id: '42',
    name: 'Hà Tĩnh',
    landmark: 'Dãy Hồng Lĩnh',
    code: 'HTH',
    accent: SovoHues.blue300,
    region: 'central',
  ),
  // Miền Trung & Tây Nguyên
  TravelPassportTheme(
    id: '44',
    name: 'Quảng Trị',
    landmark: 'Cầu Hiền Lương',
    code: 'QTI',
    accent: SovoHues.amber300,
    region: 'central',
  ),
  TravelPassportTheme(
    id: '46',
    name: 'Huế',
    landmark: 'Chùa Thiên Mụ · Sông Hương',
    code: 'HUI',
    accent: SovoHues.violet300,
    region: 'central',
  ),
  TravelPassportTheme(
    id: '48',
    name: 'Đà Nẵng',
    landmark: 'Cầu Rồng · Sông Hàn',
    code: 'DAD',
    accent: SovoHues.amber400,
    region: 'central',
  ),
  TravelPassportTheme(
    id: '51',
    name: 'Quảng Ngãi',
    landmark: 'Vách đá Lý Sơn',
    code: 'VCL',
    accent: SovoHues.sky300,
    region: 'central',
  ),
  TravelPassportTheme(
    id: '52',
    name: 'Gia Lai',
    landmark: 'Biển Hồ Pleiku',
    code: 'PXU',
    accent: SovoHues.blue300,
    region: 'central',
  ),
  TravelPassportTheme(
    id: '56',
    name: 'Khánh Hòa',
    landmark: 'Vịnh Nha Trang',
    code: 'CXR',
    accent: SovoHues.sky400,
    region: 'central',
  ),
  TravelPassportTheme(
    id: '66',
    name: 'Đắk Lắk',
    landmark: 'Cao nguyên cà phê',
    code: 'BMV',
    accent: SovoHues.emerald300,
    region: 'central',
  ),
  TravelPassportTheme(
    id: '68',
    name: 'Lâm Đồng',
    landmark: 'Rừng thông Đà Lạt',
    code: 'DLI',
    accent: SovoHues.indigo300,
    region: 'central',
  ),
  TravelPassportTheme(
    id: '75',
    name: 'Đồng Nai',
    landmark: 'Hồ Trị An',
    code: 'DNI',
    accent: SovoHues.orange300,
    region: 'south',
  ),
  // Miền Nam & Miền Tây
  TravelPassportTheme(
    id: '79',
    name: 'Hồ Chí Minh',
    landmark: 'Sông Sài Gòn · Landmark 81',
    code: 'SGN',
    accent: SovoHues.amber300,
    region: 'south',
  ),
  TravelPassportTheme(
    id: '80',
    name: 'Tây Ninh',
    landmark: 'Núi Bà Đen',
    code: 'TNH',
    accent: SovoHues.violet300,
    region: 'south',
  ),
  TravelPassportTheme(
    id: '82',
    name: 'Đồng Tháp',
    landmark: 'Đầm sen Tràm Chim',
    code: 'DTH',
    accent: SovoHues.pink300,
    region: 'south',
  ),
  TravelPassportTheme(
    id: '86',
    name: 'Vĩnh Long',
    landmark: 'Rạch dừa miền Tây',
    code: 'VLG',
    accent: SovoHues.orange300,
    region: 'south',
  ),
  TravelPassportTheme(
    id: '91',
    name: 'An Giang',
    landmark: 'Cánh đồng Tà Pạ',
    code: 'AGI',
    accent: SovoHues.yellow300,
    region: 'south',
  ),
  TravelPassportTheme(
    id: '92',
    name: 'Cần Thơ',
    landmark: 'Chợ nổi Cái Răng',
    code: 'VCA',
    accent: SovoHues.amber400,
    region: 'south',
  ),
  TravelPassportTheme(
    id: '96',
    name: 'Cà Mau',
    landmark: 'Mũi Cà Mau · Rừng đước',
    code: 'CAH',
    accent: SovoHues.emerald400,
    region: 'south',
  ),
];

TravelPassportTheme findTravelPassportTheme(String id) =>
    kTravelPassportThemes.firstWhere(
      (theme) => theme.id == id,
      orElse: () => kTravelPassportThemes.first,
    );

final ValueNotifier<String> passportThemeNotifier = ValueNotifier<String>(
  'obsidian',
);

/// What the covers are made of.
enum PassportMaterial {
  leather((strength: .34, radius: .95)),
  fabric((strength: .1, radius: 1.2)),
  plastic((strength: .72, radius: .6));

  const PassportMaterial(this.gloss);

  /// Opacity of the lamp's reflection and its radius as a share of the width.
  final ({double strength, double radius}) gloss;
}

final ValueNotifier<PassportMaterial> passportMaterialNotifier =
    ValueNotifier<PassportMaterial>(PassportMaterial.leather);

const _kPassportThemeKey = 'soco.passport.theme';
const _kPassportMaterialKey = 'soco.passport.material';

Future<void> restorePassportTheme(Api api) async {
  if (api.isDemo) return;
  try {
    final saved = await api.storage.read(key: _kPassportThemeKey);
    if (saved != null && saved.isNotEmpty) {
      passportThemeNotifier.value = findTravelPassportTheme(saved).id;
    }
    final material = await api.storage.read(key: _kPassportMaterialKey);
    passportMaterialNotifier.value =
        PassportMaterial.values.asNameMap()[material] ??
        PassportMaterial.leather;
  } catch (_) {}
}

Future<void> setPassportTheme(Api api, String themeId) async {
  final valid = findTravelPassportTheme(themeId).id;
  passportThemeNotifier.value = valid;
  if (api.isDemo) return;
  try {
    await api.storage.write(key: _kPassportThemeKey, value: valid);
  } catch (_) {}
}

Future<void> setPassportMaterial(Api api, PassportMaterial material) async {
  passportMaterialNotifier.value = material;
  if (api.isDemo) return;
  try {
    await api.storage.write(key: _kPassportMaterialKey, value: material.name);
  } catch (_) {}
}
