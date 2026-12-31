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
import '../data/market_checkout_repository.dart';
import '../data/market_read_repository.dart';
import 'market_order_tracking_screen.dart';
import 'market_product_pages.dart';
import 'widgets/market_product_card.dart';
import 'widgets/market_product_image.dart';
import 'widgets/market_seller_order_card.dart';
import '../../../core/theme/sovo_hues.dart';

export 'market_product_pages.dart';
export 'widgets/market_product_card.dart' show formatMarketPrice;

part 'market_screen/market_screen_data.dart';
part 'market_screen/market_screen_views.dart';

enum MarketSection { products, cart, orders, sell }

class MarketScreen extends StatefulWidget {
  const MarketScreen({
    super.key,
    required this.api,
    this.query = '',
    this.initialSection = MarketSection.products,
    this.initialSellerOrderId,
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
  final int? initialSellerOrderId;
  final ValueChanged<Json>? onOpenConversation;

  /// Places the header of the open section. Without it no header is shown.
  final Widget Function(SkyAppBar header)? headerBuilder;
  final VoidCallback? onBack;

  @override
  State<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends State<MarketScreen> {
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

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
  bool _sellerConfirmedFailed = false;
  int _loadRevision = 0;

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
      _openSection(widget.sectionRequest!);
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

const _categories = {
  'Tất cả': 'market.order.all',
  'Công nghệ': 'market.categoryTech',
  'Đời sống': 'market.categoryLife',
  'Thiết kế': 'market.categoryDesign',
};

const _listPadding = EdgeInsets.fromLTRB(
  SocoTokens.space4,
  SocoTokens.space1,
  SocoTokens.space4,
  108,
);

String _orderStage(Json order) => switch (order['status']) {
  'shipping' => 'shipping',
  'completed' => 'completed',
  _ => 'pending',
};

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
