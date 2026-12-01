import 'dart:convert';

import 'package:flutter_djolis/api/payments_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';

const _providers = '[{"provider":"IPAK_YULI","gatewayId":3,"name":"Ipak Yo\'li - main",'
    '"orderPayment":true,"accountPayment":true,"savedCards":true,"currencyId":"UZS",'
    '"minAmount":1,"maxAmount":50000000,"cardApi":true},'
    '{"provider":"NGENIUS","gatewayId":7,"name":"N-Genius","orderPayment":true,'
    '"accountPayment":false,"savedCards":false,"currencyId":"AED","minAmount":1,'
    '"maxAmount":null}]';

const _orderIntent = '{"orderId":9012,"provider":"iyb","amount":1530394.59,'
    '"currencyId":"UZS","checkoutUrl":"https://pay.ipakyulibank.uz/checkout?token=maxfiy-token-url",'
    '"deepLink":null,"providerServiceId":41,"existingTransactionId":null,'
    '"paymentId":8810,"status":"PENDING","expiresAt":"2026-10-15T14:00:00",'
    '"settlesAmount":null,"settlesCurrencyId":null,"fxRate":null,'
    '"failureMessage":null}';

const _debtIntent = '{"provider":"payme","amount":1250000,"currencyId":"UZS",'
    '"checkoutUrl":"https://checkout.paycom.uz/abc","providerServiceId":12,'
    '"paymentId":null,"status":null,"expiresAt":null,"settlesAmount":null,'
    '"settlesCurrencyId":null,"fxRate":null,"failureMessage":null}';

const _orderStatus = '{"orderId":9012,"provider":"iyb","status":"COMPLETED",'
    '"providerTransactionId":"IYB-55120","amount":1530394.59,'
    '"paidAt":1792051200000,"currencyId":"UZS","paymentId":8810,'
    '"detailStatus":"PAID","failureMessage":null,"fiscalUrl":"https://ofd.uz/check/551"}';

const _debtStatus = '{"provider":"payme","state":"PENDING","transactionId":"PAYME-77",'
    '"amount":1250000,"performTime":null,"currencyId":"UZS","paymentId":9910,'
    '"detailStatus":"CREATED","failureMessage":null,"fiscalUrl":null}';

const _cards = '[{"id":15,"customerId":4410,"provider":"IPAK_YULI","status":"ACTIVE",'
    '"maskedPan":"9860********1234","expiry":"2912","cardNetwork":"HUMO",'
    '"cardForm":"PERSONAL","label":"Work card","activatedAt":"2026-10-15T12:00:00",'
    '"insertAt":"2026-10-15T11:59:00"}]';

const _addedCard = '{"savedCardId":21,"addCardUrl":"https://ecom.ipakyulibank.uz/card/add?token=maxfiy-karta-url",'
    '"expiresAt":"2026-10-21T12:00:00","status":"PENDING"}';

/// 409 `SAVED_CARD_LIMIT` — eng ko'pi 5 ta aktiv karta (§6).
const _cardLimit = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"SAVED_CARD_LIMIT",'
    '"message":"Eng ko\'pi 5 ta karta saqlanadi"}';

/// Jonli serverning shakli: `errorCode` hamma biznes qoidasida bir xil,
/// aniq sabab esa faqat `businessRule` da (§0, Q92).
const _alreadyPaid = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"ONLINE_PAYMENT_ORDER_ALREADY_PAID",'
    '"message":"Buyurtma allaqachon to\'langan"}';

const _outOfRange = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"ONLINE_PAYMENT_AMOUNT_OUT_OF_RANGE",'
    '"message":"Summa 1 - 50 000 000 oralig\'ida bo\'lishi kerak",'
    '"minAmount":1,"maxAmount":50000000,"currencyId":"UZS","amount":0.5}';

const _noAccount = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"ESHOP_DEBT_PAYMENT_NO_ACCOUNT",'
    '"message":"Online to\'lov hisobi sozlanmagan"}';

const _notActive = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"SAVED_CARD_NOT_ACTIVE","message":"Karta aktiv emas"}';

Future<PaymentsApi> _api(MockClientHandler handler, {List<String>? logs}) async =>
    PaymentsApi(makeClient(await loggedInSession(), handler, logs: logs));

Map<String, dynamic> _body(http.BaseRequest request) =>
    jsonDecode((request as http.Request).body) as Map<String, dynamic>;

void main() {
  group('providers', () {
    test('GET /eshop/payment-providers, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_providers, 200);
      });

      final list = await api.providers();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/payment-providers');
      expect(seen.url.hasQuery, isFalse);
      expect(list.map((p) => p.provider), ['IPAK_YULI', 'NGENIUS']);
      expect(list.first.takesCardInApp, isTrue);
      expect(list.last.takesCardInApp, isFalse);
      expect(list.last.maxAmount, isNull);
    });

    test('bo\'sh massiv — xato emas: karta tugmalari yashiriladi', () async {
      final api = await _api((req) async => http.Response('[]', 200));

      expect(await api.providers(), isEmpty);
    });

    test('buzuq qator tashlab ketiladi, qolgani qaytadi', () async {
      final api = await _api((req) async => http.Response(
            '[{"provider":"IPAK_YULI"},"buzuq",{"gatewayId":9},'
            '{"provider":"NGENIUS"}]',
            200,
          ));

      final list = await api.providers();

      expect(list.map((p) => p.provider), ['IPAK_YULI', 'NGENIUS']);
    });

    test('ildizi massiv bo\'lmagan 200 ApiException.serverFault beradi', () async {
      final api = await _api((req) async => http.Response('{"provider":"IPAK_YULI"}', 200));

      await expectLater(
        api.providers(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('payOrder', () {
    test('POST /eshop/orders/{id}/payment — tanada faqat provider', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_orderIntent, 200);
      });

      final intent = await api.payOrder(orderId: 9012, provider: 'IPAK_YULI');

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/orders/9012/payment');
      expect(seen.url.hasQuery, isFalse);
      // Summa yuborilmaydi — buyurtma jamini server hisoblaydi (§2.2).
      expect(_body(seen), {'provider': 'IPAK_YULI'});
      expect(intent.paymentId, 8810);
      expect(intent.isPending, isTrue);
      expect(intent.checkoutUrl, startsWith('https://pay.ipakyulibank.uz/'));
    });

    test('savedCardId, clientRequestId va gatewayId tanaga qo\'shiladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_orderIntent, 200);
      });

      await api.payOrder(
        orderId: 9012,
        provider: 'IPAK_YULI',
        savedCardId: 15,
        clientRequestId: 'u-1',
        gatewayId: 3,
      );

      expect(_body(seen), {
        'provider': 'IPAK_YULI',
        'clientRequestId': 'u-1',
        'savedCardId': 15,
        'gatewayId': 3,
      });
    });

    test('berilmagan ixtiyoriy maydonlar tanaga null bo\'lib tushmaydi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_orderIntent, 200);
      });

      await api.payOrder(orderId: 9012, provider: 'PAYME', clientRequestId: '   ');

      final body = _body(seen);
      expect(body.containsKey('savedCardId'), isFalse);
      expect(body.containsKey('gatewayId'), isFalse);
      expect(body.containsKey('clientRequestId'), isFalse);
    });

    test('oldindan tekshiruv: so\'rov ketmaydi', () async {
      var calls = 0;
      final api = await _api((req) async {
        calls++;
        return http.Response(_orderIntent, 200);
      });

      for (final id in [0, -5]) {
        await expectLater(
          api.payOrder(orderId: id, provider: 'IPAK_YULI'),
          throwsA(isA<ArgumentError>()),
        );
      }
      for (final name in ['', '   ']) {
        await expectLater(
          api.payOrder(orderId: 9012, provider: name),
          throwsA(isA<ArgumentError>()),
        );
      }
      await expectLater(
        api.payOrder(orderId: 9012, provider: 'IPAK_YULI', savedCardId: 0),
        throwsA(isA<ArgumentError>()),
      );

      expect(calls, 0);
    });

    test('409 ONLINE_PAYMENT_ORDER_ALREADY_PAID businessRule bilan chiqadi',
        () async {
      final api = await _api((req) async => http.Response(_alreadyPaid, 409));

      await expectLater(
        api.payOrder(orderId: 9012, provider: 'IPAK_YULI'),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            // Diskriminator `errorCode` emas: u hamma biznes xatosida bir xil.
            .having((e) => e.errorCode, 'errorCode', 'DOC_BUSINESS_VIOLATION')
            .having((e) => e.businessRule, 'businessRule',
                'ONLINE_PAYMENT_ORDER_ALREADY_PAID')
            .having((e) => e.message, 'message', 'Buyurtma allaqachon to\'langan')),
      );
    });

    test('409 AMOUNT_OUT_OF_RANGE chegaralari extra da keladi', () async {
      final api = await _api((req) async => http.Response(_outOfRange, 409));

      try {
        await api.payOrder(orderId: 9012, provider: 'IPAK_YULI');
        fail('xato kutilgan edi');
      } on ApiException catch (e) {
        expect(e.businessRule, 'ONLINE_PAYMENT_AMOUNT_OUT_OF_RANGE');
        expect(e.extra['minAmount'], 1);
        expect(e.extra['maxAmount'], 50000000);
        expect(e.extra['currencyId'], 'UZS');
      }
    });

    test('409 SAVED_CARD_NOT_ACTIVE tarjima qilinmaydi', () async {
      final api = await _api((req) async => http.Response(_notActive, 409));

      await expectLater(
        api.payOrder(orderId: 9012, provider: 'IPAK_YULI', savedCardId: 15),
        throwsA(isA<ApiException>()
            .having((e) => e.businessRule, 'businessRule', 'SAVED_CARD_NOT_ACTIVE')),
      );
    });

    test('503 ONLINE_PAYMENT_NOT_CONFIGURED — businessRule yo\'q', () async {
      final api = await _api((req) async => http.Response(
            '{"status":503,"errorCode":"ONLINE_PAYMENT_NOT_CONFIGURED",'
            '"message":"To\'lov sozlanmagan"}',
            503,
          ));

      await expectLater(
        api.payOrder(orderId: 9012, provider: 'PAYME'),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 503)
            .having((e) => e.errorCode, 'errorCode', 'ONLINE_PAYMENT_NOT_CONFIGURED')
            .having((e) => e.businessRule, 'businessRule', isNull)),
      );
    });
  });

  group('payDebt', () {
    test('POST /eshop/debt/payment — currencyId har doim tanada', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_debtIntent, 200);
      });

      final intent = await api.payDebt(
        provider: 'PAYME',
        amount: 1250000,
        currencyId: 'UZS',
      );

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/debt/payment');
      expect(seen.url.hasQuery, isFalse);
      expect(_body(seen), {
        'provider': 'PAYME',
        'amount': 1250000,
        'currencyId': 'UZS',
      });
      expect(intent.orderId, isNull);
      expect(intent.checkoutUrl, 'https://checkout.paycom.uz/abc');
      expect(intent.status, '');
    });

    test('currencyId hamma chaqiruvda yuboriladi (Q60)', () async {
      final bodies = <Map<String, dynamic>>[];
      final api = await _api((req) async {
        bodies.add(_body(req));
        return http.Response(_debtIntent, 200);
      });

      await api.payDebt(provider: 'PAYME', amount: 100, currencyId: 'UZS');
      await api.payDebt(provider: 'IPAK_YULI', amount: 50.25, currencyId: 'USD');
      await api.payDebt(
        provider: 'IPAK_YULI',
        amount: 50.25,
        currencyId: 'USD',
        savedCardId: 15,
        clientRequestId: 'u-2',
        gatewayId: 3,
      );

      expect(bodies.map((b) => b['currencyId']), ['UZS', 'USD', 'USD']);
      expect(bodies.last, {
        'provider': 'IPAK_YULI',
        'amount': 50.25,
        'currencyId': 'USD',
        'clientRequestId': 'u-2',
        'savedCardId': 15,
        'gatewayId': 3,
      });
    });

    test('oldindan tekshiruv: so\'rov ketmaydi', () async {
      var calls = 0;
      final api = await _api((req) async {
        calls++;
        return http.Response(_debtIntent, 200);
      });

      for (final amount in [0.0, -1.0, double.nan]) {
        await expectLater(
          api.payDebt(provider: 'PAYME', amount: amount, currencyId: 'UZS'),
          throwsA(isA<ArgumentError>()),
        );
      }
      for (final name in ['', '  ']) {
        await expectLater(
          api.payDebt(provider: name, amount: 100, currencyId: 'UZS'),
          throwsA(isA<ArgumentError>()),
        );
      }
      // Valyutasiz so'rov serverda **boshqa qarzni** kamaytirardi (Q60).
      for (final currency in ['', '   ']) {
        await expectLater(
          api.payDebt(provider: 'PAYME', amount: 100, currencyId: currency),
          throwsA(isA<ArgumentError>()),
        );
      }

      expect(calls, 0);
    });

    test('409 ESHOP_DEBT_PAYMENT_NO_ACCOUNT businessRule bilan chiqadi', () async {
      final api = await _api((req) async => http.Response(_noAccount, 409));

      await expectLater(
        api.payDebt(provider: 'PAYME', amount: 100, currencyId: 'UZS'),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.errorCode, 'errorCode', 'DOC_BUSINESS_VIOLATION')
            .having((e) => e.businessRule, 'businessRule',
                'ESHOP_DEBT_PAYMENT_NO_ACCOUNT')),
      );
    });
  });

  group('status', () {
    test('GET /eshop/orders/{id}/payment/status, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_orderStatus, 200);
      });

      final intent = await api.orderPaymentStatus(9012);

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/orders/9012/payment/status');
      expect(seen.url.hasQuery, isFalse);
      expect(intent.isPaid, isTrue);
      expect(intent.providerTransactionId, 'IYB-55120');
      expect(intent.paidAt, DateTime.utc(2026, 10, 15, 13));
    });

    test('GET /eshop/debt/payment/status — paymentId URL ga tushmaydi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_debtStatus, 200);
      });

      final intent = await api.debtPaymentStatus(paymentId: 9910);

      expect(seen.method, 'GET');
      // Hujjat (§5.2) bu endpointga parametr bermaydi: har doim hisobning
      // oxirgi to'lovi qaytadi.
      expect(seen.url.path, '/eshop/debt/payment/status');
      expect(seen.url.hasQuery, isFalse);
      expect(seen.url.toString(), isNot(contains('9910')));
      // `state` / `transactionId` buyurtmanikiday o'qiladi.
      expect(intent.isPending, isTrue);
      expect(intent.providerTransactionId, 'PAYME-77');
      expect(intent.paymentId, 9910);
    });

    test('oldindan tekshiruv: so\'rov ketmaydi', () async {
      var calls = 0;
      final api = await _api((req) async {
        calls++;
        return http.Response(_orderStatus, 200);
      });

      for (final id in [0, -1]) {
        await expectLater(api.orderPaymentStatus(id), throwsA(isA<ArgumentError>()));
        await expectLater(
          api.debtPaymentStatus(paymentId: id),
          throwsA(isA<ArgumentError>()),
        );
      }

      expect(calls, 0);
    });

    test('obyekt bo\'lmagan 200 ApiException.serverFault beradi', () async {
      final api = await _api((req) async => http.Response('[]', 200));

      await expectLater(
        api.orderPaymentStatus(9012),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('saqlangan kartalar', () {
    test('GET /eshop/saved-cards, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_cards, 200);
      });

      final cards = await api.savedCards();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/saved-cards');
      expect(seen.url.hasQuery, isFalse);
      expect(cards, hasLength(1));
      expect(cards.single.id, 15);
      expect(cards.single.expiryDisplay, '12/29');
      expect(cards.single.isActive, isTrue);
    });

    test('id siz yoki buzuq qator tashlab ketiladi', () async {
      final api = await _api((req) async => http.Response(
            '[{"maskedPan":"9860********1234"},"buzuq",{"id":15},{"id":0}]',
            200,
          ));

      final cards = await api.savedCards();

      expect(cards.map((c) => c.id), [15]);
    });

    test('DELETE /eshop/saved-cards/{id} — bo\'sh 204 xato emas', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('', 204);
      });

      await api.deleteSavedCard(15);

      expect(seen.method, 'DELETE');
      expect(seen.url.path, '/eshop/saved-cards/15');
      expect(seen.url.hasQuery, isFalse);
    });

    test('o\'chirishda id tekshiriladi: so\'rov ketmaydi', () async {
      var calls = 0;
      final api = await _api((req) async {
        calls++;
        return http.Response('', 204);
      });

      for (final id in [0, -2]) {
        await expectLater(api.deleteSavedCard(id), throwsA(isA<ArgumentError>()));
      }

      expect(calls, 0);
    });

    test('POST /eshop/saved-cards — label siz tana bo\'sh obyekt', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_addedCard, 200);
      });

      final added = await api.addSavedCard();

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/saved-cards');
      expect(seen.url.hasQuery, isFalse);
      // `label` ixtiyoriy: berilmasa tanaga **qo'shilmaydi** ham, aks holda
      // serverda "bo'sh nom berildi" bo'lib qolardi (`payOrder` qoidasi).
      expect(_body(seen), isEmpty);
      expect(added.savedCardId, 21);
      expect(added.addCardUrl, contains('ipakyulibank'));
      expect(added.isPending, isTrue);
      expect(added.expiresAt, DateTime.utc(2026, 10, 21, 12));
    });

    test('label berilsa tanaga qo\'shiladi, bo\'sh label — yo\'q', () async {
      final bodies = <Map<String, dynamic>>[];
      final api = await _api((req) async {
        bodies.add(_body(req));
        return http.Response(_addedCard, 200);
      });

      await api.addSavedCard(label: '  Ish kartasi  ');
      await api.addSavedCard(label: '   ');

      expect(bodies.first, {'label': 'Ish kartasi'});
      expect(bodies.last, isEmpty);
    });

    test('addCardUrl siz javob — xato emas, lekin link yo\'q', () async {
      final api = await _api((req) async => http.Response(
            '{"savedCardId":21,"status":"PENDING"}',
            200,
          ));

      final added = await api.addSavedCard();

      // Ochadigan narsa yo'qligini ekran o'zi hal qiladi: model maydonni
      // o'ylab topmaydi.
      expect(added.addCardUrl, isNull);
      expect(added.expiresAt, isNull);
      expect(added.savedCardId, 21);
    });

    test('409 SAVED_CARD_LIMIT businessRule bilan o\'tadi', () async {
      final api = await _api((req) async => http.Response(_cardLimit, 409));

      await expectLater(
        api.addSavedCard(),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.businessRule, 'businessRule', 'SAVED_CARD_LIMIT')
            .having((e) => e.message, 'message', 'Eng ko\'pi 5 ta karta saqlanadi')),
      );
    });

    test('503 ONLINE_PAYMENT_NOT_CONFIGURED o\'tadi', () async {
      final api = await _api((req) async => http.Response(
            '{"status":503,"errorCode":"ONLINE_PAYMENT_NOT_CONFIGURED",'
            '"message":"Karta saqlash yoqilmagan"}',
            503,
          ));

      await expectLater(
        api.addSavedCard(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    test('409 SAVED_CARD_LIMIT / 502 chaqiruvchiga o\'tadi', () async {
      final api = await _api((req) async => http.Response(
            '{"status":502,"errorCode":"ONLINE_PAYMENT_GATEWAY_ERROR",'
            '"message":"Bank javob bermayapti"}',
            502,
          ));

      await expectLater(
        api.deleteSavedCard(15),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 502)),
      );
    });
  });

  group('Log', () {
    test('hech bir chaqiruv tokenni yoki header qiymatini logga yozmaydi',
        () async {
      final logs = <String>[];
      final session = await loggedInSession(access: 'maxfiy-token-xyz');
      final api = PaymentsApi(makeClient(
        session,
        (req) async => http.Response('{"status":500,"message":"Server xatosi"}', 500),
        logs: logs,
      ));

      final calls = <Future<Object?> Function()>[
        api.providers,
        () => api.payOrder(
              orderId: 9012,
              provider: 'IPAK_YULI',
              savedCardId: 15,
              clientRequestId: 'maxfiy-uuid-123',
            ),
        () => api.payDebt(
              provider: 'IPAK_YULI',
              amount: 1250000,
              currencyId: 'UZS',
              savedCardId: 15,
              clientRequestId: 'maxfiy-uuid-456',
            ),
        () => api.orderPaymentStatus(9012),
        () => api.debtPaymentStatus(paymentId: 9910),
        api.savedCards,
        () => api.addSavedCard(label: 'maxfiy-label-789'),
        () => api.deleteSavedCard(15),
      ];
      for (final call in calls) {
        await expectLater(call(), throwsA(isA<ApiException>()));
      }

      expect(logs, hasLength(calls.length));
      final joined = logs.join('\n');
      expect(joined, isNot(contains('maxfiy-token-xyz')));
      expect(joined, isNot(contains('Bearer')));
      expect(joined, isNot(contains('Authorization')));
      // So'rov tanasi ham yozilmaydi: ichida idempotentlik kaliti va karta id'si.
      expect(joined, isNot(contains('maxfiy-uuid-123')));
      expect(joined, isNot(contains('maxfiy-uuid-456')));
      expect(joined, isNot(contains('maxfiy-label-789')));
      // Boshqa headerlar: tenant, versiya, til.
      expect(joined, isNot(contains('1.0.5+5')));
      expect(joined, isNot(contains('X-Tenant-ID')));
    });

    test('muvaffaqiyatli chaqiruvlar karta raqamini va checkoutUrl ni yozmaydi',
        () async {
      final logs = <String>[];
      final api = PaymentsApi(makeClient(
        await loggedInSession(access: 'maxfiy-token-xyz'),
        (req) async => switch (req.url.path) {
          '/eshop/saved-cards' when req.method == 'POST' =>
            http.Response(_addedCard, 200),
          '/eshop/saved-cards' => http.Response(_cards, 200),
          '/eshop/debt/payment' => http.Response(_debtIntent, 200),
          _ => http.Response(_orderIntent, 200),
        },
        logs: logs,
      ));

      await api.payOrder(orderId: 9012, provider: 'IPAK_YULI');
      await api.payDebt(provider: 'PAYME', amount: 1250000, currencyId: 'UZS');
      await api.orderPaymentStatus(9012);
      await api.savedCards();
      await api.addSavedCard();

      expect(logs, isEmpty);
      final joined = logs.join('\n');
      // Link'ning query'si (bank tokeni) hech qachon logga tushmaydi.
      expect(joined, isNot(contains('maxfiy-token-url')));
      expect(joined, isNot(contains('checkoutUrl')));
      // Maskalangan karta raqami ham yozilmaydi.
      expect(joined, isNot(contains('9860')));
      expect(joined, isNot(contains('1234')));
      // Karta biriktirish linki ham bank tokenini olib yuradi.
      expect(joined, isNot(contains('maxfiy-karta-url')));
      expect(joined, isNot(contains('addCardUrl')));
    });
  });
}
