import 'dart:convert';

import 'package:flutter_djolis/models/promotion_evaluation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec §7 misoli, javoblar bo'yicha tuzatilgan: `value: 10.50`,
/// `gifts[0].productId: 1002`, to'rt summa maydoni.
const _eval = '''
{
  "applied": [
    { "applied": { "promotionId": 31, "version": 2, "code": "AK-10+1",
                   "name": "10 ta olsangiz 1 ta bepul", "type": "BUY_X_GET_Y",
                   "rewardKind": "GIFT", "times": 2, "giftEntitled": 2,
                   "giftGiven": 1, "giftUnclaimed": 1, "giftChoice": "LIST",
                   "discountPercent": null, "value": 10.50, "currencyId": "UZS",
                   "lineKeys": [1, 2], "fixed": false, "giftByProduct": [] },
      "text": "«10 ta olsangiz 1 ta bepul»: 2 dona bepul, yana 1 dona tanlang" }
  ],
  "notApplied": [],
  "hints": [
    { "hint": { "promotionId": 44, "code": "SK-5", "name": "5% chegirma",
                "kind": "QUALIFY", "missing": [] },
      "text": "Yana 120000 so'mlik xarid qiling — 5% chegirma" }
  ],
  "lines": [
    { "key": 2, "promoRole": "GIFT", "promoId": 31, "promoVersion": 2,
      "discountType": "PERCENTAGE", "discountValue": 100, "qty": 1 }
  ],
  "adjustments": [],
  "gifts": [
    { "promotionId": 31, "giftChoice": "LIST", "qtyDue": 1, "productId": 1002,
      "allowedProductIds": [1001, 1002], "boughtProductIds": [1001] }
  ],
  "subtotalAmount": 252.00,
  "discountAmount": 0.00,
  "totalAmount": 252.00,
  "currencyId": "UZS"
}
''';

Map<String, dynamic> _json(String s) => jsonDecode(s) as Map<String, dynamic>;

Map<String, dynamic> _applied(num value, String currency) => {
      'applied': {
        'promotionId': 1,
        'times': 1,
        'value': value,
        'currencyId': currency,
      },
      'text': 't',
    };

void main() {
  group('PromotionEvaluation', () {
    test('evaluate javobi o\'qiladi', () {
      final e = PromotionEvaluation.fromJson(_json(_eval));
      expect(e.applied.single.giftUnclaimed, 1);
      expect(e.applied.single.text, contains('bepul'));
      expect(e.applied.single.lineKeys, [1, 2]);
      expect(e.hints.single.kind, 'QUALIFY');
      expect(e.hints.single.promotionId, 44);
      expect(e.lines.single.key, 2);
      expect(e.lines.single.promoRole, 'GIFT');
      expect(e.gifts.single.productId, 1002);
      expect(e.gifts.single.needsChoice, isFalse);
      expect(e.needsGiftChoice, isFalse);
      expect(e.totalAmount, 252.00);
      expect(e.currencyId, 'UZS');
    });

    test('gifts: productId null va qtyDue > 0 — tanlov kerak', () {
      final e = PromotionEvaluation.fromJson({
        'gifts': [
          {
            'promotionId': 31,
            'giftChoice': 'LIST',
            'qtyDue': 1,
            'productId': null,
            'allowedProductIds': [1001, 1002],
            'boughtProductIds': [1001],
          },
        ],
      });
      expect(e.gifts.single.needsChoice, isTrue);
      expect(e.needsGiftChoice, isTrue);
      expect(e.gifts.single.allowedProductIds, [1001, 1002]);
    });

    test('benefit faqat javob valyutasidagi value larni qo\'shadi', () {
      final e = PromotionEvaluation.fromJson({
        'currencyId': 'UZS',
        'applied': [_applied(10.5, 'UZS'), _applied(3, 'USD')],
      });
      expect(e.benefit, 10.5);
    });

    test('quietNotApplied: noma\'lum sabab ko\'rsatilmaydi (allowlist)', () {
      final e = PromotionEvaluation.fromJson({
        'notApplied': [
          {'promotionId': 5, 'reason': 'SOMETHING_NEW'},
          {'promotionId': 6, 'reason': 'MIN_NOT_REACHED'},
          {'promotionId': 7},
        ],
      });
      expect(e.quietNotApplied, isEmpty);
    });

    test('quietNotApplied: faqat CUSTOMER_LIMIT_REACHED va BUDGET_EXHAUSTED',
        () {
      final e = PromotionEvaluation.fromJson({
        'notApplied': [
          {
            'promotionId': 1,
            'reason': 'NOT_COMBINABLE',
            'blockedByPromotionId': 31
          },
          {'promotionId': 2, 'reason': 'NOT_SELECTED'},
          {'promotionId': 3, 'name': 'X', 'reason': 'CUSTOMER_LIMIT_REACHED'},
          {'promotionId': 4, 'reason': 'BUDGET_EXHAUSTED'},
        ],
      });
      expect(e.notApplied, hasLength(4));
      expect(e.quietNotApplied.map((n) => n.promotionId), [3, 4]);
    });

    test('summalar yo\'q (eski deploy) — null, xato emas', () {
      final e = PromotionEvaluation.fromJson({'applied': [], 'lines': []});
      expect(e.subtotalAmount, isNull);
      expect(e.discountAmount, isNull);
      expect(e.totalAmount, isNull);
      expect(e.currencyId, isNull);
      expect(e.benefit, 0);
      expect(e.needsGiftChoice, isFalse);
    });

    test('ro\'yxatlar null — bo\'sh; buzuq elementlar tashlanadi', () {
      final e = PromotionEvaluation.fromJson({
        'applied': null,
        'hints': [
          5,
          {
            'hint': {'kind': 'QUALIFY'},
            'text': 'x',
          },
        ],
        'lines': [
          {'promoRole': 'GIFT'},
          'x',
        ],
        'gifts': [
          {'qtyDue': 1},
        ],
      });
      expect(e.applied, isEmpty);
      expect(e.hints, isEmpty);
      expect(e.lines, isEmpty);
      expect(e.gifts, isEmpty);
    });

    test('noma\'lum adjustment kind saqlanadi', () {
      final e = PromotionEvaluation.fromJson({
        'adjustments': [
          {
            'key': 1,
            'productId': 1002,
            'kind': 'GIFT_SWAPPED',
            'promoId': 31,
            'before': 2,
            'after': 1,
            'reason': 'SOMETHING_NEW',
            'text': 'Almashtirildi',
          },
        ],
      });
      final a = e.adjustments.single;
      expect(a.kind, 'GIFT_SWAPPED');
      expect(a.reason, 'SOMETHING_NEW');
      expect(a.before, 2);
      expect(a.after, 1);
      expect(a.text, 'Almashtirildi');
    });
  });

  group('PromotionAdjustment', () {
    test('text bo\'sh — element tashlanmaydi; before/after yo\'q — 0', () {
      final a = PromotionAdjustment.tryParse(
        {'key': 0, 'productId': 7, 'kind': 'GIFT_REMOVED'},
      );
      expect(a, isNotNull);
      expect(a!.text, '');
      expect(a.before, 0);
      expect(a.after, 0);
      expect(a.reason, isNull);
      expect(a.promoId, isNull);
    });

    test('key yo\'q yoki JSON obyekt emas — null', () {
      expect(
          PromotionAdjustment.tryParse({'productId': 7, 'kind': 'X'}), isNull);
      expect(PromotionAdjustment.tryParse('x'), isNull);
    });
  });
}
