import '../models/cart_line.dart';
import '../models/product.dart';
import '../models/promotion_evaluation.dart';

/// Sovg'a mahsulotini topadi: aksiya va mahsulot id si bo'yicha. Topilmasa
/// `null` — o'sha sovg'a o'tkazib yuboriladi.
typedef GiftProductLookup = Product? Function(int promotionId, int productId);

/// Ikki qator bir xilmi: to'rt maydonli kalit va miqdor, shu tartibda.
bool _sameLine(CartLine a, CartLine b) =>
    a.productId == b.productId &&
    a.uomId == b.uomId &&
    a.promoRole == b.promoRole &&
    a.promoId == b.promoId &&
    a.qty == b.qty;

bool _sameLines(List<CartLine> a, List<CartLine> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!_sameLine(a[i], b[i])) return false;
  }
  return true;
}

/// `evaluate` javobini savat qatorlariga qo'llaydi (javoblar §2, spec §7).
///
/// [sent] — so'rovga ketgan qatorlar (javobdagi `key` shu ro'yxatning
/// indeksi). Savat shu orada o'zgargan bo'lsa ([current] != [sent]) javob
/// eskirgan: `null`. O'zgarish bo'lmasa ham `null`.
///
/// 1. `lines[]`: sovg'a qatori `qty` ga tenglashtiriladi, `0` — o'chadi.
/// 2. `gifts[]` (`productId` bor, `qtyDue > 0`): shu mahsulot va aksiyaning
///    sovg'a qatoriga `qtyDue` **qo'shiladi**, yo'q bo'lsa baza birligida
///    yangi qator ochiladi. [product] topmasa — o'tkazib yuboriladi.
/// 3. `needsChoice` sovg'alariga tegilmaydi (mijoz tanlaydi).
///
/// `CartStore` ga tegmaydi: natijani chaqiruvchi `replaceLines` bilan yozadi.
List<CartLine>? applyPromotionResult({
  required List<CartLine> sent,
  required List<CartLine> current,
  required PromotionEvaluation result,
  required GiftProductLookup product,
}) {
  if (!_sameLines(sent, current)) return null;

  final lines = List<CartLine>.of(sent);
  // Olib tashlanadigan qatorlar indeks bo'yicha belgilanadi: o'chirish
  // boshqa `key` larni siljitmasligi uchun oxirida bajariladi.
  final removed = <int>{};
  var changed = false;

  for (final r in result.lines) {
    if (r.key < 0 || r.key >= sent.length) continue;
    final line = sent[r.key];
    final qty = r.qty;
    if (!line.isGift || qty == null || qty == line.qty) continue;
    if (qty <= 0) {
      removed.add(r.key);
    } else {
      lines[r.key] = line.copyWith(qty: qty);
    }
    changed = true;
  }

  final extra = <CartLine>[];
  for (final g in result.gifts) {
    final productId = g.productId;
    if (productId == null || g.qtyDue <= 0) continue;

    final i = lines.indexWhere((l) =>
        l.isGift && l.productId == productId && l.promoId == g.promotionId);
    if (i >= 0 && !removed.contains(i)) {
      lines[i] = lines[i].copyWith(qty: lines[i].qty + g.qtyDue);
      changed = true;
      continue;
    }
    final j = extra.indexWhere((l) =>
        l.productId == productId && l.promoId == g.promotionId);
    if (j >= 0) {
      extra[j] = extra[j].copyWith(qty: extra[j].qty + g.qtyDue);
      changed = true;
      continue;
    }
    final p = product(g.promotionId, productId);
    if (p == null) continue;
    extra.add(CartLine.gift(
      product: p,
      promotionId: g.promotionId,
      qty: g.qtyDue,
    ));
    changed = true;
  }

  if (!changed) return null;
  return [
    for (var i = 0; i < lines.length; i++)
      if (!removed.contains(i)) lines[i],
    ...extra,
  ];
}

/// Mijoz sovg'ani almashtirdi: shu aksiyaning **hamma** sovg'a qatori
/// o'rniga bitta yangi qator ([product], [qty]) qo'yiladi. Yangi qator
/// birinchi o'chirilgan qator o'rnida turadi (yo'q bo'lsa — oxirida).
List<CartLine> swapGift({
  required List<CartLine> lines,
  required int promotionId,
  required Product product,
  required double qty,
}) {
  final gift = CartLine.gift(
    product: product,
    promotionId: promotionId,
    qty: qty,
  );
  final result = <CartLine>[];
  var placed = false;
  for (final l in lines) {
    if (l.isGift && l.promoId == promotionId) {
      if (!placed) {
        result.add(gift);
        placed = true;
      }
      continue;
    }
    result.add(l);
  }
  if (!placed) result.add(gift);
  return result;
}
