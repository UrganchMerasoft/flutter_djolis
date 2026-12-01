import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_djolis/api/catalog_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';

/// Katalog elementi: `/all`, paged ro'yxat va `highlights` uchun bir xil shakl.
String _product(int id, {String name = 'Krem'}) => '{"id":$id,"code":"K$id",'
    '"barcode":"460000000$id","name":"$name","format":"50 ml",'
    '"categoryId":1,"categoryName":"Osnov.kategoriya 1",'
    '"subcategoryId":12,"subcategoryName":"Yuz parvarishi",'
    '"brandId":7,"brandName":"Djolis","baseUomName":"sht",'
    '"imageUrl":"/files/p$id.jpg","thumbnailUrl":"/files/p$id-thumb.jpg",'
    '"currencyId":"UZS","unitPrice":12500,"stock":40,'
    '"salesUnit":{"uomId":3,"name":"kor","factor":12,"base":false,"barcode":"460000100$id"},'
    '"stockInSalesUnits":3.333,"stockText":"3 kor 4 sht",'
    '"featured":true,"bestseller":false,"orderedByCustomers30d":5}';

String _snapshot(String items, {int total = 1, bool truncated = false}) =>
    '{"generatedAt":"2026-10-22T10:15:00","currencyId":"UZS",'
    '"total":$total,"truncated":$truncated,"items":[$items]}';

String _page(String content) => '{"page":0,"size":20,"totalElements":1,"totalPages":1,'
    '"first":true,"last":true,"sort":"id,asc","content":[$content]}';

/// `/all` ning to'liq mahsulot sahifasi: §4 dagi qo'shimcha maydonlar bilan.
String _detail(int id) => '{"id":$id,"code":"K$id","name":"Krem","currencyId":"UZS",'
    '"unitPrice":12500,"stock":40,"featured":false,"bestseller":false,'
    '"units":[{"uomId":1,"name":"sht","factor":1,"base":true,"barcode":"4600000001"}],'
    '"images":[{"imageUrl":"/files/p$id.jpg","mediumUrl":null,"thumbnailUrl":null,"main":true}],'
    '"similarProductIds":[],"specs":[],"files":[]}';

// Jonli serverdan olingan haqiqiy shakl: aniq sabab `businessRule` da,
// `errorCode` esa umumiy `DOC_BUSINESS_VIOLATION`.
const _noWarehouse = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION","businessRule":"ESHOP_NO_ROUTE_WAREHOUSE","message":"Sizga ombor biriktirilmagan","customerId":4410}';

Future<CatalogApi> _api(MockClientHandler handler, {List<String>? logs}) async =>
    CatalogApi(makeClient(await loggedInSession(), handler, logs: logs));

void main() {
  group('snapshot', () {
    test('GET /eshop/products/all, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_snapshot(_product(1)), 200);
      });

      final snapshot = await api.snapshot();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/products/all');
      // Shartli yuklash ham, paging ham yo'q: bitta parametr ham ketmasligi kerak.
      expect(seen.url.query, isEmpty);
      expect(seen.url.hasQuery, isFalse);
      expect(snapshot.items, hasLength(1));
      expect(snapshot.total, 1);
      expect(snapshot.truncated, isFalse);
      expect(snapshot.currencyId, 'UZS');
    });

    test('truncated va total javobdan o\'qiladi', () async {
      final api = await _api(
        (req) async => http.Response(_snapshot(_product(1), total: 3200, truncated: true), 200),
      );

      final snapshot = await api.snapshot();

      expect(snapshot.total, 3200);
      expect(snapshot.truncated, isTrue);
    });

    test('40 soniyalik timeout: 39 soniyada hali kutadi', () async {
      final api = await _api((req) => Completer<http.Response>().future);

      fakeAsync((async) {
        final r = track(api.snapshot());
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 39));
        expect(r.done(), isFalse, reason: '3000 mahsulot uchun 25 soniya kam');
        async.elapse(const Duration(seconds: 2));
        expect(r.done(), isTrue);
        expect(r.error(), isA<ApiException>().having((e) => e.status, 'status', 503));
      });
    });

    test('qolgan katalog chaqiruvlari standart 25 soniyada uziladi', () async {
      final api = await _api((req) => Completer<http.Response>().future);

      fakeAsync((async) {
        final list = track(api.search());
        final cats = track(api.categories());
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 26));
        expect(list.done(), isTrue, reason: 'uzun timeout faqat /all uchun');
        expect(cats.done(), isTrue);
        expect(list.error(), isA<ApiException>());
      });
    });

    test('409 ESHOP_NO_ROUTE_WAREHOUSE bo\'sh katalogdan ajratiladi', () async {
      final api = await _api((req) async => http.Response(_noWarehouse, 409));

      await expectLater(
        api.snapshot(),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.businessRule, 'businessRule', 'ESHOP_NO_ROUTE_WAREHOUSE')),
      );
    });
  });

  group('search', () {
    test('faqat berilgan parametrlar ketadi: faqat search', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_product(1)), 200);
      });

      await api.search(search: 'krem');

      expect(seen.url.path, '/eshop/products');
      expect(seen.url.queryParameters, {'page': '0', 'size': '20', 'search': 'krem'});
    });

    test('faqat berilgan parametrlar ketadi: faqat subcategoryId', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_product(1)), 200);
      });

      await api.search(subcategoryId: 12);

      expect(seen.url.queryParameters, {'page': '0', 'size': '20', 'subcategoryId': '12'});
    });

    test('uchtasi birga: filtrlar AND bo\'lib qo\'shiladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_product(1)), 200);
      });

      await api.search(subcategoryId: 12, brandId: 7, search: 'krem', page: 2, size: 50);

      expect(seen.url.queryParameters, {
        'subcategoryId': '12',
        'brandId': '7',
        'search': 'krem',
        'page': '2',
        'size': '50',
      });
    });

    test('hech narsa berilmasa faqat page va size ketadi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_product(1)), 200);
      });

      await api.search();

      expect(seen.url.queryParameters, {'page': '0', 'size': '20'});
    });

    test('bo\'sh qidiruv satri yuborilmaydi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_product(1)), 200);
      });

      await api.search(search: '   ');

      expect(seen.url.queryParameters.containsKey('search'), isFalse);
    });

    test('size 100 dan oshsa 100 ga kesiladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_product(1)), 200);
      });

      await api.search(size: 500);

      expect(seen.url.queryParameters['size'], '100');
    });

    test('categoryId hech qachon yuborilmaydi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_product(1)), 200);
      });

      await api.search(subcategoryId: 12, brandId: 7, search: 'krem');

      // `subcategoryId` ichida ham `categoryId` bor: kalitlar bo'yicha tekshiriladi.
      expect(seen.url.queryParameters.containsKey('categoryId'), isFalse);
      expect(seen.url.queryParameters.keys,
          unorderedEquals(['subcategoryId', 'brandId', 'search', 'page', 'size']));
    });

    test('PageResponse ichidagi content o\'qiladi', () async {
      final api = await _api(
        (req) async => http.Response(_page('${_product(1)},${_product(2)}'), 200),
      );

      final products = await api.search();

      expect(products.map((p) => p.id), [1, 2]);
    });

    test('buzuq element tashlab ketiladi, qolgani qaytadi', () async {
      final api = await _api(
        (req) async => http.Response(_page('${_product(1)},"buzuq",${_product(3)}'), 200),
      );

      final products = await api.search();

      expect(products.map((p) => p.id), [1, 3]);
    });

    test('content massiv bo\'lmasa ApiException (jim bo\'sh ro\'yxat emas)', () async {
      final api = await _api(
        (req) async => http.Response('{"page":0,"size":20,"content":{}}', 200),
      );

      await expectLater(
        api.search(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    test('409 ESHOP_NO_ROUTE_WAREHOUSE o\'tib ketadi', () async {
      final api = await _api((req) async => http.Response(_noWarehouse, 409));

      await expectLater(
        api.search(search: 'krem'),
        throwsA(isA<ApiException>()
            .having((e) => e.businessRule, 'businessRule', 'ESHOP_NO_ROUTE_WAREHOUSE')),
      );
    });
  });

  group('product', () {
    test('yo\'lga id qo\'shiladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_detail(4410), 200);
      });

      final detail = await api.product(4410);

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/products/4410');
      expect(seen.url.query, isEmpty);
      expect(detail.item.id, 4410);
    });

    test('404 tarjima qilinmaydi: ApiException 404 bo\'lib chiqadi', () async {
      final api = await _api(
        (req) async => http.Response('{"status":404,"message":"Mahsulot topilmadi"}', 404),
      );

      await expectLater(
        api.product(999),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)),
      );
    });
  });

  group('categories va brands', () {
    test('GET /eshop/categories, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('[{"id":12,"name":"Yuz","parentId":null,"productCount":4}]', 200);
      });

      final categories = await api.categories();

      expect(seen.url.path, '/eshop/categories');
      expect(seen.url.query, isEmpty);
      expect(categories, hasLength(1));
      expect(categories.single.id, 12);
    });

    test('kategoriyalar server tartibida qoladi (alifbo, sort raqami yo\'q)', () async {
      final api = await _api(
        (req) async => http.Response(
          '[{"id":30,"name":"Aerozol","parentId":null,"productCount":2},'
          '{"id":12,"name":"Bolalar","parentId":null,"productCount":9},'
          '{"id":21,"name":"Yuz","parentId":null,"productCount":4}]',
          200,
        ),
      );

      final categories = await api.categories();

      expect(categories.map((c) => c.id), [30, 12, 21]);
    });

    test('buzuq kategoriya tashlab ketiladi', () async {
      final api = await _api(
        (req) async => http.Response(
          '[{"id":12,"name":"Yuz","parentId":null,"productCount":4},"buzuq",'
          '{"id":30,"name":"Aerozol","parentId":null,"productCount":2}]',
          200,
        ),
      );

      final categories = await api.categories();

      expect(categories.map((c) => c.id), [12, 30]);
    });

    test('GET /eshop/brands server tartibida, buzug\'i tashlanadi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(
          '[{"id":7,"name":"Djolis","productCount":120},42,'
          '{"id":3,"name":"Alfa","productCount":9}]',
          200,
        );
      });

      final brands = await api.brands();

      expect(seen.url.path, '/eshop/brands');
      expect(brands.map((b) => b.id), [7, 3]);
    });

    test('ildizi obyekt bo\'lgan 200 xom TypeError emas, ApiException', () async {
      final api = await _api((req) async => http.Response('{}', 200));

      await expectLater(
        api.brands(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('Log', () {
    test('hech bir chaqiruv tokenni yoki header qiymatini logga yozmaydi', () async {
      final logs = <String>[];
      final session = await loggedInSession(access: 'maxfiy-token-xyz');
      final api = CatalogApi(makeClient(
        session,
        (req) async => http.Response('{"status":500,"message":"Server xatosi"}', 500),
        logs: logs,
      ));

      final calls = <Future<Object?> Function()>[
        api.snapshot,
        () => api.search(search: 'maxfiy-qidiruv'),
        () => api.product(7),
        api.categories,
        api.brands,
      ];
      for (final call in calls) {
        await expectLater(call(), throwsA(isA<ApiException>()));
      }

      expect(logs, hasLength(calls.length));
      final joined = logs.join('\n');
      expect(joined, isNot(contains('maxfiy-token-xyz')));
      expect(joined, isNot(contains('Bearer')));
      expect(joined, isNot(contains('Authorization')));
      // Query ham log qilinmaydi: qidiruv satri mijozning yozgani.
      expect(joined, isNot(contains('maxfiy-qidiruv')));
      // Boshqa headerlar ham: tenant, versiya, til.
      expect(joined, isNot(contains('1.0.5+5')));
      expect(joined, isNot(contains('X-Tenant-ID')));
    });

    test('muvaffaqiyatli chaqiruvlar umuman log yozmaydi', () async {
      final logs = <String>[];
      final session = await loggedInSession(access: 'maxfiy-token-xyz');
      final api = CatalogApi(makeClient(
        session,
        (req) async => http.Response(_snapshot(_product(1)), 200),
        logs: logs,
      ));

      await api.snapshot();

      expect(logs, isEmpty);
    });
  });
}
