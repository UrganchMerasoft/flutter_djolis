import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_djolis/models/promotion.dart';

const _item = '''
{
  "id": 31, "code": "AK-10+1", "name": "10 ta olsangiz 1 ta bepul",
  "summary": "10 dona → 1 dona bepul", "rewardKind": "GIFT",
  "giftText": "Krem A, Krem B dan bittasi",
  "dateFrom": "2026-12-01", "dateTo": "2026-12-31",
  "daysOfWeekMask": null, "standalone": false,
  "imageUrl": "/files/promotion/31/main.jpg",
  "imageThumbnailUrl": "/files/promotion/31/main_thumb.jpg",
  "imageMediumUrl": "/files/promotion/31/main_medium.jpg",
  "limitPerCustomer": 1, "limitPeriod": "MONTH",
  "timesUsed": 0, "timesLeft": 1
}
''';

const _detail = '''
{
  "promotion": $_item,
  "description": "Dekabr oyi davomida har 10 dona krem uchun 1 dona sovg'a.",
  "currencyId": null,
  "conditions": [ { "index": 0, "measure": "QTY", "min": 10, "setText": "Tovarlar: Krem A, Krem B" } ],
  "repeat": true,
  "maxTimesPerDocument": 3,
  "giftQty": 1,
  "giftChoice": "LIST",
  "giftProductIds": [1001, 1002],
  "budgetGiftLeft": 480,
  "budgetAmountLeft": null,
  "products": [
    { "conditionIndexes": [0], "giftAllowed": true,
      "product": { "id": 1001, "code": "A-1001", "name": "Krem A", "unitPrice": 126.00,
                   "currencyId": "UZS", "stock": 240, "baseUomName": "dona" } }
  ],
  "productsTruncated": false,
  "files": [ { "id": 77, "name": "aksiya.pdf", "mimeType": "application/pdf", "size": 182044,
               "kind": "FILE", "url": "https://example.com/signed" } ]
}
''';

Map<String, dynamic> _itemWith(Map<String, dynamic> patch) =>
    {...(jsonDecode(_item) as Map<String, dynamic>), ...patch};

void main() {
  test('ro\'yxat elementi spec §5 misolidan', () {
    final p = PromotionItem.tryParse(jsonDecode(_item))!;
    expect(p.id, 31);
    expect(p.code, 'AK-10+1');
    expect(p.rewardKind, 'GIFT');
    expect(p.giftText, 'Krem A, Krem B dan bittasi');
    expect(p.dateFrom, DateTime(2026, 12, 1));
    expect(p.dateTo, DateTime(2026, 12, 31));
    expect(p.daysOfWeekMask, isNull);
    expect(p.standalone, isFalse);
    expect(p.imageThumbnailUrl, '/files/promotion/31/main_thumb.jpg');
    expect(p.limitPerCustomer, 1);
    expect(p.limitPeriod, 'MONTH');
    expect(p.timesLeft, 1);
    expect(p.usedUp, isFalse);
  });

  test('timesLeft 0 — usedUp, null — cheklovsiz', () {
    expect(PromotionItem.tryParse(_itemWith({'timesLeft': 0}))!.usedUp, isTrue);
    expect(
      PromotionItem.tryParse(_itemWith({'timesLeft': null}))!.usedUp,
      isFalse,
    );
  });

  test('id yoki name yo\'q element — null', () {
    expect(PromotionItem.tryParse(_itemWith({'id': null})), isNull);
    expect(PromotionItem.tryParse(_itemWith({'name': null})), isNull);
    expect(PromotionItem.tryParse(_itemWith({'name': '  '})), isNull);
    expect(PromotionItem.tryParse('x'), isNull);
    expect(PromotionItem.tryParse(null), isNull);
  });

  test('buzuq sana — element null', () {
    expect(PromotionItem.tryParse(_itemWith({'dateTo': 'abc'})), isNull);
    expect(PromotionItem.tryParse(_itemWith({'dateFrom': null})), isNull);
  });

  test('noma\'lum rewardKind saqlanadi', () {
    final p = PromotionItem.tryParse(_itemWith({'rewardKind': 'BUNDLE'}))!;
    expect(p.rewardKind, 'BUNDLE');
  });

  test('mask 16 — faqat juma, null — hamma kun', () {
    expect(promotionWeekdays(16), [DateTime.friday]);
    expect(promotionWeekdays(null), hasLength(7));
    expect(promotionWeekdays(1), [DateTime.monday]);
    expect(promotionWeekdays(64), [DateTime.sunday]);
    expect(promotionWeekdays(0), isEmpty);
  });

  test('kartochka spec §6 misolidan', () {
    final d = PromotionDetail.fromJson(jsonDecode(_detail));
    expect(d.promotion.id, 31);
    expect(d.description, startsWith('Dekabr'));
    expect(d.currencyId, isNull);
    expect(d.conditions.single.measure, 'QTY');
    expect(d.conditions.single.min, 10);
    expect(d.conditions.single.setText, 'Tovarlar: Krem A, Krem B');
    expect(d.repeat, isTrue);
    expect(d.maxTimesPerDocument, 3);
    expect(d.giftQty, 1);
    expect(d.giftChoice, 'LIST');
    expect(d.giftProductIds, [1001, 1002]);
    expect(d.budgetGiftLeft, 480);
    expect(d.budgetAmountLeft, isNull);
    expect(d.products.single.product.id, 1001);
    expect(d.products.single.product.unitPrice, 126);
    expect(d.products.single.giftAllowed, isTrue);
    expect(d.products.single.giftOnly, isFalse);
    expect(d.productsTruncated, isFalse);
    expect(d.files.single.url, startsWith('https://'));
    expect(d.files.single.size, 182044);
  });

  test('faqat sovg\'a mahsuloti — giftOnly', () {
    final json = jsonDecode(_detail) as Map<String, dynamic>;
    (json['products'] as List)[0]['conditionIndexes'] = <int>[];
    final d = PromotionDetail.fromJson(json);
    expect(d.products.single.giftOnly, isTrue);
  });

  test('ro\'yxatlar null kelsa bo\'sh', () {
    final json = jsonDecode(_detail) as Map<String, dynamic>
      ..['conditions'] = null
      ..['giftProductIds'] = null
      ..['products'] = null
      ..['files'] = null;
    final d = PromotionDetail.fromJson(json);
    expect(d.conditions, isEmpty);
    expect(d.giftProductIds, isEmpty);
    expect(d.products, isEmpty);
    expect(d.files, isEmpty);
  });

  test('buzuq products elementi tashlanadi, qolgani o\'qiladi', () {
    final json = jsonDecode(_detail) as Map<String, dynamic>;
    final good = (json['products'] as List).first;
    json['products'] = [
      'x',
      {'conditionIndexes': [0], 'giftAllowed': false},
      {'conditionIndexes': [0], 'product': {'name': 'idsiz'}},
      good,
    ];
    final d = PromotionDetail.fromJson(json);
    expect(d.products, hasLength(1));
    expect(d.products.single.product.id, 1001);
  });
}
