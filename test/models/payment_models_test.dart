import 'dart:convert';

import 'package:flutter_djolis/models/payment_intent.dart';
import 'package:flutter_djolis/models/payment_provider.dart';
import 'package:flutter_djolis/models/customer_card.dart';
import 'package:flutter_djolis/models/saved_card.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String body) => jsonDecode(body) as Map<String, dynamic>;

/// `GET /eshop/payment-providers` qatori: §1 dagi **hamma** maydon bilan
/// (`cardApi` ham bor — yangi server).
const _fullProvider = '''
{"provider":"IPAK_YULI","gatewayId":3,"name":"Ipak Yo'li — main",
 "orderPayment":true,"accountPayment":true,"savedCards":true,
 "currencyId":"UZS","minAmount":1,"maxAmount":50000000,"cardApi":true}
''';

/// Eski server: `cardApi` **kaliti yo'q**, `maxAmount` esa `null` (yuqori
/// chegara yo'q, Q65).
const _oldServerProvider = '''
{"provider":"NGENIUS","gatewayId":7,"name":"N-Genius","orderPayment":true,
 "accountPayment":false,"savedCards":false,"currencyId":"AED","minAmount":1,
 "maxAmount":null}
''';

/// Buyurtma to'lovi javobi (§2.3) — IYB, bank sahifasi bilan.
const _orderIntent = '''
{"orderId":9012,"provider":"iyb","amount":1530394.59,"currencyId":"UZS",
 "checkoutUrl":"https://pay.ipakyulibank.uz/checkout?token=abc",
 "deepLink":"https://pay.ipakyulibank.uz/checkout?token=abc",
 "providerServiceId":41,"existingTransactionId":null,"paymentId":8810,
 "status":"PENDING","expiresAt":"2026-10-15T14:00:00","settlesAmount":120.50,
 "settlesCurrencyId":"USD","fxRate":12700.37,"failureMessage":null}
''';

/// Qarz to'lovi javobi (§3.2): `orderId` **yo'q**, `deepLink` ham hujjatda
/// ko'rsatilmagan.
const _debtIntent = '''
{"provider":"payme","amount":367.25,"currencyId":"AED",
 "checkoutUrl":"https://checkout.paycom.uz/abc","providerServiceId":12,
 "paymentId":null,"status":null,"expiresAt":null,"settlesAmount":100.00,
 "settlesCurrencyId":"USD","fxRate":3.6725,"failureMessage":null}
''';

/// Buyurtma status javobi (§5.1): `status` / `providerTransactionId` / `paidAt`.
const _orderStatus = '''
{"orderId":9012,"provider":"iyb","status":"COMPLETED",
 "providerTransactionId":"IYB-55120","amount":1530394.59,
 "paidAt":1792051200000,"currencyId":"UZS","paymentId":8810,
 "detailStatus":"PAID","failureMessage":null,
 "fiscalUrl":"https://ofd.uz/check/551"}
''';

/// Qarz status javobi (§5.2): **boshqa nomlar** — `state` / `transactionId` /
/// `performTime`.
const _debtStatus = '''
{"provider":"payme","state":"COMPLETED","transactionId":"PAYME-77",
 "amount":1250000,"performTime":1792054800000,"currencyId":"UZS",
 "paymentId":9910,"detailStatus":"PAID","failureMessage":null,
 "fiscalUrl":null}
''';

/// `SavedCardOut` (§6) — hamma maydon bilan.
const _fullCard = '''
{"id":15,"customerId":4410,"provider":"IPAK_YULI","status":"ACTIVE",
 "maskedPan":"9860********1234","expiry":"2912","cardNetwork":"HUMO",
 "cardForm":"PERSONAL","label":"Work card","activatedAt":"2026-10-15T12:00:00",
 "insertAt":"2026-10-15T11:59:00"}
''';

void main() {
  group('PaymentProvider', () {
    test('to\'liq qatorni o\'qiydi', () {
      final p = PaymentProvider.fromJson(_json(_fullProvider));

      expect(p.provider, 'IPAK_YULI');
      expect(p.gatewayId, 3);
      expect(p.name, 'Ipak Yo\'li — main');
      expect(p.orderPayment, isTrue);
      expect(p.accountPayment, isTrue);
      expect(p.savedCards, isTrue);
      expect(p.currencyId, 'UZS');
      expect(p.minAmount, 1);
      expect(p.maxAmount, 50000000);
      expect(p.cardApi, isTrue);
      expect(p.supportsSavedCards, isTrue);
      expect(p.takesCardInApp, isTrue);
    });

    test('maxAmount null = yuqori chegara yo\'q, 0 ga aylanmaydi', () {
      final p = PaymentProvider.fromJson(_json(_oldServerProvider));

      expect(p.maxAmount, isNull);
      expect(p.minAmount, 1);
      expect(p.accountPayment, isFalse);
      expect(p.supportsSavedCards, isFalse);
    });

    test('maxAmount bo\'sh satr ham = yuqori chegara yo\'q (Q170)', () {
      // Jonli server yuqori chegarasiz qatorda `null` emas, **bo'sh satr**
      // yuboradi (§21.13, Q170). Ikkalasi ham bir xil ma'noda o'qilishi
      // kerak: `0` ga aylansa, har qanday summa chegaradan oshib ketardi va
      // to'lov tugmasi hech qachon yonmasdi.
      final p = PaymentProvider.fromJson(_json(
        '{"provider":"IPAK_YULI","gatewayId":3,"accountPayment":true,'
        '"currencyId":"UZS","minAmount":1,"maxAmount":""}',
      ));

      expect(p.maxAmount, isNull);
      expect(p.minAmount, 1);
    });

    test('cardApi kaliti yo\'q (eski server) = false', () {
      final p = PaymentProvider.fromJson(_json(_oldServerProvider));

      expect(_json(_oldServerProvider).containsKey('cardApi'), isFalse);
      expect(p.cardApi, isFalse);
      expect(p.takesCardInApp, isFalse);
    });

    test('cardApi: false (yangi serverda o\'chirilgan rubilnik) ham false', () {
      final p = PaymentProvider.fromJson(
          _json('{"provider":"IPAK_YULI","cardApi":false}'));

      expect(p.takesCardInApp, isFalse);
    });

    test('cardApi mantiqiy qiymat bo\'lmasa false — "true" satri yoqmaydi', () {
      for (final raw in ['"true"', '1', 'null']) {
        final p = PaymentProvider.fromJson(
            _json('{"provider":"IPAK_YULI","cardApi":$raw}'));
        expect(p.takesCardInApp, isFalse, reason: 'cardApi: $raw');
      }
    });

    test('ixtiyoriy kalitlar yo\'q: 0 yoki bo\'sh satr o\'ylab topilmaydi', () {
      final p = PaymentProvider.fromJson(_json('{"provider":"IPAK_YULI"}'));

      expect(p.provider, 'IPAK_YULI');
      // Chegara noma'lum: `0` «chegara yo'q» degan soxta ma'no berardi.
      expect(p.minAmount, isNull);
      expect(p.maxAmount, isNull);
      // Valyutasiz summa ko'rsatilmaydi; bo'sh satr emas, `null`.
      expect(p.currencyId, isNull);
      expect(p.name, isNull);
      // `0` mavjud bo'lmagan gateway bo'lib serverga ketardi.
      expect(p.gatewayId, isNull);
      // Tugmalar ko'rsatilmaydi — bu yerda `false` xavfsiz tomon.
      expect(p.orderPayment, isFalse);
      expect(p.accountPayment, isFalse);
      expect(p.savedCards, isFalse);
      expect(p.cardApi, isFalse);
    });

    test('tryParse: obyekt bo\'lmagan yoki provayderi bo\'sh qator — null', () {
      expect(PaymentProvider.tryParse('buzuq'), isNull);
      expect(PaymentProvider.tryParse(_json('{"gatewayId":3}')), isNull);
      expect(PaymentProvider.tryParse(_json('{"provider":"  "}')), isNull);
      expect(PaymentProvider.tryParse(_json(_fullProvider)), isNotNull);
    });
  });

  group('PaymentIntent — to\'lov yaratish javobi', () {
    test('buyurtma to\'lovining hamma maydoni o\'qiladi', () {
      final p = PaymentIntent.fromJson(_json(_orderIntent));

      expect(p.orderId, 9012);
      expect(p.provider, 'iyb');
      expect(p.amount, 1530394.59);
      expect(p.currencyId, 'UZS');
      expect(p.checkoutUrl, 'https://pay.ipakyulibank.uz/checkout?token=abc');
      expect(p.deepLink, 'https://pay.ipakyulibank.uz/checkout?token=abc');
      expect(p.providerServiceId, 41);
      expect(p.existingTransactionId, isNull);
      expect(p.paymentId, 8810);
      expect(p.status, 'PENDING');
      expect(p.expiresAt, DateTime.utc(2026, 10, 15, 14));
      expect(p.settlesAmount, 120.50);
      expect(p.settlesCurrencyId, 'USD');
      expect(p.fxRate, 12700.37);
      expect(p.failureMessage, isNull);
      expect(p.isPending, isTrue);
      expect(p.isPaid, isFalse);
      expect(p.isFailed, isFalse);
    });

    test('qarz to\'lovida orderId yo\'q, status null — bo\'sh satr qoladi', () {
      final p = PaymentIntent.fromJson(_json(_debtIntent));

      expect(p.orderId, isNull);
      expect(p.provider, 'payme');
      expect(p.checkoutUrl, 'https://checkout.paycom.uz/abc');
      expect(p.deepLink, isNull);
      expect(p.paymentId, isNull);
      // `null` status «PENDING» ga aylantirilmaydi.
      expect(p.status, '');
      expect(p.isPaid, isFalse);
      expect(p.isPending, isFalse);
      expect(p.isFailed, isFalse);
      expect(p.settlesAmount, 100.00);
      expect(p.settlesCurrencyId, 'USD');
    });

    test('saqlangan karta: checkoutUrl null, status darhol yakuniy', () {
      final p = PaymentIntent.fromJson(_json(
          '{"orderId":9012,"provider":"iyb","amount":1500000,'
          '"currencyId":"UZS","checkoutUrl":null,"status":"CANCELLED",'
          '"failureMessage":"Insufficient funds"}'));

      expect(p.checkoutUrl, isNull);
      expect(p.isFailed, isTrue);
      expect(p.failureMessage, 'Insufficient funds');
    });

    test('existingTransactionId raqam bo\'lib kelsa ham satr bo\'ladi', () {
      final asNumber = PaymentIntent.fromJson(
          _json('{"existingTransactionId":550120}'));
      final asText = PaymentIntent.fromJson(
          _json('{"existingTransactionId":"IYB-550120"}'));

      expect(asNumber.existingTransactionId, '550120');
      expect(asText.existingTransactionId, 'IYB-550120');
    });

    test('hamma kalit yo\'q: hech qanday 0 / bo\'sh satr o\'ylab topilmaydi', () {
      final p = PaymentIntent.fromJson(_json('{}'));

      expect(p.orderId, isNull);
      expect(p.provider, isNull);
      expect(p.amount, isNull);
      expect(p.currencyId, isNull);
      expect(p.checkoutUrl, isNull);
      expect(p.deepLink, isNull);
      expect(p.providerServiceId, isNull);
      expect(p.existingTransactionId, isNull);
      expect(p.paymentId, isNull);
      expect(p.detailStatus, isNull);
      expect(p.expiresAt, isNull);
      expect(p.settlesAmount, isNull);
      expect(p.settlesCurrencyId, isNull);
      expect(p.fxRate, isNull);
      expect(p.failureMessage, isNull);
      expect(p.providerTransactionId, isNull);
      expect(p.paidAt, isNull);
      expect(p.fiscalUrl, isNull);
      // Noma'lum holat: uchala getter ham `false`.
      expect(p.status, '');
      expect(p.isPaid, isFalse);
      expect(p.isPending, isFalse);
      expect(p.isFailed, isFalse);
    });

    test('hamma nullable maydon null bo\'lsa ham parse yiqilmaydi', () {
      final p = PaymentIntent.fromJson(_json(
          '{"orderId":9012,"provider":null,"amount":null,"currencyId":null,'
          '"checkoutUrl":null,"deepLink":null,"existingTransactionId":null,'
          '"paymentId":null,"status":null,"detailStatus":null,"expiresAt":null,'
          '"settlesAmount":null,"settlesCurrencyId":null,"fxRate":null,'
          '"failureMessage":null,"providerTransactionId":null,"paidAt":null,'
          '"fiscalUrl":null}'));

      expect(p.orderId, 9012);
      expect(p.provider, isNull);
      expect(p.amount, isNull);
      expect(p.status, '');
      expect(p.paidAt, isNull);
    });
  });

  group('PaymentIntent — ikkala imlo', () {
    test('buyurtma statusi: status / providerTransactionId / paidAt', () {
      final p = PaymentIntent.fromJson(_json(_orderStatus));

      expect(p.status, 'COMPLETED');
      expect(p.isPaid, isTrue);
      expect(p.providerTransactionId, 'IYB-55120');
      // Epoch ms (`LocalDateTime` emas) → Toshkent devor-soati.
      expect(p.paidAt, DateTime.utc(2026, 10, 15, 13));
      expect(p.detailStatus, 'PAID');
      expect(p.fiscalUrl, 'https://ofd.uz/check/551');
    });

    test('qarz statusi: state / transactionId / performTime o\'sha joyga tushadi',
        () {
      final p = PaymentIntent.fromJson(_json(_debtStatus));

      expect(p.status, 'COMPLETED');
      expect(p.isPaid, isTrue);
      expect(p.providerTransactionId, 'PAYME-77');
      expect(p.paidAt, DateTime.utc(2026, 10, 15, 14));
      // Qarz DTO'sida buyurtma id'si yo'q.
      expect(p.orderId, isNull);
      // Faqat IYB to'ldiradi (Q63).
      expect(p.fiscalUrl, isNull);
    });

    test('status qiymatlari: NONE hech qaysi getterga tushmaydi', () {
      PaymentIntent intent(String body) => PaymentIntent.fromJson(_json(body));

      final none = intent('{"status":"NONE","provider":null}');
      expect(none.isPaid, isFalse);
      expect(none.isPending, isFalse);
      expect(none.isFailed, isFalse);
      expect(none.status, 'NONE');

      expect(intent('{"status":"PENDING"}').isPending, isTrue);
      expect(intent('{"state":"PENDING"}').isPending, isTrue);
      expect(intent('{"status":"COMPLETED"}').isPaid, isTrue);
      expect(intent('{"state":"COMPLETED"}').isPaid, isTrue);
      expect(intent('{"status":"CANCELLED"}').isFailed, isTrue);
      expect(intent('{"state":"CANCELLED"}').isFailed, isTrue);
      // Noma'lum qiymat ilovani yiqitmaydi va hech narsa da'vo qilmaydi.
      final unknown = intent('{"status":"SOMETHING_NEW"}');
      expect(unknown.status, 'SOMETHING_NEW');
      expect(unknown.isPaid, isFalse);
    });

    test('buzuq paidAt / performTime yiqitmaydi', () {
      expect(PaymentIntent.fromJson(_json('{"paidAt":"not-a-number"}')).paidAt,
          isNull);
      expect(PaymentIntent.fromJson(_json('{"performTime":0}')).paidAt, isNull);
      expect(PaymentIntent.fromJson(_json('{"paidAt":true}')).paidAt, isNull);
    });
  });

  group('SavedCard', () {
    test('to\'liq qatorni o\'qiydi', () {
      final c = SavedCard.fromJson(_json(_fullCard));

      expect(c.id, 15);
      expect(c.customerId, 4410);
      expect(c.provider, 'IPAK_YULI');
      expect(c.status, 'ACTIVE');
      expect(c.isActive, isTrue);
      expect(c.maskedPan, '9860********1234');
      expect(c.expiry, '2912');
      expect(c.cardNetwork, 'HUMO');
      expect(c.cardForm, 'PERSONAL');
      expect(c.label, 'Work card');
      expect(c.activatedAt, DateTime.utc(2026, 10, 15, 12));
      expect(c.insertAt, DateTime.utc(2026, 10, 15, 11, 59));
    });

    test('nullable maydonlar null: PENDING kartada activatedAt yo\'q', () {
      final c = SavedCard.fromJson(_json(
          '{"id":16,"customerId":4410,"provider":"IPAK_YULI","status":"PENDING",'
          '"maskedPan":"9860********9999","expiry":"3001","cardNetwork":null,'
          '"cardForm":null,"label":null,"activatedAt":null,'
          '"insertAt":"2026-10-15T11:59:00"}'));

      expect(c.cardNetwork, isNull);
      expect(c.cardForm, isNull);
      expect(c.label, isNull);
      expect(c.activatedAt, isNull);
      expect(c.isActive, isFalse);
    });

    test('ixtiyoriy kalitlar yo\'q: bo\'sh satr o\'ylab topilmaydi', () {
      final c = SavedCard.fromJson(_json('{"id":17}'));

      expect(c.id, 17);
      expect(c.customerId, isNull);
      expect(c.provider, isNull);
      expect(c.maskedPan, isNull);
      expect(c.expiry, isNull);
      expect(c.expiryDisplay, isNull);
      expect(c.cardNetwork, isNull);
      expect(c.cardForm, isNull);
      expect(c.label, isNull);
      expect(c.activatedAt, isNull);
      expect(c.insertAt, isNull);
      // Status noma'lum: karta to'lovga taklif qilinmaydi.
      expect(c.status, '');
      expect(c.isActive, isFalse);
    });

    test('expiryDisplay: YYMM → MM/YY', () {
      SavedCard card(String expiry) =>
          SavedCard.fromJson(_json('{"id":15,"expiry":"$expiry"}'));

      expect(card('2912').expiryDisplay, '12/29');
      expect(card('3001').expiryDisplay, '01/30');
      expect(card('2612').expiryDisplay, '12/26');
      // Xom qiymat o'zgarmaydi — teskari tartibni ko'rsatish kerak bo'lsa.
      expect(card('2912').expiry, '2912');
    });

    test('buzuq expiry yiqitmaydi va oy o\'ylab topilmaydi', () {
      SavedCard card(String raw) =>
          SavedCard.fromJson(_json('{"id":15,"expiry":$raw}'));

      // Allaqachon MM/YY: ikkinchi marta o'girilmaydi.
      expect(card('"29/12"').expiryDisplay, isNull);
      expect(card('"291"').expiryDisplay, isNull);
      expect(card('"29120"').expiryDisplay, isNull);
      expect(card('"abcd"').expiryDisplay, isNull);
      // Oy 13 — bunday karta yo'q.
      expect(card('"2913"').expiryDisplay, isNull);
      expect(card('"2900"').expiryDisplay, isNull);
      expect(card('""').expiryDisplay, isNull);
      expect(card('null').expiryDisplay, isNull);
      expect(card('2912').expiryDisplay, isNull); // satr emas, son
    });

    test('tryParse: obyekt bo\'lmagan yoki id siz qator — null', () {
      expect(SavedCard.tryParse('buzuq'), isNull);
      expect(SavedCard.tryParse(_json('{"maskedPan":"9860********1234"}')), isNull);
      expect(SavedCard.tryParse(_json('{"id":0}')), isNull);
      expect(SavedCard.tryParse(_json('{"id":-3}')), isNull);
      expect(SavedCard.tryParse(_json(_fullCard))?.id, 15);
    });
  });
  group('CustomerCard (karta kitobi, §8.5.7)', () {
    const full = '{"id":12,"maskedPan":"561468******2486","expiry":"12/29",'
        '"holderName":"ALISHER KARIMOV","label":"Ish kartasi","isDefault":true,'
        '"expired":false,"lastUsedAt":"2026-10-30T14:05:00",'
        '"insertAt":"2026-10-30T13:50:00"}';

    test('to\'liq qator o\'qiladi', () {
      final c = CustomerCard.fromJson(_json(full));

      expect(c.id, 12);
      expect(c.maskedPan, '561468******2486');
      // Bu yerda muddat **`MM/YY`** — `SavedCard` dagi `YYMM` ning teskarisi.
      expect(c.expiry, '12/29');
      expect(c.holderName, 'ALISHER KARIMOV');
      expect(c.label, 'Ish kartasi');
      expect(c.isDefault, isTrue);
      expect(c.expired, isFalse);
      expect(c.isPayable, isTrue);
      expect(c.lastUsedAt, DateTime.utc(2026, 10, 30, 14, 5));
    });

    test('muddati o\'tgan karta to\'lovga yaramaydi, lekin qator qoladi', () {
      final c = CustomerCard.fromJson(_json(
        '{"id":13,"maskedPan":"860012******1234","expiry":"01/20",'
        '"expired":true}',
      ));

      expect(c.expired, isTrue);
      expect(c.isPayable, isFalse);
      // Server uni o'zi o'chirmaydi — ekran kulrang qilib ko'rsatadi.
      expect(c.id, 13);
    });

    test('ixtiyoriy maydonlar null bo\'lishi mumkin', () {
      final c = CustomerCard.fromJson(_json('{"id":14}'));

      expect(c.holderName, isNull);
      expect(c.label, isNull);
      expect(c.lastUsedAt, isNull);
      // Kalit yo'q = muddati o'tmagan: ishlaydigan kartani chetlatmaymiz.
      expect(c.expired, isFalse);
      expect(c.isDefault, isFalse);
      expect(c.title, isNull);
    });

    test('nom bo\'lmasa ro\'yxatda maska ko\'rsatiladi', () {
      final c = CustomerCard.fromJson(
        _json('{"id":15,"maskedPan":"561468******2486"}'),
      );

      expect(c.title, '561468******2486');
    });

    test('id siz yoki buzuq qator tashlab ketiladi', () {
      expect(CustomerCard.tryParse('buzuq'), isNull);
      expect(CustomerCard.tryParse(_json('{"maskedPan":"5614"}')), isNull);
      expect(CustomerCard.tryParse(_json('{"id":0}')), isNull);
      expect(CustomerCard.tryParse(_json('{"id":12}'))?.id, 12);
    });
  });
}
