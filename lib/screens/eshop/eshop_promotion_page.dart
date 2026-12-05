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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error?.message ?? '',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _load,
              child: Text(tr(context, 'gl_retry')),
            ),
          ],
        ),
      );
    }
    return Column(
      children: [
        _StepBar(step: _step),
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

  Widget _bottom(PromotionDetail detail) {
    final usedUp = detail.promotion.usedUp;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          child: _step == 0
              ? FilledButton(
                  onPressed: usedUp ? null : () => _order(detail),
                  child: Text(tr(context, 'promo_order')),
                )
              : FilledButton(
                  onPressed: () => _goTo(2),
                  child: Text(tr(context, 'promo_next')),
                ),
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

/// Uch qadamli ko'rsatkich (faqat holat, bosilmaydi).
class _StepBar extends StatelessWidget {
  const _StepBar({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    const keys = ['promo_step_info', 'promo_step_goods', 'promo_step_summary'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          for (var i = 0; i < keys.length; i++)
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: i == step ? 0.9 : 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${i + 1}. ${tr(context, keys[i])}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: i == step ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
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
    final image = item.imageMediumUrl ?? item.imageUrl;
    final original = item.imageUrl ?? image;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        if (image != null)
          GestureDetector(
            key: const Key('promotion-image'),
            onTap: () => _showOriginal(context, _absolute(original!)),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: CachedNetworkImage(
                  imageUrl: _absolute(image),
                  fit: BoxFit.cover,
                  errorWidget: (context, _, __) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        GlassCard(
          margin: const EdgeInsets.only(top: 12),
          stretch: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.name, style: theme.textTheme.titleLarge),
              if (item.summary.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(item.summary, style: theme.textTheme.bodyLarge),
              ],
              if (detail.description != null) ...[
                const SizedBox(height: 8),
                Text(detail.description!),
              ],
            ],
          ),
        ),
        if (detail.conditions.isNotEmpty)
          _section(context, 'promo_conditions', [
            for (final c in detail.conditions) Text(_conditionText(context, c)),
          ]),
        _section(context, 'promo_days', [
          Text(trp(context, 'promo_period', {
            'from': _dayFormat.format(item.dateFrom),
            'to': _dayFormat.format(item.dateTo),
          })),
          if (_weekdaysText(context, item.daysOfWeekMask) case final days?)
            Text(days),
        ]),
        if (item.limitPerCustomer != null)
          _section(context, 'promo_limit', [Text(_limitText(context, item))]),
        if (detail.budgetGiftLeft != null || detail.budgetAmountLeft != null)
          _section(context, 'promo_budget', [
            if (detail.budgetGiftLeft != null)
              Text(_number.format(detail.budgetGiftLeft)),
            if (detail.budgetAmountLeft != null)
              Text(
                '${_number.format(detail.budgetAmountLeft)} '
                        '${currencyLabel(detail.currencyId ?? '')}'
                    .trim(),
              ),
          ]),
        if (detail.files.isNotEmpty)
          _section(context, 'promo_files', [
            for (final f in detail.files)
              InkWell(
                onTap: () => _open(f),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.attach_file, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          f.name,
                          style: TextStyle(
                            color: theme.primaryColor,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ]),
      ],
    );
  }

  Widget _section(BuildContext context, String key, List<Widget> children) {
    return GlassCard(
      margin: const EdgeInsets.only(top: 12),
      stretch: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, key),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
  }

  String _conditionText(BuildContext context, PromotionCondition c) {
    final key = switch (c.measure) {
      'AMOUNT' => 'promo_cond_amount',
      'DISTINCT_PRODUCTS' => 'promo_cond_distinct',
      _ => 'promo_cond_qty',
    };
    return trp(context, key, {
      'set': c.setText,
      'min': _number.format(c.min),
      'currency': currencyLabel(detail.currencyId ?? ''),
    }).replaceAll(' ,', ',').trim();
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

    final children = <Widget>[];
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
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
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
