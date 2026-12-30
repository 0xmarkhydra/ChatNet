part of '../market_screen.dart';

/// Cart, orders and selling views.
extension _MarketViews on _MarketScreenState {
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
              onPressed: () => _rebuild(() => section = MarketSection.products),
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
                  onSelected: (_) => _rebuild(() => orderFilter = f),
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
        if (_sellerConfirmedFailed) ...[
          Text(tr(context, 'api.server')),
          TextButton(
            onPressed: _loadAll,
            child: Text(tr(context, 'common.retry')),
          ),
        ],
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
                onShip: busy ? null : () => _shipSellerOrder(order),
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
              onChanged: (next) => _rebuild(() => stockDraft = next),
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
}
