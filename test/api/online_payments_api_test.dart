import 'dart:convert';

import 'package:flutter_djolis/api/online_payments_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';

/// `EshopOnlinePaymentOutDTO` (§8.5.6.1): kod yuborildi, kutilmoqda.
const _pending = '{"id":77,"provider":"IPAK_YULI","gatewayId":3,'
    '"purpose":"CUSTOMER_ACCOUNT","salesOrderId":null,"channel":"CARD_API",'
    '"status":"PENDING","appStatus":"PENDING","amount":150000.00,'
    '"currencyId":"UZS","settlesAmount":null,"settlesCurrencyId":null,'
    '"fxRate":null,"maskedPan":"860012******1234","cardNetwork":null,'
    '"failureMessage":null,"fiscalUrl":null,"paidAt":null,'
    '"expiresAt":"2026-10-22T13:10:00","insertAt":"2026-10-22T12:10:00",'
    '"gatewayRef":"0c636651-0091-4a7a-9d74-ef7da2559dd2","otpAttemptsLeft":3}';

/// Bank o'tkazmani yaratib, darhol rad etdi (§8.5.6.1).
const _createdFailed = '{"id":78,"status":"FAILED","appStatus":"FAILED",'
    '"amount":150000,"currencyId":"UZS","maskedPan":"860012******1234",'
    '"failureMessage":"Mablag\' yetarli emas","otpAttemptsLeft":null}';

const _approved = '{"result":"APPROVED","attemptsLeft":0,'
    '"payment":{"id":77,"status":"PAID","appStatus":"PAID","amount":150000,'
    '"currencyId":"UZS","paidAt":"2026-10-22T12:11:04",'
    '"fiscalUrl":"https://ofd.uz/check/551"}}';

const _wrongCode = '{"result":"WRONG_CODE","attemptsLeft":2,'
    '"payment":{"id":77,"status":"PENDING","otpAttemptsLeft":2}}';

/// 429 — soatiga 10 ta urinish, **`businessRule` siz** (§8.5.6.1, Q161).
const _tooMany = '{"status":429,"message":"Juda ko\'p urinish, bir soatdan '
    'keyin qayta urinib ko\'ring"}';

/// Bank kartani rad etdi; sabab `bankCode` da (§8.5.6.1).
const _cardRejected = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"ONLINE_PAYMENT_CARD_REJECTED","bankCode":"103",'
    '"paymentId":79,"message":"Kartada SMS-xabarnoma ulanmagan"}';

Future<OnlinePaymentsApi> _api(
  MockClientHandler handler, {
  List<String>? logs,
}) async =>
    OnlinePaymentsApi(makeClient(await loggedInSession(), handler, logs: logs));

Map<String, dynamic> _body(http.BaseRequest request) =>
    jsonDecode((request as http.Request).body) as Map<String, dynamic>;

void main() {
  group('payWithCard — terilgan karta', () {
    test('pan va expiry tanada, URLda emas', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_pending, 200);
      });

      final payment = await api.payWithCard(
        pan: '8600 1234 1234 1234',
        expiry: '09/33',
        amount: 150000,
        currencyId: 'UZS',
        gatewayId: 3,
        clientRequestId: 'uuid-1',
      );

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/online-payments/card');
      // **Karta hech qachon URL yoki query'da emas** (§8.5.6.5 p.2).
      expect(seen.url.hasQuery, isFalse);
      expect(seen.url.toString(), isNot(contains('8600')));

      final body = _body(seen);
      expect(body['pan'], '8600123412341234');
      expect(body['expiry'], '09/33');
      expect(body['amount'], 150000);
      expect(body['currencyId'], 'UZS');
      expect(body['gatewayId'], 3);
      expect(body['clientRequestId'], 'uuid-1');
      expect(body.containsKey('cardId'), isFalse);

      expect(payment.id, 77);
      expect(payment.isPending, isTrue);
      expect(payment.otpAttemptsLeft, 3);
      expect(payment.maskedPan, '860012******1234');
      expect(payment.expiresAt, DateTime.utc(2026, 10, 22, 13, 10));
    });

    test('buyurtmada summa yuborilmaydi — uni server hisoblaydi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_pending, 200);
      });

      await api.payWithCard(
        cardId: 12,
        salesOrderId: 345,
        clientRequestId: 'uuid-2',
      );

      final body = _body(seen);
      expect(body['cardId'], 12);
      expect(body['salesOrderId'], 345);
      expect(body.containsKey('amount'), isFalse);
      expect(body.containsKey('pan'), isFalse);
      expect(body.containsKey('expiry'), isFalse);
    });

    test('cardId va pan birga — so\'rov ketmaydi', () async {
      var calls = 0;
      final api = await _api((req) async {
        calls++;
        return http.Response(_pending, 200);
      });

      // Hujjat: ikkalasi ham yoki hech biri → `400`. Bunday so'rovni
      // yubormaymiz, aks holda ilovaning xatosi serverning xatosi bo'lib
      // ko'rinardi.
      await expectLater(
        api.payWithCard(cardId: 12, pan: '8600123412341234', expiry: '09/33'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        api.payWithCard(amount: 1000, currencyId: 'UZS'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        api.payWithCard(pan: '8600123412341234'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        api.payWithCard(pan: '8600', expiry: '09/33'),
        throwsA(isA<ArgumentError>()),
      );

      expect(calls, 0);
    });

    test('yaratilishda rad etilgan to\'lov o\'qiladi', () async {
      final api = await _api((req) async => http.Response(_createdFailed, 200));

      final payment = await api.payWithCard(cardId: 12, amount: 150000);

      // `status: FAILED` — kod yuborilmagan, ekran sababni ko'rsatadi va
      // yangi urinishga ruxsat beradi.
      expect(payment.isPending, isFalse);
      expect(payment.isFailed, isTrue);
      expect(payment.failureMessage, 'Mablag\' yetarli emas');
      expect(payment.otpAttemptsLeft, isNull);
    });

    test('409 CARD_REJECTED — bankCode chaqiruvchiga o\'tadi', () async {
      final api = await _api((req) async => http.Response(_cardRejected, 409));

      await expectLater(
        api.payWithCard(cardId: 12, amount: 150000),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.businessRule, 'businessRule',
                'ONLINE_PAYMENT_CARD_REJECTED')
            .having((e) => e.extra['bankCode'], 'bankCode', '103')),
      );
    });

    test('429 — businessRule yo\'q, status bo\'yicha ajratiladi', () async {
      final api = await _api((req) async => http.Response(_tooMany, 429));

      await expectLater(
        api.payWithCard(cardId: 12, amount: 150000),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 429)
            .having((e) => e.businessRule, 'businessRule', isNull)),
      );
    });
  });

  group('confirm — SMS kodi', () {
    test('POST /{id}/confirm, kod tanada', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_approved, 200);
      });

      final result = await api.confirm(77, '287684');

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/online-payments/77/confirm');
      // Kod ham maxfiy: URLda emas, tanada.
      expect(seen.url.hasQuery, isFalse);
      expect(_body(seen), {'code': '287684'});

      expect(result.isApproved, isTrue);
      expect(result.payment?.isPaid, isTrue);
      expect(result.payment?.fiscalUrl, 'https://ofd.uz/check/551');
    });

    test('WRONG_CODE — qolgan urinishlar soni', () async {
      final api = await _api((req) async => http.Response(_wrongCode, 200));

      final result = await api.confirm(77, '111111');

      expect(result.isWrongCode, isTrue);
      expect(result.attemptsLeft, 2);
      expect(result.payment?.isPaid, isFalse);
    });

    test('kod 4-6 raqam bo\'lmasa so\'rov ketmaydi', () async {
      var calls = 0;
      final api = await _api((req) async {
        calls++;
        return http.Response(_approved, 200);
      });

      for (final code in ['', '123', '1234567', 'abcd']) {
        await expectLater(
          api.confirm(77, code),
          throwsA(isA<ArgumentError>()),
        );
      }
      await expectLater(api.confirm(0, '1234'), throwsA(isA<ArgumentError>()));

      expect(calls, 0);
    });

    test('NOT_PENDING — tasdiqlaydigan narsa qolmagan', () async {
      final api = await _api((req) async => http.Response(
            '{"result":"NOT_PENDING","attemptsLeft":0,'
            '"payment":{"id":77,"status":"EXPIRED"}}',
            200,
          ));

      final result = await api.confirm(77, '287684');

      expect(result.isApproved, isFalse);
      expect(result.isWrongCode, isFalse);
      expect(result.isTerminal, isTrue);
      expect(result.isDeclined, isFalse);
      expect(result.payment?.isFailed, isTrue);
    });

    test('DECLINED — bank rad etdi, to\'lov tirik qoladi', () async {
      final api = await _api((req) async => http.Response(
            '{"result":"DECLINED","attemptsLeft":3,"bankCode":"205",'
            '"bankMessage":"Kartada mablag\' yetarli emas",'
            '"payment":{"id":77,"status":"PENDING","otpAttemptsLeft":3}}',
            200,
          ));

      final result = await api.confirm(77, '287684');

      // Kod to'g'ri edi: bu «xato kod» emas va urinish sarflanmagan.
      expect(result.isWrongCode, isFalse);
      expect(result.isTerminal, isFalse);
      expect(result.isDeclined, isTrue);
      expect(result.bankCode, '205');
      expect(result.bankMessage, 'Kartada mablag\' yetarli emas');
      expect(result.attemptsLeft, 3);
      expect(result.payment?.isPending, isTrue);
    });

    test('notanish natija — xato kod emas, rad etish deb olinadi', () async {
      // 2026-10-31 gacha server bilmagan har bir bank kodi `WRONG_CODE`
      // bo'lib kelardi: bank yangi kod qo'shganda o'sha xato qaytmasligi
      // uchun tanilmagan qiymat `DECLINED` deb qaraladi.
      final api = await _api((req) async => http.Response(
            '{"result":"SOMETHING_NEW","bankMessage":"Bank javob bermadi",'
            '"payment":{"id":77,"status":"PENDING"}}',
            200,
          ));

      final result = await api.confirm(77, '287684');

      expect(result.isWrongCode, isFalse);
      expect(result.isDeclined, isTrue);
      expect(result.bankMessage, 'Bank javob bermadi');
    });

    test('bankCode son bo\'lib kelsa ham o\'qiladi', () async {
      final api = await _api((req) async => http.Response(
            '{"result":"DECLINED","bankCode":205,'
            '"payment":{"id":77,"status":"PENDING"}}',
            200,
          ));

      expect((await api.confirm(77, '287684')).bankCode, '205');
    });

    test('APPROVED da bank maydonlari bo\'sh', () async {
      final api = await _api((req) async => http.Response(_approved, 200));

      final result = await api.confirm(77, '287684');

      expect(result.bankCode, isNull);
      expect(result.bankMessage, isNull);
      expect(result.isDeclined, isFalse);
    });
  });

  group('today / bitta to\'lov', () {
    test('GET /eshop/online-payments/today, sanasiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('[$_pending]', 200);
      });

      final list = await api.today();

      expect(seen.url.path, '/eshop/online-payments/today');
      expect(seen.url.hasQuery, isFalse);
      expect(list.single.id, 77);
    });

    test('sana berilsa query\'ga tushadi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('[]', 200);
      });

      await api.today(date: DateTime(2026, 10, 22));

      expect(seen.url.queryParameters['date'], '2026-10-22');
    });

    test('GET /eshop/online-payments/{id}', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_pending, 200);
      });

      final payment = await api.payment(77);

      expect(seen.url.path, '/eshop/online-payments/77');
      expect(payment.id, 77);
    });
  });

  group('Log', () {
    test('karta, muddat va SMS kodi logga tushmaydi', () async {
      final logs = <String>[];
      final api = await _api(
        (req) async => http.Response(
          '{"status":500,"message":"Server xatosi"}',
          500,
        ),
        logs: logs,
      );

      await expectLater(
        api.payWithCard(
          pan: '8600123412341234',
          expiry: '09/33',
          amount: 150000,
          clientRequestId: 'maxfiy-uuid',
        ),
        throwsA(isA<ApiException>()),
      );
      await expectLater(
        api.confirm(77, '287684'),
        throwsA(isA<ApiException>()),
      );

      final joined = logs.join('\n');
      expect(joined, isNot(contains('8600123412341234')));
      expect(joined, isNot(contains('8600')));
      expect(joined, isNot(contains('09/33')));
      expect(joined, isNot(contains('287684')));
      expect(joined, isNot(contains('maxfiy-uuid')));
    });
  });
}
