import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../../widgets.dart';
import 'market_order_tracking_screen.dart';
import 'market_product_pages.dart';
import 'widgets/market_product_card.dart';
import 'widgets/market_product_image.dart';
import 'widgets/market_seller_order_card.dart';
import '../../../core/theme/sovo_hues.dart';

export 'market_product_pages.dart';
export 'widgets/market_product_card.dart' show formatMarketPrice;

enum MarketSection { products, cart, orders, sell }

class MarketScreen extends StatefulWidget {
  const MarketScreen({
    super.key,
    required this.api,
    this.query = '',
    this.initialSection = MarketSection.products,
    this.onOpenConversation,
    this.sectionRequest,
    this.sectionRequestId = 0,
    this.headerBuilder,
    this.onBack,
  });

  final MarketSection? sectionRequest;
  final int sectionRequestId;
  final Api api;
  final String query;
  final MarketSection initialSection;
  final ValueChanged<Json>? onOpenConversation;

  /// Places the header of the open section. Without it no header is shown.
  final Widget Function(SkyAppBar header)? headerBuilder;
  final VoidCallback? onBack;

  @override
  State<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends State<MarketScreen> {
  static const _categories = {
    'Tất cả': 'market.order.all',
    'Công nghệ': 'market.categoryTech',
    'Đời sống': 'market.categoryLife',
    'Thiết kế': 'market.categoryDesign',
  };

  late MarketSection section = widget.initialSection;
  String selectedCategory = 'Tất cả';
  String localQuery = '';
  String orderFilter = 'all';

  List<Json> products = [];
  List<Json> myProducts = [];
  List<Json> cart = [];
  List<Json> orders = [];
  List<Json> sellerOrders = [];

  bool loading = true;
  bool busy = false;
  bool _loadFailed = false;

  final _listingForm = GlobalKey();
  final titleController = TextEditingController();
  final descriptionController = TextEditingController();
  final priceController = TextEditingController();
  final unitController = TextEditingController(text: 'VND');
  int stockDraft = 1;

  @override
  void initState() {
    super.initState();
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
        widget.api.request(
          'GET',
          '/api/marketplace/orders/seller?status=pending_confirmation&limit=50',
        ),
      ]);
      if (!mounted) return;
      setState(() {
        products = objects(object(results[0])['products']);
        cart = objects(object(results[1])['items']);
        orders = objects(object(results[2])['orders']);
        myProducts = objects(object(results[3])['products']);
        sellerOrders = objects(
          object(results[4])['orders'],
        ).where((order) => order['status'] == 'pending_confirmation').toList();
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

  void _toastLocalized(String key) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr(context, key))));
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
      _toastLocalized('market.cartUpdated');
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

  /// The server turns the whole cart of one seller into one order.
  Future<void> _checkout(Iterable<int> sellerIds) async {
    if (busy) return;
    setState(() => busy = true);
    var created = 0;
    try {
      for (final sellerId in sellerIds.toList()) {
        await widget.api.request('POST', '/api/marketplace/orders', {
          'sellerId': sellerId,
          'idempotencyKey':
              'soco_${sellerId}_${DateTime.now().millisecondsSinceEpoch}',
        });
        created++;
      }
      await _loadAll();
      if (!mounted) return;
      setState(() => section = MarketSection.orders);
      _toastLocalized('market.ordersCreated');
    } catch (_) {
      // Drop the lines that are already ordered, so a retry can continue.
      if (created > 0) await _loadAll();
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
      _toastLocalized('market.nameTooShort');
      return;
    }
    if (price == null || price <= 0) {
      _toastLocalized('market.priceInvalid');
      return;
    }
    if (!RegExp(r'^[A-Z]{2,16}$').hasMatch(unit)) {
      _toastLocalized('market.unitInvalid');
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
      _toastLocalized('market.draftCreated');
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
      _toastLocalized('market.published');
    } catch (_) {
      _toastLocalized('market.actionPublishUnconfirmed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _confirmSellerOrder(Json order) async {
    final id = (order['id'] as num?)?.toInt();
    if (id == null || busy) return;
    setState(() => busy = true);
    try {
      await widget.api.request('PUT', '/api/marketplace/orders/$id/status', {
        'status': 'confirmed',
      });
      if (!mounted) return;
      await _loadAll();
      _toastLocalized('market.sellerOrderConfirmed');
    } catch (_) {
      if (!mounted) return;
      await _loadAll();
      _toastLocalized('market.sellerOrderConfirmFailed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _openChatWith(String username) async {
    if (username.isEmpty || widget.onOpenConversation == null) {
      _toastLocalized('market.actionChatFailed');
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

  SkyAppBar _header() {
    final count = switch (section) {
      MarketSection.cart => cart.length,
      MarketSection.sell => myProducts.length,
      _ => 0,
    };
    IconButton action(
      String key,
      String label,
      IconData icon,
      VoidCallback on,
    ) => IconButton(
      key: ValueKey(key),
      tooltip: tr(context, label),
      onPressed: on,
      icon: AppIcon(icon),
    );
    return SkyAppBar(
      scene: SkyScene.explore,
      title: tr(context, switch (section) {
        MarketSection.products => 'explore.marketTitle',
        MarketSection.cart => 'market.cart',
        MarketSection.orders => 'market.orders',
        MarketSection.sell => 'market.sell',
      }),
      subtitle: count == 0
          ? ''
          : tr(context, 'market.productCount').replaceFirst(
              '{count}',
              // The server lists at most this many of the seller's products.
              section == MarketSection.sell && count >= 30 ? '30+' : '$count',
            ),
      onBack: widget.onBack,
      actions: switch (section) {
        MarketSection.products => [
          action(
            'market-header-cart',
            'market.cart',
            LucideIcons.shoppingCart,
            () => setState(() => section = MarketSection.cart),
          ),
          action(
            'market-header-sell',
            'market.sell',
            LucideIcons.plus,
            () => setState(() => section = MarketSection.sell),
          ),
        ],
        MarketSection.sell => [
          action(
            'market-header-new',
            'market.newListing',
            LucideIcons.plus,
            _showListingForm,
          ),
        ],
        _ => const [],
      },
    );
  }

  void _showListingForm() {
    final form = _listingForm.currentContext;
    if (form == null) return;
    Scrollable.ensureVisible(
      form,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      curve: Curves.easeOut,
    );
  }

  Widget _subNav() => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: SocoTokens.space4,
      vertical: SocoTokens.space2,
    ),
    child: SovoSegmented(
      key: const ValueKey('market-sub-nav'),
      items: {
        MarketSection.products: tr(context, 'market.productsHeading'),
        MarketSection.cart: tr(
          context,
          'market.cartTab',
        ).replaceFirst('{count}', '$_cartCount'),
        MarketSection.orders: tr(context, 'market.orders'),
        MarketSection.sell: tr(context, 'market.sell'),
      },
      value: section,
      onChanged: (value) => setState(() => section = value),
      itemKey: (value) => ValueKey('market-tab-${value.name}'),
    ),
  );

  static const _listPadding = EdgeInsets.fromLTRB(
    SocoTokens.space4,
    SocoTokens.space1,
    SocoTokens.space4,
    108,
  );

  Widget _buildProductsView() {
    final sovo = context.sovo;
    final items = _filteredProducts;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
      borderSide: BorderSide(color: sovo.line),
    );
    return ListView(
      key: const ValueKey('market-products-list'),
      padding: _listPadding,
      children: [
        TextField(
          key: const ValueKey('market-local-search'),
          onChanged: (value) => setState(() => localQuery = value),
          decoration: InputDecoration(
            hintText: tr(context, 'market.searchHint'),
            prefixIcon: AppIcon(
              LucideIcons.search,
              size: 18,
              color: sovo.text2,
            ),
            isDense: true,
            filled: true,
            fillColor: sovo.surface,
            border: border,
            enabledBorder: border,
          ),
        ),
        if (widget.api.isDemo) ...[
          const SizedBox(height: SocoTokens.space2),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: SocoTokens.space2,
              children: [
                for (final MapEntry(:key, :value) in _categories.entries)
                  ChoiceChip(
                    label: Text(tr(context, value)),
                    selected: selectedCategory == key,
                    onSelected: (_) => setState(() => selectedCategory = key),
                  ),
              ],
            ),
          ),
        ],
        SovoSectionTitle(
          tr(context, 'market.productsHeading'),
          textKey: const ValueKey('market-products-heading'),
        ),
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
          MarketProductGrid(
            products: items,
            demo: widget.api.isDemo,
            onOpen: _openProduct,
            onQuickCart: _addToCart,
          ),
      ],
    );
  }

  void _openProduct(Json item) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (route) => MarketProductDetailScreen(
        api: widget.api,
        product: item,
        allProducts: products,
        onAddToCart: () => _addToCart(item),
        onBuyNow: () async {
          await _addToCart(item);
          if (!route.mounted) return;
          Navigator.of(route).pop();
          setState(() => section = MarketSection.cart);
        },
        onChatSeller: () =>
            _openChatWith(item['sellerUsername']?.toString() ?? ''),
      ),
    ),
  );

  Widget _thumbnail(Json item) {
    final placeholder = Semantics(
      key: const ValueKey('market-item-photo-placeholder'),
      label: tr(context, 'market.photoUnavailable'),
      child: ColoredBox(
        color: context.sovo.primarySoft,
        child: AppIcon(LucideIcons.shoppingBag, color: context.sovo.accent),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
      child: SizedBox.square(
        dimension: 64,
        child: widget.api.isDemo
            ? Image.asset(
                marketSamplePhoto(item),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              )
            : placeholder,
      ),
    );
  }

  /// Photo, title, one supporting line and the price.
  Widget _itemSummary(Json item, String detail, String price) {
    final sovo = context.sovo;
    return Row(
      children: [
        _thumbnail(item),
        const SizedBox(width: SocoTokens.space3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item['title']?.toString() ?? '',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w600, color: sovo.text),
              ),
              if (detail.isNotEmpty)
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: sovo.text2, fontSize: 13),
                ),
              const SizedBox(height: 2),
              Text(
                price,
                style: TextStyle(
                  color: sovo.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCartView() {
    if (cart.isEmpty) {
      return ListView(
        key: const ValueKey('market-cart-list'),
        padding: _listPadding,
        children: [
          EmptyState(
            icon: LucideIcons.shoppingCart,
            title: tr(context, 'market.cartEmpty'),
            description: tr(context, 'market.cartEmptyHint'),
            action: FilledButton(
              onPressed: () => setState(() => section = MarketSection.products),
              child: Text(tr(context, 'market.viewProducts')),
            ),
          ),
        ],
      );
    }
    final sovo = context.sovo;
    final bySeller = <int, List<Json>>{};
    final totals = <String, int>{};
    for (final line in cart) {
      (bySeller[(line['sellerId'] as num?)?.toInt() ?? 0] ??= []).add(line);
      final unit = line['priceUnit']?.toString() ?? 'VND';
      totals[unit] =
          (totals[unit] ?? 0) +
          ((line['priceAmount'] as num?)?.toInt() ?? 0) *
              ((line['quantity'] as num?)?.toInt() ?? 1);
    }
    final danger = Theme.of(context).colorScheme.error;
    return Column(
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('market-cart-list'),
            padding: const EdgeInsets.fromLTRB(
              SocoTokens.space4,
              SocoTokens.space1,
              SocoTokens.space4,
              SocoTokens.space4,
            ),
            children: [
              MarketNotice(
                icon: LucideIcons.info,
                text: tr(context, 'market.paymentNotice'),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  key: const ValueKey('market-cart-clear'),
                  onPressed: busy ? null : _clearCart,
                  style: TextButton.styleFrom(foregroundColor: danger),
                  child: Text(tr(context, 'market.clearCart')),
                ),
              ),
              for (final lines in bySeller.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: SocoTokens.space3),
                  child: SovoCard(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                marketSellerLabel(context, lines.first),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: sovo.text,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => _openChatWith(
                                lines.first['sellerUsername']?.toString() ?? '',
                              ),
                              child: Text(tr(context, 'market.messageShop')),
                            ),
                          ],
                        ),
                        for (final line in lines) ...[
                          _itemSummary(
                            line,
                            line['variant']?.toString() ?? '',
                            marketPriceOf(context, line),
                          ),
                          Row(
                            children: [
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => _updateCartQty(line, 0),
                                style: TextButton.styleFrom(
                                  foregroundColor: danger,
                                  padding: EdgeInsets.zero,
                                ),
                                child: Text(tr(context, 'market.removeItem')),
                              ),
                              const Spacer(),
                              _QtyStepper(
                                value: (line['quantity'] as num?)?.toInt() ?? 1,
                                busy: busy,
                                min: 1,
                                onChanged: (next) => _updateCartQty(line, next),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        Container(
          margin: const EdgeInsets.only(bottom: 92),
          padding: const EdgeInsets.all(SocoTokens.space4),
          decoration: BoxDecoration(
            color: sovo.surface,
            border: Border.symmetric(horizontal: BorderSide(color: sovo.line)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    tr(context, 'market.totalListed'),
                    style: TextStyle(color: sovo.text2),
                  ),
                  const SizedBox(width: SocoTokens.space3),
                  Expanded(
                    child: Text(
                      [
                        for (final MapEntry(:key, :value) in totals.entries)
                          formatMarketPrice(context, value, key),
                      ].join(' + '),
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: SocoTokens.section,
                        color: sovo.text,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SocoTokens.space2),
              FilledButton(
                key: ValueKey('market-checkout-${bySeller.keys.first}'),
                onPressed: busy ? null : () => _checkout(bySeller.keys),
                child: Text(
                  tr(
                    context,
                    'market.createOrders',
                  ).replaceFirst('{count}', '${bySeller.length}'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _orderStage(Json order) => switch (order['status']) {
    'shipping' => 'shipping',
    'completed' => 'completed',
    _ => 'pending',
  };

  Widget _buildOrdersView() {
    final visible = [
      for (final order in orders)
        if (orderFilter == 'all' || _orderStage(order) == orderFilter) order,
    ];
    return ListView(
      key: const ValueKey('market-orders-list'),
      padding: _listPadding,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: SocoTokens.space2,
            children: [
              for (final f in const ['all', 'pending', 'shipping', 'completed'])
                ChoiceChip(
                  label: Text(tr(context, 'market.order.$f')),
                  selected: orderFilter == f,
                  onSelected: (_) => setState(() => orderFilter = f),
                ),
            ],
          ),
        ),
        const SizedBox(height: SocoTokens.space3),
        if (visible.isEmpty)
          EmptyState(
            icon: LucideIcons.receiptText,
            title: tr(context, 'market.ordersEmpty'),
            description: tr(context, 'market.ordersEmptyHint'),
          )
        else
          for (final order in visible) _orderCard(order),
      ],
    );
  }

  Widget _orderCard(Json order) {
    final sovo = context.sovo;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final stage = _orderStage(order);
    // Orders have no delivery data on the server; only the demo tracks them.
    final track = widget.api.isDemo && stage != 'pending';
    return Padding(
      key: ValueKey('market-order-${order['id']}'),
      padding: const EdgeInsets.only(bottom: SocoTokens.space3),
      child: SovoCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'SC-${order['id']} · ${marketSellerLabel(context, order)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: sovo.text2, fontSize: 13),
                  ),
                ),
                const SizedBox(width: SocoTokens.space2),
                Text(
                  tr(context, 'market.order.$stage'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: switch (stage) {
                      'pending' => dark ? SovoHues.amber400 : SovoHues.amber700,
                      'completed' =>
                        dark ? SovoHues.green400 : SovoHues.green700,
                      _ => sovo.accent,
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: SocoTokens.space3),
            _itemSummary(
              order,
              '${tr(context, 'market.quantity')}: ${order['quantity'] ?? 1}',
              marketPriceOf(context, order, 'amountTotal'),
            ),
            const SizedBox(height: SocoTokens.space3),
            Row(
              spacing: SocoTokens.space2,
              children: [
                if (track)
                  Expanded(
                    child: FilledButton(
                      key: ValueKey('order-track-${order['id']}'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => MarketOrderTrackingScreen(
                            order: order,
                            onChatSeller: () => _openChatWith(
                              order['sellerUsername']?.toString() ?? '',
                            ),
                          ),
                        ),
                      ),
                      child: Text(tr(context, 'market.trackShort')),
                    ),
                  ),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _openChatWith(
                      order['sellerUsername']?.toString() ?? '',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: sovo.accent,
                    ),
                    child: Text(tr(context, 'market.messageShop')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Not a lazy list: the header scrolls to the form, which must exist.
  Widget _buildSellView() => SingleChildScrollView(
    key: const ValueKey('market-sell-view'),
    padding: _listPadding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SovoSectionTitle(tr(context, 'market.myProducts')),
        if (myProducts.isEmpty)
          Text(
            tr(context, 'market.noProducts'),
            style: TextStyle(color: context.sovo.text2),
          )
        else
          SovoCard(
            child: Column(
              children: [for (final item in myProducts) _myProduct(item)],
            ),
          ),
        if (sellerOrders.isNotEmpty) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: SovoSectionTitle(tr(context, 'market.sellerOrders')),
              ),
              Text(
                '${sellerOrders.length}',
                key: const ValueKey('seller-order-count'),
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w600,
                  color: context.sovo.accent,
                ),
              ),
            ],
          ),
          for (final order in sellerOrders)
            Padding(
              padding: const EdgeInsets.only(bottom: SocoTokens.space3),
              child: MarketSellerOrderCard(
                order: order,
                onConfirm: busy ? null : () => _confirmSellerOrder(order),
                onMessage: () =>
                    _openChatWith(order['buyerUsername']?.toString() ?? ''),
              ),
            ),
        ],
        SovoSectionTitle(tr(context, 'market.newListing'), key: _listingForm),
        if (widget.api.isDemo)
          _samplePhotos()
        else
          Text(
            tr(context, 'market.draftUploadsUnavailable'),
            style: TextStyle(color: context.sovo.text2),
          ),
        _field(
          'market.productName',
          TextField(
            key: const ValueKey('sell-title'),
            controller: titleController,
            decoration: InputDecoration(
              hintText: tr(context, 'market.productNameHint'),
            ),
          ),
        ),
        _field(
          'market.description',
          TextField(
            key: const ValueKey('sell-description'),
            controller: descriptionController,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: tr(context, 'market.descriptionHint'),
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: SocoTokens.space3,
          children: [
            Expanded(
              flex: 2,
              child: _field(
                'market.listedPrice',
                TextField(
                  key: const ValueKey('sell-price'),
                  controller: priceController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(hintText: '250000'),
                ),
              ),
            ),
            Expanded(
              child: _field(
                'market.priceUnit',
                TextField(
                  key: const ValueKey('sell-unit'),
                  controller: unitController,
                  textCapitalization: TextCapitalization.characters,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: SocoTokens.space3),
        Row(
          children: [
            Expanded(child: _fieldLabel('market.quantity')),
            _QtyStepper(
              value: stockDraft,
              busy: busy,
              min: 1,
              onChanged: (next) => setState(() => stockDraft = next),
            ),
          ],
        ),
        const SizedBox(height: SocoTokens.space3),
        MarketNotice(
          icon: LucideIcons.info,
          text: tr(context, 'market.paymentNotice'),
        ),
        const SizedBox(height: SocoTokens.space3),
        FilledButton(
          key: const ValueKey('sell-create-draft'),
          onPressed: busy ? null : _createDraft,
          child: Text(tr(context, 'market.createDraft')),
        ),
      ],
    ),
  );

  Widget _fieldLabel(String key) => Text(
    tr(context, key),
    style: TextStyle(
      fontWeight: FontWeight.w600,
      fontSize: SocoTokens.label,
      color: context.sovo.text,
    ),
  );

  Widget _field(String key, Widget input) => Padding(
    padding: const EdgeInsets.only(top: SocoTokens.space3),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [_fieldLabel(key), input],
    ),
  );

  Widget _samplePhotos() {
    final sovo = context.sovo;
    return SizedBox(
      height: 80,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          InkWell(
            key: const ValueKey('sell-add-photo'),
            onTap: () => _toastLocalized('ui.comingSoon'),
            borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
            child: Container(
              width: 80,
              decoration: BoxDecoration(
                color: sovo.surface,
                borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                border: Border.all(color: sovo.accent),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppIcon(LucideIcons.images, color: sovo.accent),
                  Text(
                    tr(context, 'market.media'),
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      color: sovo.accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
          for (final i in [1, 2, 3])
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: SocoTokens.space2,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                child: Image.asset(
                  'assets/market-$i.png',
                  width: 80,
                  fit: BoxFit.cover,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _myProduct(Json item) {
    final sovo = context.sovo;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (label, color) = switch (item['status']) {
      'published' => (
        'market.onSale',
        dark ? SovoHues.green400 : SovoHues.green700,
      ),
      'draft' => ('market.draft', dark ? SovoHues.amber400 : SovoHues.amber700),
      _ => ('market.removed', sovo.text2),
    };
    final stock = tr(
      context,
      'market.stockLeft',
    ).replaceFirst('{stock}', '${item['stock'] ?? 0}');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
            child: SizedBox.square(
              dimension: 48,
              child: widget.api.isDemo
                  ? Image.asset(marketSamplePhoto(item), fit: BoxFit.cover)
                  : MarketProductImage(product: item),
            ),
          ),
          const SizedBox(width: SocoTokens.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  item['title']?.toString() ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: SocoTokens.body,
                    fontWeight: FontWeight.w600,
                    color: sovo.text,
                  ),
                ),
                Text(
                  '${marketPriceOf(context, item)} · $stock',
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    fontWeight: FontWeight.w500,
                    color: sovo.text2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: SocoTokens.space3),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                tr(context, label),
                style: TextStyle(
                  fontSize: SocoTokens.caption,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
              // The server also refuses to republish what moderation removed.
              if (item['status'] == 'draft')
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 112),
                  child: TextButton(
                    onPressed: busy
                        ? null
                        : () => _publishDraft((item['id'] as num).toInt()),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsetsDirectional.only(
                        start: SocoTokens.space3,
                      ),
                    ),
                    child: Text(
                      tr(context, 'market.publish'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.sovo.bg,
    child: Column(
      children: [
        if (widget.headerBuilder case final place?) place(_header()),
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

class _QtyStepper extends StatelessWidget {
  const _QtyStepper({
    required this.value,
    required this.onChanged,
    required this.min,
    this.busy = false,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final bool busy;
  final int min;

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    Widget button(IconData icon, String tooltip, VoidCallback? onTap) =>
        IconButton(
          tooltip: tr(context, tooltip),
          onPressed: onTap,
          style: IconButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: sovo.text,
            fixedSize: const Size.square(SocoTokens.touch),
          ),
          icon: AppIcon(icon, size: 16),
        );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: sovo.surface2,
        borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(
            LucideIcons.minus,
            'market.decreaseQuantity',
            busy || value <= min ? null : () => onChanged(value - 1),
          ),
          Text(
            '$value',
            style: TextStyle(fontWeight: FontWeight.w700, color: sovo.text),
          ),
          button(
            LucideIcons.plus,
            'market.increaseQuantity',
            busy ? null : () => onChanged(value + 1),
          ),
        ],
      ),
    );
  }
}
