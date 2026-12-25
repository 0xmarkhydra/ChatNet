part of '../market_screen.dart';

/// Loading, cart, checkout, drafts and the product list.
extension _MarketData on _MarketScreenState {
  Future<void> _loadAll() async {
    _rebuild(() {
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
      _rebuild(() {
        products = objects(object(results[0])['products']);
        cart = objects(object(results[1])['items']);
        orders = objects(object(results[2])['orders']);
        myProducts = objects(object(results[3])['products']);
        loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      _rebuild(() {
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
    _rebuild(() => busy = true);
    try {
      await widget.api.request('PUT', '/api/marketplace/cart/$id', {
        'quantity': nextQty,
      });
      await _loadAll();
      _toastLocalized('market.cartUpdated');
    } catch (_) {
      _toastLocalized('market.actionAddFailed');
    } finally {
      if (mounted) _rebuild(() => busy = false);
    }
  }

  Future<void> _clearCart() async {
    if (busy) return;
    _rebuild(() => busy = true);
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
      if (mounted) _rebuild(() => busy = false);
    }
  }

  Future<void> _updateCartQty(Json item, int nextQty) async {
    final id = (item['id'] as num?)?.toInt();
    if (id == null || busy) return;
    _rebuild(() => busy = true);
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
      if (mounted) _rebuild(() => busy = false);
    }
  }

  /// The server turns the whole cart of one seller into one order.
  Future<void> _checkout(Iterable<int> sellerIds) async {
    if (busy) return;
    _rebuild(() => busy = true);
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
      _rebuild(() => section = MarketSection.orders);
      _toastLocalized('market.ordersCreated');
    } catch (_) {
      // Drop the lines that are already ordered, so a retry can continue.
      if (created > 0) await _loadAll();
      _toastLocalized('market.actionOrderUnconfirmed');
    } finally {
      if (mounted) _rebuild(() => busy = false);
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
    _rebuild(() => busy = true);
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
      _rebuild(() => stockDraft = 1);
      await _loadAll();
      _toastLocalized('market.draftCreated');
    } catch (_) {
      _toastLocalized('market.actionDraftUnconfirmed');
    } finally {
      if (mounted) _rebuild(() => busy = false);
    }
  }

  Future<void> _publishDraft(int id) async {
    if (busy) return;
    _rebuild(() => busy = true);
    try {
      await widget.api.request('POST', '/api/marketplace/products/$id/publish');
      await _loadAll();
      _toastLocalized('market.published');
    } catch (_) {
      _toastLocalized('market.actionPublishUnconfirmed');
    } finally {
      if (mounted) _rebuild(() => busy = false);
    }
  }

  Future<void> _openChatWithSeller(Json productOrOrder) async {
    final username = productOrOrder['sellerUsername']?.toString() ?? '';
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

  Widget _subNav() {
    const sections = MarketSection.values;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SocoTokens.space2),
      child: MobileSubtabBar(
        key: const ValueKey('market-sub-nav'),
        labels: [
          tr(context, 'market.productsHeading'),
          tr(context, 'market.cartTab').replaceFirst('{count}', '$_cartCount'),
          tr(context, 'market.orders'),
          tr(context, 'market.sell'),
        ],
        tabKeys: [for (final s in sections) ValueKey('market-tab-${s.name}')],
        selectedIndex: section.index,
        onSelected: (i) => _rebuild(() => section = sections[i]),
      ),
    );
  }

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
          onChanged: (value) => _rebuild(() => localQuery = value),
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
                    onSelected: (_) => _rebuild(() => selectedCategory = key),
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
          _rebuild(() => section = MarketSection.cart);
        },
        onChatSeller: () => _openChatWithSeller(item),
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
}
