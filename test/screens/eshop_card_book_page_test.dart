import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/cards_api.dart';
import 'package:flutter_djolis/screens/eshop/eshop_card_book_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

http.Response _problem(int status, String message) => _json({
      'status': status,
      'errorCode': 'DOC_BUSINESS_VIOLATION',
      'message': message,
    }, status);

/// `CardOut` qatori (§8.5.7). `expiry` bu yerda **`MM/YY`**.
Map<String, Object?> cardRow({
  int id = 12,
  String maskedPan = '561468******2486',
  String expiry = '12/29',
  String? label = 'Ish kartasi',
  bool isDefault = true,
  bool expired = false,
}) =>
    {
      'id': id,
      'maskedPan': maskedPan,
      'expiry': expiry,
      if (label != null) 'label': label,
      'isDefault': isDefault,
      'expired': expired,
      'insertAt': '2026-10-30T13:50:00',
    };

/// Karta kitobining mock backendi.
class Backend {
  Backend({this.cards = const []});

  List<Map<String, Object?>> cards;

  /// `GET /eshop/cards` ni butunlay almashtiradi (xato uchun).
  http.Response Function()? onList;

  /// `POST /eshop/cards` javobi.
  http.Response Function(Map<String, dynamic> body)? onAdd;

  final List<Map<String, dynamic>> addBodies = [];
  final List<int> deleted = [];
  int listCalls = 0;

  MockClientHandler get handler => (request) async {
        final path = request.url.path;
        final method = request.method;

        if (path == '/eshop/cards' && method == 'GET') {
          listCalls += 1;
          return onList?.call() ?? _json(cards);
        }
        if (path == '/eshop/cards' && method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          addBodies.add(body);
          return onAdd?.call(body) ?? _json(cardRow());
        }
        if (path.startsWith('/eshop/cards/') && method == 'DELETE') {
          deleted.add(int.parse(path.split('/').last));
          return http.Response('', 204);
        }
        return http.Response('yo\'q', 404);
      };
}

Future<void> pumpBook(WidgetTester tester, Backend backend) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final api = CardsApi(makeClient(await loggedInSession(), backend.handler));
  await tester.pumpWidget(localizedApp(home: EshopCardBookPage(api: api)));
  await tester.pumpAndSettle();
}

Future<void> openAddDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('card-book-add')));
  await tester.pumpAndSettle();
}

Future<void> fillCard(
  WidgetTester tester, {
  String pan = '8600123412341234',
  String expiry = '0933',
  String label = 'Ish kartasi',
}) async {
  await tester.enterText(find.byKey(const Key('card-pan')), pan);
  await tester.enterText(find.byKey(const Key('card-expiry')), expiry);
  await tester.enterText(find.byKey(const Key('card-label')), label);
  await tester.pumpAndSettle();
}

void main() {
  group('ro\'yxat', () {
    testWidgets('karta maskasi va muddati chiziladi', (tester) async {
      await pumpBook(tester, Backend(cards: [cardRow()]));

      expect(find.text('Ish kartasi'), findsOneWidget);
      // **Faqat maska** — karta raqami ilovada yo'q, to'rttalab ajratiladi.
      expect(find.text('5614 68** **** 2486'), findsOneWidget);
      expect(find.text('12/29'), findsOneWidget);
    });

    testWidgets('bo\'sh ro\'yxatda markazdagi tugma chiqadi', (tester) async {
      await pumpBook(tester, Backend());

      expect(find.byKey(const Key('card-book-fab')), findsOneWidget);
      expect(find.textContaining('Ro\'yxat bo\'sh'), findsOneWidget);
    });

    testWidgets('kartasi borlarda FAB yo\'q, faqat AppBar dagi +',
        (tester) async {
      await pumpBook(tester, Backend(cards: [cardRow()]));

      expect(find.byKey(const Key('card-book-fab')), findsNothing);
      expect(find.byKey(const Key('card-book-add')), findsOneWidget);
    });

    testWidgets('muddati o\'tgan karta ro\'yxatda qoladi va belgilanadi',
        (tester) async {
      await pumpBook(
        tester,
        Backend(cards: [cardRow(expiry: '01/20', expired: true)]),
      );

      // Server uni o'zi o'chirmaydi (§8.5.7) — mijoz ko'radi va o'chiradi.
      expect(find.text('5614 68** **** 2486'), findsOneWidget);
      expect(find.text('Muddati o\'tgan'), findsOneWidget);
    });

    testWidgets('ro\'yxat yiqilsa sabab va qayta urinish chiqadi',
        (tester) async {
      final backend = Backend()
        ..onList = () => _problem(500, 'Server javob bermadi');
      await pumpBook(tester, backend);

      expect(find.text('Kartalar yuklanmadi'), findsOneWidget);
      expect(find.text('Server javob bermadi'), findsOneWidget);

      backend.onList = null;
      backend.cards = [cardRow()];
      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();

      expect(find.text('Ish kartasi'), findsOneWidget);
    });
  });

  group('qo\'shish', () {
    testWidgets('raqam va muddat tanada ketadi, ro\'yxat yangilanadi',
        (tester) async {
      final backend = Backend();
      await pumpBook(tester, backend);
      final before = backend.listCalls;

      await openAddDialog(tester);
      await fillCard(tester);
      backend.cards = [cardRow()];
      await tester.tap(find.byKey(const Key('card-save')));
      await tester.pumpAndSettle();

      final body = backend.addBodies.single;
      expect(body['pan'], '8600123412341234');
      expect(body['expiry'], '09/33');
      expect(body['label'], 'Ish kartasi');
      // CVV hech qachon yuborilmaydi va so'ralmaydi (§8.5.6.5).
      expect(body.containsKey('cvv'), isFalse);

      // Tartibni server beradi, shuning uchun ro'yxat qayta o'qiladi.
      expect(backend.listCalls, greaterThan(before));
      expect(find.text('Ish kartasi'), findsOneWidget);
    });

    testWidgets('nom ixtiyoriy — berilmasa tanaga qo\'shilmaydi',
        (tester) async {
      final backend = Backend();
      await pumpBook(tester, backend);

      await openAddDialog(tester);
      await fillCard(tester, label: '');
      await tester.tap(find.byKey(const Key('card-save')));
      await tester.pumpAndSettle();

      expect(backend.addBodies.single.containsKey('label'), isFalse);
    });

    testWidgets('qisqa raqam va buzuq muddat so\'rovni to\'xtatadi',
        (tester) async {
      final backend = Backend();
      await pumpBook(tester, backend);

      await openAddDialog(tester);
      await fillCard(tester, pan: '8600', expiry: '0933');
      await tester.tap(find.byKey(const Key('card-save')));
      await tester.pumpAndSettle();

      expect(find.text('Karta raqami 16–19 xonali bo\'lishi kerak'),
          findsOneWidget);
      expect(backend.addBodies, isEmpty);

      // Oy 13 — bunday karta bo'lmaydi.
      await fillCard(tester, pan: '8600123412341234', expiry: '1333');
      await tester.tap(find.byKey(const Key('card-save')));
      await tester.pumpAndSettle();

      expect(find.text('Oy noto‘g‘ri (01–12)'), findsOneWidget);
      expect(backend.addBodies, isEmpty);
    });

    testWidgets('dublikat kartada serverning matni ko\'rsatiladi',
        (tester) async {
      final backend = Backend()
        ..onAdd = (_) => _problem(409, 'Bu karta allaqachon saqlangan');
      await pumpBook(tester, backend);

      await openAddDialog(tester);
      await fillCard(tester);
      await tester.tap(find.byKey(const Key('card-save')));
      await tester.pumpAndSettle();

      // Oyna yopilmaydi: mijoz boshqa karta kiritishi mumkin.
      expect(find.text('Bu karta allaqachon saqlangan'), findsOneWidget);
      expect(find.byKey(const Key('card-save')), findsOneWidget);
    });
  });

  group('o\'chirish', () {
    testWidgets('surib o\'chirilganda qator yo\'qoladi', (tester) async {
      final backend = Backend(cards: [cardRow()]);
      await pumpBook(tester, backend);

      await tester.drag(
        find.text('5614 68** **** 2486'),
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('O\'chirish'));
      await tester.pumpAndSettle();

      expect(backend.deleted, [12]);
      expect(find.text('5614 68** **** 2486'), findsNothing);
      // O'chirgandan keyin bo'sh holat ko'rinadi.
      expect(find.byKey(const Key('card-book-fab')), findsOneWidget);
    });
  });
}
