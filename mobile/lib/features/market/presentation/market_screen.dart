import 'package:flutter/material.dart';
import 'package:soco/presentation/soco_nav_clearance.dart';

import '../../../api.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sovo/sovo_button.dart';
import '../../../core/widgets/mobile_subtab_bar.dart';
import '../../../localization.dart';
import '../../../theme.dart';
import '../../../widgets.dart';

enum MarketSection { products, cart, orders, sell }

/// Lets the shell render the cart header (back, count, clear) in place of its
/// shared header while the cart section is open.
class MarketController extends ChangeNotifier {
  bool cartMode = false;
  int cartCount = 0;
  VoidCallback? back;
  VoidCallback? clear;

  void update(bool mode, int count) {
    if (mode == cartMode && count == cartCount) return;
    cartMode = mode;
    cartCount = count;
    notifyListeners();
  }
}

String formatMarketPrice(int amount, String unit) {
  final digits = amount.toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write('.');
    buf.write(digits[i]);
  }
  return unit.toUpperCase() == 'VND' ? '${buf.toString()}đ' : '$buf $unit';
}

class MarketScreen extends StatefulWidget {
  const MarketScreen({
    super.key,
    required this.api,
    this.query = '',
    this.initialSection = MarketSection.products,
    this.onOpenConversation,
    this.controller,
    this.sectionRequest,
    this.sectionRequestId = 0,
  });

  final MarketController? controller;
  final MarketSection? sectionRequest;
  final int sectionRequestId;
  final Api api;
  final String query;
  final MarketSection initialSection;
  final ValueChanged<Json>? onOpenConversation;

  @override
  State<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends State<MarketScreen> {
  static const _paymentNotice =
      'Chưa cấu hình phương thức thanh toán. Không thu tiền hoặc đặt đơn thật; chức năng đơn hiện dùng để kiểm thử.';
  static const _aiNotice =
      'Trợ lý AI đăng bán sẽ được tích hợp ở bước tiếp theo. Đây là biểu mẫu dự phòng để tạo bản nháp, chưa phải AI.';
  static const _categories = ['Tất cả', 'Công nghệ', 'Đời sống', 'Thiết kế'];

  late MarketSection section = widget.initialSection;
  String selectedCategory = 'Tất cả';
  String localQuery = '';
  String orderFilter = 'all';

  List<Json> products = [];
  List<Json> myProducts = [];
  List<Json> cart = [];
  List<Json> orders = [];
  final Set<int> selectedCartIds = {};

  bool loading = true;
  bool busy = false;
  bool _loadFailed = false;

  final titleController = TextEditingController();
  final descriptionController = TextEditingController();
  final priceController = TextEditingController();
  final unitController = TextEditingController(text: 'VND');
  int stockDraft = 1;

  @override
  void initState() {
    super.initState();
    widget.controller?.back = () =>
        setState(() => section = MarketSection.products);
    widget.controller?.clear = () {
      if (!busy) _clearCart();
    };
    _loadAll();
  }

  @override
  void didUpdateWidget(covariant MarketScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      setState(() {});
    }
    if (oldWidget.sectionRequestId != widget.sectionRequestId &&
        widget.sectionRequest != null) {
      setState(() => section = widget.sectionRequest!);
    }
  }

  @override
  void dispose() {
    widget.controller?.back = null;
    widget.controller?.clear = null;
    titleController.dispose();
    descriptionController.dispose();
    priceController.dispose();
    unitController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      loading = true;
      _loadFailed = false;
    });
    try {
      final results = await Future.wait([
        widget.api.request('GET', '/api/marketplace/products'),
        widget.api.request('GET', '/api/marketplace/cart'),
        widget.api.request('GET', '/api/marketplace/orders'),
        widget.api.request('GET', '/api/marketplace/products/mine'),
      ]);
      if (!mounted) return;
      final loadedCart = objects(object(results[1])['items']);
      setState(() {
        products = objects(object(results[0])['products']);
        cart = loadedCart;
        selectedCartIds
          ..clear()
          ..addAll(loadedCart.map((e) => (e['id'] as num).toInt()));
        orders = objects(object(results[2])['orders']);
        myProducts = objects(object(results[3])['products']);
        loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        loading = false;
        _loadFailed = true;
      });
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _toastLocalized(String key) {
    if (!mounted) return;
    _toast(tr(context, key));
  }

  Future<void> _addToCart(Json product, {int delta = 1}) async {
    final id = (product['id'] as num?)?.toInt();
    if (id == null || busy) return;
    final existing = cart.where((item) => item['id'] == id).firstOrNull;
    final nextQty = (((existing?['quantity'] as num?)?.toInt() ?? 0) + delta)
        .clamp(1, 99);
    setState(() => busy = true);
    try {
      await widget.api.request('PUT', '/api/marketplace/cart/$id', {
        'quantity': nextQty,
      });
      await _loadAll();
      _toast('Đã cập nhật giỏ hàng.');
    } catch (_) {
      _toastLocalized('market.actionAddFailed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _clearCart() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      for (final line in List<Json>.of(cart)) {
        await widget.api.request(
          'DELETE',
          '/api/marketplace/cart/${line['id']}',
        );
      }
      await _loadAll();
    } catch (_) {
      _toastLocalized('market.actionClearFailed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _updateCartQty(Json item, int nextQty) async {
    final id = (item['id'] as num?)?.toInt();
    if (id == null || busy) return;
    setState(() => busy = true);
    try {
      if (nextQty <= 0) {
        await widget.api.request('DELETE', '/api/marketplace/cart/$id');
      } else {
        await widget.api.request('PUT', '/api/marketplace/cart/$id', {
          'quantity': nextQty.clamp(1, 99),
        });
      }
      await _loadAll();
    } catch (_) {
      _toastLocalized('market.actionQuantityFailed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _checkoutSeller(int sellerId) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final key = 'soco_${sellerId}_${DateTime.now().millisecondsSinceEpoch}';
      await widget.api.request('POST', '/api/marketplace/orders', {
        'sellerId': sellerId,
        'idempotencyKey': key,
      });
      await _loadAll();
      if (!mounted) return;
      setState(() => section = MarketSection.orders);
      _toast('Đã tạo đơn kiểm thử (chưa thu tiền online).');
    } catch (_) {
      _toastLocalized('market.actionOrderUnconfirmed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _createDraft() async {
    final title = titleController.text.trim();
    final price = int.tryParse(
      priceController.text.replaceAll(RegExp(r'[^0-9]'), ''),
    );
    final unit = unitController.text.trim().toUpperCase();
    if (title.length < 2) {
      _toast('Nhập tên sản phẩm ít nhất 2 ký tự.');
      return;
    }
    if (price == null || price <= 0) {
      _toast('Nhập giá niêm yết lớn hơn 0.');
      return;
    }
    if (!RegExp(r'^[A-Z]{2,16}$').hasMatch(unit)) {
      _toast('Đơn vị giá phải từ 2-16 chữ cái in hoa (VD: VND).');
      return;
    }
    setState(() => busy = true);
    try {
      await widget.api.request('POST', '/api/marketplace/products', {
        'title': title,
        'description': descriptionController.text.trim(),
        'priceAmount': price,
        'priceUnit': unit,
        'stock': stockDraft,
      });
      titleController.clear();
      descriptionController.clear();
      priceController.clear();
      setState(() => stockDraft = 1);
      await _loadAll();
      _toast('Đã tạo bản nháp sản phẩm.');
    } catch (_) {
      _toastLocalized('market.actionDraftUnconfirmed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _publishDraft(int id) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.api.request('POST', '/api/marketplace/products/$id/publish');
      await _loadAll();
      _toast('Đã đăng bán sản phẩm lên Chợ Sovo.');
    } catch (_) {
      _toastLocalized('market.actionPublishUnconfirmed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _openChatWithSeller(Json productOrOrder) async {
    final username = productOrOrder['sellerUsername']?.toString() ?? '';
    if (username.isEmpty || widget.onOpenConversation == null) {
      _toast('Đã mở hộp thoại liên hệ người bán.');
      return;
    }
    try {
      final room = object(
        await widget.api.request('POST', '/api/conversations/direct', {
          'username': username,
        }),
      );
      widget.onOpenConversation?.call(room);
    } catch (_) {
      _toastLocalized('market.actionChatFailed');
    }
  }

  int get _cartCount => cart.fold<int>(
    0,
    (sum, e) => sum + ((e['quantity'] as num?)?.toInt() ?? 1),
  );

  List<Json> get _filteredProducts {
    final q = (localQuery.isNotEmpty ? localQuery : widget.query)
        .trim()
        .toLowerCase();
    return products.where((item) {
      final matchCat =
          !widget.api.isDemo ||
          selectedCategory == 'Tất cả' ||
          item['category'] == selectedCategory;
      final matchQ =
          q.isEmpty ||
          item['title'].toString().toLowerCase().contains(q) ||
          item['description'].toString().toLowerCase().contains(q);
      return matchCat && matchQ;
    }).toList();
  }

  Widget _noticeBanner({
    required IconData icon,
    required String text,
    Color? bg,
    Color? border,
    Color? fg,
  }) {
    // Defaults to a warning notice.
    final c = context.sovo;
    bg ??= c.tint(c.warning);
    border ??= c.warning.withValues(alpha: .4);
    fg ??= c.onTint(c.warning);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(icon, size: 17, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: fg,
                fontSize: 12,
                height: 1.38,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Cart and orders live on their own page (opened from the header cart
  /// button), so the market tab bar only carries browsing and selling.
  Widget _subNav() {
    final inactive = context.sovo.text2;
    final selected = context.sovo.accent;
    final inCart =
        section == MarketSection.cart || section == MarketSection.orders;
    final tabs = inCart
        ? [
            (MarketSection.cart, LucideIcons.shoppingCart, 'Giỏ ($_cartCount)'),
            (MarketSection.orders, LucideIcons.receiptText, 'Đơn hàng'),
          ]
        : [
            (MarketSection.products, LucideIcons.shoppingBag, 'Sản phẩm'),
            (MarketSection.sell, LucideIcons.circlePlus, 'Bán hàng'),
          ];
    if (MediaQuery.sizeOf(context).width <= 760) {
      return MobileSubtabBar(
        key: const ValueKey('market-sub-nav'),
        labels: [for (final item in tabs) item.$3],
        tabKeys: [
          for (final item in tabs) ValueKey('market-tab-${item.$1.name}'),
        ],
        selectedIndex: tabs.indexWhere((item) => item.$1 == section),
        onSelected: (i) => setState(() => section = tabs[i].$1),
      );
    }
    return Container(
      key: const ValueKey('market-sub-nav'),
      margin: const EdgeInsets.fromLTRB(20, 10, 20, 8),
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: context.sovo.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: context.sovo.line),
      ),
      child: Row(
        children: [
          for (final item in tabs)
            Expanded(
              child: InkWell(
                key: ValueKey('market-tab-${item.$1.name}'),
                onTap: () => setState(() => section = item.$1),
                borderRadius: BorderRadius.circular(20),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(
                    vertical: 11,
                    horizontal: 4,
                  ),
                  decoration: BoxDecoration(
                    color: section == item.$1
                        ? (context.sovo.surface2)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AppIcon(
                        item.$2,
                        size: 16,
                        color: section == item.$1 ? selected : inactive,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          item.$3,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: section == item.$1 ? selected : inactive,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildProductsView() {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = theme.colorScheme;
    final line = context.sovo.line;
    final items = _filteredProducts;
    return ListView(
      key: const ValueKey('market-products-list'),
      // With a cart the checkout bar below already clears the dock.
      padding: EdgeInsets.fromLTRB(
        20,
        6,
        20,
        cart.isEmpty ? SocoNavClearance.of(context) : 16,
      ),
      children: [
        // Phones search from the header Search icon (shell query).
        if (MediaQuery.sizeOf(context).width > 760)
          SizedBox(
            height: 48,
            child: TextField(
              key: const ValueKey('market-local-search'),
              onChanged: (value) => setState(() => localQuery = value),
              style: TextStyle(fontSize: 13.5),
              decoration: InputDecoration(
                hintText: tr(context, 'market.searchHint'),
                hintStyle: TextStyle(fontSize: 13.5, color: context.sovo.text2),
                prefixIcon: AppIcon(
                  LucideIcons.search,
                  size: 18,
                  color: dark ? colors.onSurfaceVariant : context.sovo.text2,
                ),
                isDense: true,
                filled: true,
                fillColor: context.sovo.surface,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide(color: line),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide(color: line),
                ),
              ),
            ),
          ),
        if (widget.api.isDemo) ...[
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final cat in _categories)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(cat),
                      showCheckmark: false,
                      selected: selectedCategory == cat,
                      onSelected: (_) => setState(() => selectedCategory = cat),
                      selectedColor: dark
                          ? colors.primary
                          : context.sovo.primary,
                      labelStyle: TextStyle(
                        color: selectedCategory == cat
                            ? context.sovo.onPrimary
                            : context.sovo.text,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                      backgroundColor: context.sovo.surface,
                      side: BorderSide(
                        color: selectedCategory == cat
                            ? (dark ? colors.primary : context.sovo.primary)
                            : line,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text(
            tr(context, 'market.productsHeading'),
            key: const ValueKey('market-products-heading'),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: context.sovo.text,
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          EmptyState(
            icon: LucideIcons.store,
            title: tr(context, 'market.catalogNoMatch'),
            description: tr(
              context,
              widget.api.isDemo
                  ? 'market.catalogEmptyDemoHint'
                  : 'market.catalogEmptySearchHint',
            ),
          )
        else
          _MarketProductGrid(
            count: items.length,
            itemBuilder: (context, idx) {
              final item = items[idx];
              final price = formatMarketPrice(
                (item['priceAmount'] as num?)?.toInt() ?? 0,
                item['priceUnit']?.toString() ?? 'VND',
              );
              return _ProductCard(
                product: item,
                showSamplePhoto: widget.api.isDemo,
                formattedPrice: price,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MarketProductDetailScreen(
                      api: widget.api,
                      product: item,
                      allProducts: products,
                      onAddToCart: () => _addToCart(item),
                      onBuyNow: () async {
                        await _addToCart(item);
                        if (!context.mounted) return;
                        Navigator.of(context).pop();
                        setState(() => section = MarketSection.cart);
                      },
                      onChatSeller: () => _openChatWithSeller(item),
                    ),
                  ),
                ),
                onQuickCart: () => _addToCart(item),
              );
            },
          ),
      ],
    );
  }

  Widget _transactionThumbnail(Json item) {
    final placeholder = Semantics(
      key: const ValueKey('market-item-photo-placeholder'),
      label: tr(context, 'market.photoUnavailable'),
      child: ColoredBox(
        color: context.sovo.primarySoft,
        child: AppIcon(LucideIcons.shoppingBag, color: context.sovo.accent),
      ),
    );
    if (!widget.api.isDemo) return placeholder;
    final index = ((item['id'] as num?)?.toInt() ?? 0).abs() % 6 + 1;
    return Image.asset(
      'assets/market-$index.png',
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
    );
  }

  Widget _buildCartView() {
    final grouped = <int, List<Json>>{};
    for (final line in cart) {
      final sid = (line['sellerId'] as num?)?.toInt() ?? 0;
      grouped.putIfAbsent(sid, () => []).add(line);
    }
    var selectedTotal = 0;
    var selectedQty = 0;
    for (final line in cart) {
      final id = (line['id'] as num?)?.toInt() ?? -1;
      if (!selectedCartIds.contains(id)) continue;
      final qty = (line['quantity'] as num?)?.toInt() ?? 1;
      selectedQty += qty;
      selectedTotal += ((line['priceAmount'] as num?)?.toInt() ?? 0) * qty;
    }
    final checkoutSeller = grouped.entries
        .where(
          (e) => e.value.any(
            (l) => selectedCartIds.contains((l['id'] as num?)?.toInt()),
          ),
        )
        .map((e) => e.key)
        .firstOrNull;
    final list = ListView(
      key: const ValueKey('market-cart-list'),
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
      children: [
        _noticeBanner(icon: LucideIcons.info, text: _paymentNotice),
        const SizedBox(height: 12),
        if (cart.isEmpty)
          EmptyState(
            icon: LucideIcons.shoppingCart,
            title: 'Giỏ hàng đang trống',
            description: 'Thêm sản phẩm từ Chợ Sovo để tạo đơn kiểm thử.',
            action: FilledButton(
              onPressed: () => setState(() => section = MarketSection.products),
              child: Text(tr(context, 'market.viewProducts')),
            ),
          )
        else ...[
          for (final entry in grouped.entries)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: context.sovo.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: context.sovo.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Checkbox(
                        value: entry.value.every(
                          (l) => selectedCartIds.contains(
                            (l['id'] as num?)?.toInt(),
                          ),
                        ),
                        onChanged: (checked) => setState(() {
                          for (final l in entry.value) {
                            final id = (l['id'] as num?)?.toInt();
                            if (id == null) continue;
                            checked == true
                                ? selectedCartIds.add(id)
                                : selectedCartIds.remove(id);
                          }
                        }),
                      ),
                      AppIcon(
                        LucideIcons.store,
                        size: 18,
                        color: context.sovo.accent,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          entry.value.first['sellerName']?.toString() ??
                              'Gian hàng #${entry.key}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: context.sovo.text,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _openChatWithSeller(entry.value.first),
                        child: Text(tr(context, 'market.messageShop')),
                      ),
                    ],
                  ),
                  const Divider(height: 12),
                  for (final line in entry.value)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Checkbox(
                            value: selectedCartIds.contains(
                              (line['id'] as num?)?.toInt(),
                            ),
                            onChanged: (checked) {
                              final id = (line['id'] as num?)?.toInt();
                              if (id == null) return;
                              setState(() {
                                if (checked == true) {
                                  selectedCartIds.add(id);
                                } else {
                                  selectedCartIds.remove(id);
                                }
                              });
                            },
                          ),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 52,
                              height: 52,
                              child: _transactionThumbnail(line),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  line['title']?.toString() ?? '',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: context.sovo.text,
                                  ),
                                ),
                                if (line['variant'] != null)
                                  Text(
                                    line['variant'].toString(),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: context.sovo.text2,
                                    ),
                                  ),
                                const SizedBox(height: 3),
                                Text(
                                  formatMarketPrice(
                                    (line['priceAmount'] as num?)?.toInt() ?? 0,
                                    line['priceUnit']?.toString() ?? 'VND',
                                  ),
                                  style: TextStyle(
                                    color: context.sovo.accent,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _QtyStepper(
                            value: (line['quantity'] as num?)?.toInt() ?? 1,
                            busy: busy,
                            onChanged: (next) => _updateCartQty(line, next),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.sovo.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.sovo.line),
            ),
            child: Column(
              children: [
                _summaryRow(
                  'Tạm tính ($selectedQty sản phẩm)',
                  formatMarketPrice(selectedTotal, 'VND'),
                ),
                const SizedBox(height: 6),
                _summaryRow('Đơn vị hiển thị', 'VND (không thu tiền online)'),
                const Divider(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      tr(context, 'market.totalListed'),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: context.sovo.text,
                      ),
                    ),
                    Text(
                      formatMarketPrice(selectedTotal, 'VND'),
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                        color: context.sovo.accent,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
    if (cart.isEmpty) return list;
    return Column(
      children: [
        Expanded(child: list),
        Container(
          margin: EdgeInsets.only(bottom: SocoNavClearance.dockOf(context)),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: context.sovo.surface,
            border: Border(top: BorderSide(color: context.sovo.line)),
          ),
          child: Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tr(context, 'market.totalListed'),
                    style: TextStyle(fontSize: 11, color: context.sovo.text2),
                  ),
                  Text(
                    formatMarketPrice(selectedTotal, 'VND'),
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: context.sovo.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: FilledButton(
                  key: ValueKey('market-checkout-${checkoutSeller ?? 0}'),
                  onPressed: busy || checkoutSeller == null
                      ? null
                      : () => _checkoutSeller(checkoutSeller),
                  child: Text('Tạo đơn hàng ($selectedQty)'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryRow(String label, String value) => Row(
    children: [
      Expanded(
        flex: 3,
        child: Text(
          label,
          style: TextStyle(color: context.sovo.text2, fontSize: 12.5),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        flex: 2,
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: TextStyle(
            color: context.sovo.text,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ],
  );

  Widget _buildOrdersView() {
    const filters = [
      ('all', 'Tất cả'),
      ('pending', 'Chờ xác nhận'),
      ('shipping', 'Đang giao'),
      ('completed', 'Hoàn tất'),
    ];
    final visible = orders.where((o) {
      final status = o['status']?.toString() ?? '';
      return switch (orderFilter) {
        'pending' =>
          status == 'awaiting_payment_configuration' || status == 'pending',
        'shipping' => status == 'shipping',
        'completed' => status == 'completed',
        _ => true,
      };
    }).toList();
    return ListView(
      key: const ValueKey('market-orders-list'),
      padding: EdgeInsets.fromLTRB(14, 4, 14, SocoNavClearance.of(context)),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final f in filters)
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.zero,
                labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                showCheckmark: false,
                label: Text(f.$2),
                selected: orderFilter == f.$1,
                onSelected: (_) => setState(() => orderFilter = f.$1),
                selectedColor: context.sovo.primary,
                labelStyle: TextStyle(
                  color: orderFilter == f.$1
                      ? context.sovo.onPrimary
                      : context.sovo.text,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
                backgroundColor: context.sovo.surface,
                side: BorderSide(
                  color: orderFilter == f.$1
                      ? context.sovo.primary
                      : context.sovo.line,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          EmptyState(
            icon: LucideIcons.receiptText,
            title: 'Chưa có đơn hàng nào',
            description:
                'Tạo đơn từ Giỏ hàng để theo dõi hành trình giao nhận.',
            action: SovoButton(
              key: const ValueKey('market-orders-empty-cart'),
              label: tr(context, 'market.cart'),
              icon: LucideIcons.shoppingCart,
              variant: SovoButtonVariant.secondary,
              onPressed: () => setState(() => section = MarketSection.cart),
            ),
          )
        else
          for (final order in visible) _orderCard(order),
      ],
    );
  }

  Widget _orderCard(Json order) {
    final status = order['status']?.toString() ?? '';
    final isShipping = status == 'shipping';
    final isCompleted = status == 'completed';
    final (badgeText, badgeBg, badgeFg) = isShipping
        ? ('Đang giao', context.sovo.primarySoft, context.sovo.primary)
        : isCompleted
        ? (
            'Hoàn tất',
            context.sovo.tint(context.sovo.success),
            context.sovo.onTint(context.sovo.success),
          )
        : (
            'Chờ xác nhận',
            context.sovo.tint(context.sovo.warning),
            context.sovo.onTint(context.sovo.warning),
          );
    final price = formatMarketPrice(
      (order['amountTotal'] as num?)?.toInt() ?? 0,
      order['priceUnit']?.toString() ?? 'VND',
    );
    return Container(
      key: ValueKey('market-order-${order['id']}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.sovo.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.sovo.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              UserAvatar(
                name: order['sellerName']?.toString() ?? '',
                size: 24,
                fetchProfileImage: false,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${order['sellerName'] ?? 'Gian hàng #${order['sellerId']}'} · #SC-${order['id']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: context.sovo.text,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    color: badgeFg,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: _transactionThumbnail(order),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order['title']?.toString() ?? 'Đơn hàng Chợ Sovo',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: context.sovo.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'SL: ${order['quantity'] ?? 1} · ${isShipping ? 'Giao nội thành Q.1' : 'Đặt giữ kiểm thử'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: context.sovo.text2, fontSize: 12),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      price,
                      style: TextStyle(
                        color: context.sovo.accent,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (isShipping) ...[
            const SizedBox(height: 10),
            InkWell(
              key: ValueKey('order-track-${order['id']}'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => MarketOrderTrackingScreen(
                    order: order,
                    onChatSeller: () => _openChatWithSeller(order),
                  ),
                ),
              ),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: context.sovo.tint(context.sovo.info),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: context.sovo.info.withValues(alpha: .25),
                  ),
                ),
                child: Row(
                  children: [
                    AppIcon(
                      LucideIcons.truck,
                      size: 16,
                      color: context.sovo.info,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isShipping
                            ? 'Shipper cách bạn 1,2 km · Xem hành trình'
                            : isCompleted
                            ? 'Đã giao thành công · Xem chi tiết hành trình'
                            : 'Xem tiến độ & hành trình đơn hàng',
                        style: TextStyle(
                          color: context.sovo.onTint(context.sovo.info),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    AppIcon(
                      LucideIcons.chevronRight,
                      size: 16,
                      color: context.sovo.onTint(context.sovo.info),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: context.sovo.surface2,
                    foregroundColor: context.sovo.text,
                  ),
                  onPressed: () => _openChatWithSeller(order),
                  child: Text(isCompleted ? 'Mua lại' : 'Nhắn shop'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  style: isCompleted || isShipping
                      ? null
                      : FilledButton.styleFrom(
                          backgroundColor: context.sovo.surface,
                          foregroundColor: context.sovo.text2,
                          side: BorderSide(color: context.sovo.line),
                        ),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => MarketOrderTrackingScreen(
                        order: order,
                        onChatSeller: () => _openChatWithSeller(order),
                      ),
                    ),
                  ),
                  child: Text(
                    isCompleted
                        ? 'Đánh giá ★'
                        : isShipping
                        ? 'Đã nhận hàng'
                        : 'Hủy đơn',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSellView() {
    return ListView(
      key: const ValueKey('market-sell-view'),
      padding: EdgeInsets.fromLTRB(14, 4, 14, SocoNavClearance.of(context)),
      children: [
        _noticeBanner(icon: LucideIcons.info, text: _paymentNotice),
        const SizedBox(height: 10),
        _noticeBanner(
          icon: LucideIcons.sparkles,
          text: _aiNotice,
          bg: context.sovo.primarySoft,
          border: context.sovo.primary.withValues(alpha: .25),
          fg: context.sovo.primary,
        ),
        const SizedBox(height: 12),
        if (widget.api.isDemo)
          SizedBox(
            height: 78,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  InkWell(
                    key: const ValueKey('sell-add-photo'),
                    onTap: () => _toast('Chọn ảnh/video sẽ có ở bản sau.'),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: 78,
                      decoration: BoxDecoration(
                        color: context.sovo.primarySoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: context.sovo.primary),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AppIcon(
                            LucideIcons.images,
                            size: 24,
                            color: context.sovo.accent,
                          ),
                          SizedBox(height: 4),
                          Text(
                            tr(context, 'market.media'),
                            style: TextStyle(
                              fontSize: 11,
                              color: context.sovo.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  for (final i in [1, 2, 3])
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.asset(
                          'assets/market-$i.png',
                          width: 78,
                          height: 78,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              const SizedBox(width: 78, height: 78),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          )
        else
          Text(
            tr(context, 'market.draftUploadsUnavailable'),
            style: TextStyle(color: context.sovo.text2),
          ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.sovo.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: context.sovo.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(context, 'market.productName'),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: context.sovo.text,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('sell-title'),
                controller: titleController,
                decoration: InputDecoration(
                  hintText: tr(context, 'market.productNameHint'),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                tr(context, 'market.description'),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: context.sovo.text,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('sell-description'),
                controller: descriptionController,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: tr(context, 'market.descriptionHint'),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(context, 'market.listedPrice'),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                            color: context.sovo.text,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          key: const ValueKey('sell-price'),
                          controller: priceController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(hintText: '250000'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(context, 'market.priceUnit'),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                            color: context.sovo.text,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          key: const ValueKey('sell-unit'),
                          controller: unitController,
                          textCapitalization: TextCapitalization.characters,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(context, 'market.quantity'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                          color: context.sovo.text,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _QtyStepper(
                        value: stockDraft,
                        busy: busy,
                        min: 1,
                        onChanged: (next) => setState(() => stockDraft = next),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                tr(context, 'market.priceUnitNote'),
                style: TextStyle(color: context.sovo.text2, fontSize: 11.5),
              ),
              const SizedBox(height: 14),
              FilledButton(
                key: const ValueKey('sell-create-draft'),
                onPressed: busy ? null : _createDraft,
                child: Text(tr(context, 'market.createDraft')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.sovo.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: context.sovo.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Danh sách sản phẩm của tôi (${myProducts.length})',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: context.sovo.text,
                ),
              ),
              const SizedBox(height: 10),
              if (myProducts.isEmpty)
                Text(
                  tr(context, 'market.noProducts'),
                  style: TextStyle(color: context.sovo.text2, fontSize: 12.5),
                )
              else
                for (final item in myProducts)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: context.sovo.bg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: context.sovo.line),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item['title']?.toString() ?? '',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: context.sovo.text,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${formatMarketPrice((item['priceAmount'] as num?)?.toInt() ?? 0, item['priceUnit']?.toString() ?? 'VND')} · Kho: ${item['stock'] ?? 0}',
                                style: TextStyle(
                                  color: context.sovo.text2,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (item['status'] == 'draft')
                          FilledButton.tonal(
                            onPressed: busy
                                ? null
                                : () => _publishDraft(
                                    (item['id'] as num).toInt(),
                                  ),
                            child: Text(tr(context, 'market.publish')),
                          )
                        else
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: context.sovo.tint(context.sovo.success),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              tr(context, 'market.onSale'),
                              style: TextStyle(
                                color: context.sovo.onTint(
                                  context.sovo.success,
                                ),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final cartMode = controller != null && section == MarketSection.cart;
    if (controller != null) {
      final count = cart.length;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => controller.update(cartMode, count),
      );
    }
    return ColoredBox(
      color: context.sovo.bg,
      child: Column(
        children: [
          if (!cartMode && controller == null && section == MarketSection.cart)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 20, 0),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('market-cart-back'),
                    tooltip: tr(context, 'common.back'),
                    onPressed: () =>
                        setState(() => section = MarketSection.products),
                    icon: AppIcon(
                      LucideIcons.arrowLeft,
                      color: context.sovo.text,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Giỏ hàng (${cart.length})',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 22,
                        color: context.sovo.text,
                      ),
                    ),
                  ),
                  if (cart.isNotEmpty)
                    TextButton(
                      key: const ValueKey('market-cart-clear'),
                      onPressed: busy ? null : _clearCart,
                      child: Text(tr(context, 'market.clearSelection')),
                    ),
                ],
              ),
            ),
          if (!cartMode && section == MarketSection.orders)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 20, 0),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('market-orders-back'),
                    tooltip: tr(context, 'common.back'),
                    onPressed: () =>
                        setState(() => section = MarketSection.products),
                    icon: AppIcon(
                      LucideIcons.arrowLeft,
                      color: context.sovo.text,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      tr(context, 'market.orders'),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 22,
                        color: context.sovo.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          _subNav(),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : _loadFailed
                ? EmptyState(
                    icon: LucideIcons.cloudOff,
                    title: tr(context, 'market.catalogInterrupted'),
                    description: tr(context, 'market.catalogUnavailable'),
                    action: FilledButton(
                      onPressed: _loadAll,
                      child: Text(tr(context, 'market.retryCatalog')),
                    ),
                  )
                : switch (section) {
                    MarketSection.products => _buildProductsView(),
                    MarketSection.cart => _buildCartView(),
                    MarketSection.orders => _buildOrdersView(),
                    MarketSection.sell => _buildSellView(),
                  },
          ),
        ],
      ),
    );
  }
}

const _marketDetailActions = <String, (String, String, String)>{
  'vi': ('Xem trang', 'Nhắn shop', 'Đặt mua ngay'),
  'en': ('View shop', 'Message seller', 'Buy now'),
  'zh': ('查看店铺', '联系卖家', '立即购买'),
  'ja': ('ショップを見る', '出品者に連絡', '今すぐ購入'),
  'ko': ('상점 보기', '판매자에게 메시지', '지금 구매'),
};
String _marketSellerLabel(BuildContext context, Json product) {
  final name = product['sellerName']?.toString().trim() ?? '';
  if (name.isNotEmpty) return name;
  const labels = <String, String>{
    'vi': 'Gian hàng',
    'en': 'Shop',
    'zh': '店铺',
    'ja': 'ショップ',
    'ko': '상점',
  };
  final label = labels[UiTranslations.localeOf(context)] ?? labels['en']!;
  final id = product['sellerId'];
  return id is int && id > 0 ? '$label #$id' : label;
}

bool _marketUsesNaturalCardHeight(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(15) > 15;

class _MarketProductGrid extends StatelessWidget {
  const _MarketProductGrid({
    required this.count,
    required this.itemBuilder,
    this.seller = false,
  });

  final int count;
  final IndexedWidgetBuilder itemBuilder;
  final bool seller;

  @override
  Widget build(BuildContext context) {
    if (!_marketUsesNaturalCardHeight(context)) {
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: count,
        gridDelegate: seller
            ? const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: .68,
              )
            : const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 240,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                mainAxisExtent: 248,
              ),
        itemBuilder: itemBuilder,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        final columns = seller
            ? 2
            : (constraints.maxWidth / 252).ceil().clamp(1, count);
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < count; i++)
              SizedBox(width: width, child: itemBuilder(context, i)),
          ],
        );
      },
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.showSamplePhoto,
    required this.formattedPrice,
    required this.onTap,
    required this.onQuickCart,
  });

  final Json product;
  final bool showSamplePhoto;
  final String formattedPrice;
  final VoidCallback onTap;
  final VoidCallback onQuickCart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = theme.colorScheme;
    final accent = dark ? colors.secondary : context.sovo.primary;
    final muted = dark ? colors.onSurfaceVariant : context.sovo.text2;
    final imageIndex = ((product['id'] as num?)?.toInt() ?? 0).abs() % 6 + 1;
    final natural = _marketUsesNaturalCardHeight(context);
    final sellerLabel = _marketSellerLabel(context, product);
    final details = Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: Column(
        mainAxisSize: natural ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            formattedPrice,
            maxLines: natural ? null : 1,
            overflow: natural ? null : TextOverflow.ellipsis,
            style: TextStyle(
              color: accent,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            product['title']?.toString() ?? '',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
              color: context.sovo.text,
            ),
          ),
          if (natural) const SizedBox(height: 8) else const Spacer(),
          Row(
            children: [
              UserAvatar(name: sellerLabel, size: 18, fetchProfileImage: false),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  sellerLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        key: ValueKey("market-card-surface-${product['id']}"),
        decoration: BoxDecoration(
          color: context.sovo.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: context.sovo.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                Container(
                  height: 132,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: dark ? colors.surfaceContainer : null,
                    gradient: dark
                        ? null
                        : LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              context.sovo.primarySoft,
                              context.sovo.tint(context.sovo.secondary),
                            ],
                          ),
                  ),
                  child: showSamplePhoto
                      ? Image.asset(
                          'assets/market-$imageIndex.png',
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Center(
                            child: AppIcon(
                              LucideIcons.shoppingBag,
                              size: 36,
                              color: accent,
                            ),
                          ),
                        )
                      : Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              tr(context, 'market.photoUnavailable'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: muted, fontSize: 12),
                            ),
                          ),
                        ),
                ),
                Positioned(
                  top: 1,
                  right: 1,
                  child: Tooltip(
                    message: tr(context, 'market.addToCart'),
                    child: InkWell(
                      key: ValueKey('market-card-cart-${product['id']}'),
                      onTap: onQuickCart,
                      customBorder: const CircleBorder(),
                      child: SizedBox.square(
                        dimension: 44,
                        child: Center(
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: context.sovo.surface,
                              shape: BoxShape.circle,
                            ),
                            child: AppIcon(
                              LucideIcons.shoppingCart,
                              size: 16,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (natural) details else Expanded(child: details),
          ],
        ),
      ),
    );
  }
}

class _QtyStepper extends StatelessWidget {
  const _QtyStepper({
    required this.value,
    required this.onChanged,
    this.busy = false,
    this.min = 0,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final bool busy;
  final int min;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.sovo.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.sovo.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: tr(context, 'market.decreaseQuantity'),
            child: InkWell(
              onTap: busy || value <= min ? null : () => onChanged(value - 1),
              borderRadius: BorderRadius.circular(10),
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: AppIcon(LucideIcons.minus, size: 15),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '$value',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
          ),
          Tooltip(
            message: tr(context, 'market.increaseQuantity'),
            child: InkWell(
              onTap: busy ? null : () => onChanged(value + 1),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: EdgeInsets.all(6),
                child: AppIcon(
                  LucideIcons.plus,
                  size: 15,
                  color: context.sovo.accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 10b Market — Chi tiết sản phẩm
class MarketProductDetailScreen extends StatelessWidget {
  const MarketProductDetailScreen({
    super.key,
    required this.api,
    required this.product,
    required this.allProducts,
    required this.onAddToCart,
    required this.onBuyNow,
    required this.onChatSeller,
  }) : readOnly = false;

  const MarketProductDetailScreen.readOnly({
    super.key,
    required this.api,
    required this.product,
  }) : allProducts = const [],
       onAddToCart = null,
       onBuyNow = null,
       onChatSeller = null,
       readOnly = true;

  final Api api;
  final Json product;
  final List<Json> allProducts;
  final VoidCallback? onAddToCart;
  final VoidCallback? onBuyNow;
  final VoidCallback? onChatSeller;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = theme.colorScheme;
    final surface = context.sovo.surface;
    final line = context.sovo.line;
    final ink = context.sovo.text;
    final muted = dark ? colors.onSurfaceVariant : context.sovo.text2;
    final accent = dark ? colors.secondary : context.sovo.primary;
    final demo = api.isDemo;
    final stock = product['stock'];
    final sellerName = _marketSellerLabel(context, product);
    final sellerUsername = product['sellerUsername']?.toString() ?? '';
    final price = formatMarketPrice(
      (product['priceAmount'] as num?)?.toInt() ?? 0,
      product['priceUnit']?.toString() ?? 'VND',
    );
    final noPhoto = ColoredBox(
      key: const ValueKey('market-detail-photo-placeholder'),
      color: dark ? colors.surfaceContainer : context.sovo.primarySoft,
      child: Center(
        child: Text(
          tr(context, 'market.photoUnavailable'),
          textAlign: TextAlign.center,
          style: TextStyle(color: muted),
        ),
      ),
    );
    // The demo hero already draws its share and heart decorations.
    Widget circle(
      IconData icon,
      VoidCallback? onTap, {
      String? tooltip,
      bool visible = false,
    }) => IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: visible ? surface : Colors.transparent,
      ),
      icon: AppIcon(icon, size: 20, color: visible ? ink : Colors.transparent),
    );
    final stackActions =
        _marketUsesNaturalCardHeight(context) &&
        MediaQuery.sizeOf(context).width <= 480;
    final (shopLabel, chatLabel, buyLabel) =
        _marketDetailActions[UiTranslations.localeOf(context)] ??
        _marketDetailActions['en']!;
    Widget cartAction() => IconButton(
      key: const ValueKey('detail-add-cart'),
      tooltip: tr(context, 'market.addToCart'),
      onPressed: onAddToCart,
      icon: const AppIcon(LucideIcons.shoppingCart),
    );
    Widget chatAction() =>
        OutlinedButton(onPressed: onChatSeller, child: Text(chatLabel));
    Widget buyAction() =>
        FilledButton(onPressed: onBuyNow, child: Text(buyLabel));
    Widget sellerButton() => OutlinedButton(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MarketShopScreen(
            api: api,
            sellerName: sellerName,
            sellerUsername: sellerUsername,
            sellerId: (product['sellerId'] as num?)?.toInt() ?? 0,
            products: allProducts
                .where((p) => p['sellerId'] == product['sellerId'])
                .toList(),
            onChatSeller: onChatSeller,
          ),
        ),
      ),
      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
      child: Text(shopLabel, style: const TextStyle(fontSize: 12)),
    );
    return Scaffold(
      key: const ValueKey('market-detail-canvas'),
      backgroundColor: context.sovo.isDark
          ? context.sovo.bg
          : context.sovo.surface,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          SizedBox(
            height: 300,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (demo)
                  Image.asset(
                    'assets/market-detail-hero.png',
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => noPhoto,
                  )
                else
                  noPhoto,
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 40, 12, 0),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Row(
                        children: [
                          circle(
                            LucideIcons.arrowLeft,
                            () => Navigator.of(context).maybePop(),
                            tooltip: tr(context, 'ui.back'),
                            visible: true,
                          ),
                          if (demo) ...[
                            const Spacer(),
                            circle(
                              LucideIcons.share2,
                              null,
                              tooltip: tr(context, 'ui.share'),
                            ),
                            const SizedBox(width: 8),
                            circle(
                              LucideIcons.heart,
                              null,
                              tooltip: tr(context, 'ui.favorite'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        price,
                        style: TextStyle(
                          color: accent,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    if (demo)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: context.sovo.tint(context.sovo.success),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          tr(context, 'market.condition'),
                          style: TextStyle(
                            color: context.sovo.onTint(context.sovo.success),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  product['title']?.toString() ?? '',
                  style: TextStyle(
                    color: dark ? ink : context.sovo.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 8),
                if (demo)
                  Text(
                    tr(context, 'market.demoLocation'),
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                const SizedBox(height: 14),
                Container(
                  key: const ValueKey('market-detail-seller-surface'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          UserAvatar(
                            name: sellerName,
                            username: sellerUsername.isEmpty
                                ? null
                                : sellerUsername,
                            size: 44,
                            fetchProfileImage: !api.isDemo,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  sellerName,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: ink,
                                  ),
                                ),
                                if (demo) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    '4,9 ★ (34 đánh giá) · 98% phản hồi',
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (!readOnly && !stackActions) sellerButton(),
                        ],
                      ),
                      if (!readOnly && stackActions) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: sellerButton(),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  product['description']?.toString().isNotEmpty == true
                      ? product['description'].toString()
                      : 'Sản phẩm được niêm yết trên Chợ Sovo.',
                  style: TextStyle(color: muted, height: 1.45),
                ),
                if (stock is num) ...[
                  const SizedBox(height: 4),
                  Text(
                    tr(
                      context,
                      'market.stockRemaining',
                    ).replaceFirst('{stock}', '$stock'),
                    style: TextStyle(
                      color: muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (!readOnly) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: dark
                          ? colors.surfaceContainer
                          : context.sovo.primarySoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      tr(context, 'market.autoTranslate'),
                      style: TextStyle(color: accent, fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: readOnly
          ? null
          : SafeArea(
              child: Container(
                key: const ValueKey('market-detail-actions-surface'),
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: BoxDecoration(
                  color: surface,
                  border: Border(top: BorderSide(color: line)),
                ),
                child: stackActions
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              cartAction(),
                              const SizedBox(width: 8),
                              Expanded(child: chatAction()),
                            ],
                          ),
                          const SizedBox(height: 8),
                          buyAction(),
                        ],
                      )
                    : Row(
                        children: [
                          cartAction(),
                          const SizedBox(width: 8),
                          chatAction(),
                          const SizedBox(width: 8),
                          Expanded(child: buyAction()),
                        ],
                      ),
              ),
            ),
    );
  }
}

/// 10c Market — Gian hàng người bán
class MarketShopScreen extends StatelessWidget {
  const MarketShopScreen({
    super.key,
    required this.api,
    required this.sellerName,
    this.sellerUsername = '',
    this.sellerId = 0,
    this.products = const [],
    this.onChatSeller,
  });

  final Api api;
  final String sellerName;
  final String sellerUsername;
  final int sellerId;
  final List<Json> products;
  final VoidCallback? onChatSeller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = theme.colorScheme;
    final surface = context.sovo.surface;
    final ink = context.sovo.text;
    final muted = dark ? colors.onSurfaceVariant : context.sovo.text2;
    final line = context.sovo.line;
    final active = dark ? colors.primary : context.sovo.primary;
    final demo = api.isDemo;
    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 11, color: muted)),
        ],
      ),
    );
    return Scaffold(
      key: const ValueKey('market-shop-canvas'),
      backgroundColor: dark ? theme.scaffoldBackgroundColor : context.sovo.bg,
      appBar: AppBar(
        title: Text(tr(context, 'market.shop')),
        backgroundColor: surface,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            key: const ValueKey('market-shop-seller-panel'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: line),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    UserAvatar(
                      name: sellerName,
                      username: sellerUsername.isEmpty ? null : sellerUsername,
                      size: 52,
                      fetchProfileImage: !api.isDemo,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sellerName,
                            style: TextStyle(
                              color: ink,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (demo) ...[
                            const SizedBox(height: 2),
                            Text(
                              '4,9 ★ (34 đánh giá) · Phản hồi trong 1 giờ',
                              style: TextStyle(color: muted, fontSize: 11.5),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (demo) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      stat('${products.length}', 'Đang bán'),
                      stat('42', 'Đã bán'),
                      stat('98%', 'Phản hồi'),
                    ],
                  ),
                ],
                if (demo || onChatSeller != null) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: onChatSeller,
                          child: Text(tr(context, 'market.messageOwner')),
                        ),
                      ),
                      if (demo) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: () =>
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(tr(context, 'ui.comingSoon')),
                                  ),
                                ),
                            child: Text(tr(context, 'market.followShop')),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (demo)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (i, label) in [
                    'Đang bán (${products.length})',
                    'Đánh giá (26)',
                    'Giới thiệu',
                  ].indexed)
                    Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: i == 0 ? active : surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: i == 0 ? active : line),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: i == 0 ? context.sovo.onPrimary : muted,
                        ),
                      ),
                    ),
                ],
              ),
            )
          else
            Semantics(
              header: true,
              child: Text(
                tr(context, 'market.productsHeading'),
                style: TextStyle(
                  color: ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          const SizedBox(height: 12),
          if (products.isEmpty)
            const EmptyState(
              icon: LucideIcons.store,
              title: 'Chưa có sản phẩm công khai',
              description: 'Gian hàng này hiện chưa đăng bán mặt hàng nào.',
            )
          else
            _MarketProductGrid(
              count: products.length,
              seller: true,
              itemBuilder: (context, index) {
                final p = products[index];
                return _ProductCard(
                  product: p,
                  showSamplePhoto: api.isDemo,
                  formattedPrice: formatMarketPrice(
                    (p['priceAmount'] as num?)?.toInt() ?? 0,
                    p['priceUnit']?.toString() ?? 'VND',
                  ),
                  onTap: () {},
                  onQuickCart: () {},
                );
              },
            ),
        ],
      ),
    );
  }
}

/// 10g Market — Theo dõi đơn hàng kiểu Shopee
class MarketOrderTrackingScreen extends StatelessWidget {
  const MarketOrderTrackingScreen({
    super.key,
    required this.order,
    required this.onChatSeller,
  });

  final Json order;
  final VoidCallback onChatSeller;

  @override
  Widget build(BuildContext context) {
    final status = order['status']?.toString() ?? '';
    final activeStep = status == 'completed'
        ? 3
        : status == 'shipping'
        ? 2
        : 1;
    final price = formatMarketPrice(
      (order['amountTotal'] as num?)?.toInt() ?? 0,
      order['priceUnit']?.toString() ?? 'VND',
    );
    const steps = ['Đã đặt', 'Chuẩn bị', 'Đang giao', 'Hoàn tất'];
    const events = [
      (
        'Đang giao hàng đến địa chỉ của bạn',
        '14:15 · Đường Lê Lợi, Q.1 — Shipper sẽ gọi trước khi đến',
        true,
      ),
      (
        'Đã rời kho trung chuyển Quận 3',
        '13:05 · Bưu cục Sovo Express Q.3',
        false,
      ),
      (
        'Người bán đã giao cho đơn vị vận chuyển',
        '10:40 · Shop đã đóng gói hoàn tất',
        false,
      ),
      (
        'Tạo đơn đặt giữ kiểm thử thành công',
        '09:18 · Chưa thu tiền online (đơn kiểm thử)',
        false,
      ),
    ];

    return Scaffold(
      backgroundColor: context.sovo.bg,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(context, 'market.trackOrder'),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            Text(
              '#SC-${order['id']} · Sovo Express',
              style: TextStyle(fontSize: 11.5, color: context.sovo.text2),
            ),
          ],
        ),
        backgroundColor: Colors.white,
      ),
      body: ListView(
        key: const ValueKey('order-tracking-body'),
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: socoGradient,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  activeStep == 3
                      ? 'Đơn hàng đã giao thành công'
                      : activeStep == 2
                      ? 'Đơn hàng đang trên đường giao'
                      : 'Đơn kiểm thử đang chờ xác nhận',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr(context, 'market.eta'),
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    for (var i = 0; i < steps.length; i++) ...[
                      Expanded(
                        flex: 3,
                        child: Column(
                          children: [
                            Container(
                              width: i == activeStep ? 26 : 22,
                              height: i == activeStep ? 26 : 22,
                              decoration: BoxDecoration(
                                color: i == activeStep
                                    ? context.sovo.info
                                    : i < activeStep
                                    ? Colors.white
                                    : Colors.white24,
                                shape: BoxShape.circle,
                                border: i == activeStep
                                    ? Border.all(color: Colors.white, width: 2)
                                    : null,
                              ),
                              child: AppIcon(
                                i < activeStep
                                    ? LucideIcons.check
                                    : i == 2
                                    ? LucideIcons.truck
                                    : LucideIcons.package,
                                size: 13,
                                color: i < activeStep
                                    ? context.sovo.accent
                                    : Colors.white,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              steps[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: i <= activeStep
                                    ? Colors.white
                                    : Colors.white60,
                                fontSize: 10,
                                fontWeight: i == activeStep
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (i < steps.length - 1)
                        Expanded(
                          flex: 2,
                          child: Container(
                            height: 2.5,
                            margin: const EdgeInsets.only(bottom: 20),
                            color: i < activeStep
                                ? Colors.white
                                : Colors.white30,
                          ),
                        ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.sovo.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: context.sovo.line),
            ),
            child: Column(
              children: [
                Container(
                  height: 98,
                  decoration: BoxDecoration(
                    color: context.sovo.surface2,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.sovo.line),
                  ),
                  child: Stack(
                    children: [
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 28),
                          child: Divider(
                            thickness: 4,
                            color: context.sovo.primary.withValues(alpha: .33),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 12,
                        top: 10,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: context.sovo.text,
                            borderRadius: BorderRadius.all(Radius.circular(12)),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            child: Text(
                              '● Cách bạn 1,2 km · ~8 phút',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 24,
                        top: 37,
                        child: _mapPin(
                          LucideIcons.store,
                          Colors.white,
                          context.sovo.primary,
                        ),
                      ),
                      Positioned(
                        left: 155,
                        top: 34,
                        child: _mapPin(
                          LucideIcons.truck,
                          context.sovo.info,
                          Colors.white,
                        ),
                      ),
                      Positioned(
                        right: 24,
                        top: 37,
                        child: _mapPin(
                          LucideIcons.mapPin,
                          context.sovo.primary,
                          Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const UserAvatar(
                      name: 'Nguyễn Văn Minh',
                      size: 38,
                      online: true,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr(context, 'market.shipperName'),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: context.sovo.text,
                            ),
                          ),
                          Text(
                            tr(context, 'market.shipperPlate'),
                            style: TextStyle(
                              color: context.sovo.text2,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: tr(context, 'market.callShipper'),
                      onPressed: () {},
                      icon: AppIcon(
                        LucideIcons.phone,
                        color: context.sovo.info,
                      ),
                    ),
                    SizedBox(width: 6),
                    IconButton(
                      tooltip: tr(context, 'market.messageShipper'),
                      onPressed: onChatSeller,
                      icon: const AppIcon(LucideIcons.messageCircle),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.sovo.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: context.sovo.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, 'market.shippingJourney'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: context.sovo.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'MVĐ: SCX99${order['id']}',
                      style: TextStyle(
                        color: context.sovo.accent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < events.length; i++)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        children: [
                          Container(
                            width: events[i].$3 ? 12 : 9,
                            height: events[i].$3 ? 12 : 9,
                            decoration: BoxDecoration(
                              color: events[i].$3
                                  ? context.sovo.info
                                  : context.sovo.line,
                              shape: BoxShape.circle,
                            ),
                          ),
                          if (i < events.length - 1)
                            Container(
                              width: 2,
                              height: 36,
                              color: events[i].$3
                                  ? context.sovo.info.withValues(alpha: .33)
                                  : context.sovo.line,
                            ),
                        ],
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                events[i].$1,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                  color: events[i].$3
                                      ? context.sovo.onTint(context.sovo.info)
                                      : context.sovo.text,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                events[i].$2,
                                style: TextStyle(
                                  color: context.sovo.text2,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.sovo.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: context.sovo.line),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order['title']?.toString() ?? 'Đơn hàng Chợ Sovo',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: context.sovo.text,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'SL: ${order['quantity'] ?? 1} · Giá niêm yết (${order['priceUnit'] ?? 'VND'})',
                        style: TextStyle(
                          color: context.sovo.text2,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  price,
                  style: TextStyle(
                    color: context.sovo.accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          decoration: BoxDecoration(
            color: context.sovo.surface,
            border: Border(top: BorderSide(color: context.sovo.line)),
          ),
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: onChatSeller,
                icon: const AppIcon(LucideIcons.messageCircle, size: 17),
                label: Text(tr(context, 'market.messageShop')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(tr(context, 'market.testOrderNoted')),
                      ),
                    );
                    Navigator.of(context).pop();
                  },
                  icon: const AppIcon(LucideIcons.circleCheck, size: 18),
                  label: Text(tr(context, 'market.received')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mapPin(IconData icon, Color bg, Color fg) => Container(
    width: 28,
    height: 28,
    decoration: BoxDecoration(
      color: bg,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 2),
      boxShadow: const [
        BoxShadow(
          color: Color(0x260F172A),
          blurRadius: 8,
          offset: Offset(0, 3),
        ),
      ],
    ),
    child: AppIcon(icon, size: 14, color: fg),
  );
}
