import 'dart:convert';

import 'package:flutter_djolis/api/customers_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';

/// `EndCustomerOutDTO` qatori (§20.3).
///
/// Matn ataylab ASCII: `http.Response` tanani Latin-1 bilan kodlaydi va
/// kirillcha / tipografik belgi testni javob qurishdayoq yiqitadi.
String _row(int id, {String status = 'ACTIVE', String source = 'ESHOP'}) =>
    '{"id":$id,"customerId":1205,"customerName":"Shifo Med clinic",'
    '"name":"Jasur Aliyev","phone":"998901234567","email":"jasur@example.com",'
    '"address":"Tashkent, Chilonzor 9","latitude":41.2856,"longitude":69.2034,'
    '"attributes":{"birthYear":1990},"notes":"Evening delivery",'
    '"status":"$status","consentAt":"2026-10-13T10:15:00","source":"$source",'
    '"insertAt":"2026-10-13T10:15:00","updatedAt":"2026-10-13T10:15:00",'
    '"insertUserId":null,"lastUpdateUserId":null,"insertCustomerId":1205}';

String _page(String content) =>
    '{"page":0,"size":20,"totalElements":1,"totalPages":1,'
    '"first":true,"last":true,"sort":"insertAt,desc","content":[$content]}';

String _price(int productId, {String source = 'CUSTOMER'}) =>
    '{"productId":$productId,"unitPrice":1000000,"currencyId":"UZS",'
    '"source":"$source","converted":false,"originalUnitPrice":1000000,'
    '"originalCurrencyId":"UZS","retailPriceId":9}';

/// Minimal yaroqli `EndCustomerInDTO` — §20.3 ning majburiy ikkitasi.
Map<String, Object?> _form({
  String? name = 'Jasur Aliyev',
  String? phone = '+998 90 123 45 67',
}) =>
    <String, Object?>{'name': name, 'phone': phone};

// Jonli serverdan olingan haqiqiy shakl: aniq sabab `businessRule` da,
// `errorCode` esa umumiy `DOC_BUSINESS_VIOLATION` (§20.6, Q92).
const _phoneTaken =
    '{"type":"https://erp.inwens.com/problems/document/business",'
    '"title":"Document Business Rule Violation","status":409,'
    '"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"END_CUSTOMER_PHONE_TAKEN",'
    '"message":"Bu telefonli mijoz allaqachon mavjud","customerId":1205}';

const _featureDisabled =
    '{"type":"https://erp.inwens.com/problems/document/business",'
    '"title":"Document Business Rule Violation","status":409,'
    '"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"END_CUSTOMER_DISABLED",'
    '"message":"Bu imkoniyat yoqilmagan"}';

Future<CustomersApi> _api(MockClientHandler handler, {List<String>? logs}) async =>
    CustomersApi(makeClient(await loggedInSession(), handler, logs: logs));

/// So'rov ketmasligini tekshirish uchun: har qanday chaqiruvni yiqitadi.
Future<http.Response> _neverCalled(http.BaseRequest req) async {
  fail('so\'rov yuborilmasligi kerak edi: ${req.method} ${req.url}');
}

void main() {
  group('list', () {
    test('GET /eshop/end-customers?page=&size=', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_row(31)), 200);
      });

      final rows = await api.list();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/end-customers');
      expect(seen.url.queryParameters, {'page': '0', 'size': '20'});
      expect(rows, hasLength(1));
      expect(rows.single.id, 31);
      expect(rows.single.isActive, isTrue);
    });

    test('page va size uzatiladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_row(31)), 200);
      });

      await api.list(page: 2, size: 50);

      expect(seen.url.queryParameters, {'page': '2', 'size': '50'});
    });

    test('size 500 gacha kesiladi (§20.3 ning aniq chegarasi)', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_row(31)), 200);
      });

      await api.list(size: 1000);

      expect(seen.url.queryParameters['size'], '${CustomersApi.maxPageSize}');
      expect(CustomersApi.maxPageSize, 500);
    });

    test('status va search query\'ga tushadi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_row(31)), 200);
      });

      await api.list(status: 'INACTIVE', search: 'Jasur');

      expect(seen.url.queryParameters, {
        'status': 'INACTIVE',
        'search': 'Jasur',
        'page': '0',
        'size': '20',
      });
    });

    test('bo\'sh search parametr sifatida yuborilmaydi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_row(31)), 200);
      });

      await api.list(search: '   ');

      expect(seen.url.queryParameters.containsKey('search'), isFalse);
    });

    test('feature detektori: size 1 bilan chaqiruv (§20.2)', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_row(31)), 200);
      });

      await api.list(size: 1);

      expect(seen.url.queryParameters['size'], '1');
    });

    test('server tartibi saqlanadi (eng yangisi birinchi)', () async {
      final api = await _api(
        (req) async => http.Response(
          _page('${_row(33)},${_row(32)},${_row(31)}'),
          200,
        ),
      );

      expect((await api.list()).map((c) => c.id), [33, 32, 31]);
    });

    test('buzuq qator tashlanadi, qolgani qoladi', () async {
      final api = await _api(
        (req) async => http.Response(
          _page('${_row(31)},{"name":"idsiz"},"qator",${_row(33)}'),
          200,
        ),
      );

      expect((await api.list()).map((c) => c.id), [31, 33]);
    });

    test('content massiv bo\'lmasa ApiException (jim bo\'sh ro\'yxat emas)',
        () async {
      final api = await _api(
        (req) async => http.Response('{"page":0,"content":{}}', 200),
      );

      await expectLater(
        api.list(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    test('ildizi massiv bo\'lgan 200 xom TypeError emas, ApiException', () async {
      final api = await _api((req) async => http.Response('[]', 200));

      await expectLater(api.list(), throwsA(isA<ApiException>()));
    });

    test('bo\'sh content — xato emas', () async {
      final api = await _api(
        (req) async => http.Response(
          '{"page":0,"size":20,"totalElements":0,"totalPages":0,'
          '"first":true,"last":true,"sort":"insertAt,desc","content":[]}',
          200,
        ),
      );

      expect(await api.list(), isEmpty);
    });

    test('manfiy page: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(api.list(page: -1), throwsA(isA<ArgumentError>()));
    });

    test('size 0 yoki manfiy: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(api.list(size: 0), throwsA(isA<ArgumentError>()));
      await expectLater(api.list(size: -5), throwsA(isA<ArgumentError>()));
    });

    test('noma\'lum status: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(api.list(status: 'DELETED'), throwsA(isA<ArgumentError>()));
      // Registr ham muhim: server kichik harfni filtr deb tanimaydi.
      await expectLater(api.list(status: 'active'), throwsA(isA<ArgumentError>()));
    });
  });

  group('byId', () {
    test('GET /eshop/end-customers/{id}, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_row(31), 200);
      });

      final customer = await api.byId(31);

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/end-customers/31');
      expect(seen.url.hasQuery, isFalse);
      expect(customer.id, 31);
      expect(customer.name, 'Jasur Aliyev');
    });

    test('404 (boshqa mijozning id\'si) tarjima qilinmaydi', () async {
      final api = await _api(
        (req) async => http.Response('{"status":404,"message":"Topilmadi"}', 404),
      );

      await expectLater(
        api.byId(31),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)),
      );
    });

    test('idsiz 2xx tana: serverFault', () async {
      final api = await _api((req) async => http.Response('{"name":"Jasur"}', 200));

      await expectLater(
        api.byId(31),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    test('id 0 yoki manfiy: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(api.byId(0), throwsA(isA<ArgumentError>()));
      await expectLater(api.byId(-7), throwsA(isA<ArgumentError>()));
    });
  });

  group('create', () {
    test('POST /eshop/end-customers, hamma oq ro\'yxat maydoni bilan', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_row(31), 201);
      });

      final customer = await api.create(<String, Object?>{
        'name': 'Jasur Aliyev',
        'phone': '+998 90 123 45 67',
        'email': 'jasur@example.com',
        'address': 'Tashkent, Chilonzor 9',
        'latitude': 41.2856,
        'longitude': 69.2034,
        'attributes': <String, Object?>{'birthYear': 1990},
        'notes': 'Evening delivery',
        'consentAt': '2026-10-13T10:15:00',
      });

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/end-customers');
      expect(seen.url.hasQuery, isFalse);
      expect(jsonDecode(seen.body), {
        'name': 'Jasur Aliyev',
        'phone': '+998 90 123 45 67',
        'email': 'jasur@example.com',
        'address': 'Tashkent, Chilonzor 9',
        'notes': 'Evening delivery',
        'latitude': 41.2856,
        'longitude': 69.2034,
        'attributes': {'birthYear': 1990},
        'consentAt': '2026-10-13T10:15:00',
      });
      expect(customer.id, 31);
    });

    test('faqat majburiy ikki maydon: boshqa kalit tanaga qo\'shilmaydi', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_row(31), 201);
      });

      await api.create(_form());

      expect(jsonDecode(seen.body),
          {'name': 'Jasur Aliyev', 'phone': '+998 90 123 45 67'});
    });

    test('OQ RO\'YXAT: kutilmagan kalitlar serverga yetmaydi', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_row(31), 201);
      });

      await api.create(<String, Object?>{
        ..._form(),
        // Legacy `mijoz-add` tanasi: oxirgi mijozda parol yo'q.
        'psw': '1',
        // Egani server tokendan oladi.
        'customerId': 999,
        'id': 777,
        'status': 'ANONYMIZED',
        'source': 'STAFF',
        'insertAt': '2020-01-01T00:00:00',
      });

      final body = jsonDecode(seen.body) as Map<String, Object?>;
      expect(body.keys, unorderedEquals(<String>['name', 'phone']));
      expect(body.containsKey('psw'), isFalse);
      expect(body.containsKey('customerId'), isFalse);
      expect(body.containsKey('status'), isFalse);
      expect(body.containsKey('source'), isFalse);
    });

    test('satr maydonlarining bo\'shliqlari olib tashlanadi', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_row(31), 201);
      });

      await api.create(<String, Object?>{
        'name': '  Jasur Aliyev  ',
        'phone': '  998901234567  ',
        'email': '   ',
      });

      final body = jsonDecode(seen.body) as Map<String, Object?>;
      expect(body['name'], 'Jasur Aliyev');
      expect(body['phone'], '998901234567');
      // Bo'sh satr "yo'q" deb qaraladi.
      expect(body.containsKey('email'), isFalse);
    });

    test('409 END_CUSTOMER_PHONE_TAKEN jonli shaklida chaqiruvchiga o\'tadi',
        () async {
      final api = await _api((req) async => http.Response(_phoneTaken, 409));

      await expectLater(
        api.create(_form()),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.errorCode, 'errorCode', 'DOC_BUSINESS_VIOLATION')
            .having((e) => e.businessRule, 'businessRule', 'END_CUSTOMER_PHONE_TAKEN')
            .having((e) => e.message, 'message', 'Bu telefonli mijoz allaqachon mavjud')),
      );
    });

    test('201 javobi obyekt bo\'lmasa serverFault', () async {
      final api = await _api((req) async => http.Response('[]', 201));

      await expectLater(
        api.create(_form()),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    group('ArgumentError guard\'lari (so\'rov ketmaydi)', () {
      test('name yo\'q yoki bo\'sh', () async {
        final api = await _api(_neverCalled);

        await expectLater(
          api.create(<String, Object?>{'phone': '998901234567'}),
          throwsA(isA<ArgumentError>()),
        );
        await expectLater(api.create(_form(name: '  ')), throwsA(isA<ArgumentError>()));
      });

      test('phone yo\'q yoki bo\'sh (Q86: name + phone mahalliy tekshiriladi)',
          () async {
        final api = await _api(_neverCalled);

        await expectLater(
          api.create(<String, Object?>{'name': 'Jasur'}),
          throwsA(isA<ArgumentError>()),
        );
        await expectLater(api.create(_form(phone: '')), throwsA(isA<ArgumentError>()));
      });

      test('telefonda birorta raqam yo\'q', () async {
        final api = await _api(_neverCalled);

        await expectLater(
          api.create(_form(phone: '+-- ()')),
          throwsA(isA<ArgumentError>()),
        );
      });

      test('raqamlar soni tekshirilmaydi (§20.3, 2026-11-11)', () async {
        // Avval bu yerda 9–15 qoidasi bor edi — serverning o'sha paytdagi
        // qoidasi. Endi server shablonga solishtiradi va shablonni ilova
        // o'qiy olmaydi, ya'ni bu yerda taxmin qilish chet el raqamini
        // asossiz rad etish bo'lardi.
        late http.Request seen;
        final api = await _api((req) async {
          seen = req;
          return http.Response(_row(31), 201);
        });

        await api.create(_form(phone: '+1 202 555 0136'));

        expect((jsonDecode(seen.body) as Map)['phone'], '+1 202 555 0136');
      });

      test('terilgan raqam o\'zgarishsiz ketadi', () async {
        late http.Request seen;
        final api = await _api((req) async {
          seen = req;
          return http.Response(_row(31), 201);
        });

        await api.create(_form(phone: '+998 90 123 45 67'));

        // Bo'shliqlarni server o'zi tozalaydi.
        expect((jsonDecode(seen.body) as Map)['phone'], '+998 90 123 45 67');
      });

      test('uzunlik chegarasidan oshgan maydon', () async {
        final api = await _api(_neverCalled);

        await expectLater(
          api.create(_form(name: 'a' * (CustomersApi.maxNameLength + 1))),
          throwsA(isA<ArgumentError>()),
        );
        await expectLater(
          api.create(<String, Object?>{
            ..._form(),
            'notes': 'a' * (CustomersApi.maxNotesLength + 1),
          }),
          throwsA(isA<ArgumentError>()),
        );
      });

      test('koordinatalardan faqat bittasi', () async {
        final api = await _api(_neverCalled);

        await expectLater(
          api.create(<String, Object?>{..._form(), 'latitude': 41.2856}),
          throwsA(isA<ArgumentError>()),
        );
        await expectLater(
          api.create(<String, Object?>{..._form(), 'longitude': 69.2034}),
          throwsA(isA<ArgumentError>()),
        );
      });

      test('koordinata son emas', () async {
        final api = await _api(_neverCalled);

        await expectLater(
          api.create(<String, Object?>{
            ..._form(),
            'latitude': '41.2856',
            'longitude': '69.2034',
          }),
          throwsA(isA<ArgumentError>()),
        );
      });

      test('attributes obyekt emas', () async {
        final api = await _api(_neverCalled);

        await expectLater(
          api.create(<String, Object?>{..._form(), 'attributes': 'birthYear=1990'}),
          throwsA(isA<ArgumentError>()),
        );
      });

      test('satr kutilgan maydon son bo\'lib kelsa', () async {
        final api = await _api(_neverCalled);

        await expectLater(
          api.create(<String, Object?>{..._form(), 'email': 42}),
          throwsA(isA<ArgumentError>()),
        );
      });
    });
  });

  group('update', () {
    test('PUT /eshop/end-customers/{id}, to\'liq forma tanada', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_row(31), 200);
      });

      final customer = await api.update(31, <String, Object?>{
        'name': 'Jasur Aliyev',
        'phone': '998901234567',
        'email': 'jasur@example.com',
        'address': 'Tashkent, Chilonzor 9',
        'notes': 'Evening delivery',
      });

      expect(seen.method, 'PUT');
      expect(seen.url.path, '/eshop/end-customers/31');
      expect(seen.url.hasQuery, isFalse);
      expect(jsonDecode(seen.body), {
        'name': 'Jasur Aliyev',
        'phone': '998901234567',
        'email': 'jasur@example.com',
        'address': 'Tashkent, Chilonzor 9',
        'notes': 'Evening delivery',
      });
      expect(customer.id, 31);
    });

    test('OQ RO\'YXAT: kutilmagan kalit PUT da ham tushib qoladi', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_row(31), 200);
      });

      await api.update(31, <String, Object?>{
        ..._form(),
        'psw': 'maxfiy',
        'status': 'ACTIVE',
        'customerId': 999,
      });

      final body = jsonDecode(seen.body) as Map<String, Object?>;
      expect(body.keys, unorderedEquals(<String>['name', 'phone']));
    });

    test('null qiymatli maydon tanaga qo\'shilmaydi (to\'liq almashtirish uni tozalaydi)',
        () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_row(31), 200);
      });

      await api.update(31, <String, Object?>{
        ..._form(),
        'email': null,
        'attributes': null,
        'consentAt': null,
      });

      final body = jsonDecode(seen.body) as Map<String, Object?>;
      expect(body.keys, unorderedEquals(<String>['name', 'phone']));
      expect(body.containsKey('email'), isFalse);
      expect(body.containsKey('attributes'), isFalse);
    });

    test('409 END_CUSTOMER_ANONYMIZED tarjima qilinmaydi', () async {
      final api = await _api(
        (req) async => http.Response(
          '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
          '"businessRule":"END_CUSTOMER_ANONYMIZED",'
          '"message":"Bu yozuv anonimlashtirilgan"}',
          409,
        ),
      );

      await expectLater(
        api.update(31, _form()),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.businessRule, 'businessRule', 'END_CUSTOMER_ANONYMIZED')),
      );
    });

    test('2xx tanasi obyekt bo\'lmasa serverFault', () async {
      final api = await _api((req) async => http.Response('"ok"', 200));

      await expectLater(
        api.update(31, _form()),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    test('id 0 yoki manfiy: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(api.update(0, _form()), throwsA(isA<ArgumentError>()));
      await expectLater(api.update(-2, _form()), throwsA(isA<ArgumentError>()));
    });

    test('name siz tana: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(
        api.update(31, <String, Object?>{'phone': '998901234567'}),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('activate / deactivate', () {
    test('POST /eshop/end-customers/{id}/activate, tanasiz', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_row(31), 200);
      });

      await api.activate(31);

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/end-customers/31/activate');
      expect(seen.url.hasQuery, isFalse);
      expect(seen.body, isEmpty);
    });

    test('POST /eshop/end-customers/{id}/deactivate, tanasiz', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_row(31, status: 'INACTIVE'), 200);
      });

      await api.deactivate(31);

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/end-customers/31/deactivate');
      expect(seen.url.hasQuery, isFalse);
      expect(seen.body, isEmpty);
    });

    test('javob tanasi bo\'sh bo\'lsa ham yiqilmaydi (tana o\'qilmaydi)', () async {
      final api = await _api((req) async => http.Response('', 204));

      await api.activate(31);
      await api.deactivate(31);
    });

    test('409 END_CUSTOMER_ANONYMIZED activate\'da chiqadi', () async {
      final api = await _api(
        (req) async => http.Response(
          '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
          '"businessRule":"END_CUSTOMER_ANONYMIZED","message":"Anonim yozuv"}',
          409,
        ),
      );

      await expectLater(
        api.activate(31),
        throwsA(isA<ApiException>()
            .having((e) => e.businessRule, 'businessRule', 'END_CUSTOMER_ANONYMIZED')),
      );
    });

    test('id 0 yoki manfiy: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(api.activate(0), throwsA(isA<ArgumentError>()));
      await expectLater(api.deactivate(-1), throwsA(isA<ArgumentError>()));
    });
  });

  group('retailPrices', () {
    test('GET /eshop/retail-prices?productIds= (takroriy kalit)', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('[${_price(501)},${_price(502, source: "RRP")}]', 200);
      });

      final prices = await api.retailPrices(productIds: [501, 502]);

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/retail-prices');
      expect(seen.url.queryParametersAll['productIds'], ['501', '502']);
      expect(prices, hasLength(2));
      expect(prices.first.productId, 501);
      expect(prices.first.isCustomerPrice, isTrue);
      expect(prices.last.isRecommended, isTrue);
    });

    test('so\'rov tartibi saqlanadi', () async {
      final api = await _api(
        (req) async => http.Response(
          '[${_price(503)},${_price(501)},${_price(502)}]',
          200,
        ),
      );

      final prices = await api.retailPrices(productIds: [503, 501, 502]);

      expect(prices.map((p) => p.productId), [503, 501, 502]);
    });

    test('narxsiz (NONE) element tashlanmaydi', () async {
      final api = await _api(
        (req) async => http.Response(
          '[{"productId":503,"unitPrice":null,"currencyId":"UZS",'
          '"source":"NONE","converted":false,"retailPriceId":null}]',
          200,
        ),
      );

      final prices = await api.retailPrices(productIds: [503]);

      expect(prices, hasLength(1));
      expect(prices.single.hasPrice, isFalse);
    });

    test('buzuq element tashlanadi, qolgani qoladi', () async {
      final api = await _api(
        (req) async => http.Response(
          '[${_price(501)},{"unitPrice":5000},"narx",${_price(502)}]',
          200,
        ),
      );

      final prices = await api.retailPrices(productIds: [501, 502]);

      expect(prices.map((p) => p.productId), [501, 502]);
    });

    test('ildizi obyekt bo\'lgan 200 ApiException', () async {
      final api = await _api((req) async => http.Response('{}', 200));

      await expectLater(
        api.retailPrices(productIds: [501]),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    test('bo\'sh productIds: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      // §20.4 `productIds` siz chaqiruvni ta'riflamaydi: "hamma chakana
      // narxlarni o'qish" bu API da yo'q.
      await expectLater(api.retailPrices(), throwsA(isA<ArgumentError>()));
    });

    test('musbat bo\'lmagan productId: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(
        api.retailPrices(productIds: [501, 0]),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        api.retailPrices(productIds: [-5]),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('page > 0: ArgumentError — bu endpointda paging yo\'q', () async {
      final api = await _api(_neverCalled);

      await expectLater(
        api.retailPrices(page: 1, productIds: [501]),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('size musbat bo\'lmasa ArgumentError', () async {
      final api = await _api(_neverCalled);

      await expectLater(
        api.retailPrices(size: 0, productIds: [501]),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('setRetailPrices', () {
    test('PUT /eshop/retail-prices, currencyId null va items', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('{"id":12,"itemCount":2}', 200);
      });

      await api.setRetailPrices(<Map<String, Object?>>[
        <String, Object?>{'productId': 501, 'unitPrice': 1000000},
        <String, Object?>{'productId': 502, 'unitPrice': 320000},
      ]);

      expect(seen.method, 'PUT');
      expect(seen.url.path, '/eshop/retail-prices');
      expect(seen.url.hasQuery, isFalse);
      expect(jsonDecode(seen.body), {
        'currencyId': null,
        'items': [
          {'productId': 501, 'unitPrice': 1000000},
          {'productId': 502, 'unitPrice': 320000},
        ],
      });
    });

    test('OQ RO\'YXAT: kutilmagan kalitlar qatordan tushib qoladi', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('{"id":12}', 200);
      });

      await api.setRetailPrices(<Map<String, Object?>>[
        <String, Object?>{
          'productId': 501,
          'unitPrice': 1000000,
          // Mahsulot modelidan kelib qoladigan kalitlar; eng xavflisi —
          // bizning sotish valyutamiz va narx ro'yxatining id'si.
          'currencyId': 'USD',
          'productName': 'Accu-Chek glucometer',
          'retailPriceId': 9,
          'uomId': 1,
        },
      ]);

      final body = jsonDecode(seen.body) as Map<String, Object?>;
      final item = (body['items'] as List).single as Map<String, Object?>;
      expect(item.keys, unorderedEquals(<String>['productId', 'unitPrice']));
      expect(item.containsKey('currencyId'), isFalse);
      expect(item.containsKey('retailPriceId'), isFalse);
      // Qator darajasida valyuta yo'q; tananing ildizida esa doimo `null`.
      expect(body['currencyId'], isNull);
    });

    test('nol narx o\'tadi (N7: faqat price >= 0 tekshiriladi)', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('{"id":12}', 200);
      });

      await api.setRetailPrices(<Map<String, Object?>>[
        <String, Object?>{'productId': 501, 'unitPrice': 0},
      ]);

      final item = ((jsonDecode(seen.body) as Map)['items'] as List).single as Map;
      expect(item['unitPrice'], 0);
    });

    test('javob tanasi o\'qilmaydi (bo\'sh 204 ham yiqitmaydi)', () async {
      final api = await _api((req) async => http.Response('', 204));

      await api.setRetailPrices(<Map<String, Object?>>[
        <String, Object?>{'productId': 501, 'unitPrice': 1000},
      ]);
    });

    test('400 (noma\'lum mahsulot) chaqiruvchiga o\'tadi', () async {
      final api = await _api(
        (req) async => http.Response(
          '{"status":400,"message":"Mahsulot topilmadi"}',
          400,
        ),
      );

      await expectLater(
        api.setRetailPrices(<Map<String, Object?>>[
          <String, Object?>{'productId': 999999, 'unitPrice': 1000},
        ]),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 400)),
      );
    });

    test('bo\'sh items: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(
        api.setRetailPrices(<Map<String, Object?>>[]),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('productId yo\'q yoki musbat emas: ArgumentError, so\'rov ketmaydi',
        () async {
      final api = await _api(_neverCalled);

      await expectLater(
        api.setRetailPrices(<Map<String, Object?>>[
          <String, Object?>{'unitPrice': 1000},
        ]),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        api.setRetailPrices(<Map<String, Object?>>[
          <String, Object?>{'productId': 0, 'unitPrice': 1000},
        ]),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('manfiy yoki son bo\'lmagan narx: ArgumentError, so\'rov ketmaydi',
        () async {
      final api = await _api(_neverCalled);

      await expectLater(
        api.setRetailPrices(<Map<String, Object?>>[
          <String, Object?>{'productId': 501, 'unitPrice': -1},
        ]),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        api.setRetailPrices(<Map<String, Object?>>[
          <String, Object?>{'productId': 501, 'unitPrice': '1000'},
        ]),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        api.setRetailPrices(<Map<String, Object?>>[
          <String, Object?>{'productId': 501},
        ]),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('bitta buzuq qator butun so\'rovni to\'xtatadi', () async {
      final api = await _api(_neverCalled);

      await expectLater(
        api.setRetailPrices(<Map<String, Object?>>[
          <String, Object?>{'productId': 501, 'unitPrice': 1000},
          <String, Object?>{'productId': 502, 'unitPrice': -5},
        ]),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('409 END_CUSTOMER_DISABLED — feature o\'chiq (§20.2)', () {
    test('blokning har bir endpointi shu xatoni berishi mumkin', () async {
      final api = await _api((req) async => http.Response(_featureDisabled, 409));

      final calls = <Future<Object?> Function()>[
        api.list,
        () => api.byId(31),
        () => api.create(_form()),
        () => api.update(31, _form()),
        () => api.activate(31),
        () => api.deactivate(31),
        () => api.retailPrices(productIds: [501]),
        () => api.setRetailPrices(<Map<String, Object?>>[
              <String, Object?>{'productId': 501, 'unitPrice': 1000},
            ]),
      ];

      for (final call in calls) {
        await expectLater(
          call(),
          throwsA(isA<ApiException>()
              .having((e) => e.status, 'status', 409)
              .having((e) => e.errorCode, 'errorCode', 'DOC_BUSINESS_VIOLATION')
              .having((e) => e.businessRule, 'businessRule', 'END_CUSTOMER_DISABLED')),
        );
      }
    });

    test('END_CUSTOMER_LIMIT_REACHED create\'da businessRule bo\'yicha keladi',
        () async {
      final api = await _api(
        (req) async => http.Response(
          '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
          '"businessRule":"END_CUSTOMER_LIMIT_REACHED",'
          '"message":"Mijozlar soni chegarasiga yetdingiz"}',
          409,
        ),
      );

      await expectLater(
        api.create(_form()),
        throwsA(isA<ApiException>()
            .having((e) => e.businessRule, 'businessRule', 'END_CUSTOMER_LIMIT_REACHED')
            .having((e) => e.message, 'message', 'Mijozlar soni chegarasiga yetdingiz')),
      );
    });
  });

  group('Log', () {
    test('mijozning shaxsiy ma\'lumoti va sessiya tokeni logga tushmaydi',
        () async {
      final logs = <String>[];
      final api = CustomersApi(makeClient(
        await loggedInSession(access: 'maxfiy-token-xyz'),
        (req) async => http.Response('{"status":500,"message":"Server xatosi"}', 500),
        logs: logs,
      ));

      await expectLater(
        api.create(<String, Object?>{
          'name': 'MAXFIY-BEMOR-ISMI',
          'phone': '998901234567',
          'notes': 'MAXFIY-IZOH',
        }),
        throwsA(isA<ApiException>()),
      );

      expect(logs, hasLength(1));
      final joined = logs.join('\n');
      // So'rov tanasi umuman log qilinmaydi.
      expect(joined, isNot(contains('MAXFIY-BEMOR-ISMI')));
      expect(joined, isNot(contains('MAXFIY-IZOH')));
      expect(joined, isNot(contains('998901234567')));
      // Sessiya tokeni va headerlar ham.
      expect(joined, isNot(contains('maxfiy-token-xyz')));
      expect(joined, isNot(contains('Bearer')));
      expect(joined, isNot(contains('Authorization')));
      expect(joined, isNot(contains('X-Tenant-ID')));
      expect(joined, isNot(contains('1.0.5+5')));
    });

    test('muvaffaqiyatli chaqiruv umuman log yozmaydi', () async {
      final logs = <String>[];
      final api = CustomersApi(makeClient(
        await loggedInSession(),
        (req) async => http.Response(
          req.url.path == '/eshop/end-customers' ? _page(_row(31)) : _row(31),
          200,
        ),
        logs: logs,
      ));

      await api.list();
      await api.byId(31);
      await api.activate(31);

      expect(logs, isEmpty);
    });

    test('ArgumentError da hech narsa log qilinmaydi', () async {
      final logs = <String>[];
      final api = CustomersApi(
        makeClient(await loggedInSession(), _neverCalled, logs: logs),
      );

      await expectLater(
        api.create(<String, Object?>{'name': 'MAXFIY-BEMOR-ISMI'}),
        throwsA(isA<ArgumentError>()),
      );

      expect(logs, isEmpty);
    });

    test('xato javobda mijoz ismi hech bir chaqiruvda logga tushmaydi', () async {
      final logs = <String>[];
      final api = CustomersApi(makeClient(
        await loggedInSession(access: 'maxfiy-token-xyz'),
        (req) async => http.Response(
          '{"status":500,"message":"Server xatosi"}',
          500,
        ),
        logs: logs,
      ));

      final calls = <Future<Object?> Function()>[
        api.list,
        () => api.byId(31),
        () => api.update(31, _form()),
        () => api.deactivate(31),
        () => api.retailPrices(productIds: [501]),
      ];
      for (final call in calls) {
        await expectLater(call(), throwsA(isA<ApiException>()));
      }

      expect(logs, hasLength(calls.length));
      final joined = logs.join('\n');
      expect(joined, isNot(contains('Jasur')));
      expect(joined, isNot(contains('maxfiy-token-xyz')));
      expect(joined, isNot(contains('Bearer')));
    });
  });
}
