import 'dart:convert';

import 'package:flutter_djolis/api/catalog_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_djolis/core/catalog_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';

/// `/all`, `/categories`, `/brands` uchun javob beruvchi mock.
///
/// [onAll] har chaqiruvda nechanchi marta ekanini oladi, shunda testlar
/// birinchi va ikkinchi yuklash orasidagi farqni yoza oladi.
MockClientHandler handler({
  required http.Response Function(int call) onAll,
  int? Function()? countAll,
}) {
  var calls = 0;
  return (request) async {
    final path = request.url.path;
    if (path == '/eshop/products/all') {
      calls += 1;
      countAll?.call();
      return onAll(calls);
    }
    if (path == '/eshop/categories') {
      return http.Response(
        jsonEncode([
          {'id': 10, 'name': 'Parfyumeriya', 'productCount': 4},
        ]),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path == '/eshop/brands') {
      return http.Response(
        jsonEncode([
          {'id': 5, 'name': 'Nivea', 'productCount': 2},
        ]),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response('yo\'q', 404);
  };
}

http.Response okCatalog({int total = 1}) => http.Response(
      jsonEncode({
        'generatedAt': '2026-10-22T12:00:00',
        'currencyId': 'UZS',
        'total': total,
        'truncated': false,
        'items': [
          {'id': 1, 'name': 'Shampun', 'unitPrice': 12000},
        ],
      }),
      200,
      headers: {'content-type': 'application/json'},
    );

/// Jonli serverdagi shakl: aniq sabab `businessRule` da.
http.Response problem(int status, String rule) => http.Response(
      jsonEncode({
        'status': status,
        'errorCode': 'DOC_BUSINESS_VIOLATION',
        'businessRule': rule,
        'message': 'xato',
      }),
      status,
      headers: {'content-type': 'application/problem+json'},
    );

Future<CatalogStore> makeStore(
  MockClientHandler h, {
  DateTime Function()? now,
  Duration staleAfter = const Duration(minutes: 10),
}) async {
  final session = await loggedInSession();
  final api = CatalogApi(makeClient(session, h));
  return CatalogStore(api, now: now, staleAfter: staleAfter);
}

void main() {
  test('yuklangandan keyin katalog, kategoriya va brendlar turadi', () async {
    final store = await makeStore(handler(onAll: (_) => okCatalog()));
    await store.load();

    expect(store.hasCatalog, isTrue);
    expect(store.snapshot!.items.single.name, 'Shampun');
    expect(store.categories.single.name, 'Parfyumeriya');
    expect(store.brands.single.name, 'Nivea');
    expect(store.error, isNull);
    expect(store.isLoading, isFalse);
  });

  test('yangi katalog qayta yuklanmaydi', () async {
    var calls = 0;
    final store = await makeStore(
      handler(onAll: (_) => okCatalog(), countAll: () => calls += 1),
    );
    await store.load();
    await store.load();

    expect(calls, 1, reason: 'ikkinchi load() so\'rov yubormasligi kerak');
  });

  test('force berilsa yangi bo\'lsa ham qayta yuklanadi', () async {
    var calls = 0;
    final store = await makeStore(
      handler(onAll: (_) => okCatalog(), countAll: () => calls += 1),
    );
    await store.load();
    await store.load(force: true);

    expect(calls, 2);
  });

  test('10 daqiqadan keyin eskiradi va qayta yuklanadi', () async {
    var clock = DateTime(2026, 10, 22, 12, 0);
    var calls = 0;
    final store = await makeStore(
      handler(onAll: (_) => okCatalog(), countAll: () => calls += 1),
      now: () => clock,
    );
    await store.load();
    expect(store.isStale, isFalse);

    clock = clock.add(const Duration(minutes: 10));
    expect(store.isStale, isTrue);
    await store.load();
    expect(calls, 2);
  });

  test('bir vaqtda kelgan ikki chaqiruv bitta so\'rovni baham ko\'radi', () async {
    var calls = 0;
    final store = await makeStore(
      handler(onAll: (_) => okCatalog(), countAll: () => calls += 1),
    );
    await Future.wait([store.load(), store.load()]);

    expect(calls, 1, reason: '3000 mahsulotli javob ikki marta yuklanmasligi kerak');
  });

  test('xato bo\'lsa error to\'ladi, katalog bo\'sh qoladi', () async {
    final store = await makeStore(
      handler(onAll: (_) => problem(409, 'ESHOP_NO_ROUTE_WAREHOUSE')),
    );
    await store.load();

    expect(store.hasCatalog, isFalse);
    expect(store.error, isA<ApiException>());
    expect(store.error!.isNoRouteWarehouse, isTrue);
    expect(store.isLoading, isFalse);
  });

  test('yangilash yiqilsa eski katalog saqlanadi', () async {
    final store = await makeStore(
      handler(onAll: (call) => call == 1 ? okCatalog() : problem(500, 'SERVER')),
    );
    await store.load();
    expect(store.hasCatalog, isTrue);

    await store.load(force: true);

    expect(store.hasCatalog, isTrue,
        reason: 'yangilash yiqilgani mijozni bo\'sh ekranda qoldirmasligi kerak');
    expect(store.snapshot!.items.single.name, 'Shampun');
    expect(store.error, isNotNull);
  });

  test('muvaffaqiyatli yangilash eski xatoni tozalaydi', () async {
    final store = await makeStore(
      handler(onAll: (call) => call == 1 ? problem(500, 'SERVER') : okCatalog()),
    );
    await store.load();
    expect(store.error, isNotNull);

    await store.load(force: true);

    expect(store.error, isNull);
    expect(store.hasCatalog, isTrue);
  });

  test('tinglovchilarga xabar beradi', () async {
    final store = await makeStore(handler(onAll: (_) => okCatalog()));
    var notified = 0;
    store.addListener(() => notified += 1);

    await store.load();

    expect(notified, greaterThanOrEqualTo(2),
        reason: 'yuklash boshlanishi va tugashi ko\'rinishi kerak');
  });
}
