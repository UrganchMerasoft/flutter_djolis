import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/catalog_api.dart';
import 'package:flutter_djolis/api/customers_api.dart';
import 'package:flutter_djolis/screens/eshop/eshop_clients_page.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

/// Serverga ketgan bitta so'rov: usul, yo'l, query va (bo'lsa) tana.
class _Call {
  _Call(this.method, this.path, this.query, this.body);

  final String method;
  final String path;
  final Map<String, List<String>> query;
  final String body;

  String? get page => query['page']?.first;
  String? get size => query['size']?.first;
  List<String> get productIds => query['productIds'] ?? const [];

  Map<String, Object?> get json =>
      body.isEmpty ? const {} : jsonDecode(body) as Map<String, Object?>;
}

/// Matn faqat ASCII: `http.Response(String, …)` tanani latin1 bilan
/// kodlaydi, `ApiClient` esa utf8 bilan o'qiydi.
http.Response _json(Object body, {int status = 200}) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// §3 dagi `PageResponse` qobig'i.
http.Response _page(List<Object> items) => _json({
      'content': items,
      'page': 0,
      'size': 20,
      'totalElements': items.length,
      'totalPages': 1,
      'first': true,
      'last': true,
    });

http.Response _problem(
  int status, {
  String? businessRule,
  String message = 'Server xatosi',
}) =>
    http.Response(
      jsonEncode({
        'status': status,
        // Jonli serverdagi shakl: aniq sabab faqat `businessRule` da.
        'errorCode': status == 409 ? 'DOC_BUSINESS_VIOLATION' : null,
        'businessRule': businessRule,
        'message': message,
      }),
      status,
      headers: {'content-type': 'application/problem+json'},
    );

/// `EndCustomerOutDTO` (§20.3).
Map<String, Object?> _customer({
  required int id,
  String name = 'Jasur Aliyev',
  String? phone = '998901234567',
  String status = 'ACTIVE',
  Map<String, Object?> extra = const {},
}) =>
    {
      'id': id,
      'customerId': 1205,
      'customerName': 'Shifo Med klinikasi',
      'name': name,
      'phone': phone,
      'status': status,
      'source': 'ESHOP',
      ...extra,
    };

/// Katalogdagi mahsulot (§6).
Map<String, Object?> _product({
  required int id,
  required String name,
  String baseUomName = 'sht',
}) =>
    {
      'id': id,
      'name': name,
      'baseUomName': baseUomName,
      'currencyId': 'UZS',
      'unitPrice': 46.88,
      'featured': false,
      'bestseller': false,
    };

/// `ResolvedRetailPriceDTO` (§20.4).
Map<String, Object?> _price({
  required int productId,
  double? unitPrice,
  String source = 'CUSTOMER',
  String? currencyId = 'UZS',
}) =>
    {
      'productId': productId,
      'unitPrice': unitPrice,
      'currencyId': currencyId,
      'source': source,
      'converted': false,
      'originalUnitPrice': unitPrice,
      'originalCurrencyId': currencyId,
      'retailPriceId': unitPrice == null ? null : 9,
    };

final RegExp _byId = RegExp(r'^/eshop/end-customers/(\d+)$');
final RegExp _action = RegExp(r'^/eshop/end-customers/(\d+)/(activate|deactivate)$');

/// Hamma chaqiruvni [calls] ga yozadigan mock.
MockClientHandler _handler(
  List<_Call> calls, {
  FutureOr<http.Response> Function(_Call call, int index)? onList,
  FutureOr<http.Response> Function(_Call call)? onCreate,
  FutureOr<http.Response> Function(int id, _Call call)? onUpdate,
  FutureOr<http.Response> Function(int id, String action)? onAction,
  FutureOr<http.Response> Function(_Call call)? onProducts,
  FutureOr<http.Response> Function(_Call call)? onRetailPrices,
  FutureOr<http.Response> Function(_Call call)? onSavePrices,
  FutureOr<http.Response> Function(_Call call)? onLimit,
}) {
  var listCalls = 0;
  return (request) async {
    final path = request.url.path;
    final call = _Call(
      request.method,
      path,
      request.url.queryParametersAll,
      request.body,
    );
    calls.add(call);

    if (path == '/eshop/end-customers') {
      if (request.method == 'POST') {
        return onCreate?.call(call) ??
            _json(_customer(id: 99), status: 201);
      }
      listCalls += 1;
      return onList?.call(call, listCalls) ?? _page(const []);
    }

    // Deploydan oldingi server bu yo'lni `{id}` deb o'qiydi va xato beradi —
    // `onLimit` berilmasa shu holat (404) qoladi.
    if (path == '/eshop/end-customers/limit' && onLimit != null) {
      return onLimit(call);
    }

    final action = _action.firstMatch(path);
    if (action != null) {
      final id = int.parse(action.group(1)!);
      return onAction?.call(id, action.group(2)!) ?? _json(_customer(id: id));
    }

    final byId = _byId.firstMatch(path);
    if (byId != null) {
      final id = int.parse(byId.group(1)!);
      return onUpdate?.call(id, call) ?? _json(_customer(id: id));
    }

    if (path == '/eshop/products') {
      return onProducts?.call(call) ?? _page(const []);
    }

    if (path == '/eshop/retail-prices') {
      if (request.method == 'PUT') {
        return onSavePrices?.call(call) ?? _json({'id': 12, 'itemCount': 1});
      }
      return onRetailPrices?.call(call) ?? _json(const <Object>[]);
    }

    return http.Response('yo\'q', 404);
  };
}

/// Bitta `MockClient` ustida ikkala API ham quriladi: ekran chakana narxlar
/// uchun katalogni ham so'raydi (`GET /eshop/retail-prices` faqat
/// `productIds` bilan ishlaydi, §20.4).
Future<({CustomersApi customers, CatalogApi catalog})> _makeApis(
  MockClientHandler handler,
) async {
  final session = await loggedInSession();
  final client = makeClient(session, handler);
  return (customers: CustomersApi(client), catalog: CatalogApi(client));
}

Future<void> _show(
  WidgetTester tester,
  ({CustomersApi customers, CatalogApi catalog}) apis,
) {
  return tester.pumpWidget(localizedApp(
    home: EshopClientsPage(api: apis.customers, catalogApi: apis.catalog),
  ));
}

List<_Call> _listCalls(List<_Call> calls) => calls
    .where((c) => c.path == '/eshop/end-customers' && c.method == 'GET')
    .toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('oxirgi mijozlar limiti (N6)', () {
    FloatingActionButton fab(WidgetTester tester) =>
        tester.widget<FloatingActionButton>(find.byKey(const Key('clients-add')));

    testWidgets('«3 / 5» ko\'rsatiladi, qo\'shish ochiq', (tester) async {
      final apis = await _makeApis(_handler(<_Call>[],
          onLimit: (_) => _json({'customerId': 4410, 'limit': 5, 'used': 3})));

      await _show(tester, apis);
      await tester.pumpAndSettle();

      expect(find.text('Mijozlar: 3 / 5'), findsOneWidget);
      expect(fab(tester).onPressed, isNotNull);
    });

    testWidgets('limit to\'lsa qo\'shish yopiladi va sababi yoziladi',
        (tester) async {
      final apis = await _makeApis(_handler(<_Call>[],
          onLimit: (_) => _json({'customerId': 4410, 'limit': 5, 'used': 5})));

      await _show(tester, apis);
      await tester.pumpAndSettle();

      expect(find.text('Mijozlar: 5 / 5'), findsOneWidget);
      expect(find.text('Limit to\'ldi — yangi mijoz qo\'shib bo\'lmaydi'),
          findsOneWidget);
      expect(fab(tester).onPressed, isNull);
    });

    testWidgets('limit 0 — qo\'shib bo\'lmaydi', (tester) async {
      final apis = await _makeApis(_handler(<_Call>[],
          onLimit: (_) => _json({'customerId': 4410, 'limit': 0, 'used': 0})));

      await _show(tester, apis);
      await tester.pumpAndSettle();

      expect(fab(tester).onPressed, isNull);
    });

    testWidgets('limit null — cheklov yo\'q, hisoblagich chizilmaydi',
        (tester) async {
      final apis = await _makeApis(_handler(<_Call>[],
          onLimit: (_) => _json({'customerId': 4410, 'limit': null, 'used': 7})));

      await _show(tester, apis);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('clients-limit')), findsNothing);
      expect(fab(tester).onPressed, isNotNull);
    });

    testWidgets('deploydan oldin (400) — hisoblagich yo\'q, qo\'shish ochiq',
        (tester) async {
      final apis = await _makeApis(_handler(<_Call>[],
          onLimit: (_) => _json({'status': 400, 'message': 'Bad id'}, status: 400)));

      await _show(tester, apis);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('clients-limit')), findsNothing);
      expect(find.text('Ma\'lumot yuklanmadi'), findsNothing);
      expect(fab(tester).onPressed, isNotNull);
    });

    testWidgets('pastga tortilganda limit qayta o\'qiladi', (tester) async {
      final calls = <_Call>[];
      final apis = await _makeApis(_handler(calls,
          onLimit: (_) => _json({'customerId': 4410, 'limit': 5, 'used': 3})));

      await _show(tester, apis);
      await tester.pumpAndSettle();
      await tester.fling(find.byType(Scrollable).last, const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(
        calls.where((c) => c.path == '/eshop/end-customers/limit').length,
        2,
      );
    });
  });

  testWidgets('spinner ko\'rinadi, keyin mijozlar chiqadi', (tester) async {
    final gate = Completer<http.Response>();
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(calls, onList: (_, __) => gate.future),
    );

    await _show(tester, apis);
    await tester.pump();

    expect(find.byType(SpinKitCircle), findsOneWidget);
    expect(find.text('Jasur Aliyev'), findsNothing);

    gate.complete(_page([
      _customer(id: 1),
      _customer(
        id: 2,
        name: 'Dilnoza Karimova',
        phone: '998937778899',
        status: 'INACTIVE',
      ),
    ]));
    // `pumpAndSettle` ishlatilmaydi: spinner animatsiyasi kadr so'rab turadi.
    await tester.pump();
    await tester.pump();

    expect(find.byType(SpinKitCircle), findsNothing);
    expect(find.text('Jasur Aliyev'), findsOneWidget);
    expect(find.text('Dilnoza Karimova'), findsOneWidget);

    // Telefon formatlangan holda (§20.3).
    expect(find.text('+998 90 123 45 67'), findsOneWidget);
    expect(find.text('+998 93 777 88 99'), findsOneWidget);

    // Faol / nofaol belgisi.
    expect(find.text('Faol'), findsOneWidget);
    expect(find.text('Nofaol'), findsOneWidget);

    // Vaqtinchalik kirish kodi tugmasi hech qachon chizilmaydi (5-bosqich,
    // Q135) — eski ekrandagi "Code" shu yerda yo'q.
    expect(find.text('Code'), findsNothing);
    expect(find.textContaining('kod'), findsNothing);
  });

  testWidgets('ro\'yxat 0-sahifani 20 ta qator bilan so\'raydi',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(_handler(calls));

    await _show(tester, apis);
    await tester.pumpAndSettle();

    final list = _listCalls(calls);
    expect(list, hasLength(1));
    expect(list.single.page, '0');
    expect(list.single.size, '20');
  });

  testWidgets('bo\'sh ro\'yxat uchun bo\'sh holat ko\'rsatiladi',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(_handler(calls, onList: (_, __) => _page([])));

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.text('Mijoz yo\'q'), findsOneWidget);
    expect(find.text('Ma\'lumot yuklanmadi'), findsNothing);
    // Bo'sh ro'yxatda ham qo'shish tugmasi turadi.
    expect(find.byKey(const Key('clients-add')), findsOneWidget);
  });

  testWidgets('500 xatosi butun ekranni egallaydi, Qayta urinish tiklaydi',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(calls, onList: (_, index) {
        if (index == 1) return _problem(500, message: 'Server yiqildi');
        return _page([_customer(id: 1)]);
      }),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.text('Ma\'lumot yuklanmadi'), findsOneWidget);
    expect(find.text('Server yiqildi'), findsOneWidget);

    await tester.tap(find.text('Qayta urinish'));
    await tester.pumpAndSettle();

    expect(find.text('Ma\'lumot yuklanmadi'), findsNothing);
    expect(find.text('Jasur Aliyev'), findsOneWidget);
  });

  testWidgets('pastga tortish 0-sahifani qayta so\'raydi', (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(calls, onList: (_, __) => _page([_customer(id: 1)])),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();
    expect(_listCalls(calls), hasLength(1));

    await tester.fling(find.text('Jasur Aliyev'), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    final list = _listCalls(calls);
    expect(list, hasLength(2));
    expect(list.last.page, '0',
        reason: 'yangilash har doim birinchi sahifadan boshlanadi');
    expect(find.text('Jasur Aliyev'), findsOneWidget);
  });

  testWidgets('to\'liq sahifadan keyin "Ko\'proq yuklash" 1-sahifani so\'raydi',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(calls, onList: (call, _) {
        // 0-sahifa to'liq (20 ta) — demak yana bor; 1-sahifa to'liq emas.
        if (call.page == '0') {
          return _page([
            for (var i = 1; i <= 20; i++)
              _customer(id: i, name: 'Mijoz $i'),
          ]);
        }
        return _page([_customer(id: 99, name: 'Oxirgi mijoz')]);
      }),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('clients-load-more')),
      400,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const Key('clients-load-more')));
    await tester.pumpAndSettle();

    final list = _listCalls(calls);
    expect(list, hasLength(2));
    expect(list.last.page, '1');
    expect(list.last.size, '20');

    // Qisqa sahifa keldi — tugma yo'qoladi, yangi mijoz qo'shiladi.
    expect(find.byKey(const Key('clients-load-more')), findsNothing);
    expect(find.text('Oxirgi mijoz'), findsOneWidget);
  });

  testWidgets('yuklangandan keyingi xato ro\'yxatni saqlab banner chiqaradi',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(calls, onList: (_, index) {
        if (index == 1) return _page([_customer(id: 1)]);
        return _problem(500, message: 'Server yiqildi');
      }),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    await tester.fling(find.text('Jasur Aliyev'), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(find.text('Jasur Aliyev'), findsOneWidget,
        reason: 'yuklangan ro\'yxat ekranda qolishi kerak');
    expect(find.text('Server yiqildi'), findsOneWidget);
    expect(find.text('Ma\'lumot yuklanmadi'), findsNothing);

    await tester.tap(find.byTooltip('Yopish'));
    await tester.pumpAndSettle();

    expect(find.text('Server yiqildi'), findsNothing);
    expect(find.text('Jasur Aliyev'), findsOneWidget);
  });

  testWidgets('qo\'shish §20.3 dagi tanani yuboradi', (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(calls, onList: (_, __) => _page([])),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('clients-add')));
    await tester.pumpAndSettle();
    expect(find.text('Yangi mijoz'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('client-form-name')),
      'Jasur Aliyev',
    );
    await tester.enterText(
      find.byKey(const Key('client-form-phone')),
      '998901234567',
    );
    await tester.pump();

    await tester.scrollUntilVisible(
      find.byKey(const Key('client-form-save')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const Key('client-form-save')));
    await tester.pumpAndSettle();

    final post = calls
        .where((c) => c.path == '/eshop/end-customers' && c.method == 'POST')
        .toList();
    expect(post, hasLength(1));
    // Faqat to'ldirilgan maydonlar ketadi; `psw` / `customerId` / `status`
    // umuman yo'q (§20.3, §21.3).
    // Maydon raqamni `+998 XX XXX XX XX` ko'rinishiga keltiradi
    // (§20.3, 2026-11-11): server endi `998` ni o'zi qo'shmaydi.
    expect(post.single.json, {
      'name': 'Jasur Aliyev',
      'phone': '+998 90 123 45 67',
    });

    // Saqlangandan keyin ro'yxat qayta o'qiladi.
    expect(_listCalls(calls), hasLength(2));
  });

  testWidgets('rozilik belgilansa consentAt yuboriladi', (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(_handler(calls, onList: (_, __) => _page([])));

    await _show(tester, apis);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('clients-add')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('client-form-name')),
      'Dilnoza Karimova',
    );
    await tester.enterText(
      find.byKey(const Key('client-form-phone')),
      '+998 93 777 88 99',
    );
    await tester.pump();

    await tester.scrollUntilVisible(
      find.byKey(const Key('client-form-consent')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const Key('client-form-consent')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('client-form-save')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const Key('client-form-save')));
    await tester.pumpAndSettle();

    final body = calls
        .firstWhere(
            (c) => c.path == '/eshop/end-customers' && c.method == 'POST')
        .json;
    expect(body['name'], 'Dilnoza Karimova');
    // Vaqt mintaqasi belgisisiz `LocalDateTime` (§20.3).
    expect(
      body['consentAt'],
      matches(RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$')),
    );
  });

  testWidgets('tahrirlash o\'zgargan maydon bilan to\'liq PUT yuboradi',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(calls, onList: (_, __) => _page([
            _customer(id: 31, extra: {
              'email': 'jasur@example.com',
              'address': 'Toshkent, Chilonzor 9',
              'notes': 'Kechqurun yetkazish',
            }),
          ])),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('client-edit-31')));
    await tester.pumpAndSettle();
    expect(find.text('Mijozni tahrirlash'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('client-form-name')),
      'Jasur Aliev',
    );
    await tester.pump();

    await tester.scrollUntilVisible(
      find.byKey(const Key('client-form-save')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const Key('client-form-save')));
    await tester.pumpAndSettle();

    final put = calls
        .where((c) => c.path == '/eshop/end-customers/31' && c.method == 'PUT')
        .toList();
    expect(put, hasLength(1));
    // `PUT` — to'liq almashtirish: o'zgargan ism bilan birga qolgan
    // maydonlar ham ketadi, aks holda ular serverda tozalanardi (§20.3).
    expect(put.single.json, {
      'name': 'Jasur Aliev',
      'phone': '+998 90 123 45 67',
      'email': 'jasur@example.com',
      'address': 'Toshkent, Chilonzor 9',
      'notes': 'Kechqurun yetkazish',
    });

    expect(_listCalls(calls), hasLength(2));
  });

  testWidgets('nofaol qilish tasdiqdan keyin qatorni darhol yangilaydi',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(calls, onList: (_, __) => _page([_customer(id: 31)])),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();
    expect(find.text('Faol'), findsOneWidget);

    await tester.tap(find.byKey(const Key('client-toggle-31')));
    await tester.pumpAndSettle();

    // Tasdiqsiz hech narsa yuborilmaydi.
    expect(find.text('Nofaol qilinsinmi?'), findsOneWidget);
    expect(calls.where((c) => c.path.contains('deactivate')), isEmpty);

    await tester.tap(find.byKey(const Key('clients-toggle-confirm')));
    await tester.pumpAndSettle();

    expect(
      calls.where((c) => c.path == '/eshop/end-customers/31/deactivate'),
      hasLength(1),
    );
    expect(find.text('Nofaol'), findsOneWidget);
    expect(find.text('Faol'), findsNothing);
  });

  testWidgets('nofaol qilish yiqilsa qator oldingi holatiga qaytadi',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(
        calls,
        onList: (_, __) => _page([_customer(id: 31)]),
        onAction: (_, __) => _problem(500, message: 'Server yiqildi'),
      ),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('client-toggle-31')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('clients-toggle-confirm')));
    await tester.pumpAndSettle();

    // Chaqiruv ketdi, lekin yiqildi — ekranda yolg'on holat qolmaydi.
    expect(
      calls.where((c) => c.path == '/eshop/end-customers/31/deactivate'),
      hasLength(1),
    );
    expect(find.text('Faol'), findsOneWidget);
    expect(find.text('Nofaol'), findsNothing);
    expect(find.text('Server yiqildi'), findsOneWidget);
  });

  testWidgets('anonimlashtirilgan qatorda tahrir va faollik tugmasi yo\'q',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(calls, onList: (_, __) => _page([
            _customer(
              id: 44,
              name: 'Anonymized #44',
              phone: null,
              status: 'ANONYMIZED',
            ),
          ])),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.text('Anonim'), findsOneWidget);
    expect(find.byKey(const Key('client-edit-44')), findsNothing);
    expect(find.byKey(const Key('client-toggle-44')), findsNothing);
  });

  testWidgets('409 END_CUSTOMER_DISABLED da qayta urinish taklif qilinmaydi',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(calls, onList: (_, __) => _problem(
            409,
            businessRule: 'END_CUSTOMER_DISABLED',
            message: 'Feature off',
          )),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.text('Mijozlar bo\'limi yoqilmagan'), findsOneWidget);
    expect(find.text('Qayta urinish'), findsNothing);
  });

  testWidgets('qidiruv serverga search bo\'lib ketadi', (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(calls, onList: (call, _) {
        if (call.query['search']?.first == 'Dilnoza') {
          return _page([_customer(id: 2, name: 'Dilnoza Karimova')]);
        }
        return _page([_customer(id: 1)]);
      }),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();
    expect(find.text('Jasur Aliyev'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('clients-search')), 'Dilnoza');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    final list = _listCalls(calls);
    expect(list, hasLength(2));
    // Lokal filtr yo'q: qidiruv serverga ketadi va 0-sahifadan boshlanadi.
    expect(list.last.query['search'], ['Dilnoza']);
    expect(list.last.page, '0');
    expect(find.text('Dilnoza Karimova'), findsOneWidget);
    expect(find.text('Jasur Aliyev'), findsNothing);
  });

  testWidgets('status chipi serverga status bo\'lib ketadi', (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(calls, onList: (call, _) {
        if (call.query['status']?.first == 'INACTIVE') return _page([]);
        return _page([_customer(id: 1)]);
      }),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();
    expect(_listCalls(calls).single.query.containsKey('status'), isFalse);

    await tester.tap(find.byKey(const Key('clients-status-INACTIVE')));
    await tester.pumpAndSettle();

    final list = _listCalls(calls);
    expect(list, hasLength(2));
    expect(list.last.query['status'], ['INACTIVE']);
    expect(list.last.page, '0');
    // Filtr ostida bo'sh ro'yxat "mijoz yo'q" emas.
    expect(find.text('Mos mijoz topilmadi'), findsOneWidget);
    expect(find.text('Mijoz yo\'q'), findsNothing);
  });

  testWidgets('chakana narxlar katalog id\'lari bilan o\'qiladi',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(
        calls,
        onList: (_, __) => _page([_customer(id: 1)]),
        onProducts: (_) => _page([
          _product(id: 501, name: 'Accu-Chek glukometr'),
          _product(id: 502, name: 'Nivea krem'),
        ]),
        onRetailPrices: (_) => _json([
          _price(productId: 501, unitPrice: 1000000),
          _price(productId: 502, source: 'NONE', unitPrice: null),
        ]),
      ),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('clients-retail-prices')));
    await tester.pumpAndSettle();

    final get = calls
        .where((c) => c.path == '/eshop/retail-prices' && c.method == 'GET')
        .toList();
    expect(get, hasLength(1));
    // `productIds` siz chaqiruv API da yo'q (§20.4): id'lar katalogdan.
    expect(get.single.productIds, ['501', '502']);

    expect(find.text('Accu-Chek glukometr'), findsOneWidget);
    expect(find.text('Nivea krem'), findsOneWidget);
    expect(find.text('Sizniki'), findsOneWidget);
    expect(find.text('Narx yo\'q'), findsOneWidget);

    // Narx tahrir maydoniga guruh ajratgichsiz tushadi.
    final field = tester.widget<TextField>(
      find.byKey(const Key('retail-price-501')),
    );
    expect(field.controller?.text, '1000000');
  });

  testWidgets('chakana narxni saqlash faqat o\'zgargan qatorni yuboradi',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(
        calls,
        onList: (_, __) => _page([_customer(id: 1)]),
        onProducts: (_) => _page([
          _product(id: 501, name: 'Accu-Chek glukometr'),
          _product(id: 502, name: 'Nivea krem'),
        ]),
        onRetailPrices: (_) => _json([
          _price(productId: 501, unitPrice: 1000000),
          _price(productId: 502, unitPrice: 300000),
        ]),
      ),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('clients-retail-prices')));
    await tester.pumpAndSettle();

    // Faqat bittasi o'zgaradi; ikkinchisi qo'l tegmay qoladi.
    await tester.enterText(
      find.byKey(const Key('retail-price-502')),
      '320000',
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('retail-save')));
    await tester.pumpAndSettle();

    final put = calls
        .where((c) => c.path == '/eshop/retail-prices' && c.method == 'PUT')
        .toList();
    expect(put, hasLength(1));
    expect(put.single.json, {
      // Valyuta har doim `null`: kompaniyaning chakana valyutasi ishlatiladi
      // (§20.4 ning tavsiyasi).
      'currencyId': null,
      'items': [
        {'productId': 502, 'unitPrice': 320000},
      ],
    });

    // Saqlangandan keyin `GET` qayta o'qiladi (§20.4).
    expect(
      calls.where((c) => c.path == '/eshop/retail-prices' && c.method == 'GET'),
      hasLength(2),
    );
  });

  testWidgets('hech narsa o\'zgarmasa saqlash so\'rov yubormaydi',
      (tester) async {
    final calls = <_Call>[];
    final apis = await _makeApis(
      _handler(
        calls,
        onList: (_, __) => _page([_customer(id: 1)]),
        onProducts: (_) => _page([
          _product(id: 501, name: 'Accu-Chek glukometr'),
        ]),
        onRetailPrices: (_) => _json([
          _price(productId: 501, unitPrice: 1000000),
        ]),
      ),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('clients-retail-prices')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('retail-save')));
    await tester.pumpAndSettle();

    // Bo'sh `items` serverda `400` bo'lardi (§20.4) — chaqiruv yuborilmaydi.
    expect(
      calls.where((c) => c.path == '/eshop/retail-prices' && c.method == 'PUT'),
      isEmpty,
    );
    expect(find.text('O\'zgartirilgan narx yo\'q'), findsOneWidget);
  });

  group('telefon shabloni (§20.3, 2026-11-11)', () {
    Future<void> openForm(WidgetTester tester, List<_Call> calls,
        {FutureOr<http.Response> Function(_Call call)? onCreate}) async {
      final apis = await _makeApis(
        _handler(calls, onList: (_, __) => _page([]), onCreate: onCreate),
      );
      await _show(tester, apis);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('clients-add')));
      await tester.pumpAndSettle();
    }

    Future<void> fill(WidgetTester tester, String phone) async {
      await tester.enterText(
        find.byKey(const Key('client-form-name')),
        'Jasur Aliyev',
      );
      await tester.enterText(find.byKey(const Key('client-form-phone')), phone);
      await tester.pump();
    }

    Future<void> save(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        find.byKey(const Key('client-form-save')),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.byKey(const Key('client-form-save')));
      await tester.pumpAndSettle();
    }

    testWidgets('yangi forma `+998` bilan ochiladi', (tester) async {
      await openForm(tester, <_Call>[]);

      final field = tester.widget<TextFormField>(
          find.byKey(const Key('client-form-phone')));

      expect(field.controller!.text, '+998 ');
    });

    testWidgets('raqam `+998 XX XXX XX XX` ko\'rinishiga keladi',
        (tester) async {
      await openForm(tester, <_Call>[]);

      await tester.enterText(
          find.byKey(const Key('client-form-phone')), '998901234567');
      await tester.pump();

      final field = tester.widget<TextFormField>(
          find.byKey(const Key('client-form-phone')));
      expect(field.controller!.text, '+998 90 123 45 67');
    });

    testWidgets('mamlakat kodisiz raqam saqlanmaydi', (tester) async {
      // Server endi `998` ni o'zi qo'shmaydi — bunday raqam shablonda
      // rad etilardi.
      final calls = <_Call>[];
      await openForm(tester, calls);

      await fill(tester, '901234567');
      await save(tester);

      expect(
        find.text(
            'Telefonni mamlakat kodi bilan yozing, masalan +998 90 123 45 67.'),
        findsOneWidget,
      );
      expect(calls.where((c) => c.method == 'POST'), isEmpty);
    });

    testWidgets('`PHONE_FORMAT_MISMATCH` namuna bilan maydon ostida chiqadi',
        (tester) async {
      await openForm(
        tester,
        <_Call>[],
        onCreate: (_) => http.Response(
          jsonEncode({
            'status': 409,
            'errorCode': 'DOC_BUSINESS_VIOLATION',
            'documentType': 'END_CUSTOMER',
            'businessRule': 'PHONE_FORMAT_MISMATCH',
            'field': 'phone',
            'template': '+998 XX XXX XX XX',
            'example': '+998 12 345 67 89',
            'message': 'server matni',
          }),
          409,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );

      await fill(tester, '998901234567');
      await save(tester);

      // Serverning umumiy matni emas, namunali matn — va forma ochiq qoladi.
      expect(find.text('Telefonni +998 12 345 67 89 ko\'rinishida kiriting.'),
          findsOneWidget);
      expect(find.text('server matni'), findsNothing);
      // Forma yopilmadi: saqlash tugmasi hamon joyida.
      expect(find.byKey(const Key('client-form-save')), findsOneWidget);
    });

    testWidgets('raqam o\'zgarsa serverning xatosi tozalanadi', (tester) async {
      await openForm(
        tester,
        <_Call>[],
        onCreate: (_) => http.Response(
          jsonEncode({
            'status': 409,
            'errorCode': 'DOC_BUSINESS_VIOLATION',
            'businessRule': 'PHONE_FORMAT_MISMATCH',
            'example': '+998 12 345 67 89',
            'message': 'server matni',
          }),
          409,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );

      await fill(tester, '998901234567');
      await save(tester);
      // Saqlash tugmasiga qarab surilgandik — maydonni qaytarib olamiz.
      await tester.scrollUntilVisible(
        find.byKey(const Key('client-form-phone')),
        -300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.enterText(
          find.byKey(const Key('client-form-phone')), '998931112233');
      await tester.pumpAndSettle();

      expect(find.text('Telefonni +998 12 345 67 89 ko\'rinishida kiriting.'),
          findsNothing);
    });
  });
}
