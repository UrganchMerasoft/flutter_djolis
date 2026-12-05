import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/cards_api.dart';
import 'package:flutter_djolis/api/online_payments_api.dart';
import 'package:flutter_djolis/api/orders_api.dart';
import 'package:flutter_djolis/api/payments_api.dart';
import 'package:flutter_djolis/core/mysettings.dart';
import 'package:flutter_djolis/screens/eshop/eshop_card_payment_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_orders_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_theme.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

/// Serverga ketgan bitta so'rov: yo'l va query (status takrorlanadigan).
class _Call {
  _Call(this.path, this.query);

  final String path;
  final Map<String, List<String>> query;

  List<String> get statuses => query['status'] ?? const [];
  String? get page => query['page']?.first;
  String? get size => query['size']?.first;
}

/// Matn faqat ASCII: `http.Response(String, …)` tanani latin1 bilan
/// kodlaydi, `ApiClient` esa utf8 bilan o'qiydi.
http.Response _json(Object body) => http.Response(
      jsonEncode(body),
      200,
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

Map<String, Object?> _order({
  required int id,
  required String number,
  required String status,
  String date = '2026-10-20',
  double total = 240000,
  List<Object> items = const [],
  List<int> invoiceIds = const [],
  Map<String, Object?> extra = const {},
}) =>
    {
      'id': id,
      'orderNumber': number,
      'orderDate': date,
      'status': status,
      'currencyId': 'UZS',
      'totalAmount': total,
      'items': items,
      'invoiceIds': invoiceIds,
      ...extra,
    };

Map<String, Object?> _item({
  int productId = 7,
  String name = 'Nivea krem',
  double qty = 2,
  double unitPrice = 126,
  double amount = 252,
  String? uomName = 'kor',
  int? uomId = 3,
}) =>
    {
      'productId': productId,
      'productName': name,
      'qty': qty,
      'unitPrice': unitPrice,
      'amount': amount,
      'uomId': uomId,
      'uomName': uomName,
    };

/// Ro'yxat va detal so'rovlariga javob beruvchi mock; har bir chaqiruv
/// [calls] ga yoziladi.
MockClientHandler _handler(
  List<_Call> calls, {
  FutureOr<http.Response> Function(_Call call, int index)? onList,
  FutureOr<http.Response> Function(int id)? onDetail,
  FutureOr<http.Response> Function(int invoiceId)? onPdf,
}) {
  var listCalls = 0;
  return (request) async {
    final path = request.url.path;
    final call = _Call(path, request.url.queryParametersAll);
    calls.add(call);

    if (path == '/eshop/orders') {
      listCalls += 1;
      return onList?.call(call, listCalls) ?? _page(const []);
    }
    final detail = RegExp(r'^/eshop/orders/(\d+)$').firstMatch(path);
    if (detail != null) {
      final id = int.parse(detail.group(1)!);
      return onDetail?.call(id) ??
          _json(_order(id: id, number: 'SO-1', status: 'ACCEPTED'));
    }
    final pdf = RegExp(r'^/eshop/mixed-invoice/(\d+)/print$').firstMatch(path);
    if (pdf != null) {
      final id = int.parse(pdf.group(1)!);
      return onPdf?.call(id) ??
          http.Response.bytes(
            const [0x25, 0x50, 0x44, 0x46],
            200,
            headers: {'content-type': 'application/pdf'},
          );
    }
    return http.Response('yo\'q', 404);
  };
}

Future<OrdersApi> _makeApi(MockClientHandler handler) async {
  final session = await loggedInSession();
  return OrdersApi(makeClient(session, handler));
}

Future<void> _show(WidgetTester tester, OrdersApi api) {
  return tester.pumpWidget(_wrapped(EshopOrdersPage(api: api)));
}

/// Ekranlar `MySettings` ni o'qiydi (demo akkaunt qoidasi, Q127), shuning
/// uchun testlar ham uni beradi — ilovadagi kabi.
late MySettings _settings;

Widget _wrapped(Widget home) => ChangeNotifierProvider<MySettings>.value(
      value: _settings,
      child: localizedApp(home: home),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    _settings = MySettings(await SharedPreferences.getInstance());
  });

  testWidgets('spinner ko\'rinadi, keyin buyurtmalar chiqadi', (tester) async {
    final gate = Completer<http.Response>();
    final calls = <_Call>[];
    final api = await _makeApi(
      _handler(calls, onList: (_, __) => gate.future),
    );

    await _show(tester, api);
    await tester.pump();

    expect(find.byType(SpinKitCircle), findsOneWidget);
    expect(find.text('SO-009012'), findsNothing);

    gate.complete(_page([
      _order(id: 1, number: 'SO-009012', status: 'ACCEPTED', items: [_item()]),
      _order(id: 2, number: 'SO-009011', status: 'PROCESSING'),
    ]));
    // `pumpAndSettle` ishlatilmaydi: spinner animatsiyasi kadr so'rab turadi.
    await tester.pump();
    await tester.pump();

    expect(find.byType(SpinKitCircle), findsNothing);
    expect(find.text('SO-009012'), findsOneWidget);
    expect(find.text('SO-009011'), findsOneWidget);
    expect(find.text('Qabul qilindi'), findsOneWidget);
    expect(find.text('Tayyorlanmoqda'), findsOneWidget);

    // Sana — faqat kun, soat ko'rsatilmaydi (Q123, N20).
    expect(find.text('20.10.2026'), findsNWidgets(2));
    expect(find.text('1 qator'), findsOneWidget);
    // `ru` guruh ajratgichi — uzilmas bo'shliq.
    expect(find.text('240 000 UZS'), findsNWidgets(2));
  });

  testWidgets('Active tab beshta faol statusni so\'raydi', (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(_handler(calls));

    await _show(tester, api);
    await tester.pumpAndSettle();

    final listCalls = calls.where((c) => c.path == '/eshop/orders').toList();
    expect(listCalls, hasLength(1),
        reason: 'ekran ochilganda faqat Active tab so\'rov yuboradi');
    expect(listCalls.single.statuses, [
      'DRAFT',
      'ACCEPTED',
      'PROCESSING',
      'SHIPPED',
      'DELIVERED',
    ]);
    expect(listCalls.single.page, '0');
    expect(listCalls.single.size, '20');
  });

  testWidgets('Arxiv tab\'iga o\'tilganda ikkita arxiv statusi so\'raladi',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(
      _handler(calls, onList: (call, _) {
        if (call.statuses.contains('COMPLETED')) {
          return _page([
            _order(id: 9, number: 'SO-008000', status: 'COMPLETED'),
          ]);
        }
        return _page([
          _order(id: 1, number: 'SO-009012', status: 'ACCEPTED'),
        ]);
      }),
    );

    await _show(tester, api);
    await tester.pumpAndSettle();
    expect(find.text('SO-009012'), findsOneWidget);

    await tester.tap(find.text('Arxiv'));
    await tester.pumpAndSettle();

    final listCalls = calls.where((c) => c.path == '/eshop/orders').toList();
    expect(listCalls, hasLength(2));
    expect(listCalls.last.statuses, ['COMPLETED', 'CANCELLED']);
    expect(listCalls.last.page, '0');

    expect(find.text('SO-008000'), findsOneWidget);
    expect(find.text('Yakunlandi'), findsOneWidget);
  });

  testWidgets('bo\'sh tab uchun bo\'sh holat ko\'rsatiladi', (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(_handler(calls, onList: (_, __) => _page([])));

    await _show(tester, api);
    await tester.pumpAndSettle();

    expect(find.text('Faol buyurtma yo\'q'), findsOneWidget);
    expect(find.text('Buyurtmalar yuklanmadi'), findsNothing);
  });

  testWidgets('500 xatosi butun ekranni egallaydi, Qayta urinish tiklaydi',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(
      _handler(calls, onList: (_, index) {
        if (index == 1) return _problem(500, message: 'Server yiqildi');
        return _page([
          _order(id: 1, number: 'SO-009012', status: 'ACCEPTED'),
        ]);
      }),
    );

    await _show(tester, api);
    await tester.pumpAndSettle();

    expect(find.text('Buyurtmalar yuklanmadi'), findsOneWidget);
    expect(find.text('Server yiqildi'), findsOneWidget);

    await tester.tap(find.text('Qayta urinish'));
    await tester.pumpAndSettle();

    expect(find.text('Buyurtmalar yuklanmadi'), findsNothing);
    expect(find.text('SO-009012'), findsOneWidget);
  });

  testWidgets('pastga tortish 0-sahifani qayta so\'raydi', (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(
      _handler(calls,
          onList: (_, __) => _page([
                _order(id: 1, number: 'SO-009012', status: 'ACCEPTED'),
              ])),
    );

    await _show(tester, api);
    await tester.pumpAndSettle();

    final before = calls.where((c) => c.path == '/eshop/orders').length;
    expect(before, 1);

    await tester.fling(find.text('SO-009012'), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    final listCalls = calls.where((c) => c.path == '/eshop/orders').toList();
    expect(listCalls, hasLength(2));
    expect(listCalls.last.page, '0',
        reason: 'yangilash har doim birinchi sahifadan boshlanadi');
    expect(find.text('SO-009012'), findsOneWidget);
  });

  testWidgets('to\'liq sahifadan keyin "Ko\'proq yuklash" 1-sahifani so\'raydi',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(
      _handler(calls, onList: (call, _) {
        // 0-sahifa to'liq (20 ta) — demak yana bor; 1-sahifa to'liq emas.
        if (call.page == '0') {
          return _page([
            for (var i = 0; i < 20; i++)
              _order(
                  id: i,
                  number: 'SO-1${i.toString().padLeft(2, '0')}',
                  status: 'ACCEPTED'),
          ]);
        }
        return _page([
          _order(id: 99, number: 'SO-900', status: 'ACCEPTED'),
        ]);
      }),
    );

    await _show(tester, api);
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('orders-load-more')),
      400,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const Key('orders-load-more')));
    await tester.pumpAndSettle();

    final listCalls = calls.where((c) => c.path == '/eshop/orders').toList();
    expect(listCalls, hasLength(2));
    expect(listCalls.last.page, '1');
    expect(listCalls.last.size, '20');

    // Qisqa sahifa keldi — tugma yo'qoladi, yangi buyurtma qo'shiladi.
    expect(find.byKey(const Key('orders-load-more')), findsNothing);
    expect(find.text('SO-900'), findsOneWidget);
  });

  testWidgets('yuklangandan keyingi xato ro\'yxatni saqlab banner chiqaradi',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(
      _handler(calls, onList: (_, index) {
        if (index == 1) {
          return _page([
            _order(id: 1, number: 'SO-009012', status: 'ACCEPTED'),
          ]);
        }
        return _problem(500, message: 'Server yiqildi');
      }),
    );

    await _show(tester, api);
    await tester.pumpAndSettle();
    expect(find.text('SO-009012'), findsOneWidget);

    await tester.fling(find.text('SO-009012'), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(find.text('SO-009012'), findsOneWidget,
        reason: 'yuklangan ro\'yxat ekranda qolishi kerak');
    expect(find.text('Server yiqildi'), findsOneWidget);
    expect(find.text('Buyurtmalar yuklanmadi'), findsNothing);

    await tester.tap(find.byTooltip('Yopish'));
    await tester.pumpAndSettle();

    expect(find.text('Server yiqildi'), findsNothing);
    expect(find.text('SO-009012'), findsOneWidget);
  });

  testWidgets('detal ochilib, qator qty/narx/summa bilan chiziladi',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(
      _handler(
        calls,
        onList: (_, __) => _page([
          _order(id: 42, number: 'SO-009012', status: 'ACCEPTED'),
        ]),
        onDetail: (id) => _json(_order(
          id: id,
          number: 'SO-009012',
          status: 'ACCEPTED',
          total: 252,
          items: [_item()],
          extra: {
            'paymentMethod': 'CARD',
            'deliveryDate': '2026-10-25',
            'customerLocationAddress': 'Toshkent, Chilonzor 5',
            'notes': 'Ertalab keltiring',
            'paymentNotes': 'Karta bilan',
          },
        )),
      ),
    );

    await _show(tester, api);
    await tester.pumpAndSettle();

    await tester.tap(find.text('SO-009012'));
    await tester.pumpAndSettle();

    expect(calls.last.path, '/eshop/orders/42');

    // Sarlavha maydonlari.
    expect(find.text('Karta'), findsOneWidget);
    expect(find.text('25.10.2026'), findsOneWidget);
    expect(find.text('Toshkent, Chilonzor 5'), findsOneWidget);
    expect(find.text('Ertalab keltiring'), findsOneWidget);
    expect(find.text('Karta bilan'), findsOneWidget);

    // Qator: `qty uom × unitPrice` va o'ng tomonda `amount`.
    expect(find.text('Nivea krem'), findsOneWidget);
    expect(find.text('2 kor × 126 UZS'), findsOneWidget);
    expect(find.text('252 UZS'), findsNWidgets(2));
  });

  Future<void> openDetail(
    WidgetTester tester,
    Map<String, Object?> order,
  ) async {
    final api = await _makeApi(
      _handler(
        <_Call>[],
        onList: (_, __) => _page([
          _order(id: 42, number: 'SO-009012', status: 'ACCEPTED'),
        ]),
        onDetail: (id) => _json(order),
      ),
    );
    await _show(tester, api);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SO-009012'));
    await tester.pumpAndSettle();
  }

  testWidgets('free qator — Бесплатно, summa yo\'q', (tester) async {
    await openDetail(
      tester,
      _order(
        id: 42,
        number: 'SO-009012',
        status: 'ACCEPTED',
        total: 252,
        items: [
          _item(),
          {
            ..._item(
              productId: 8,
              name: 'Sovga krem',
              qty: 1,
              unitPrice: 99,
              amount: 99,
            ),
            'free': true,
            'amountTotal': 0,
            'discountAmount': 0,
            'cashbackPercent': 5,
            'cashbackAmount': 5,
          },
        ],
      ),
    );

    expect(find.text('Sovga krem'), findsOneWidget);
    expect(find.text('🎁 Bepul'), findsOneWidget);
    expect(find.text('1 kor'), findsOneWidget);
    expect(find.textContaining('99'), findsNothing);
    expect(find.textContaining('0 UZS'), findsNothing);
    // Bepul qatorda keshbek yo'q.
    expect(find.textContaining('5%'), findsNothing);
  });

  testWidgets('chegirmali qator — amountTotal', (tester) async {
    await openDetail(
      tester,
      _order(
        id: 42,
        number: 'SO-009012',
        status: 'ACCEPTED',
        total: 200,
        items: [
          {
            ..._item(),
            'discountAmount': 52,
            'amountTotal': 200,
          },
        ],
      ),
    );

    expect(find.text('2 kor × 126 UZS'), findsOneWidget);
    expect(find.text('Aksiya chegirmasi: 52 UZS'), findsOneWidget);
    // Qator + sarlavha jami.
    expect(find.text('200 UZS'), findsNWidgets(2));
    expect(find.text('252 UZS'), findsNothing);
  });

  testWidgets('promotions ro\'yxati tafsilotda', (tester) async {
    await openDetail(
      tester,
      _order(
        id: 42,
        number: 'SO-009012',
        status: 'ACCEPTED',
        items: [_item()],
        extra: {
          'promotions': [
            {
              'promotionId': 1,
              'name': '10 + 1 Krem',
              'times': 1,
              'giftEntitled': 1,
              'giftQty': 1,
              'value': 99,
              'currencyId': 'UZS',
            },
            {
              'promotionId': 2,
              'name': 'Yozgi aksiya',
              'times': 1,
              'giftEntitled': 0,
              'giftQty': 0,
              'value': 0,
            },
          ],
        },
      ),
    );

    expect(find.text('10 + 1 Krem'), findsOneWidget);
    expect(find.text('Yozgi aksiya'), findsOneWidget);
    expect(find.text('Sizning foydangiz: 99 UZS'), findsOneWidget);
    expect(find.textContaining('Sizning foydangiz'), findsOneWidget);
  });

  testWidgets('eski buyurtma — avvalgidek', (tester) async {
    await openDetail(
      tester,
      _order(
        id: 42,
        number: 'SO-009012',
        status: 'ACCEPTED',
        total: 252,
        items: [_item()],
      ),
    );

    expect(find.text('2 kor × 126 UZS'), findsOneWidget);
    expect(find.text('252 UZS'), findsNWidgets(2));
    expect(find.textContaining('Aksiya chegirmasi'), findsNothing);
    expect(find.textContaining('Sizning foydangiz'), findsNothing);
    expect(find.textContaining('🎁'), findsNothing);
  });

  testWidgets('uomName yo\'q qatorda birliksiz qty x narx chiqadi',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(
      _handler(
        calls,
        onList: (_, __) => _page([
          _order(id: 42, number: 'SO-009012', status: 'ACCEPTED'),
        ]),
        onDetail: (id) => _json(_order(
          id: id,
          number: 'SO-009012',
          status: 'ACCEPTED',
          total: 252,
          // Ma'lumot nuqsoni: `uomId` / `uomName` yo'q — birlik o'ylab
          // topilmaydi.
          items: [_item(uomName: null, uomId: null)],
        )),
      ),
    );

    await _show(tester, api);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SO-009012'));
    await tester.pumpAndSettle();

    expect(find.text('2 × 126 UZS'), findsOneWidget);
    expect(find.textContaining('kor'), findsNothing);
  });

  testWidgets('invoiceIds bo\'sh bo\'lsa chop etish tugmasi yo\'q',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(
      _handler(
        calls,
        onList: (_, __) => _page([
          _order(id: 42, number: 'SO-009012', status: 'ACCEPTED'),
        ]),
        onDetail: (id) => _json(_order(
          id: id,
          number: 'SO-009012',
          status: 'ACCEPTED',
          items: [_item()],
        )),
      ),
    );

    await _show(tester, api);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SO-009012'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('order-print')), findsNothing);
    // Bekor qilish / tahrirlash tugmasi hech qachon chizilmaydi (Q53, Q54).
    expect(find.text('Bekor qilish'), findsNothing);
    expect(find.text('Tahrirlash'), findsNothing);
  });

  testWidgets('invoiceIds bo\'lsa chop etish tugmasi chiqadi', (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(
      _handler(
        calls,
        onList: (_, __) => _page([
          _order(id: 42, number: 'SO-009012', status: 'COMPLETED'),
        ]),
        onDetail: (id) => _json(_order(
          id: id,
          number: 'SO-009012',
          status: 'COMPLETED',
          items: [_item()],
          invoiceIds: [77],
        )),
      ),
    );

    await _show(tester, api);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SO-009012'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('order-print')), findsOneWidget);
    expect(find.text('Chop etish'), findsOneWidget);
  });

  testWidgets('409 TEMPLATE_MISSING uchun maxsus matn ko\'rsatiladi',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(
      _handler(
        calls,
        onList: (_, __) => _page([
          _order(id: 42, number: 'SO-009012', status: 'COMPLETED'),
        ]),
        onDetail: (id) => _json(_order(
          id: id,
          number: 'SO-009012',
          status: 'COMPLETED',
          items: [_item()],
          invoiceIds: [77],
        )),
        onPdf: (_) => _problem(
          409,
          businessRule: 'TEMPLATE_MISSING',
          message: 'Shablon yo\'q',
        ),
      ),
    );

    await _show(tester, api);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SO-009012'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('order-print')));
    await tester.pumpAndSettle();

    expect(
      find.text('Chop etish hali sozlanmagan, kompaniya bilan bog\'laning'),
      findsOneWidget,
    );
    // Serverning umumiy matni emas, aynan shu holatning matni.
    expect(find.text('Shablon yo\'q'), findsNothing);

    // Yuklash tugagach tugma yana bosiladigan holatga qaytadi.
    final button =
        tester.widget<ElevatedButton>(find.byKey(const Key('order-print')));
    expect(button.onPressed, isNotNull);
  });

  testWidgets('detal 404: qayta urinish emas, orqaga taklif qilinadi',
      (tester) async {
    // `404` va `403` ni qayta urinish hech qachon o'zgartirmaydi (§14) —
    // "Qayta urinish" tugmasi mijozni bir xil xatoga qaytaraverardi.
    final api = await _makeApi(
      _handler(
        <_Call>[],
        onList: (_, __) =>
            _page([_order(id: 42, number: 'SO-009012', status: 'ACCEPTED')]),
        onDetail: (_) => _problem(404, message: 'Buyurtma topilmadi'),
      ),
    );

    await _show(tester, api);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SO-009012'));
    await tester.pumpAndSettle();

    expect(find.text('Buyurtma topilmadi'), findsWidgets);
    expect(find.text('Orqaga'), findsOneWidget);
    expect(find.text('Qayta urinish'), findsNothing);
  });

  testWidgets('detal 403: boshqa mijozning buyurtmasi deyiladi',
      (tester) async {
    final api = await _makeApi(
      _handler(
        <_Call>[],
        onList: (_, __) =>
            _page([_order(id: 42, number: 'SO-009012', status: 'ACCEPTED')]),
        onDetail: (_) => _problem(403, message: 'Ruxsat yo\'q'),
      ),
    );

    await _show(tester, api);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SO-009012'));
    await tester.pumpAndSettle();

    expect(find.text('Bu buyurtma sizga tegishli emas'), findsOneWidget);
    expect(find.text('Qayta urinish'), findsNothing);
  });
  group('buyurtma to\'lovi qaysi ekranni ochadi (§8.5.2)', () {
    testWidgets('cardApi: true — karta tanlanadigan ekran', (tester) async {
      Future<http.Response> handler(http.Request req) async {
        if (req.url.path == '/eshop/payment-providers') {
          return http.Response(
            '[{"provider":"IPAK_YULI","gatewayId":1,"orderPayment":true,'
            '"accountPayment":true,"currencyId":"UZS","cardApi":true}]',
            200,
          );
        }
        if (req.url.path == '/eshop/cards') {
          return http.Response('[]', 200);
        }
        return _handler(
          <_Call>[],
          onList: (_, __) => _page([
            _order(id: 1, number: 'SO-009012', status: 'ACCEPTED'),
          ]),
        )(req);
      }

      final session = await loggedInSession();
      await tester.pumpWidget(_wrapped(
        EshopOrdersPage(
          api: OrdersApi(makeClient(session, handler)),
          paymentsApi: PaymentsApi(makeClient(session, handler)),
          cardsApi: CardsApi(makeClient(session, handler)),
          onlinePaymentsApi: OnlinePaymentsApi(makeClient(session, handler)),
        ),
      ));
      await tester.pumpAndSettle();

      // Ro'yxatdan buyurtmani ochamiz.
      await tester.tap(find.text('SO-009012').first);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('order-pay')));
      await tester.pumpAndSettle();

      expect(find.byType(EshopCardPaymentPage), findsOneWidget);
      // Buyurtmada summa maydoni bo'lmaydi: jamini server hisoblaydi.
      expect(find.byKey(const ValueKey('card-pay-amount')), findsNothing);
    });

    testWidgets('bayroqsiz — karta ekrani ochilmaydi', (tester) async {
      // `paymentsApi` berilmagan: qo'shimcha so'rov ham ketmaydi.
      final calls = <String>[];
      await _show(
        tester,
        await _makeApi((req) async {
          calls.add(req.url.path);
          return _handler(<_Call>[])(req);
        }),
      );
      await tester.pumpAndSettle();

      expect(calls.any((p) => p == '/eshop/payment-providers'), isFalse);
    });
  });

  group('to\'langan buyurtmada «To\'lash» ko\'rinmaydi (§8.5.3, §21.16)', () {
    /// Ro'yxat, detal va `…/payment/status` ga javob beradigan mock.
    MockClientHandler statusMock(
      FutureOr<http.Response> Function() onStatus, {
      List<String>? paths,
      bool cardApi = false,
    }) =>
        (request) async {
          final path = request.url.path;
          paths?.add(path);
          if (path == '/eshop/payment-providers') {
            return http.Response(
              '[{"provider":"IPAK_YULI","gatewayId":1,"orderPayment":true,'
              '"accountPayment":true,"currencyId":"UZS",'
              '"cardApi":$cardApi}]',
              200,
            );
          }
          if (path == '/eshop/orders/1/payment/status') return onStatus();
          if (path == '/eshop/cards') return http.Response('[]', 200);
          return _handler(
            <_Call>[],
            onList: (_, __) => _page([
              _order(id: 1, number: 'SO-009012', status: 'ACCEPTED'),
            ]),
          )(request);
        };

    Future<void> openDetail(
      WidgetTester tester,
      MockClientHandler handler,
    ) async {
      final session = await loggedInSession();
      await tester.pumpWidget(_wrapped(
        EshopOrdersPage(
          api: OrdersApi(makeClient(session, handler)),
          paymentsApi: PaymentsApi(makeClient(session, handler)),
          cardsApi: CardsApi(makeClient(session, handler)),
          onlinePaymentsApi: OnlinePaymentsApi(makeClient(session, handler)),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SO-009012').first);
      await tester.pumpAndSettle();
    }

    http.Response statusBody(String status) => _json({
          'orderId': 1,
          'provider': 'payme',
          'status': status,
          'amount': 240000,
        });

    testWidgets('COMPLETED — tugma chizilmaydi', (tester) async {
      await openDetail(tester, statusMock(() => statusBody('COMPLETED')));

      // Buyurtma statusi hali `ACCEPTED`, ya'ni `isPayable` — tugmani
      // faqat to'lov holati yashiradi. Shu tekshiruv bo'lmasa, Payme bilan
      // to'langan buyurtmani karta bilan yana to'lash mumkin bo'lardi.
      expect(find.byKey(const Key('order-pay')), findsNothing);
    });

    testWidgets('NONE — tugma ko\'rinadi', (tester) async {
      await openDetail(tester, statusMock(() => statusBody('NONE')));
      expect(find.byKey(const Key('order-pay')), findsOneWidget);
    });

    testWidgets('VIP akkauntda «To\'lash» chizilmaydi', (tester) async {
      // `+998977406675` — Q127 bo'yicha haqiqiy mijoz, demo uchun
      // ishlatiladi: to'lov yo'llari ekrandan olib tashlanadi.
      _settings.eshopPhone = '+998977406675';
      await openDetail(tester, statusMock(() => statusBody('NONE')));

      expect(find.byKey(const Key('order-pay')), findsNothing);
    });

    testWidgets('PENDING — tugma ko\'rinadi', (tester) async {
      // Boshlangan, lekin tugamagan to'lov to'lanmagan buyurtma bilan teng.
      await openDetail(tester, statusMock(() => statusBody('PENDING')));
      expect(find.byKey(const Key('order-pay')), findsOneWidget);
    });

    testWidgets('CANCELLED — tugma ko\'rinadi', (tester) async {
      await openDetail(tester, statusMock(() => statusBody('CANCELLED')));
      expect(find.byKey(const Key('order-pay')), findsOneWidget);
    });

    testWidgets('holat o\'qilmasa tugma baribir ko\'rinadi', (tester) async {
      await openDetail(
        tester,
        statusMock(() => _problem(500, message: 'Server xatosi')),
      );

      // Bitta yiqilgan so'rov mijozni to'lovdan mahrum qilmaydi: ikki marta
      // yechilishdan serverning o'zi (§21.16) va to'lov ekranidagi
      // `ONLINE_PAYMENT_ORDER_ALREADY_PAID` saqlaydi.
      expect(find.byKey(const Key('order-pay')), findsOneWidget);
      expect(find.text('Server xatosi'), findsNothing);
    });

    testWidgets('javob kelmaguncha panel umuman chizilmaydi', (tester) async {
      final gate = Completer<http.Response>();
      await openDetail(tester, statusMock(() => gate.future));

      // Tugmani ko'rsatib keyin yashirish mijozga aynan o'sha lahzada
      // bosish imkonini qoldirardi.
      expect(find.byKey(const Key('order-pay')), findsNothing);
      expect(find.byType(EshopBottomBar), findsNothing);

      gate.complete(statusBody('NONE'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('order-pay')), findsOneWidget);
    });

    testWidgets('to\'lov ekrani yopilgach buyurtma qayta o\'qiladi',
        (tester) async {
      final paths = <String>[];
      await openDetail(
        tester,
        statusMock(() => statusBody('NONE'), paths: paths, cardApi: true),
      );

      int detailCalls() => paths.where((p) => p == '/eshop/orders/1').length;
      expect(detailCalls(), 1);

      await tester.tap(find.byKey(const Key('order-pay')));
      await tester.pumpAndSettle();
      expect(find.byType(EshopCardPaymentPage), findsOneWidget);

      // Orqaga qaytish ham qayta o'qishni boshlaydi: server «allaqachon
      // to'langan» degan bo'lishi mumkin, demak tugmaning ko'rinishi ham
      // o'zgargan bo'lishi mumkin.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(detailCalls(), 2);
    });
  });
}
