import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';
import 'widgets.dart';

/// 04b Bản đồ SocCO (Quanh đây). Stylised map with sample pins until a real
/// map and nearby-people feed are plugged in (see MOBILE_DESIGN_GAPS.md).
class SocoMapView extends StatefulWidget {
  const SocoMapView({
    super.key,
    required this.api,
    required this.onBack,
    required this.onOpenList,
    this.onChat,
  });

  final Api api;
  final VoidCallback onBack;
  final VoidCallback onOpenList;
  final VoidCallback? onChat;

  @override
  State<SocoMapView> createState() => _SocoMapViewState();
}

class _Pin {
  const _Pin(this.name, this.label, this.dx, this.dy, this.kind);
  final String name;
  final String label;
  final double dx;
  final double dy;
  final String kind; // friend | trade
}

const _pins = [
  _Pin('Maya', 'Maya · 350m', .2, .3, 'friend'),
  _Pin('Alex Trần', 'Alex · 600m', .62, .43, 'friend'),
  _Pin('Minh Anh', 'Minh Anh', .86, .27, 'friend'),
  _Pin('MacBook', '18,5tr', .14, .6, 'trade'),
  _Pin('Cà phê', '2,45tr', .62, .72, 'trade'),
  _Pin('Planner', '480k', .82, .6, 'trade'),
];

class _SocoMapViewState extends State<SocoMapView> {
  String filter = 'all';
  _Pin selected = _pins[1];

  @override
  Widget build(BuildContext context) {
    final visible = _pins
        .where(
          (p) =>
              filter == 'all' ||
              (filter == 'friends' && p.kind == 'friend') ||
              (filter == 'trade' && p.kind == 'trade'),
        )
        .toList();
    return Stack(
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              children: [
                const Positioned.fill(
                  child: CustomPaint(painter: _MapPainter()),
                ),
                for (final p in visible)
                  Positioned(
                    left: p.dx * box.maxWidth - 28,
                    top: p.dy * box.maxHeight - 28,
                    child: GestureDetector(
                      key: ValueKey('map-pin-${p.name}'),
                      onTap: () => setState(() => selected = p),
                      child: _PinView(pin: p, active: p == selected),
                    ),
                  ),
                Positioned(
                  left: box.maxWidth * .5 - 9,
                  top: box.maxHeight * .5 - 9,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: socoBlue,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  children: [
                    _RoundButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Quay lại',
                      onTap: widget.onBack,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: socoLine),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.place_outlined,
                              size: 16,
                              color: socoBlue,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Bản đồ SocCO · Q.1',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: socoText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: socoLine),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.circle, size: 8, color: Color(0xFF16A34A)),
                          SizedBox(width: 5),
                          Text(
                            'Đang bật',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF047857),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    for (final f in [
                      ('all', 'Tất cả', Icons.explore_outlined),
                      (
                        'friends',
                        'Kết bạn (${_pins.where((p) => p.kind == 'friend').length})',
                        Icons.person_add_alt_1_outlined,
                      ),
                      (
                        'trade',
                        'Mua bán (${_pins.where((p) => p.kind == 'trade').length})',
                        Icons.storefront_outlined,
                      ),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: ValueKey('map-filter-${f.$1}'),
                          avatar: Icon(
                            f.$3,
                            size: 16,
                            color: filter == f.$1 ? Colors.white : socoBlue,
                          ),
                          label: Text(f.$2),
                          selected: filter == f.$1,
                          showCheckmark: false,
                          selectedColor: socoText,
                          backgroundColor: Colors.white,
                          shape: const StadiumBorder(
                            side: BorderSide(color: socoLine),
                          ),
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: filter == f.$1 ? Colors.white : socoText,
                          ),
                          onSelected: (_) => setState(() => filter = f.$1),
                        ),
                      ),
                  ],
                ),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _RoundButton(
                        key: const ValueKey('map-locate'),
                        icon: Icons.my_location_rounded,
                        tooltip: 'Vị trí của tôi',
                        onTap: () => setState(() => selected = _pins[1]),
                      ),
                      const SizedBox(height: 8),
                      _RoundButton(
                        key: const ValueKey('map-open-list'),
                        icon: Icons.tune_rounded,
                        tooltip: 'Danh sách & bộ lọc',
                        onTap: widget.onOpenList,
                      ),
                    ],
                  ),
                ),
              ),
              _bottomCard(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bottomCard() {
    final trade = selected.kind == 'trade';
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F0F172A),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD5DDF0),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              UserAvatar(
                name: selected.name,
                size: 48,
                fetchProfileImage: false,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            selected.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              color: socoText,
                            ),
                          ),
                        ),
                        if (!trade) ...[
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.verified_rounded,
                            size: 15,
                            color: socoBlue,
                          ),
                        ],
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEAF1FF),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            selected.label.contains('·')
                                ? selected.label.split('· ').last
                                : selected.label,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: socoBlue,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      trade
                          ? 'Sản phẩm gần bạn'
                          : 'Đang bật chia sẻ vị trí · 6 bạn chung',
                      style: const TextStyle(color: socoMuted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('map-chat'),
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: const StadiumBorder(),
                    side: const BorderSide(color: Color(0xFFD5DDF0)),
                  ),
                  onPressed:
                      widget.onChat ??
                      () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Nhắn làm quen qua bản đồ sắp có.'),
                        ),
                      ),
                  label: const Text('Nhắn làm quen'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('map-friend'),
                  icon: Icon(
                    trade
                        ? Icons.shopping_bag_outlined
                        : Icons.person_add_alt_1_rounded,
                    size: 17,
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Tính năng kết bạn qua bản đồ sắp có.'),
                    ),
                  ),
                  label: Text(trade ? 'Xem sản phẩm' : 'Kết bạn ngay'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    style: IconButton.styleFrom(
      backgroundColor: Colors.white,
      side: const BorderSide(color: socoLine),
      minimumSize: const Size.square(40),
    ),
    icon: Icon(icon, color: socoText, size: 20),
  );
}

class _PinView extends StatelessWidget {
  const _PinView({required this.pin, required this.active});

  final _Pin pin;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final trade = pin.kind == 'trade';
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: trade ? Colors.white : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: active ? socoBlue : socoLine),
      ),
      child: Text(
        pin.label,
        maxLines: 1,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: socoText,
        ),
      ),
    );
    if (trade) {
      return Container(
        padding: const EdgeInsets.fromLTRB(4, 4, 9, 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: active ? socoBlue : socoLine, width: 1.5),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1A0F172A),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: pin.name == 'Planner'
                    ? const Color(0xFF7C3AED)
                    : pin.name == 'MacBook'
                    ? socoBlue
                    : const Color(0xFFF59E0B),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.shopping_bag_outlined,
                size: 13,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              pin.label,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: socoText,
              ),
            ),
          ],
        ),
      );
    }
    final size = active ? 52.0 : 44.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              colors: [Color(0xFF2563EB), Color(0xFFD946EF), Color(0xFFF59E0B)],
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x290F172A),
                blurRadius: 8,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
            ),
            child: ClipOval(
              child: UserAvatar(
                name: pin.name,
                size: size - 9,
                fetchProfileImage: false,
              ),
            ),
          ),
        ),
        const SizedBox(height: 3),
        pill,
      ],
    );
  }
}

class _MapPainter extends CustomPainter {
  const _MapPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFEAF0F8),
    );
    final block = Paint()..color = const Color(0xFFDDE7F3);
    final park = Paint()..color = const Color(0xFFD5EBDD);
    final road = Paint()
      ..color = Colors.white
      ..strokeWidth = 10
      ..style = PaintingStyle.stroke;
    canvas.drawRect(
      Rect.fromLTWH(
        size.width * .05,
        size.height * .2,
        size.width * .28,
        size.height * .2,
      ),
      park,
    );
    canvas.drawRect(
      Rect.fromLTWH(
        size.width * .66,
        size.height * .55,
        size.width * .3,
        size.height * .14,
      ),
      block,
    );
    for (final y in [.18, .5, .8]) {
      canvas.drawLine(
        Offset(0, size.height * y),
        Offset(size.width, size.height * (y + .05)),
        road,
      );
    }
    for (final x in [.15, .5, .78]) {
      canvas.drawLine(
        Offset(size.width * x, 0),
        Offset(size.width * (x - .05), size.height),
        road,
      );
    }
    final center = Offset(size.width * .5, size.height * .5);
    final ring = Paint()
      ..color = socoBlue.withValues(alpha: .08)
      ..style = PaintingStyle.fill;
    final edge = Paint()
      ..color = socoBlue.withValues(alpha: .25)
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, size.width * .42, ring);
    canvas.drawCircle(center, size.width * .42, edge);
    canvas.drawCircle(center, size.width * .22, edge);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
