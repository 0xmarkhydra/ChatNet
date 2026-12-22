import 'package:flutter/material.dart';

import '../../../api.dart';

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

  String? get assetPath =>
      id == 'obsidian' ? null : 'assets/travel/provinces/$id.jpg';
}

const kTravelPassportThemes = <TravelPassportTheme>[
  TravelPassportTheme(
    id: 'obsidian',
    name: 'Obsidian Booklet',
    landmark: 'VN Edition · Mặc định',
    code: 'VN',
    accent: Color(0xFF7DD3FC),
    region: 'default',
  ),
  // Bắc Bộ & Tây Bắc
  TravelPassportTheme(
    id: '01',
    name: 'Hà Nội',
    landmark: 'Hồ Hoàn Kiếm · Tháp Rùa',
    code: 'HAN',
    accent: Color(0xFFFCD34D),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '04',
    name: 'Cao Bằng',
    landmark: 'Thác Bản Giốc',
    code: 'CBG',
    accent: Color(0xFF67E8F9),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '08',
    name: 'Tuyên Quang',
    landmark: 'Hồ Na Hang',
    code: 'TQG',
    accent: Color(0xFF5EEAD4),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '11',
    name: 'Điện Biên',
    landmark: 'Đèo Pha Đin',
    code: 'DIN',
    accent: Color(0xFFFDBA74),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '12',
    name: 'Lai Châu',
    landmark: 'Đèo Ô Quy Hồ',
    code: 'LCH',
    accent: Color(0xFFC4B5FD),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '14',
    name: 'Sơn La',
    landmark: 'Đồi chè Mộc Châu',
    code: 'SLA',
    accent: Color(0xFF6EE7B7),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '15',
    name: 'Lào Cai',
    landmark: 'Đỉnh Fansipan · Sa Pa',
    code: 'SAP',
    accent: Color(0xFFFDE68A),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '19',
    name: 'Thái Nguyên',
    landmark: 'Hồ Núi Cốc',
    code: 'TNG',
    accent: Color(0xFFA5B4FC),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '20',
    name: 'Lạng Sơn',
    landmark: 'Đỉnh Mẫu Sơn',
    code: 'LSN',
    accent: Color(0xFFDDD6FE),
    region: 'north',
  ),
  // Đông Bắc & Đồng bằng Sông Hồng
  TravelPassportTheme(
    id: '22',
    name: 'Quảng Ninh',
    landmark: 'Vịnh Hạ Long',
    code: 'VDO',
    accent: Color(0xFF2DD4BF),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '24',
    name: 'Bắc Ninh',
    landmark: 'Thuyền đèn Quan họ',
    code: 'BNH',
    accent: Color(0xFFFCD34D),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '25',
    name: 'Phú Thọ',
    landmark: 'Đền Hùng',
    code: 'PTH',
    accent: Color(0xFFFBBF24),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '31',
    name: 'Hải Phòng',
    landmark: 'Vịnh Cát Bà',
    code: 'HPH',
    accent: Color(0xFF22D3EE),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '33',
    name: 'Hưng Yên',
    landmark: 'Đầm sen cổ tự',
    code: 'HYN',
    accent: Color(0xFFF9A8D4),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '37',
    name: 'Ninh Bình',
    landmark: 'Tràng An',
    code: 'NBH',
    accent: Color(0xFF5EEAD4),
    region: 'north',
  ),
  TravelPassportTheme(
    id: '38',
    name: 'Thanh Hóa',
    landmark: 'Ruộng bậc thang Pù Luông',
    code: 'THD',
    accent: Color(0xFFFDE047),
    region: 'central',
  ),
  TravelPassportTheme(
    id: '40',
    name: 'Nghệ An',
    landmark: 'Làng Sen hoàng hôn',
    code: 'VII',
    accent: Color(0xFFF9A8D4),
    region: 'central',
  ),
  TravelPassportTheme(
    id: '42',
    name: 'Hà Tĩnh',
    landmark: 'Dãy Hồng Lĩnh',
    code: 'HTH',
    accent: Color(0xFF93C5FD),
    region: 'central',
  ),
  // Miền Trung & Tây Nguyên
  TravelPassportTheme(
    id: '44',
    name: 'Quảng Trị',
    landmark: 'Cầu Hiền Lương',
    code: 'QTI',
    accent: Color(0xFFFCD34D),
    region: 'central',
  ),
  TravelPassportTheme(
    id: '46',
    name: 'Huế',
    landmark: 'Chùa Thiên Mụ · Sông Hương',
    code: 'HUI',
    accent: Color(0xFFC4B5FD),
    region: 'central',
  ),
  TravelPassportTheme(
    id: '48',
    name: 'Đà Nẵng',
    landmark: 'Cầu Rồng · Sông Hàn',
    code: 'DAD',
    accent: Color(0xFFFBBF24),
    region: 'central',
  ),
  TravelPassportTheme(
    id: '51',
    name: 'Quảng Ngãi',
    landmark: 'Vách đá Lý Sơn',
    code: 'VCL',
    accent: Color(0xFF7DD3FC),
    region: 'central',
  ),
  TravelPassportTheme(
    id: '52',
    name: 'Gia Lai',
    landmark: 'Biển Hồ Pleiku',
    code: 'PXU',
    accent: Color(0xFF93C5FD),
    region: 'central',
  ),
  TravelPassportTheme(
    id: '56',
    name: 'Khánh Hòa',
    landmark: 'Vịnh Nha Trang',
    code: 'CXR',
    accent: Color(0xFF38BDF8),
    region: 'central',
  ),
  TravelPassportTheme(
    id: '66',
    name: 'Đắk Lắk',
    landmark: 'Cao nguyên cà phê',
    code: 'BMV',
    accent: Color(0xFF6EE7B7),
    region: 'central',
  ),
  TravelPassportTheme(
    id: '68',
    name: 'Lâm Đồng',
    landmark: 'Rừng thông Đà Lạt',
    code: 'DLI',
    accent: Color(0xFFA5B4FC),
    region: 'central',
  ),
  TravelPassportTheme(
    id: '75',
    name: 'Đồng Nai',
    landmark: 'Hồ Trị An',
    code: 'DNI',
    accent: Color(0xFFFDBA74),
    region: 'south',
  ),
  // Miền Nam & Miền Tây
  TravelPassportTheme(
    id: '79',
    name: 'Hồ Chí Minh',
    landmark: 'Sông Sài Gòn · Landmark 81',
    code: 'SGN',
    accent: Color(0xFFFCD34D),
    region: 'south',
  ),
  TravelPassportTheme(
    id: '80',
    name: 'Tây Ninh',
    landmark: 'Núi Bà Đen',
    code: 'TNH',
    accent: Color(0xFFC4B5FD),
    region: 'south',
  ),
  TravelPassportTheme(
    id: '82',
    name: 'Đồng Tháp',
    landmark: 'Đầm sen Tràm Chim',
    code: 'DTH',
    accent: Color(0xFFF9A8D4),
    region: 'south',
  ),
  TravelPassportTheme(
    id: '86',
    name: 'Vĩnh Long',
    landmark: 'Rạch dừa miền Tây',
    code: 'VLG',
    accent: Color(0xFFFDBA74),
    region: 'south',
  ),
  TravelPassportTheme(
    id: '91',
    name: 'An Giang',
    landmark: 'Cánh đồng Tà Pạ',
    code: 'AGI',
    accent: Color(0xFFFDE047),
    region: 'south',
  ),
  TravelPassportTheme(
    id: '92',
    name: 'Cần Thơ',
    landmark: 'Chợ nổi Cái Răng',
    code: 'VCA',
    accent: Color(0xFFFBBF24),
    region: 'south',
  ),
  TravelPassportTheme(
    id: '96',
    name: 'Cà Mau',
    landmark: 'Mũi Cà Mau · Rừng đước',
    code: 'CAH',
    accent: Color(0xFF34D399),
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

const _kPassportThemeKey = 'soco.passport.theme';

Future<void> restorePassportTheme(Api api) async {
  if (api.isDemo) return;
  try {
    final saved = await api.storage.read(key: _kPassportThemeKey);
    if (saved != null && saved.isNotEmpty) {
      passportThemeNotifier.value = findTravelPassportTheme(saved).id;
    }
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
