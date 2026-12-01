import 'dart:convert';
import 'dart:io';

import 'package:flutter_djolis/models/cash_payment_qr.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String raw) =>
    jsonDecode(raw) as Map<String, dynamic>;

/// §9.6 dagi javobning o'zi.
const _created = '''
{
  "id": 41, "reference": "QR-000041", "status": "PENDING",
  "qrPayload": "INWENSPAY:men:Vb3xg0yS1QXJ2e1cH8m9zA",
  "shareText": "Naqd to'lov: Baraka savdo",
  "customerId": 800, "customerName": "Baraka savdo",
  "createdAt": "2026-11-09T14:02:10", "expiresAt": "2026-11-09T14:04:10",
  "secondsLeft": 120,
  "currencyId": "USD", "totalReceived": 100.00, "totalChange": 3.92,
  "totalAmount": 96.08, "notes": "Avgust uchun",
  "lines": [
    { "currencyId": "USD", "sign": 1, "amount": 100.00, "fxRate": null, "amountDebt": 100.00 },
    { "currencyId": "UZS", "sign": -1, "amount": 50000.00, "fxRate": 12750.0, "amountDebt": 3.92 }
  ],
  "closedAt": null, "cashTenderId": null, "cashTenderNumber": null,
  "salesRepId": null, "salesRepName": null
}
''';

void main() {
  group('CashQrConfig', () {
    test('§9.6 javobini o\'qiydi', () {
      final config = CashQrConfig.fromJson(_json(
        '{"mode":"OPTIONAL","enabled":true,"debtCurrencyId":"USD",'
        '"currencies":["USD","UZS"],"rate":12750,"ttlSeconds":120}',
      ));

      expect(config.enabled, isTrue);
      expect(config.isRequired, isFalse);
      expect(config.debtCurrencyId, 'USD');
      expect(config.currencies, ['USD', 'UZS']);
      expect(config.rate, 12750);
      expect(config.ttlSeconds, 120);
    });

    test('`REQUIRED` — maslahat matni uchun', () {
      final config = CashQrConfig.fromJson(_json('{"mode":"REQUIRED","enabled":true}'));

      expect(config.isRequired, isTrue);
    });

    test('`enabled` kelmasa — o\'chiq', () {
      // Bayroq `bool` emas (masalan `"true"`) bo'lsa ham o'chiq deb o'qiladi:
      // tugmani ko'rsatish qarori faqat haqiqiy `true` bilan.
      expect(CashQrConfig.fromJson(_json('{}')).enabled, isFalse);
      expect(CashQrConfig.fromJson(_json('{"enabled":"true"}')).enabled, isFalse);
    });

    test('`off` — hech narsa yoqilmagan', () {
      const config = CashQrConfig.off();

      expect(config.enabled, isFalse);
      expect(config.usableCurrencies, isEmpty);
      expect(config.rate, isNull);
    });

    test('valyutalar kelmasa — qarz valyutasi qoladi', () {
      final config = CashQrConfig.fromJson(
          _json('{"enabled":true,"debtCurrencyId":"USD"}'));

      expect(config.usableCurrencies, ['USD']);
    });

    test('takroriy va buzuq valyuta kodlari tashlanadi', () {
      final config = CashQrConfig.fromJson(_json(
          '{"enabled":true,"currencies":["USD","USD"," ",7,"UZS"]}'));

      expect(config.usableCurrencies, ['USD', 'UZS']);
    });
  });

  group('CashQrLine', () {
    test('qaytim qatori `-1` bilan ketadi', () {
      const line = CashQrLine.change(currencyId: 'UZS', amount: 50000);

      expect(line.sign, -1);
      expect(line.toJson(), {'currencyId': 'UZS', 'sign': -1, 'amount': 50000.0});
    });

    test('berilgan pul qatori `1` bilan ketadi', () {
      const line = CashQrLine.received(currencyId: 'USD', amount: 100);

      expect(line.sign, 1);
      expect(line.toJson(), {'currencyId': 'USD', 'sign': 1, 'amount': 100.0});
    });

    test('noma\'lum belgi «berilgan pul» deb o\'qiladi', () {
      final line = CashQrLine.tryParse(
          _json('{"currencyId":"UZS","sign":0,"amount":10}'));

      expect(line!.sign, 1);
    });

    test('valyutasiz yoki summasiz qator — `null`', () {
      expect(CashQrLine.tryParse(_json('{"sign":1,"amount":10}')), isNull);
      expect(CashQrLine.tryParse(_json('{"currencyId":"UZS","sign":1}')), isNull);
      expect(CashQrLine.tryParse('buzuq'), isNull);
    });
  });

  group('CashPaymentQr', () {
    test('yaratish javobini to\'liq o\'qiydi', () {
      final qr = CashPaymentQr.fromJson(_json(_created));

      expect(qr.id, 41);
      expect(qr.reference, 'QR-000041');
      expect(qr.qrPayload, 'INWENSPAY:men:Vb3xg0yS1QXJ2e1cH8m9zA');
      expect(qr.shareText, isNotNull);
      expect(qr.customerName, 'Baraka savdo');
      expect(qr.secondsLeft, 120);
      expect(qr.currencyId, 'USD');
      expect(qr.totalAmount, 96.08);
      expect(qr.lines, hasLength(2));
      expect(qr.lines.last.sign, -1);
      expect(qr.isPending, isTrue);
      expect(qr.isFinal, isFalse);
    });

    test('to\'langan: hujjat raqami va agent', () {
      final qr = CashPaymentQr.fromJson(_json(
        '{"id":41,"status":"REDEEMED","totalAmount":96.08,"currencyId":"USD",'
        '"cashTenderNumber":"KO-1021","salesRepName":"Aziz"}',
      ));

      expect(qr.isPaid, isTrue);
      expect(qr.isFinal, isTrue);
      expect(qr.cashTenderNumber, 'KO-1021');
      expect(qr.salesRepName, 'Aziz');
    });

    test('kuryer skanerlasa — uning nomi (§9.6, 2026-11-10)', () {
      final qr = CashPaymentQr.fromJson(_json(
        '{"id":41,"status":"REDEEMED","deliverId":900,"deliverName":"Sardor",'
        '"salesRepName":null,"mixedInvoiceId":4410,'
        '"mixedInvoiceNumber":"MI-004410"}',
      ));

      expect(qr.deliverName, 'Sardor');
      expect(qr.takenByName, 'Sardor');
      expect(qr.mixedInvoiceNumber, 'MI-004410');
      expect(qr.mixedInvoiceId, 4410);
    });

    test('agent skanerlasa — avvalgidek uning nomi', () {
      final qr = CashPaymentQr.fromJson(_json(
          '{"id":41,"status":"REDEEMED","salesRepName":"Aziz","deliverName":null}'));

      expect(qr.takenByName, 'Aziz');
    });

    test('ofis kassiri: ikkalasi ham yo\'q — hech narsa chizilmaydi', () {
      final qr = CashPaymentQr.fromJson(_json('{"id":41,"status":"REDEEMED"}'));

      expect(qr.takenByName, isNull);
      expect(qr.mixedInvoiceNumber, isNull);
    });

    test('eski server: yangi kalitlar umuman yo\'q — model yiqilmaydi', () {
      // Deploygacha to'rtta maydon javobda bo'lmaydi (§9.6, 2026-11-10).
      final qr = CashPaymentQr.fromJson(_json(
          '{"id":41,"status":"REDEEMED","salesRepName":"Aziz",'
          '"cashTenderNumber":"KO-1"}'));

      expect(qr.isPaid, isTrue);
      expect(qr.takenByName, 'Aziz');
      expect(qr.deliverName, isNull);
      expect(qr.mixedInvoiceId, isNull);
    });

    test('`EXPIRED` va `CANCELLED` — yakuniy, lekin to\'langan emas', () {
      final expired = CashPaymentQr.fromJson(_json('{"id":1,"status":"EXPIRED"}'));
      final cancelled =
          CashPaymentQr.fromJson(_json('{"id":1,"status":"CANCELLED"}'));

      expect(expired.isFinal, isTrue);
      expect(expired.isPaid, isFalse);
      expect(cancelled.isFinal, isTrue);
      expect(cancelled.isPaid, isFalse);
    });

    test('noma\'lum holat — na «to\'landi», na yakuniy', () {
      // Karta to'lovidagi qoida (§8.5.6.2): noma'lum javob hech qachon
      // muvaffaqiyat deb ko'rsatilmaydi. Bu yerda u so'rashni ham
      // to'xtatmaydi — QR baribir o'z vaqtida tugaydi.
      final qr = CashPaymentQr.fromJson(_json('{"id":1,"status":"QANDAYDIR"}'));

      expect(qr.isPaid, isFalse);
      expect(qr.isFinal, isFalse);
      expect(qr.isPending, isFalse);
    });

    test('holat so\'rovida `qrPayload` yo\'q', () {
      final qr = CashPaymentQr.fromJson(_json(
          '{"id":41,"status":"PENDING","qrPayload":null,"shareText":null}'));

      expect(qr.qrPayload, isNull);
      expect(qr.shareText, isNull);
    });
  });

  group('matnlar', () {
    test('kvitansiya va faktura yorliqlari har tilda farq qiladi', () {
      // «To'landi» ekranida ikkalasi yonma-yon turadi: bir xil yorliq
      // bilan mijoz qaysi raqam nima ekanini ajrata olmaydi.
      for (final lang in const ['uz', 'ru', 'en', 'ar']) {
        final map = jsonDecode(File('lang/$lang.json').readAsStringSync())
            as Map<String, dynamic>;

        expect(
          map['cashqr_paid_receipt'],
          isNot(map['cashqr_paid_invoice']),
          reason: lang,
        );
      }
    });
  });
}
