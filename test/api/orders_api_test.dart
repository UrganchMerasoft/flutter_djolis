import 'dart:convert';

import 'package:flutter_djolis/api/orders_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';

/// `POST /eshop/orders` ning `201` javobi (§12).
const _created = '{"id":9012,"orderNumber":"SO-009012","orderDate":"2026-10-22",'
    '"deliveryDate":"2026-10-24","currencyId":"UZS","status":"ACCEPTED",'
    '"totalAmount":252000,"notes":null,"customerLocationId":55,'
    '"customerLocationAddress":"Drujba 12","items":[{"productId":4410,'
    '"productCode":"K4410","productName":"Krem","qty":2,"unitPrice":126000,'
    '"amount":252000,"uomId":3,"uomName":"kor","cashbackPercent":null,'
    '"cashbackAmount":null}],"invoiceIds":[],"paymentMethod":"CASH_ON_DELIVERY",'
    '"creditUntilDate":null,"paymentNotes":null,"cashbackCurrencyId":null,'
    '"cashbackAmount":null,"cashbackHoldAmount":null}';

/// Jonli serverdan olingan haqiqiy shakl: aniq sabab `businessRule` da,
/// `errorCode` esa umumiy `DOC_BUSINESS_VIOLATION`.
const _creditExceeded = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"CREDIT_LIMIT_EXCEEDED","message":"Kredit limiti oshib ketdi",'
    '"creditLimit":1000,"currentDebt":800,"openOrders":150,"thisOrder":200,'
    '"availableLimit":50,"currencyId":"USD"}';

const _deliveryDateRequired = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"ESHOP_DELIVERY_DATE_REQUIRED","message":"Sana tanlanishi shart"}';

const _noPrice = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"ESHOP_NO_PRICE","message":"4410, 4411 hozir buyurtma qilinmaydi"}';

/// `GET /eshop/orders` ning `PageResponse` konverti (§13): eng yangisi
/// birinchi.
const _page = '{"content":['
    '{"id":9012,"orderNumber":"SO-009012","orderDate":"2026-10-22",'
    '"status":"ACCEPTED","totalAmount":252000,"items":[],"invoiceIds":[7001]},'
    '{"id":9011,"orderNumber":"SO-009011","orderDate":"2026-10-20",'
    '"status":"COMPLETED","totalAmount":100000,"items":[],"invoiceIds":[]},'
    '{"id":9010,"orderNumber":"SO-009010","orderDate":"2026-10-18",'
    '"status":"CANCELLED","totalAmount":50000,"items":[],"invoiceIds":[]}'
    '],"page":0,"size":20,"totalElements":3,"totalPages":1}';

/// Chop etish shabloni sozlanmagan: aniq sabab `businessRule` da.
const _templateMissing = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"TEMPLATE_MISSING","message":"Chop etish shabloni sozlanmagan"}';

Future<OrdersApi> _api(MockClientHandler handler, {List<String>? logs}) async =>
    OrdersApi(makeClient(await loggedInSession(), handler, logs: logs));

Map<String, dynamic> _body(http.BaseRequest request) =>
    jsonDecode((request as http.Request).body) as Map<String, dynamic>;

void main() {
  group('locations', () {
    test('GET /eshop/locations, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(
          '[{"id":55,"address":"Drujba 12","landmark":null,"code":null,'
          '"phone":null,"regionName":null,"areaName":null}]',
          200,
        );
      });

      final locations = await api.locations();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/locations');
      expect(seen.url.hasQuery, isFalse);
      expect(locations.single.id, 55);
      expect(locations.single.displayName, 'Drujba 12');
    });

    test('bo\'sh ro\'yxat — mijozda manzil yo\'q', () async {
      final api = await _api((req) async => http.Response('[]', 200));

      expect(await api.locations(), isEmpty);
    });

    test('buzuq va id\'siz elementlar tashlab ketiladi', () async {
      final api = await _api((req) async => http.Response(
            '[{"id":55,"address":"Drujba 12"},"buzuq",{"address":"id yo\'q"},'
            '{"id":"56","address":"satr id"},{"id":0},{"id":57}]',
            200,
          ));

      final locations = await api.locations();

      expect(locations.map((l) => l.id), [55, 57]);
      expect(locations.last.displayName, '#57');
    });

    test('ildizi massiv bo\'lmasa ApiException (jim bo\'sh ro\'yxat emas)', () async {
      final api = await _api((req) async => http.Response('{}', 200));

      await expectLater(
        api.locations(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('creditLimit', () {
    test('GET /eshop/credit-limit, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(
          '{"hasLimit":true,"creditLimit":1000,"currentDebt":800,"openOrders":150,'
          '"availableLimit":50,"exceeded":false,"enforced":true,"currencyId":"USD",'
          '"asOfDate":"2026-10-22"}',
          200,
        );
      });

      final limit = await api.creditLimit();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/credit-limit');
      expect(seen.url.hasQuery, isFalse);
      expect(limit.availableLimit, 50);
      expect(limit.currencyId, 'USD');
      expect(limit.shouldWarn, isFalse);
    });

    test('limit oshgan javob shouldWarn beradi', () async {
      final api = await _api((req) async => http.Response(
            '{"hasLimit":true,"creditLimit":1000,"currentDebt":1100,"openOrders":0,'
            '"availableLimit":-100,"exceeded":true,"enforced":true,'
            '"currencyId":"USD","asOfDate":"2026-10-22"}',
            200,
          ));

      final limit = await api.creditLimit();

      expect(limit.exceeded, isTrue);
      expect(limit.shouldWarn, isTrue);
    });
  });

  group('create — so\'rov tanasi', () {
    test('create: promotionId va sovg\'a maydonlari tanaga tushadi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      await api.create(
        clientRequestId: 'f1a2b3c4-0000-4000-8000-000000000009',
        paymentMethod: 'CARD',
        promotionId: 31,
        items: [
          {'productId': 4410, 'qty': 2, 'uomId': 3},
          {'productId': 4411, 'qty': 1, 'promoRole': 'GIFT', 'promoId': 31},
        ],
      );

      final body = _body(seen);
      expect(body['promotionId'], 31);
      expect(body['items'], [
        {'productId': 4410, 'qty': 2, 'uomId': 3},
        {'productId': 4411, 'qty': 1, 'promoRole': 'GIFT', 'promoId': 31},
      ]);
    });

    test('create: promotionId berilmasa tanada kalit yo\'q', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      await api.create(
        clientRequestId: 'f1a2b3c4-0000-4000-8000-000000000010',
        paymentMethod: 'CARD',
        items: [
          {'productId': 4410, 'qty': 2},
        ],
      );

      expect(_body(seen).containsKey('promotionId'), isFalse);
    });

    test('minimal buyurtma: faqat shart maydonlar ketadi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      await api.create(
        clientRequestId: 'f1a2b3c4-0000-4000-8000-000000000001',
        paymentMethod: 'CARD',
        items: [
          {'productId': 4410, 'qty': 2},
        ],
      );

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/orders');
      expect(seen.url.hasQuery, isFalse);
      expect(_body(seen), {
        'clientRequestId': 'f1a2b3c4-0000-4000-8000-000000000001',
        'paymentMethod': 'CARD',
        'items': [
          {'productId': 4410, 'qty': 2},
        ],
      });
    });

    test('hamma ixtiyoriy maydon berilgan buyurtma', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      await api.create(
        clientRequestId: 'f1a2b3c4-0000-4000-8000-000000000002',
        paymentMethod: 'CREDIT',
        items: [
          {'productId': 4410, 'qty': 2, 'uomId': 3},
          {'productId': 4411, 'qty': 1.5},
        ],
        customerLocationId: 55,
        deliveryDate: '2026-10-24',
        notes: 'Eshik oldiga qoldiring',
        creditUntilDate: '2026-11-25',
        paymentNotes: '25-sanaga qadar',
      );

      expect(_body(seen), {
        'clientRequestId': 'f1a2b3c4-0000-4000-8000-000000000002',
        'paymentMethod': 'CREDIT',
        'items': [
          {'productId': 4410, 'qty': 2, 'uomId': 3},
          {'productId': 4411, 'qty': 1.5},
        ],
        'customerLocationId': 55,
        'deliveryDate': '2026-10-24',
        'notes': 'Eshik oldiga qoldiring',
        'creditUntilDate': '2026-11-25',
        'paymentNotes': '25-sanaga qadar',
      });
    });

    test('baza birligida uomId umuman yuborilmaydi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      await api.create(
        clientRequestId: 'u-1',
        paymentMethod: 'CARD',
        items: [
          {'productId': 4410, 'qty': 0.75},
        ],
      );

      final items = (_body(seen)['items'] as List).cast<Map<String, dynamic>>();
      expect(items.single.containsKey('uomId'), isFalse);
      expect(items.single, {'productId': 4410, 'qty': 0.75});
    });

    test('unitPrice tanaga hech qachon tushmaydi (§8.1, §21.5)', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      // Chaqiruvchi savat qatorini narxi bilan uzatib yuborgan holat.
      await api.create(
        clientRequestId: 'u-2',
        paymentMethod: 'CARD',
        items: [
          {'productId': 4410, 'qty': 2, 'uomId': 3, 'unitPrice': 126000, 'amount': 252000},
        ],
      );

      final body = _body(seen);
      final items = (body['items'] as List).cast<Map<String, dynamic>>();
      expect(items.single, {'productId': 4410, 'qty': 2, 'uomId': 3});
      expect((seen as http.Request).body, isNot(contains('unitPrice')));
      expect((seen as http.Request).body, isNot(contains('126000')));
      // Legacy maydonlar ham o'tmaydi.
      expect(body.containsKey('payType'), isFalse);
      expect(body.containsKey('itogSumm'), isFalse);
    });

    test('berilmagan ixtiyoriy maydon null bo\'lib ham ketmaydi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 201);
      });

      await api.create(
        clientRequestId: 'u-3',
        paymentMethod: 'CASHBACK',
        items: [
          {'productId': 4410, 'qty': 1},
        ],
      );

      expect(_body(seen).keys, unorderedEquals(['clientRequestId', 'paymentMethod', 'items']));
    });
  });

  group('create — javoblar', () {
    test('201: buyurtma o\'qiladi', () async {
      final api = await _api((req) async => http.Response(_created, 201));

      final order = await api.create(
        clientRequestId: 'u-4',
        paymentMethod: 'CASH_ON_DELIVERY',
        deliveryDate: '2026-10-24',
        items: [
          {'productId': 4410, 'qty': 2},
        ],
      );

      expect(order.id, 9012);
      expect(order.orderNumber, 'SO-009012');
      expect(order.status, 'ACCEPTED');
      expect(order.isActive, isTrue);
      expect(order.items.single.productId, 4410);
      expect(order.canPrint, isFalse);
    });

    test('200 (idempotent replay) ham muvaffaqiyat, 201 bilan bir xil', () async {
      final api = await _api((req) async => http.Response(
            _created,
            200,
            headers: {'idempotent-replayed': 'true'},
          ));

      final order = await api.create(
        clientRequestId: 'u-5',
        paymentMethod: 'CARD',
        items: [
          {'productId': 4410, 'qty': 2},
        ],
      );

      expect(order.id, 9012, reason: 'takror yuborilgan retry xato emas');
      expect(order.status, 'ACCEPTED');
    });

    test('bir xil clientRequestId bilan ikki urinish bir xil buyurtma beradi', () async {
      var calls = 0;
      final api = await _api((req) async {
        calls++;
        return http.Response(_created, calls == 1 ? 201 : 200);
      });

      const id = 'f1a2b3c4-0000-4000-8000-000000000003';
      final items = [
        {'productId': 4410, 'qty': 2}
      ];
      final first = await api.create(
          clientRequestId: id, paymentMethod: 'CARD', items: items);
      final second = await api.create(
          clientRequestId: id, paymentMethod: 'CARD', items: items);

      expect(calls, 2);
      expect(first.id, second.id);
    });
  });

  group('create — oldindan tekshiruv', () {
    test('bo\'sh items: ArgumentError, so\'rov ketmaydi', () async {
      var calls = 0;
      final api = await _api((req) async {
        calls++;
        return http.Response(_created, 201);
      });

      await expectLater(
        api.create(clientRequestId: 'u-6', paymentMethod: 'CARD', items: const []),
        throwsA(isA<ArgumentError>()),
      );
      expect(calls, 0);
    });

    test('bo\'sh clientRequestId: ArgumentError, so\'rov ketmaydi', () async {
      var calls = 0;
      final api = await _api((req) async {
        calls++;
        return http.Response(_created, 201);
      });

      for (final id in ['', '   ']) {
        await expectLater(
          api.create(
            clientRequestId: id,
            paymentMethod: 'CARD',
            items: [
              {'productId': 4410, 'qty': 2},
            ],
          ),
          throwsA(isA<ArgumentError>()),
        );
      }
      expect(calls, 0);
    });
  });

  group('create — 409 lar tarjima qilinmaydi', () {
    test('CREDIT_LIMIT_EXCEEDED raqamlari extra dan o\'qiladi (USD)', () async {
      final api = await _api((req) async => http.Response(_creditExceeded, 409));

      try {
        await api.create(
          clientRequestId: 'u-7',
          paymentMethod: 'CREDIT',
          creditUntilDate: '2026-11-25',
          items: [
            {'productId': 4410, 'qty': 2},
          ],
        );
        fail('ApiException kutilgan edi');
      } on ApiException catch (e) {
        expect(e.status, 409);
        // Jonli server aniq sababni `businessRule` da beradi.
        expect(e.businessRule, 'CREDIT_LIMIT_EXCEEDED');
        expect(e.errorCode, 'DOC_BUSINESS_VIOLATION');
        expect(e.message, 'Kredit limiti oshib ketdi');
        expect(e.extra['creditLimit'], 1000);
        expect(e.extra['currentDebt'], 800);
        expect(e.extra['openOrders'], 150);
        expect(e.extra['thisOrder'], 200);
        expect(e.extra['availableLimit'], 50);
        expect(e.extra['currencyId'], 'USD');
      }
    });

    test('businessRule o\'zgarishsiz o\'tadi, errorCode umumiy qoladi', () async {
      final api = await _api((req) async => http.Response(_deliveryDateRequired, 409));

      await expectLater(
        api.create(
          clientRequestId: 'u-8',
          paymentMethod: 'CASH_ON_DELIVERY',
          items: [
            {'productId': 4410, 'qty': 2},
          ],
        ),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.businessRule, 'businessRule', 'ESHOP_DELIVERY_DATE_REQUIRED')
            .having((e) => e.errorCode, 'errorCode', 'DOC_BUSINESS_VIOLATION')),
      );
    });

    test('ESHOP_NO_PRICE ham tarjimasiz chiqadi', () async {
      final api = await _api((req) async => http.Response(_noPrice, 409));

      await expectLater(
        api.create(
          clientRequestId: 'u-9',
          paymentMethod: 'CARD',
          items: [
            {'productId': 4410, 'qty': 2},
          ],
        ),
        throwsA(isA<ApiException>()
            .having((e) => e.businessRule, 'businessRule', 'ESHOP_NO_PRICE')
            .having((e) => e.message, 'message', contains('4410'))),
      );
    });

    test('503: sales rep sozlanmagan — businessRule yo\'q', () async {
      final api = await _api((req) async => http.Response('{"status":503}', 503));

      await expectLater(
        api.create(
          clientRequestId: 'u-10',
          paymentMethod: 'CARD',
          items: [
            {'productId': 4410, 'qty': 2},
          ],
        ),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 503)
            .having((e) => e.businessRule, 'businessRule', isNull)),
      );
    });
  });

  group('list — query', () {
    test('statussiz chaqiruv status parametrini umuman yubormaydi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page, 200);
      });

      await api.list();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/orders');
      expect(seen.url.queryParametersAll.containsKey('status'), isFalse);
      expect(seen.url.query, 'page=0&size=20');
    });

    test('Active to\'plami beshta takroriy status bo\'lib ketadi (vergul emas)', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page, 200);
      });

      await api.list(statuses: kActiveOrderStatuses);

      // Xom query: vergulga ulangan bitta qiymat bu tekshiruvdan o'tmaydi.
      expect(
        seen.url.query,
        'status=DRAFT&status=ACCEPTED&status=PROCESSING&status=SHIPPED'
        '&status=DELIVERED&page=0&size=20',
      );
      expect(seen.url.queryParametersAll['status'], kActiveOrderStatuses);
      expect(seen.url.query, isNot(contains('%2C')));
      expect(seen.url.query, isNot(contains(',')));
    });

    test('Archive to\'plami ikkita takroriy status beradi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page, 200);
      });

      await api.list(statuses: kArchiveOrderStatuses);

      expect(seen.url.query, 'status=COMPLETED&status=CANCELLED&page=0&size=20');
    });

    test('page va size har doim yuboriladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page, 200);
      });

      await api.list(page: 3, size: 50);

      expect(seen.url.queryParameters['page'], '3');
      expect(seen.url.queryParameters['size'], '50');
    });

    test('100 dan katta size kesiladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page, 200);
      });

      await api.list(size: 500);

      expect(seen.url.queryParameters['size'], '100');
    });
  });

  group('list — javob', () {
    test('content o\'qiladi va server tartibi (eng yangisi birinchi) saqlanadi', () async {
      final api = await _api((req) async => http.Response(_page, 200));

      final orders = await api.list();

      expect(orders.map((o) => o.id), [9012, 9011, 9010]);
      expect(orders.first.orderNumber, 'SO-009012');
      expect(orders.first.isActive, isTrue);
      expect(orders.first.canPrint, isTrue);
      expect(orders[1].isArchived, isTrue);
    });

    test('buzuq element tashlab ketiladi, qolgani qoladi', () async {
      final api = await _api((req) async => http.Response(
            '{"content":[{"id":9012,"status":"ACCEPTED","items":[],"invoiceIds":[]},'
            '"buzuq",42,{"id":9011,"status":"COMPLETED","items":[],"invoiceIds":[]}],'
            '"page":0,"size":20,"totalElements":4,"totalPages":1}',
            200,
          ));

      final orders = await api.list();

      expect(orders.map((o) => o.id), [9012, 9011]);
    });

    test('content massiv bo\'lmasa ApiException (jim bo\'sh ro\'yxat emas)', () async {
      final api = await _api((req) async => http.Response(
            '{"content":{"id":9012},"page":0,"size":20}',
            200,
          ));

      await expectLater(
        api.list(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('byId', () {
    test('GET /eshop/orders/{id}', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_created, 200);
      });

      final order = await api.byId(9012);

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/orders/9012');
      expect(seen.url.hasQuery, isFalse);
      expect(order.id, 9012);
      expect(order.items.single.productId, 4410);
    });

    test('404 — noma\'lum buyurtma, tarjimasiz o\'tadi', () async {
      final api = await _api(
          (req) async => http.Response('{"status":404,"message":"Topilmadi"}', 404));

      await expectLater(
        api.byId(9999),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)),
      );
    });

    test('403 — boshqa mijozning buyurtmasi, tarjimasiz o\'tadi', () async {
      final api = await _api(
          (req) async => http.Response('{"status":403,"message":"Ruxsat yo\'q"}', 403));

      await expectLater(
        api.byId(9011),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 403)),
      );
    });
  });

  group('invoicePdf', () {
    test('yo\'l, format=PDF va application/pdf so\'raladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response.bytes(const [37, 80, 68, 70], 200);
      });

      await api.invoicePdf(7001);

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/mixed-invoice/7001/print');
      expect(seen.url.query, 'format=PDF');
      expect(seen.headers['Accept'], 'application/pdf');
    });

    test('baytlar o\'zgarishsiz qaytadi', () async {
      const pdf = [37, 80, 68, 70, 45, 49, 46, 52, 10, 0, 255, 13];
      final api = await _api((req) async => http.Response.bytes(pdf, 200));

      final bytes = await api.invoicePdf(7001);

      expect(bytes, pdf);
    });

    test('invoiceId 0 yoki manfiy: ArgumentError, so\'rov ketmaydi', () async {
      var calls = 0;
      final api = await _api((req) async {
        calls++;
        return http.Response.bytes(const [37, 80, 68, 70], 200);
      });

      for (final id in [0, -1]) {
        await expectLater(api.invoicePdf(id), throwsA(isA<ArgumentError>()));
      }
      expect(calls, 0);
    });

    test('409 TEMPLATE_MISSING businessRule bilan chiqadi', () async {
      final api = await _api((req) async => http.Response(_templateMissing, 409));

      await expectLater(
        api.invoicePdf(7001),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.businessRule, 'businessRule', 'TEMPLATE_MISSING')
            .having((e) => e.errorCode, 'errorCode', 'DOC_BUSINESS_VIOLATION')),
      );
    });

    test('404 — faktura yo\'q, sizniki emas yoki posted emas', () async {
      final api = await _api(
          (req) async => http.Response('{"status":404,"message":"Topilmadi"}', 404));

      await expectLater(
        api.invoicePdf(7001),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)),
      );
    });
  });

  group('Log', () {
    test('hech bir chaqiruv tokenni yoki header qiymatini logga yozmaydi', () async {
      final logs = <String>[];
      final session = await loggedInSession(access: 'maxfiy-token-xyz');
      final api = OrdersApi(makeClient(
        session,
        (req) async => http.Response('{"status":500,"message":"Server xatosi"}', 500),
        logs: logs,
      ));

      final calls = <Future<Object?> Function()>[
        api.locations,
        api.creditLimit,
        () => api.create(
              clientRequestId: 'maxfiy-uuid-123',
              paymentMethod: 'CREDIT',
              items: [
                {'productId': 4410, 'qty': 2},
              ],
              notes: 'maxfiy-izoh',
              paymentNotes: 'maxfiy-tolov-izohi',
            ),
        () => api.list(statuses: kActiveOrderStatuses),
        () => api.byId(9012),
        () => api.invoicePdf(7001),
      ];
      for (final call in calls) {
        await expectLater(call(), throwsA(isA<ApiException>()));
      }

      expect(logs, hasLength(calls.length));
      final joined = logs.join('\n');
      expect(joined, isNot(contains('maxfiy-token-xyz')));
      expect(joined, isNot(contains('Bearer')));
      expect(joined, isNot(contains('Authorization')));
      // So'rov tanasi ham log qilinmaydi: ichida mijozning izohi va manzili.
      expect(joined, isNot(contains('maxfiy-uuid-123')));
      expect(joined, isNot(contains('maxfiy-izoh')));
      expect(joined, isNot(contains('maxfiy-tolov-izohi')));
      // Boshqa headerlar ham: tenant, versiya, til.
      expect(joined, isNot(contains('1.0.5+5')));
      expect(joined, isNot(contains('X-Tenant-ID')));
    });

    test('muvaffaqiyatli chaqiruvlar umuman log yozmaydi', () async {
      final logs = <String>[];
      final api = OrdersApi(makeClient(
        await loggedInSession(access: 'maxfiy-token-xyz'),
        (req) async => http.Response(_created, 201),
        logs: logs,
      ));

      await api.create(
        clientRequestId: 'u-11',
        paymentMethod: 'CARD',
        items: [
          {'productId': 4410, 'qty': 2},
        ],
      );

      expect(logs, isEmpty);
    });
  });
}
