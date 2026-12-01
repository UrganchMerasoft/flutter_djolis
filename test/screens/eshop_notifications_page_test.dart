import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/consignment_api.dart';
import 'package:flutter_djolis/api/notifications_api.dart';
import 'package:flutter_djolis/screens/eshop/eshop_consignment_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_notifications_page.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

/// Serverga ketgan bitta so'rov: metod, yo'l va query.
class _Call {
  _Call(this.method, this.path, this.query);

  final String method;
  final String path;
  final Map<String, String> query;

  String? get page => query['page'];
  String? get size => query['size'];

  @override
  String toString() => '$method $path $query';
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

http.Response _problem(int status, {String message = 'Server xatosi'}) =>
    http.Response(
      jsonEncode({'status': status, 'message': message}),
      status,
      headers: {'content-type': 'application/problem+json'},
    );

Map<String, Object?> _notif({
  required int id,
  String type = 'ORDER_CREATED',
  String? title = 'Buyurtma qabul qilindi',
  String? body = 'SO-009012 raqamli buyurtma yaratildi',
  String? imageUrl,
  bool isRead = false,
  String insertAt = '2026-10-22T10:15:00',
  String? referenceType = 'SALES_ORDER',
  int? referenceId = 11,
}) =>
    {
      'id': id,
      'type': type,
      'title': title,
      'body': body,
      'imageUrl': imageUrl,
      'mediaUrl': null,
      'mediaType': null,
      'referenceType': referenceType,
      'referenceId': referenceId,
      'isRead': isRead,
      'insertAt': insertAt,
      'readAt': isRead ? '2026-10-22T11:00:00' : null,
    };

Map<String, Object?> _story({
  required int id,
  String? caption = 'Yangi mahsulot',
  String mediaType = 'IMAGE',
}) =>
    {
      'id': id,
      'caption': caption,
      'mediaType': mediaType,
      'mediaUrl': '/files/stories/$id.jpg',
      'thumbnailUrl': '/files/stories/$id-thumb.jpg',
      'durationSeconds': 5,
      'expiresAt': '2026-10-25T23:59:00',
    };

/// To'liq sahifa (`size` bilan teng) — "Ko'proq yuklash" shu holatda chiqadi.
List<Object> _fullPage({int from = 1}) => List<Object>.generate(
      20,
      (i) => _notif(id: from + i, title: 'Xabar ${from + i}', body: null),
    );

/// Tasma, stories va "o'qildi" chaqiruvlariga javob beradigan mock; har bir
/// chaqiruv [calls] ga yoziladi.
MockClientHandler _handler(
  List<_Call> calls, {
  FutureOr<http.Response> Function(_Call call, int index)? onList,
  FutureOr<http.Response> Function()? onStories,
  FutureOr<http.Response> Function(int id)? onRead,
  FutureOr<http.Response> Function()? onReadAll,
}) {
  var listCalls = 0;
  return (request) async {
    final path = request.url.path;
    final call = _Call(request.method, path, request.url.queryParameters);
    calls.add(call);

    if (path == '/eshop/notifications') {
      listCalls += 1;
      return onList?.call(call, listCalls) ?? _page(const []);
    }
    if (path == '/eshop/stories') {
      return onStories?.call() ?? _json(const <Object>[]);
    }
    if (path == '/eshop/notifications/read-all') {
      return onReadAll?.call() ?? _json({'updated': 3});
    }
    final read = RegExp(r'^/eshop/notifications/(\d+)/read$').firstMatch(path);
    if (read != null) {
      final id = int.parse(read.group(1)!);
      // Bo'sh tana emas, bo'sh JSON obyekt: hujjat `read` javobining tanasini
      // ko'rsatmaydi (bo'shliq), shuning uchun ikkala o'qish usuli ham
      // ishlaydigan shakl beriladi.
      return onRead?.call(id) ?? _json(const <String, Object?>{});
    }
    return http.Response('yo\'q', 404);
  };
}

Future<NotificationsApi> _makeApi(MockClientHandler handler) async {
  final session = await loggedInSession();
  return NotificationsApi(makeClient(session, handler));
}

Future<void> _show(WidgetTester tester, NotificationsApi api) {
  return tester.pumpWidget(localizedApp(home: EshopNotificationsPage(api: api)));
}

/// Ekranni chizadi va birinchi javoblarni qabul qiladi.
///
/// `pumpAndSettle` ishlatilmaydi: SpinKit animatsiyasi kadr so'rab turadi.
Future<void> _showAndLoad(WidgetTester tester, NotificationsApi api) async {
  await _show(tester, api);
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

final _loadMore = find.byKey(const Key('notifications-load-more'));
final _markAll = find.byKey(const Key('notifications-mark-all'));
final _stories = find.byKey(const Key('notifications-stories'));
final _banner = find.byKey(const Key('notifications-banner'));
final _retry = find.byKey(const Key('notifications-retry'));

Finder _unread(int id) => find.byKey(Key('notification-unread-$id'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('spinner ko\'rinadi, keyin qatorlar chiqadi', (tester) async {
    final gate = Completer<http.Response>();
    final calls = <_Call>[];
    final api = await _makeApi(_handler(calls, onList: (_, __) => gate.future));

    await _show(tester, api);
    await tester.pump();

    expect(find.byType(SpinKitCircle), findsOneWidget);
    expect(find.text('Buyurtma qabul qilindi'), findsNothing);

    gate.complete(_page([
      _notif(id: 1),
      _notif(id: 2, type: 'BROADCAST', title: 'Yangi aksiya', body: null),
    ]));
    await tester.pump();
    await tester.pump();

    expect(find.byType(SpinKitCircle), findsNothing);
    expect(find.text('Buyurtma qabul qilindi'), findsOneWidget);
    expect(find.text('Yangi aksiya'), findsOneWidget);
    // Sana va soat: `insertAt` — Toshkent devor-vaqti, zona o'girilmaydi.
    expect(find.text('22.10.2026 10:15'), findsNWidgets(2));

    // Ekran ochilishi o'zi so'rov yuboradi — push kutilmaydi (N14, Q77).
    final list = calls.where((c) => c.path == '/eshop/notifications').toList();
    expect(list, hasLength(1));
    expect(list.single.page, '0');
    expect(list.single.size, '20');
  });

  testWidgets('storylar bor — lenta ko\'rinadi va to\'liq ekran ochiladi',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(_handler(
      calls,
      onList: (_, __) => _page([_notif(id: 1)]),
      onStories: () => _json([_story(id: 12), _story(id: 13, caption: null)]),
    ));

    await _showAndLoad(tester, api);

    expect(_stories, findsOneWidget);
    expect(find.byKey(const Key('story-12')), findsOneWidget);
    expect(find.byKey(const Key('story-13')), findsOneWidget);
    expect(find.text('Yangi mahsulot'), findsOneWidget);

    await tester.tap(find.byKey(const Key('story-12')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byKey(const Key('story-viewer')), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
  });

  testWidgets('stories bo\'sh — lenta umuman chizilmaydi', (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(_handler(
      calls,
      onList: (_, __) => _page([_notif(id: 1)]),
      onStories: () => _json(const <Object>[]),
    ));

    await _showAndLoad(tester, api);

    // Chaqiruv bo'ldi, lekin bo'sh javob hech narsa chizmaydi (§14).
    expect(calls.where((c) => c.path == '/eshop/stories'), hasLength(1));
    expect(_stories, findsNothing);
    expect(find.text('Buyurtma qabul qilindi'), findsOneWidget);
  });

  testWidgets('qator bosilsa markRead chaqiriladi va qator o\'qilgan bo\'ladi',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(_handler(
      calls,
      onList: (_, __) => _page([_notif(id: 7), _notif(id: 8, isRead: true)]),
    ));

    await _showAndLoad(tester, api);

    expect(_unread(7), findsOneWidget);
    // Server allaqachon o'qilgan degan qatorda belgi yo'q.
    expect(_unread(8), findsNothing);

    await tester.tap(find.byKey(const Key('notification-row-7')));
    await tester.pump();

    // Belgi javobni kutmay yo'qoladi (idempotent chaqiruv, §13).
    expect(_unread(7), findsNothing);

    await tester.pump();
    expect(
      calls.where((c) => c.path == '/eshop/notifications/7/read'),
      hasLength(1),
    );
    expect(_unread(7), findsNothing);

    // Takroriy bosish yangi chaqiruv yubormaydi.
    await tester.tap(find.byKey(const Key('notification-row-7')));
    await tester.pump();
    expect(
      calls.where((c) => c.path == '/eshop/notifications/7/read'),
      hasLength(1),
    );
  });

  testWidgets('markRead yiqilsa qator yana o\'qilmagan bo\'ladi',
      (tester) async {
    final calls = <_Call>[];
    // Javob ushlab turiladi: optimistik belgi va uning qaytarilishi ikki
    // alohida kadrda ko'rinishi kerak.
    final gate = Completer<http.Response>();
    final api = await _makeApi(_handler(
      calls,
      onList: (_, __) => _page([_notif(id: 7)]),
      onRead: (_) => gate.future,
    ));

    await _showAndLoad(tester, api);
    expect(_unread(7), findsOneWidget);

    await tester.tap(find.byKey(const Key('notification-row-7')));
    await tester.pump();
    // Belgi javobni kutmay yo'qoladi.
    expect(_unread(7), findsNothing);

    gate.complete(_problem(500, message: 'Server javob bermadi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    // Yolg'on "o'qildi" qolib ketmaydi: belgi qaytariladi va sabab aytiladi.
    expect(_unread(7), findsOneWidget);
    expect(find.textContaining('Server javob bermadi'), findsOneWidget);
  });

  testWidgets('hammasini o\'qilgan deb belgilash read-all ni chaqiradi',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(_handler(
      calls,
      onList: (_, __) => _page([_notif(id: 7), _notif(id: 8)]),
    ));

    await _showAndLoad(tester, api);

    expect(_markAll, findsOneWidget);
    expect(find.byTooltip('Hammasini o\'qilgan deb belgilash'), findsOneWidget);
    expect(_unread(7), findsOneWidget);
    expect(_unread(8), findsOneWidget);

    await tester.tap(_markAll);
    await tester.pump();
    await tester.pump();

    expect(
      calls.where((c) => c.path == '/eshop/notifications/read-all'),
      hasLength(1),
    );
    expect(_unread(7), findsNothing);
    expect(_unread(8), findsNothing);
    // O'qilmagan qolmagach tugma ham ketadi.
    expect(_markAll, findsNothing);
  });

  testWidgets('o\'qilmagan qator bo\'lmasa "hammasini belgilash" yo\'q',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(_handler(
      calls,
      onList: (_, __) => _page([_notif(id: 7, isRead: true)]),
    ));

    await _showAndLoad(tester, api);

    expect(find.byKey(const Key('notification-row-7')), findsOneWidget);
    expect(_markAll, findsNothing);
  });

  testWidgets('"Ko\'proq yuklash" 1-sahifani so\'raydi', (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(_handler(
      calls,
      onList: (_, index) =>
          index == 1 ? _page(_fullPage()) : _page([_notif(id: 99, title: 'Oxirgi xabar')]),
    ));

    await _showAndLoad(tester, api);

    await tester.scrollUntilVisible(
      _loadMore,
      400,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(_loadMore);
    await tester.pump();
    await tester.pump();

    final list = calls.where((c) => c.path == '/eshop/notifications').toList();
    expect(list, hasLength(2));
    expect(list[1].page, '1');
    expect(list[1].size, '20');

    await tester.scrollUntilVisible(
      find.text('Oxirgi xabar'),
      400,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Oxirgi xabar'), findsOneWidget);
    // Sahifa to'liq kelmadi — tugma boshqa chizilmaydi.
    expect(_loadMore, findsNothing);
  });

  testWidgets('pastga tortish 0-sahifani qayta so\'raydi', (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(_handler(
      calls,
      onList: (_, index) => _page([
        _notif(id: 1, title: index == 1 ? 'Eski xabar' : 'Yangi xabar'),
      ]),
    ));

    await _showAndLoad(tester, api);
    expect(find.text('Eski xabar'), findsOneWidget);

    await tester.fling(find.byType(ListView), const Offset(0, 350), 1000);
    await tester.pumpAndSettle();

    final list = calls.where((c) => c.path == '/eshop/notifications').toList();
    expect(list, hasLength(2));
    expect(list[1].page, '0');
    // Storylar ham qayta o'qiladi.
    expect(calls.where((c) => c.path == '/eshop/stories'), hasLength(2));
    expect(find.text('Yangi xabar'), findsOneWidget);
    expect(find.text('Eski xabar'), findsNothing);
  });

  testWidgets('bo\'sh tasma — do\'stona bo\'sh holat', (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(_handler(calls, onList: (_, __) => _page(const [])));

    await _showAndLoad(tester, api);

    expect(find.text('Bildirishnoma yo\'q'), findsOneWidget);
    expect(_loadMore, findsNothing);
    expect(_markAll, findsNothing);
    expect(find.byKey(const Key('notifications-retry')), findsNothing);
  });

  testWidgets('500 va hech narsa yuklanmagan — qayta urinish tiklaydi',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(_handler(
      calls,
      onList: (_, index) => index == 1
          ? _problem(500, message: 'Server vaqtincha javob bermayapti')
          : _page([_notif(id: 1)]),
    ));

    await _showAndLoad(tester, api);

    expect(find.text('Bildirishnomalar yuklanmadi'), findsOneWidget);
    expect(find.text('Server vaqtincha javob bermayapti'), findsOneWidget);
    expect(_retry, findsOneWidget);

    await tester.tap(_retry);
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(_retry, findsNothing);
    expect(find.text('Buyurtma qabul qilindi'), findsOneWidget);
  });

  testWidgets('yuklangandan keyingi xato ro\'yxatni saqlaydi, banner chiqadi',
      (tester) async {
    final calls = <_Call>[];
    final api = await _makeApi(_handler(
      calls,
      onList: (_, index) => index == 1
          ? _page(_fullPage())
          : _problem(503, message: 'Server vaqtincha javob bermayapti'),
    ));

    await _showAndLoad(tester, api);
    expect(find.text('Xabar 1'), findsOneWidget);

    await tester.scrollUntilVisible(
      _loadMore,
      400,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(_loadMore);
    await tester.pump();
    await tester.pump();

    // Ro'yxat joyida qoladi, xato esa yopiladigan banner bo'lib chiqadi.
    expect(_banner, findsOneWidget);
    expect(find.text('Server vaqtincha javob bermayapti'), findsOneWidget);
    expect(find.byKey(const Key('notification-row-20')), findsOneWidget);

    await tester.tap(find.byKey(const Key('notifications-banner-close')));
    await tester.pump();
    expect(_banner, findsNothing);
    expect(find.byKey(const Key('notification-row-20')), findsOneWidget);
  });

  group('konsignatsiya qatorini bosish (§23)', () {
    /// `CONSIGNMENT_FILL_UP` qatori: `referenceType = TRANSFER`.
    Map<String, Object?> consignmentRow({int? referenceId = 4120}) => _notif(
          id: 1,
          type: 'CONSIGNMENT_FILL_UP',
          title: 'Do\'koningizga tovar yo\'lda',
          body: 'Konsignatsiya tovari jo\'natildi (TRN-004120).',
          referenceType: 'TRANSFER',
          referenceId: referenceId,
        );

    /// Bildirishnomalar + konsignatsiya detali bitta mockda.
    MockClientHandler bothApis(List<_Call> calls, Map<String, Object?> row) {
      final base = _handler(calls, onList: (_, __) => _page([row]));
      return (req) async {
        if (req.url.path.startsWith('/eshop/consignment/')) {
          return _json({
            'head': {
              'id': 4120,
              'transferNumber': 'TRN-004120',
              'direction': 'IN',
              'status': 'DISPATCHED',
              'transferDate': '2026-11-07',
              'storeName': 'Chilonzor',
              'canConfirm': true,
            },
            'lines': const <Object>[],
          });
        }
        return base(req);
      };
    }

    Future<List<_Call>> show(
      WidgetTester tester, {
      int? referenceId = 4120,
    }) async {
      final calls = <_Call>[];
      final handler = bothApis(calls, consignmentRow(referenceId: referenceId));
      final session = await loggedInSession();
      await tester.pumpWidget(localizedApp(
        home: EshopNotificationsPage(
          api: NotificationsApi(makeClient(session, handler)),
          consignmentApi: ConsignmentApi(makeClient(session, handler)),
        ),
      ));
      await tester.pumpAndSettle();
      return calls;
    }

    testWidgets('bosilsa yetkazma detali ochiladi', (tester) async {
      await show(tester);

      await tester.tap(find.text('Do\'koningizga tovar yo\'lda'));
      await tester.pumpAndSettle();

      expect(find.byType(EshopConsignmentDetailPage), findsOneWidget);
      expect(find.text('TRN-004120'), findsOneWidget);
    });

    testWidgets('bosilganda o\'qilgan ham deb belgilanadi', (tester) async {
      final calls = await show(tester);

      await tester.tap(find.text('Do\'koningizga tovar yo\'lda'));
      await tester.pumpAndSettle();

      expect(
        calls.any((c) => c.path == '/eshop/notifications/1/read'),
        isTrue,
      );
    });

    testWidgets('idsiz qator ekranni ochmaydi', (tester) async {
      // Idsiz `TRANSFER` qatori `GET /transfers/null` ga olib borardi.
      await show(tester, referenceId: null);

      await tester.tap(find.text('Do\'koningizga tovar yo\'lda'));
      await tester.pumpAndSettle();

      expect(find.byType(EshopConsignmentDetailPage), findsNothing);
    });

    testWidgets('buyurtma qatori avvalgidek hech qayerga olib bormaydi',
        (tester) async {
      // Bu ekranda marshrutlar hosti yo'q: `SALES_ORDER` ataylab ochilmaydi.
      final calls = <_Call>[];
      final handler = _handler(calls, onList: (_, __) => _page([_notif(id: 2)]));
      await _show(tester, await _makeApi(handler));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Buyurtma qabul qilindi'));
      await tester.pumpAndSettle();

      expect(find.byType(EshopConsignmentDetailPage), findsNothing);
      expect(
        calls.any((c) => c.path == '/eshop/notifications/2/read'),
        isTrue,
      );
    });
  });
}
