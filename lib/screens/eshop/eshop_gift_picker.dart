import 'package:flutter/material.dart';

import '../../core/api_exception.dart';
import '../../core/cart_store.dart';
import '../../core/l10n.dart';
import '../../core/promotion_cart_sync.dart';
import '../../core/promotions_store.dart';
import '../../models/product.dart';
import '../../models/promotion_evaluation.dart';

/// «Выбрать подарок»: mijoz bepul tovarni ro'yxatdan tanlaydi.
///
/// Variantlar: `due.allowedProductIds` bor bo'lsa — shular, aks holda
/// (`SAME_SET`) kartochkadagi `giftAllowed` tovarlar. Sotib olinganlar
/// ([GiftDue.boughtProductIds]) birinchi turadi.
///
/// Tanlov shu aksiyaning **hamma** sovg'a qatori o'rniga bitta qator qo'yadi
/// ([swapGift]); miqdor = savatdagi shu aksiya sovg'alari + `qtyDue`, aks
/// holda tanlov allaqachon qo'yilgan sovg'alarni tushirib yuborardi.
/// Savat bitta [CartStore.replaceLines] bilan o'zgaradi.
Future<void> showGiftPicker(
  BuildContext context, {
  required GiftDue due,
  required PromotionsStore promotions,
  required CartStore cart,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final List<Product> options;
  try {
    options = await _options(due, promotions);
  } on ApiException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    return;
  }
  if (!context.mounted) return;

  final picked = await showModalBottomSheet<Product>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              tr(sheet, 'promo_gift_choose_title'),
              style: Theme.of(sheet).textTheme.titleMedium,
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final p in options)
                  ListTile(
                    key: Key('promo-gift-option-${p.id}'),
                    title: Text(p.name),
                    onTap: () => Navigator.of(sheet).pop(p),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  if (picked == null) return;

  final already = cart.lines
      .where((l) => l.isGift && l.promoId == due.promotionId)
      .fold<double>(0, (sum, l) => sum + l.qty);
  try {
    await cart.replaceLines(swapGift(
      lines: cart.lines,
      promotionId: due.promotionId,
      product: picked,
      qty: already + due.qtyDue,
    ));
  } on ArgumentError catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('${e.message}')));
  }
}

Future<List<Product>> _options(GiftDue due, PromotionsStore promotions) async {
  final detail = await promotions.detail(due.promotionId);
  final allowed = due.allowedProductIds;
  final list = [
    for (final p in detail.products)
      if (allowed != null ? allowed.contains(p.product.id) : p.giftAllowed)
        p.product,
  ];
  final bought = due.boughtProductIds.toSet();
  // Dart sort barqaror emas: indeks bilan tartibni saqlaymiz.
  final indexed = list.indexed.toList()
    ..sort((a, b) {
      final ba = bought.contains(a.$2.id) ? 0 : 1;
      final bb = bought.contains(b.$2.id) ? 0 : 1;
      return ba != bb ? ba.compareTo(bb) : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}
