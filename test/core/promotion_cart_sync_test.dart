import 'package:flutter_djolis/core/promotion_cart_sync.dart';
import 'package:flutter_djolis/models/cart_line.dart';
import 'package:flutter_djolis/models/product.dart';
import 'package:flutter_djolis/models/promotion_evaluation.dart';
import 'package:flutter_test/flutter_test.dart';

Product _product(int id, String name) => Product(
      id: id,
      name: name,
      featured: false,
      bestseller: false,
      baseUomName: 'дона',
      unitPrice: 1000,
    );

CartLine _paid(int id, double qty) => CartLine(
      productId: id,
      name: 'P$id',
      uomId: 5,
      uomName: 'дона',
      factor: 1,
      base: true,
      qty: qty,
      unitPrice: 1000,
    );

CartLine _gift(int id, double qty, {int promo = 7}) =>
    CartLine.gift(product: _product(id, 'P$id'), promotionId: promo, qty: qty);

PromotionEvaluation _eval({
  List<PromotionLineResult> lines = const [],
  List<GiftDue> gifts = const [],
}) =>
    PromotionEvaluation(
      applied: const [],
      notApplied: const [],
      hints: const [],
      lines: lines,
      adjustments: const [],
      gifts: gifts,
    );

GiftDue _due(int promo, double qty, int? productId) => GiftDue(
      promotionId: promo,
      qtyDue: qty,
      boughtProductIds: const [],
      productId: productId,
    );

Product? _lookup(int promo, int id) => _product(id, 'P$id');

void main() {
  group('applyPromotionResult', () {
    test('javoblar §2 misoli: Krem B ga 1 qo\'shiladi, Krem A qo\'shilmaydi',
        () {
      // Krem A (1001) sotib olingan, mijoz o'zi Krem B (1002) ni tanlagan.
      final sent = [_paid(1001, 2), _gift(1002, 1)];
      final r = applyPromotionResult(
        sent: sent,
        current: sent,
        result: _eval(
          lines: const [
            PromotionLineResult(key: 1, promoRole: 'GIFT', promoId: 7, qty: 1),
          ],
          gifts: [_due(7, 1, 1002)],
        ),
        product: _lookup,
      );
      expect(r, isNotNull);
      expect(r!.length, 2);
      expect(r[0].productId, 1001);
      expect(r[0].isGift, isFalse);
      expect(r[1].productId, 1002);
      expect(r[1].qty, 2);
      expect(r.where((l) => l.productId == 1001 && l.isGift), isEmpty);
    });

    test('lines[].qty 0 — sovg\'a qatori o\'chadi', () {
      final sent = [_paid(1, 3), _gift(2, 1)];
      final r = applyPromotionResult(
        sent: sent,
        current: sent,
        result: _eval(lines: const [
          PromotionLineResult(key: 1, promoRole: 'GIFT', promoId: 7, qty: 0),
        ]),
        product: _lookup,
      );
      expect(r!.map((l) => l.productId), [1]);
    });

    test('lines[].qty 1 (2 dan) — qisqaradi', () {
      final sent = [_paid(1, 3), _gift(2, 2)];
      final r = applyPromotionResult(
        sent: sent,
        current: sent,
        result: _eval(lines: const [
          PromotionLineResult(key: 1, promoRole: 'GIFT', promoId: 7, qty: 1),
        ]),
        product: _lookup,
      );
      expect(r!.length, 2);
      expect(r[1].qty, 1);
      expect(r[1].isGift, isTrue);
    });

    test('qtyDue — mavjud qatorga qo\'shiladi, yangi qator ochilmaydi', () {
      final sent = [_paid(1, 3), _gift(2, 1)];
      final r = applyPromotionResult(
        sent: sent,
        current: sent,
        result: _eval(gifts: [_due(7, 2, 2)]),
        product: _lookup,
      );
      expect(r!.length, 2);
      expect(r[1].qty, 3);
    });

    test('sovg\'a qatori yo\'q — CartLine.gift bilan yaratiladi, baza birligida',
        () {
      final sent = [_paid(1, 3)];
      final r = applyPromotionResult(
        sent: sent,
        current: sent,
        result: _eval(gifts: [_due(7, 1.5, 9)]),
        product: _lookup,
      );
      expect(r!.length, 2);
      final g = r[1];
      expect(g.productId, 9);
      expect(g.isGift, isTrue);
      expect(g.promoId, 7);
      expect(g.qty, 1.5);
      expect(g.base, isTrue);
      expect(g.factor, 1);
    });

    test('needsChoice — hech narsa o\'zgarmaydi, null', () {
      final sent = [_paid(1, 3)];
      final r = applyPromotionResult(
        sent: sent,
        current: sent,
        result: _eval(gifts: [_due(7, 1, null)]),
        product: _lookup,
      );
      expect(r, isNull);
    });

    test('sent current dan farq qiladi — null', () {
      final sent = [_paid(1, 3), _gift(2, 2)];
      final current = [_paid(1, 4), _gift(2, 2)];
      final r = applyPromotionResult(
        sent: sent,
        current: current,
        result: _eval(gifts: [_due(7, 1, 2)]),
        product: _lookup,
      );
      expect(r, isNull);
    });

    test('product topilmadi — o\'sha sovg\'a o\'tkazib yuboriladi', () {
      final sent = [_paid(1, 3)];
      final r = applyPromotionResult(
        sent: sent,
        current: sent,
        result: _eval(gifts: [_due(7, 1, 9), _due(8, 1, 10)]),
        product: (promo, id) => id == 9 ? null : _product(id, 'P$id'),
      );
      expect(r!.length, 2);
      expect(r[1].productId, 10);
      expect(r[1].promoId, 8);
    });
  });

  group('swapGift', () {
    test('swapGift: A va B sovg\'alari o\'rniga bitta C', () {
      final lines = [
        _paid(1, 3),
        _gift(2, 1),
        _gift(3, 1),
        _gift(4, 1, promo: 8),
      ];
      final r = swapGift(
        lines: lines,
        promotionId: 7,
        product: _product(5, 'C'),
        qty: 2,
      );
      expect(r.length, 3);
      expect(r.where((l) => l.isGift && l.promoId == 7).length, 1);
      final c = r.firstWhere((l) => l.productId == 5);
      expect(c.qty, 2);
      expect(c.promoId, 7);
      // Boshqa aksiyaning sovg'asiga tegilmaydi.
      expect(r.any((l) => l.productId == 4 && l.promoId == 8), isTrue);
    });
  });
}
