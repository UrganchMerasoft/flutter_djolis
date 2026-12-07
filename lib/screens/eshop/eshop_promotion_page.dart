import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_config.dart';
import '../../core/api_exception.dart';
import '../../core/cart_store.dart';
import '../../core/catalog_store.dart';
import '../../core/currency.dart';
import '../../core/l10n.dart';
import '../../core/promotion_cart_controller.dart';
import '../../core/promotions_store.dart';
import '../../core/sales_hold_store.dart';
import '../../models/product.dart';
import '../../models/promotion.dart';
import 'eshop_cart_page.dart';
import 'eshop_product_card.dart';
import 'eshop_product_page.dart';
import 'eshop_theme.dart';

final DateFormat _dayFormat = DateFormat('dd.MM.yyyy');
final NumberFormat _number = NumberFormat('#,##0.##', 'ru');

/// Aksiya kartochkasi: uch qadam (spec §10.2) —
/// «Акция» → «Товары» → «Итог».
///
/// Ekran hech narsa hisoblamaydi: matnlar (`summary`, `setText`) serverdan
/// kelgancha ko'rsatiladi, savat hisobi esa «Итог» qadamidagi [EshopCartPage]
/// va [PromotionCartController] da.
///
/// «Итог» — savat sahifasining o'zi (o'z `Scaffold`i bilan); orqaga qaytish
/// bir qadam oldinga, 1-qadamda esa sahifadan chiqadi.
class EshopPromotionPage extends StatefulWidget {
  const EshopPromotionPage({
    super.key,
    required this.promotionId,
    required this.store,
    required this.cart,
    required this.controller,
    required this.onCheckout,
    this.salesHold,
    this.catalogStore,
    this.launcher,
  });

  final int promotionId;
  final PromotionsStore store;
  final CartStore cart;
  final PromotionCartController controller;
  final void Function(BuildContext context) onCheckout;

  /// «Итог» (savat sahifasi) ga uzatiladi: blok banneri va tugma holati.
  final SalesHoldStore? salesHold;

  /// «Итог» ga uzatiladi: qatorlardagi keshbek foizi.
  final CatalogStore? catalogStore;

  /// Fayl havolasini ochadi. `null` bo'lsa tashqi ilova (`url_launcher`);
  /// testlar o'zinikini beradi.
  final Future<void> Function(Uri uri)? launcher;

  @override
  State<EshopPromotionPage> createState() => _EshopPromotionPageState();
}

class _EshopPromotionPageState extends State<EshopPromotionPage> {
  PromotionDetail? _detail;
  ApiException? _error;
  bool _loading = true;
  int _step = 0;

  /// «Заказать по акции» bosilgan: savat shu aksiya bo'yicha yig'ilmoqda.
  bool _ordered = false;

  /// Savat oxirgi marta ko'rilganda bo'sh edi.
  late bool _cartWasEmpty;

  @override
  void initState() {
    super.initState();
    _cartWasEmpty = widget.cart.isEmpty;
    widget.cart.addListener(_onCartChanged);
    _load();
  }

  @override
  void dispose() {
    widget.cart.removeListener(_onCartChanged);
    // Bo'sh savat bilan chiqildi: mijoz uchun bu oddiy savat, keyingi oddiy
    // buyurtmaga `promotionId` yopishib qolmasin (§9.5).
    final cart = widget.cart;
    if (cart.promotionId == widget.promotionId && cart.isEmpty) {
      unawaited(cart.setPromotion(null));
    }
    super.dispose();
  }

  /// Oxirgi qator o'chganda [CartStore] aksiyani tushiradi. Mijoz shu
  /// kartochkada qolib yana tovar qo'shsa, savat yana shu aksiyaniki.
  void _onCartChanged() {
    final cart = widget.cart;
    final wasEmpty = _cartWasEmpty;
    _cartWasEmpty = cart.isEmpty;
    if (_ordered && wasEmpty && !cart.isEmpty && cart.promotionId == null) {
      unawaited(cart.setPromotion(widget.promotionId));
    }
    // «Keyingi» tugmasidagi savat soni.
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await widget.store.detail(widget.promotionId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isPromotionNotAvailable) {
        // Aksiya endi yo'q: xabar, kesh tozalanadi va sahifa yopiladi.
        // Messenger sahifadan oldin olinadi: pop'dan keyin context yaroqsiz.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
        widget.store.forget(widget.promotionId);
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _goTo(int step) => setState(() => _step = step);

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    // «Итог» — savat sahifasining o'zi, qadam paneli ustiga qo'yilmaydi.
    if (detail != null && _step == 2) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _goTo(1);
        },
        child: EshopCartPage(
          title: detail.promotion.name,
          header: _stepBar(),
          store: widget.cart,
          onCheckout: widget.onCheckout,
          promotions: widget.controller,
          promotionsStore: widget.store,
          salesHold: widget.salesHold,
          catalogStore: widget.catalogStore,
        ),
      );
    }
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goTo(_step - 1);
      },
      child: EshopScaffold(
        appBar: eshopAppBar(
          context,
          title: detail?.promotion.name ?? tr(context, 'my_discounts'),
          centerTitle: true,
        ),
        body: _body(detail),
        bottomNavigationBar: detail == null ? null : _bottom(detail),
      ),
    );
  }

  Widget _body(PromotionDetail? detail) {
    if (_loading) return const EshopLoader();
    if (detail == null) {
      return Center(
        child: GlassCard(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_outlined,
                  size: 40, color: Colors.grey.shade600),
              const SizedBox(height: 12),
              Text(
                _error?.message ?? '',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade800),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: _load,
                child: Text(tr(context, 'gl_retry')),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        _stepBar(),
        Expanded(
          child: _step == 0
              ? _InfoStep(detail: detail, launcher: widget.launcher)
              : _GoodsStep(
                  detail: detail,
                  onOpenProduct: _openProduct,
                ),
        ),
      ],
    );
  }

  /// Qadamlar paneli: o'tilgan qadamga qaytish mumkin; «Товары» va «Итог»
  /// ga faqat «Заказать по акции» dan keyin (savat shu aksiyaga ulanadi).
  Widget _stepBar() => _StepBar(
        step: _step,
        reachable: _ordered ? 2 : 0,
        onTap: _goTo,
      );

  Widget _bottom(PromotionDetail detail) {
    final usedUp = detail.promotion.usedUp;
    final count = widget.cart.lineCount;
    final style = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(54),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    );
    return EshopBottomBar(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: _step == 0
          ? FilledButton(
              style: style,
              onPressed: usedUp ? null : () => _order(detail),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.shopping_bag_outlined, size: 20),
                  const SizedBox(width: 8),
                  Flexible(child: Text(tr(context, 'promo_order'))),
                ],
              ),
            )
          : FilledButton(
              style: style,
              onPressed: () => _goTo(2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(tr(context, 'promo_next')),
                  if (count > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      key: const Key('promotion-next-count'),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$count',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                  const SizedBox(width: 6),
                  const Icon(Icons.arrow_forward, size: 20),
                ],
              ),
            ),
    );
  }

  void _openProduct(Product product) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EshopProductPage(
          productId: product.id,
          title: product.name,
          cartStore: widget.cart,
        ),
      ),
    );
  }

  /// «Заказать по акции»: savat holatiga qarab so'raydi (javoblar §7).
  Future<void> _order(PromotionDetail detail) async {
    final id = detail.promotion.id;
    final cart = widget.cart;
    final current = cart.promotionId;
    if (cart.isEmpty || current == id) {
      await cart.setPromotion(id);
    } else if (current != null) {
      // Boshqa aksiyaning savati: almashtirish tasdiqlanadi.
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr(ctx, 'promo_replace_cart')),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(tr(ctx, 'gl_cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(tr(ctx, 'gl_yes')),
            ),
          ],
        ),
      );
      if (ok != true) return;
      await cart.setPromotion(id, clearLines: true);
    } else {
      // Oddiy savatda tovar bor: ko'chirish yoki qaytadan boshlash.
      final keep = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr(ctx, 'promo_move_goods')),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(tr(ctx, 'promo_start_over')),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(tr(ctx, 'promo_move')),
            ),
          ],
        ),
      );
      if (keep == null) return;
      await cart.setPromotion(id, clearLines: !keep);
    }
    _ordered = true;
    if (!mounted) return;
    _goTo(1);
  }
}

/// Uch qadamli ko'rsatkich: raqamli doiralar chiziq bilan ulangan,
/// o'tilgan qadamda belgi. [reachable] gacha bo'lgan qadamga bosib o'tiladi.
class _StepBar extends StatelessWidget {
  const _StepBar({
    required this.step,
    required this.reachable,
    required this.onTap,
  });

  final int step;
  final int reachable;
  final ValueChanged<int> onTap;

  static const _keys = [
    'promo_step_info',
    'promo_step_goods',
    'promo_step_summary',
  ];

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).primaryColor;
    final idle = Colors.grey.shade400;
    Widget line(bool active) => Expanded(
          child: Container(height: 2, color: active ? primary : idle),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: GlassCard(
        key: const Key('promotion-steps'),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(
          children: [
            for (var i = 0; i < _keys.length; i++)
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: i != step && i <= reachable ? () => onTap(i) : null,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          i == 0 ? const Spacer() : line(i <= step),
                          _dot(i, primary),
                          i == _keys.length - 1
                              ? const Spacer()
                              : line(i < step),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        tr(context, _keys[i]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              i == step ? FontWeight.w700 : FontWeight.w500,
                          color: i <= step
                              ? Colors.grey.shade900
                              : Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _dot(int i, Color primary) {
    final done = i < step;
    final active = i <= step;
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? primary : Colors.white.withValues(alpha: 0.8),
        border: Border.all(
          color: active ? primary : Colors.grey.shade400,
          width: 1.5,
        ),
      ),
      child: done
          ? const Icon(Icons.check, size: 16, color: Colors.white)
          : Text(
              '${i + 1}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: active ? Colors.white : Colors.grey.shade700,
              ),
            ),
    );
  }
}

String _absolute(String raw) {
  if (Uri.tryParse(raw)?.hasScheme ?? false) return raw;
  return raw.startsWith('/')
      ? '${ApiConfig.baseUrl}$raw'
      : '${ApiConfig.baseUrl}/$raw';
}

/// 1-qadam: aksiya haqida hamma narsa.
class _InfoStep extends StatelessWidget {
  const _InfoStep({required this.detail, required this.launcher});

  final PromotionDetail detail;
  final Future<void> Function(Uri uri)? launcher;

  @override
  Widget build(BuildContext context) {
    final item = detail.promotion;
    final theme = Theme.of(context);
    final primary = theme.primaryColor;
    final image = item.imageMediumUrl ?? item.imageUrl;
    final original = item.imageUrl ?? image;
    final headline = item.summary.isNotEmpty ? item.summary : item.name;

    final info = <Widget>[
      _InfoRow(
        icon: Icons.event_outlined,
        label: tr(context, 'promo_days'),
        values: [
          trp(context, 'promo_period', {
            'from': _dayFormat.format(item.dateFrom),
            'to': _dayFormat.format(item.dateTo),
          }),
          if (_weekdaysText(context, item.daysOfWeekMask) case final days?)
            days,
        ],
      ),
      if (item.limitPerCustomer != null)
        _InfoRow(
          icon: Icons.repeat,
          label: tr(context, 'promo_limit'),
          values: [_limitText(context, item)],
        ),
      if (detail.budgetGiftLeft != null || detail.budgetAmountLeft != null)
        _InfoRow(
          icon: Icons.inventory_2_outlined,
          label: tr(context, 'promo_budget'),
          values: [
            if (detail.budgetGiftLeft != null)
              _number.format(detail.budgetGiftLeft),
            if (detail.budgetAmountLeft != null)
              '${_number.format(detail.budgetAmountLeft)} '
                      '${currencyLabel(detail.currencyId ?? '')}'
                  .trim(),
          ],
        ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        if (image != null)
          GestureDetector(
            key: const Key('promotion-image'),
            onTap: () => _showOriginal(context, _absolute(original!)),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CachedNetworkImage(
                      imageUrl: _absolute(image),
                      fit: BoxFit.cover,
                      errorWidget: (context, _, __) => const SizedBox.shrink(),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.35),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.zoom_out_map,
                            size: 18, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        // Asosiy mazmun: nima beriladi (nom AppBar'da turibdi).
        GlassCard(
          margin: EdgeInsets.only(top: image != null ? 12 : 0),
          stretch: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  GlassSlot(
                    padding: const EdgeInsets.all(8),
                    child: Icon(Icons.card_giftcard, color: primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      headline,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                  ),
                ],
              ),
              if (detail.description != null) ...[
                const SizedBox(height: 12),
                Text(
                  detail.description!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.grey.shade800,
                    height: 1.4,
                  ),
                ),
              ],
              if (item.usedUp) ...[
                const SizedBox(height: 12),
                Row(
                  key: const Key('promotion-used-up'),
                  children: [
                    Icon(Icons.check_circle_outline,
                        size: 18, color: Colors.grey.shade700),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tr(context, 'promo_used_up'),
                        style: TextStyle(
                          color: Colors.grey.shade800,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        // Muddat, limit, byudjet — bitta kartochkada, ikonkali qatorlar.
        GlassCard(
          margin: const EdgeInsets.only(top: 12),
          stretch: true,
          child: Column(
            children: [
              for (var i = 0; i < info.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 20,
                    color: Colors.white.withValues(alpha: 0.7),
                  ),
                info[i],
              ],
            ],
          ),
        ),
        if (detail.conditions.isNotEmpty)
          GlassCard(
            margin: const EdgeInsets.only(top: 12),
            stretch: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GlassCardTitle(
                  icon: Icons.checklist,
                  title: tr(context, 'promo_conditions'),
                ),
                for (final c in detail.conditions) ...[
                  const SizedBox(height: 12),
                  _ConditionTile(
                    min: _conditionMin(context, c),
                    products: c.setText,
                  ),
                ],
              ],
            ),
          ),
        if (detail.files.isNotEmpty)
          GlassCard(
            margin: const EdgeInsets.only(top: 12),
            stretch: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GlassCardTitle(
                  icon: Icons.attach_file,
                  title: tr(context, 'promo_files'),
                ),
                const SizedBox(height: 6),
                for (final f in detail.files)
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _open(f),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          GlassSlot(
                            padding: const EdgeInsets.all(6),
                            child: Icon(Icons.description_outlined,
                                size: 18, color: primary),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              f.name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600),
                            ),
                          ),
                          Icon(Icons.open_in_new,
                              size: 18, color: Colors.grey.shade700),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  /// Shartning qiymati («kamida 10 dona»); tovarlar ro'yxati alohida.
  String _conditionMin(BuildContext context, PromotionCondition c) {
    final key = switch (c.measure) {
      'AMOUNT' => 'promo_cond_min_amount',
      'DISTINCT_PRODUCTS' => 'promo_cond_min_distinct',
      _ => 'promo_cond_min_qty',
    };
    return trp(context, key, {
      'min': _number.format(c.min),
      'currency': currencyLabel(detail.currencyId ?? ''),
    }).trim();
  }

  /// Hafta kunlari; har kuni bo'lsa `null` (alohida qator kerak emas).
  String? _weekdaysText(BuildContext context, int? mask) {
    final days = promotionWeekdays(mask);
    if (days.length == 7) return null;
    return days.map((d) => tr(context, 'promo_wd_$d')).join(', ');
  }

  /// Ma'lum davrlar; boshqasi (yoki `null`) — davrsiz matn.
  static const Set<String> _limitPeriods = {
    'PROMOTION',
    'MONTH',
    'WEEK',
    'DAY'
  };

  String _limitText(BuildContext context, PromotionItem item) {
    final total = item.limitPerCustomer!;
    final params = <String, Object?>{
      'left': item.timesLeft ?? total,
      'total': total,
    };
    final period = item.limitPeriod;
    if (period == null || !_limitPeriods.contains(period)) {
      return trp(context, 'promo_limit_left_no_period', params);
    }
    return trp(context, 'promo_limit_left', {
      ...params,
      'period': tr(context, 'promo_limit_$period'),
    });
  }

  void _showOriginal(BuildContext context, String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: EdgeInsets.zero,
        child: GestureDetector(
          onTap: () => Navigator.of(ctx).pop(),
          child: InteractiveViewer(
            child: CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.contain,
              errorWidget: (context, _, __) =>
                  const Icon(Icons.broken_image, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }

  /// Havola qisqa muddatli imzolangan: darhol ochiladi, hech qayerda
  /// saqlanmaydi.
  Future<void> _open(PromotionFile file) async {
    final uri = Uri.tryParse(file.url);
    if (uri == null) return;
    final open = launcher;
    if (open != null) {
      await open(uri);
    } else {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}

/// 2-qadam: aksiya tovarlari.
class _GoodsStep extends StatelessWidget {
  const _GoodsStep({required this.detail, required this.onOpenProduct});

  final PromotionDetail detail;
  final void Function(Product product) onOpenProduct;

  @override
  Widget build(BuildContext context) {
    final paid = [
      for (final p in detail.products)
        if (!p.giftOnly) p.product,
    ];
    final gifts = [
      for (final p in detail.products)
        if (p.giftOnly) p.product,
    ];
    final categories = {for (final p in paid) p.categoryName};
    // Kategoriya sarlavhalari faqat ro'yxat uzun va aralash bo'lganda.
    final grouped = paid.length > 10 && categories.length > 1;

    final children = <Widget>[
      GlassCard(
        key: const Key('promotion-goods-hint'),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        stretch: true,
        child: Row(
          children: [
            Icon(Icons.lightbulb_outline,
                size: 20, color: Theme.of(context).primaryColor),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr(context, 'promo_goods_hint'),
                style: TextStyle(color: Colors.grey.shade800, height: 1.3),
              ),
            ),
          ],
        ),
      ),
    ];
    if (grouped) {
      // Kategoriyasiz tovarlar oxirida, sarlavhasiz.
      final names = [
        ...categories.whereType<String>(),
        if (categories.contains(null)) null,
      ];
      for (final name in names) {
        if (name != null) children.add(_header(context, name));
        for (final p in paid.where((p) => p.categoryName == name)) {
          children.add(_card(p, tappable: true));
        }
      }
    } else {
      for (final p in paid) {
        children.add(_card(p, tappable: true));
      }
    }
    if (gifts.isNotEmpty) {
      children.add(_header(context, tr(context, 'promo_gifts')));
      for (final p in gifts) {
        children.add(_card(p, tappable: false));
      }
    }
    if (detail.productsTruncated) {
      children.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: Text(
            tr(context, 'promo_more_goods'),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: children,
    );
  }

  Widget _header(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  Widget _card(Product product, {required bool tappable}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: EshopProductCard(
          product: product,
          currencyId: product.currencyId ?? detail.currencyId ?? '',
          // Sovg'a tovari tugmasiz: uni faqat sovg'a sifatida tanlash mumkin,
          // pullik qator qo'shib bo'lmaydi. Narx/qoldiq o'rniga «Бесплатно»:
          // narxsiz yoki qoldiqsiz sovg'a ham bepul tovar bo'la oladi (§6).
          onTap: tappable ? () => onOpenProduct(product) : null,
          gift: !tappable,
        ),
      );
}

/// Ma'lumot qatori: ikonka, kichik sarlavha va qiymat(lar).
class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.values,
  });

  final IconData icon;
  final String label;
  final List<String> values;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GlassSlot(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, size: 20, color: theme.primaryColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: Colors.grey.shade700),
              ),
              const SizedBox(height: 2),
              for (final v in values)
                Text(
                  v,
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Bitta shart: qiymat belgisi + qaysi tovarlar. Uzun ro'yxat yig'iq
/// turadi, «Hammasini ko'rsatish» bilan ochiladi.
class _ConditionTile extends StatefulWidget {
  const _ConditionTile({required this.min, required this.products});

  final String min;
  final String products;

  @override
  State<_ConditionTile> createState() => _ConditionTileState();
}

class _ConditionTileState extends State<_ConditionTile> {
  static const _collapsedLines = 3;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.primaryColor;
    final style = theme.textTheme.bodyMedium
        ?.copyWith(color: Colors.grey.shade800, height: 1.4);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: primary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: primary.withValues(alpha: 0.25)),
          ),
          child: Text(
            widget.min,
            style: TextStyle(
              color: primary,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
        if (widget.products.isNotEmpty) ...[
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final painter = TextPainter(
                text: TextSpan(text: widget.products, style: style),
                maxLines: _collapsedLines,
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
              )..layout(maxWidth: constraints.maxWidth);
              final long = painter.didExceedMaxLines;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    alignment: Alignment.topCenter,
                    child: Text(
                      widget.products,
                      style: style,
                      maxLines: _expanded ? null : _collapsedLines,
                      overflow: _expanded ? null : TextOverflow.ellipsis,
                    ),
                  ),
                  if (long)
                    TextButton.icon(
                      key: const Key('promotion-condition-toggle'),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 36),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: primary,
                      ),
                      onPressed: () => setState(() => _expanded = !_expanded),
                      icon: Icon(
                        _expanded ? Icons.expand_less : Icons.expand_more,
                        size: 20,
                      ),
                      label: Text(
                        tr(context,
                            _expanded ? 'promo_show_less' : 'promo_show_all'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}
