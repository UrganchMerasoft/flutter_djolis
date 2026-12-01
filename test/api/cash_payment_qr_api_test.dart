import 'dart:convert';

import 'package:flutter_djolis/api/cash_payment_qr_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_djolis/models/cash_payment_qr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';

const _config = '{"mode":"OPTIONAL","enabled":true,"debtCurrencyId":"USD",'
    '"currencies":["USD","UZS"],"rate":12750,"ttlSeconds":120}';

const _created = '{"id":41,"reference":"QR-000041","status":"PENDING",'
    '"qrPayload":"INWENSPAY:men:Vb3xg0yS1QXJ2e1cH8m9zA",'
    '"shareText":"Naqd to\'lov","customerName":"Baraka savdo","secondsLeft":120,'
    '"currencyId":"USD","totalReceived":100.0,"totalChange":3.92,'
    '"totalAmount":96.08,"lines":[]}';

const _redeemed = '{"id":41,"status":"REDEEMED","currencyId":"USD",'
    '"totalAmount":96.08,"cashTenderNumber":"KO-1021","salesRepName":"Aziz",'
    '"qrPayload":null,"shareText":null,"lines":[]}';

const _cancelled = '{"id":41,"status":"CANCELLED","qrPayload":null,'
    '"shareText":null,"lines":[]}';

/// Jonli serverning shakli: aniq sabab faqat `businessRule` da (§0, Q92).
const _qrOff = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"CASH_QR_OFF","message":"«QR orqali naqd to\'lash» o\'chirilgan"}';

const _invoiceNotFound = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"CASH_QR_INVOICE_NOT_FOUND","message":"Hujjat topilmadi"}';

const _notCancellable = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"CASH_QR_NOT_CANCELLABLE","message":"Kodni bekor qilib bo\'lmaydi"}';

Future<CashPaymentQrApi> _api(MockClientHandler handler,
        {List<String>? logs}) async =>
    CashPaymentQrApi(makeClient(await loggedInSession(), handler, logs: logs));

Map<String, dynamic> _body(http.BaseRequest request) =>
    jsonDecode((request as http.Request).body) as Map<String, dynamic>;

void main() {
  group('config', () {
    test('GET /eshop/cash-payment-qr/config', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_config, 200);
      });

      final config = await api.config();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/cash-payment-qr/config');
      expect(config.enabled, isTrue);
      expect(config.currencies, ['USD', 'UZS']);
    });

    test('deploygacha `404` keladi — bu «o\'chiq», xato emas', () async {
      // Backend V938 yozilgan, lekin deploy qilinmagan: endpoint umuman yo'q.
      // Bu chaqiruv Main tabdan ketadi, ya'ni xato bo'lsa mijoz har safar
      // dashboard ochganda uni ko'rardi.
      final api = await _api((req) async => http.Response(
            '{"status":404,"message":"Topilmadi"}',
            404,
          ));

      final config = await api.config();

      expect(config.enabled, isFalse);
    });

    test('server xatosi ham tugmani yashiradi, chaqiruvchini yiqitmaydi',
        () async {
      final api = await _api((req) async => http.Response('bo\'sh', 500));

      expect((await api.config()).enabled, isFalse);
    });
  });

  group('create', () {
    test('POST /eshop/cash-payment-qr — qatorlar belgisi bilan', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      final qr = await api.create(lines: const [
        CashQrLine.received(currencyId: 'USD', amount: 100),
        CashQrLine.change(currencyId: 'UZS', amount: 50000),
      ]);

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/cash-payment-qr');
      expect(_body(seen)['lines'], [
        {'currencyId': 'USD', 'sign': 1, 'amount': 100.0},
        {'currencyId': 'UZS', 'sign': -1, 'amount': 50000.0},
      ]);
      expect(qr.id, 41);
      expect(qr.qrPayload, 'INWENSPAY:men:Vb3xg0yS1QXJ2e1cH8m9zA');
      expect(qr.secondsLeft, 120);
    });

    test('nol summali qator tanaga umuman qo\'shilmaydi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      await api.create(lines: const [
        CashQrLine.received(currencyId: 'USD', amount: 100),
        CashQrLine.received(currencyId: 'UZS', amount: 0),
      ]);

      expect(_body(seen)['lines'], hasLength(1));
    });

    test('berilmagan ixtiyoriy maydonlar tanada yo\'q', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      await api.create(
          lines: const [CashQrLine.received(currencyId: 'USD', amount: 1)]);

      final body = _body(seen);
      expect(body.containsKey('currencyId'), isFalse);
      expect(body.containsKey('customerLocationId'), isFalse);
      expect(body.containsKey('notes'), isFalse);
    });

    test('berilgan ixtiyoriy maydonlar ketadi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      await api.create(
        lines: const [CashQrLine.received(currencyId: 'USD', amount: 1)],
        currencyId: 'UZS',
        customerLocationId: 7,
        notes: '  Avgust uchun  ',
      );

      final body = _body(seen);
      expect(body['currencyId'], 'UZS');
      expect(body['customerLocationId'], 7);
      expect(body['notes'], 'Avgust uchun');
    });

    test('hujjat id berilsa tanaga qo\'shiladi (§9.6, 2026-11-10)', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      await api.create(
        lines: const [CashQrLine.received(currencyId: 'USD', amount: 1)],
        mixedInvoiceId: 4410,
      );

      expect(_body(seen)['mixedInvoiceId'], 4410);
    });

    test('hujjat id berilmasa tanada umuman yo\'q', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      await api.create(
          lines: const [CashQrLine.received(currencyId: 'USD', amount: 1)]);

      expect(_body(seen).containsKey('mixedInvoiceId'), isFalse);
    });

    test('yaroqsiz hujjat id serverga bormaydi', () async {
      var called = false;
      final api = await _api((req) async {
        called = true;
        return http.Response(_created, 201);
      });

      expect(
        () => api.create(
          lines: const [CashQrLine.received(currencyId: 'USD', amount: 1)],
          mixedInvoiceId: 0,
        ),
        throwsArgumentError,
      );
      expect(called, isFalse);
    });

    test('`CASH_QR_INVOICE_NOT_FOUND` chaqiruvchiga o\'tadi', () async {
      final api = await _api((req) async => http.Response(_invoiceNotFound, 409));

      await expectLater(
        api.create(
          lines: const [CashQrLine.received(currencyId: 'USD', amount: 1)],
          mixedInvoiceId: 999,
        ),
        throwsA(isA<ApiException>().having((e) => e.businessRule,
            'businessRule', 'CASH_QR_INVOICE_NOT_FOUND')),
      );
    });

    test('musbat qator qolmasa so\'rov ketmaydi', () async {
      var called = false;
      final api = await _api((req) async {
        called = true;
        return http.Response(_created, 201);
      });

      expect(
        () => api.create(
            lines: const [CashQrLine.received(currencyId: 'USD', amount: 0)]),
        throwsArgumentError,
      );
      expect(called, isFalse);
    });

    test('`409` `businessRule` bilan chaqiruvchiga o\'tadi', () async {
      final api = await _api((req) async => http.Response(_qrOff, 409));

      await expectLater(
        api.create(
            lines: const [CashQrLine.received(currencyId: 'USD', amount: 1)]),
        throwsA(isA<ApiException>()
            .having((e) => e.businessRule, 'businessRule', 'CASH_QR_OFF')),
      );
    });
  });

  group('status va cancel', () {
    test('GET /eshop/cash-payment-qr/{id}', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_redeemed, 200);
      });

      final qr = await api.status(41);

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/cash-payment-qr/41');
      expect(qr.isPaid, isTrue);
      expect(qr.cashTenderNumber, 'KO-1021');
      expect(qr.qrPayload, isNull);
    });

    test('POST /eshop/cash-payment-qr/{id}/cancel', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_cancelled, 200);
      });

      final qr = await api.cancel(41);

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/cash-payment-qr/41/cancel');
      expect(qr.isCancelled, isTrue);
    });

    test('bekor qilib bo\'lmasa `businessRule` keladi', () async {
      final api = await _api((req) async => http.Response(_notCancellable, 409));

      await expectLater(
        api.cancel(41),
        throwsA(isA<ApiException>().having(
            (e) => e.businessRule, 'businessRule', 'CASH_QR_NOT_CANCELLABLE')),
      );
    });

    test('yaroqsiz id serverga bormaydi', () async {
      var called = false;
      final api = await _api((req) async {
        called = true;
        return http.Response(_redeemed, 200);
      });

      expect(() => api.status(0), throwsArgumentError);
      expect(() => api.cancel(-1), throwsArgumentError);
      expect(called, isFalse);
    });
  });

  group('maxfiylik', () {
    test('`qrPayload` logga tushmaydi', () async {
      // Server o'zida faqat hash saqlaydi. Muvaffaqiyatli javob tanasi
      // umuman yozilmaydi — faqat yiqilgan so'rovlar yoziladi.
      final logs = <String>[];
      final api = await _api(
        (req) async => http.Response(_created, 201),
        logs: logs,
      );

      await api.create(
          lines: const [CashQrLine.received(currencyId: 'USD', amount: 1)]);

      expect(logs.join('\n'), isNot(contains('INWENSPAY')));
    });
  });
}
