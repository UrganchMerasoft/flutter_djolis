import 'dart:convert';

import 'package:flutter_djolis/models/credit_limit.dart';
import 'package:flutter_djolis/models/customer_location.dart';
import 'package:flutter_djolis/models/eshop_order.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String body) => jsonDecode(body) as Map<String, dynamic>;

/// `GET /eshop/orders/{id}` ning to'liq javobi (§12): har bir maydon bor.
const _fullOrder = '''
{"id":9012,"orderNumber":"SO-009012","orderDate":"2026-10-22",
 "deliveryDate":"2026-10-24","currencyId":"UZS","status":"ACCEPTED",
 "totalAmount":252000,"notes":"Eshik oldiga","customerLocationId":55,
 "customerLocationAddress":"Toshkent, Drujba 12",
 "items":[{"productId":4410,"productCode":"K4410","productName":"Krem","qty":2,
   "unitPrice":126000,"amount":252000,"uomId":3,"uomName":"kor",
   "cashbackPercent":1.5,"cashbackAmount":3780}],
 "invoiceIds":[771,772],"paymentMethod":"CREDIT","creditUntilDate":"2026-11-25",
 "paymentNotes":"25-sanaga qadar","cashbackCurrencyId":"USD",
 "cashbackAmount":3780,"cashbackHoldAmount":0}
''';

/// Nullable bo'lishi mumkin bo'lgan hamma maydon yo'q: faqat `id`, `status`,
/// `items` va `invoiceIds`.
const _bareOrder = '{"id":9013,"status":"DRAFT","items":[],"invoiceIds":[]}';

void main() {
  group('CustomerLocation', () {
    test('koordinatalar va isDefault o\'qiladi (N21)', () {
      final l = CustomerLocation.fromJson(_json(
        '{"id":702,"address":"Ikkinchi manzil","latitude":41.325,'
        '"longitude":69.301,"isDefault":true}',
      ));

      expect(l.latitude, 41.325);
      expect(l.longitude, 69.301);
      expect(l.isDefault, isTrue);
    });

    test('deploydan oldingi shakl: koordinata null, isDefault false', () {
      final l = CustomerLocation.fromJson(_json('{"id":55,"address":"Drujba 12"}'));

      expect(l.latitude, isNull);
      expect(l.longitude, isNull);
      expect(l.isDefault, isFalse);
    });

    test('to\'liq manzilni o\'qiydi', () {
      final l = CustomerLocation.fromJson(_json(
        '{"id":55,"address":"Drujba 12","landmark":"Metro yonida","code":"L-55",'
        '"phone":"+998901234567","regionName":"Toshkent","areaName":"Yunusobod"}',
      ));

      expect(l.id, 55);
      expect(l.address, 'Drujba 12');
      expect(l.landmark, 'Metro yonida');
      expect(l.code, 'L-55');
      expect(l.phone, '+998901234567');
      expect(l.regionName, 'Toshkent');
      expect(l.areaName, 'Yunusobod');
    });

    test('displayName: address bo\'lsa o\'sha ishlatiladi', () {
      final l = CustomerLocation.fromJson(_json(
        '{"id":55,"address":"Drujba 12","landmark":"Metro yonida","code":"L-55"}',
      ));

      expect(l.displayName, 'Drujba 12');
    });

    test('displayName: address yo\'q bo\'lsa landmark ga tushadi', () {
      final l = CustomerLocation.fromJson(_json(
        '{"id":55,"address":null,"landmark":"Metro yonida","code":"L-55"}',
      ));

      expect(l.displayName, 'Metro yonida');
    });

    test('displayName: address va landmark yo\'q bo\'lsa code ga tushadi', () {
      final l = CustomerLocation.fromJson(
        _json('{"id":55,"address":null,"landmark":null,"code":"L-55"}'),
      );

      expect(l.displayName, 'L-55');
    });

    test('displayName: uchtasi ham yo\'q bo\'lsa #id qoladi', () {
      final l = CustomerLocation.fromJson(
        _json('{"id":55,"address":null,"landmark":null,"code":null}'),
      );

      expect(l.displayName, '#55');
    });

    test('bo\'sh satr ham "yo\'q" deb o\'qiladi va zahiraga o\'tadi', () {
      final l = CustomerLocation.fromJson(
        _json('{"id":55,"address":"   ","landmark":"","code":"L-55"}'),
      );

      expect(l.address, isNull);
      expect(l.landmark, isNull);
      expect(l.displayName, 'L-55');
    });

    test('id dan boshqa hamma maydoni null bo\'lgan manzil (Q125)', () {
      final l = CustomerLocation.fromJson(_json(
        '{"id":7,"address":null,"landmark":null,"code":null,"phone":null,'
        '"regionName":null,"areaName":null}',
      ));

      expect(l.id, 7);
      expect(l.address, isNull);
      expect(l.landmark, isNull);
      expect(l.code, isNull);
      expect(l.phone, isNull);
      expect(l.regionName, isNull);
      expect(l.areaName, isNull);
      expect(l.displayName, '#7');
    });

    test('maydonlar butunlay yo\'q bo\'lsa ham exception tashlanmaydi', () {
      final l = CustomerLocation.fromJson(_json('{"id":7}'));

      expect(l.id, 7);
      expect(l.displayName, '#7');
    });

    test('noto\'g\'ri turdagi maydon null bo\'ladi, id esa 0 ga tushadi', () {
      final l = CustomerLocation.fromJson(_json(
        '{"id":"55","address":42,"landmark":true,"code":[],"phone":{},'
        '"regionName":1.5,"areaName":0}',
      ));

      expect(l.id, 0, reason: 'satr id yuborilsa manzil ishlatib bo\'lmaydi');
      expect(l.address, isNull);
      expect(l.landmark, isNull);
      expect(l.code, isNull);
      expect(l.phone, isNull);
      expect(l.regionName, isNull);
      expect(l.areaName, isNull);
      expect(l.displayName, '#0');
    });
  });

  group('CreditLimit', () {
    test('§9 dagi to\'liq javobni o\'qiydi', () {
      final c = CreditLimit.fromJson(_json(
        '{"hasLimit":true,"creditLimit":1000,"currentDebt":800,"openOrders":150,'
        '"availableLimit":50,"exceeded":false,"enforced":true,"currencyId":"USD",'
        '"asOfDate":"2026-10-22"}',
      ));

      expect(c.hasLimit, isTrue);
      expect(c.creditLimit, 1000);
      expect(c.currentDebt, 800);
      expect(c.openOrders, 150);
      expect(c.availableLimit, 50);
      expect(c.exceeded, isFalse);
      expect(c.enforced, isTrue);
      expect(c.currencyId, 'USD');
      expect(c.asOfDate, DateTime.utc(2026, 10, 22));
    });

    test('hasLimit false: limit maydonlari null, blok yashiriladi', () {
      final c = CreditLimit.fromJson(_json(
        '{"hasLimit":false,"creditLimit":null,"currentDebt":0,"openOrders":0,'
        '"availableLimit":null,"exceeded":false,"enforced":false,'
        '"currencyId":"USD","asOfDate":"2026-10-22"}',
      ));

      expect(c.hasLimit, isFalse);
      expect(c.creditLimit, isNull);
      expect(c.availableLimit, isNull);
      expect(c.shouldWarn, isFalse);
    });

    test('shouldWarn: exceeded true bo\'lsa ogohlantiriladi', () {
      final c = CreditLimit.fromJson(_json(
        '{"hasLimit":true,"creditLimit":1000,"availableLimit":120,'
        '"exceeded":true,"enforced":true,"currencyId":"USD"}',
      ));

      expect(c.shouldWarn, isTrue,
          reason: 'availableLimit musbat bo\'lsa ham server oshganini aytdi');
    });

    test('shouldWarn: availableLimit nol bo\'lsa ogohlantiriladi', () {
      final c = CreditLimit.fromJson(_json(
        '{"hasLimit":true,"creditLimit":1000,"availableLimit":0,'
        '"exceeded":false,"enforced":true,"currencyId":"USD"}',
      ));

      expect(c.shouldWarn, isTrue);
    });

    test('shouldWarn: availableLimit manfiy bo\'lsa ogohlantiriladi', () {
      final c = CreditLimit.fromJson(_json(
        '{"hasLimit":true,"creditLimit":1000,"availableLimit":-20.5,'
        '"exceeded":false,"enforced":false,"currencyId":"USD"}',
      ));

      expect(c.shouldWarn, isTrue);
    });

    test('shouldWarn: limit yetarli bo\'lsa ogohlantirilmaydi', () {
      final c = CreditLimit.fromJson(_json(
        '{"hasLimit":true,"creditLimit":1000,"availableLimit":50,'
        '"exceeded":false,"enforced":true,"currencyId":"USD"}',
      ));

      expect(c.shouldWarn, isFalse,
          reason: 'qolgan hollarda qaror serverda (409 CREDIT_LIMIT_EXCEEDED)');
    });

    test('shouldWarn: availableLimit yo\'q va exceeded false — ogohlantirish yo\'q', () {
      final c = CreditLimit.fromJson(
        _json('{"hasLimit":true,"exceeded":false,"enforced":false,"currencyId":"USD"}'),
      );

      expect(c.availableLimit, isNull);
      expect(c.shouldWarn, isFalse);
    });

    test('valyuta kodi kelmasa USD deb o\'ylab topilmaydi', () {
      final c = CreditLimit.fromJson(
        _json('{"hasLimit":true,"availableLimit":50,"exceeded":false,"enforced":false}'),
      );

      expect(c.currencyId, isEmpty);
    });

    test('noto\'g\'ri turdagi bayroq false, buzuq sana null bo\'ladi', () {
      final c = CreditLimit.fromJson(_json(
        '{"hasLimit":"true","exceeded":1,"enforced":"yes","availableLimit":[],'
        '"currencyId":7,"asOfDate":"buzuq-sana"}',
      ));

      expect(c.hasLimit, isFalse);
      expect(c.exceeded, isFalse);
      expect(c.enforced, isFalse);
      expect(c.availableLimit, isNull);
      expect(c.currencyId, isEmpty);
      expect(c.asOfDate, isNull);
      expect(c.shouldWarn, isFalse);
    });
  });

  group('EshopOrder', () {
    test('to\'liq javobni o\'qiydi (§12)', () {
      final o = EshopOrder.fromJson(_json(_fullOrder));

      expect(o.id, 9012);
      expect(o.orderNumber, 'SO-009012');
      expect(o.orderDate, DateTime.utc(2026, 10, 22));
      expect(o.deliveryDate, DateTime.utc(2026, 10, 24));
      expect(o.currencyId, 'UZS');
      expect(o.status, 'ACCEPTED');
      expect(o.totalAmount, 252000);
      expect(o.notes, 'Eshik oldiga');
      expect(o.customerLocationId, 55);
      expect(o.customerLocationAddress, 'Toshkent, Drujba 12');
      expect(o.invoiceIds, [771, 772]);
      expect(o.paymentMethod, 'CREDIT');
      expect(o.creditUntilDate, DateTime.utc(2026, 11, 25));
      expect(o.paymentNotes, '25-sanaga qadar');
      expect(o.cashbackCurrencyId, 'USD');
      expect(o.cashbackAmount, 3780);
      expect(o.cashbackHoldAmount, 0);

      final item = o.items.single;
      expect(item.productId, 4410);
      expect(item.productCode, 'K4410');
      expect(item.productName, 'Krem');
      expect(item.qty, 2);
      expect(item.unitPrice, 126000);
      expect(item.amount, 252000);
      expect(item.uomId, 3);
      expect(item.uomName, 'kor');
      expect(item.cashbackPercent, 1.5);
      expect(item.cashbackAmount, 3780);
    });

    test('nullable maydonlarning hammasi yo\'q bo\'lsa ham o\'qiladi', () {
      final o = EshopOrder.fromJson(_json(_bareOrder));

      expect(o.id, 9013);
      expect(o.status, 'DRAFT');
      expect(o.items, isEmpty);
      expect(o.invoiceIds, isEmpty);
      expect(o.orderNumber, isNull);
      expect(o.orderDate, isNull);
      expect(o.deliveryDate, isNull);
      expect(o.currencyId, isNull);
      expect(o.totalAmount, isNull);
      expect(o.notes, isNull);
      expect(o.customerLocationId, isNull);
      expect(o.customerLocationAddress, isNull);
      expect(o.paymentMethod, isNull);
      expect(o.creditUntilDate, isNull);
      expect(o.paymentNotes, isNull);
      expect(o.cashbackCurrencyId, isNull);
      expect(o.cashbackAmount, isNull);
      expect(o.cashbackHoldAmount, isNull);
    });

    test('nullable maydonlar ochiq-oydin null bo\'lib kelsa ham', () {
      final o = EshopOrder.fromJson(_json(
        '{"id":9014,"orderNumber":null,"orderDate":null,"deliveryDate":null,'
        '"currencyId":null,"status":"PROCESSING","totalAmount":null,"notes":null,'
        '"customerLocationId":null,"customerLocationAddress":null,"items":[],'
        '"invoiceIds":[],"paymentMethod":null,"creditUntilDate":null,'
        '"paymentNotes":null,"cashbackCurrencyId":null,"cashbackAmount":null,'
        '"cashbackHoldAmount":null}',
      ));

      expect(o.id, 9014);
      expect(o.status, 'PROCESSING');
      expect(o.deliveryDate, isNull);
      expect(o.paymentMethod, isNull,
          reason: 'ofis kiritgan buyurtmada paymentMethod null bo\'ladi');
      expect(o.cashbackHoldAmount, isNull);
    });

    test('items yoki invoiceIds massiv bo\'lmasa bo\'sh ro\'yxat bo\'ladi', () {
      final o = EshopOrder.fromJson(
        _json('{"id":9015,"status":"ACCEPTED","items":{},"invoiceIds":"771"}'),
      );

      expect(o.items, isEmpty);
      expect(o.invoiceIds, isEmpty);
      expect(o.canPrint, isFalse);
    });

    test('buzuq qator tashlab ketiladi, qolgani qaytadi', () {
      final o = EshopOrder.fromJson(_json(
        '{"id":9016,"status":"ACCEPTED","invoiceIds":[],"items":['
        '{"productId":4410,"qty":2,"unitPrice":126000},'
        '"buzuq",'
        '{"productId":null,"qty":5},'
        '{"qty":1},'
        '{"productId":0,"qty":1},'
        '{"productId":4411,"qty":3}]}',
      ));

      expect(o.items.map((i) => i.productId), [4410, 4411]);
    });

    test('qatorning ixtiyoriy maydonlari yo\'q bo\'lsa qator saqlanadi', () {
      final o = EshopOrder.fromJson(_json(
        '{"id":9017,"status":"ACCEPTED","invoiceIds":[],'
        '"items":[{"productId":4410}]}',
      ));

      final item = o.items.single;
      expect(item.productId, 4410);
      expect(item.qty, isNull);
      expect(item.unitPrice, isNull);
      expect(item.uomId, isNull);
      expect(item.uomName, isNull);
    });

    test('EshopOrderItem.tryParse obyekt bo\'lmagan elementni rad etadi', () {
      expect(EshopOrderItem.tryParse('buzuq'), isNull);
      expect(EshopOrderItem.tryParse(null), isNull);
      expect(EshopOrderItem.tryParse(<String, dynamic>{'qty': 2}), isNull);
      expect(EshopOrderItem.tryParse(<String, dynamic>{'productId': 4410})?.productId, 4410);
    });

    test('canPrint: hisob-faktura bo\'lsa print tugmasi bor', () {
      final o = EshopOrder.fromJson(
        _json('{"id":9018,"status":"COMPLETED","items":[],"invoiceIds":[771]}'),
      );

      expect(o.canPrint, isTrue);
    });

    test('canPrint: hisob-faktura bo\'lmasa print tugmasi yo\'q', () {
      final o = EshopOrder.fromJson(
        _json('{"id":9019,"status":"ACCEPTED","items":[],"invoiceIds":[]}'),
      );

      expect(o.canPrint, isFalse);
    });

    test('canPrint: invoiceIds maydoni butunlay yo\'q bo\'lsa ham false', () {
      final o = EshopOrder.fromJson(_json('{"id":9020,"status":"ACCEPTED","items":[]}'));

      expect(o.invoiceIds, isEmpty);
      expect(o.canPrint, isFalse);
    });

    test('invoiceIds dan buzuq va nolga teng id\'lar tashlanadi', () {
      final o = EshopOrder.fromJson(_json(
        '{"id":9021,"status":"COMPLETED","items":[],'
        '"invoiceIds":[771,"772",null,0,-5,773.5,774]}',
      ));

      expect(o.invoiceIds, [771, 774]);
      expect(o.canPrint, isTrue);
    });

    test('Q52: Active tab\'i statuslari', () {
      for (final status in ['DRAFT', 'ACCEPTED', 'PROCESSING', 'SHIPPED', 'DELIVERED']) {
        final o = EshopOrder.fromJson(
          _json('{"id":1,"status":"$status","items":[],"invoiceIds":[]}'),
        );
        expect(o.isActive, isTrue, reason: '$status Active bo\'lishi kerak');
        expect(o.isArchived, isFalse, reason: '$status arxivda bo\'lmasligi kerak');
      }
    });

    test('Q52: Archive tab\'i statuslari', () {
      for (final status in ['COMPLETED', 'CANCELLED']) {
        final o = EshopOrder.fromJson(
          _json('{"id":1,"status":"$status","items":[],"invoiceIds":[]}'),
        );
        expect(o.isArchived, isTrue, reason: '$status Archive bo\'lishi kerak');
        expect(o.isActive, isFalse, reason: '$status Active bo\'lmasligi kerak');
      }
    });

    test('DELIVERED Active\'da qoladi — Q52 §21.3 ni bekor qiladi', () {
      final o = EshopOrder.fromJson(
        _json('{"id":1,"status":"DELIVERED","items":[],"invoiceIds":[]}'),
      );

      expect(o.isActive, isTrue);
      expect(o.isArchived, isFalse);
    });

    test('noma\'lum yoki yo\'q status hech qaysi tab\'ga tushmaydi', () {
      for (final body in [
        '{"id":1,"status":"ON_HOLD","items":[],"invoiceIds":[]}',
        '{"id":1,"status":null,"items":[],"invoiceIds":[]}',
        '{"id":1,"status":7,"items":[],"invoiceIds":[]}',
        '{"id":1,"items":[],"invoiceIds":[]}',
      ]) {
        final o = EshopOrder.fromJson(_json(body));
        expect(o.isActive, isFalse, reason: body);
        expect(o.isArchived, isFalse, reason: body);
      }
    });
  });
}
