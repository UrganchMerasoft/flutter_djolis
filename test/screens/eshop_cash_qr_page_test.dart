import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/cash_payment_qr_api.dart';
import 'package:flutter_djolis/models/cash_payment_qr.dart';
import 'package:flutter_djolis/screens/eshop/eshop_cash_qr_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, Object?> _created({
  int id = 41,
  int secondsLeft = 120,
  String payload = 'INWENSPAY:men:Vb3xg0yS1QXJ2e1cH8m9zA',
  num totalAmount = 96.08,
  String currencyId = 'USD',
}) =>
    {
      'id': id,
      'reference': 'QR-000041',
      'status': 'PENDING',
      'qrPayload': payload,
      'shareText': 'Naqd to\'lov: Baraka savdo',
      'customerName': 'Baraka savdo',
      'secondsLeft': secondsLeft,
      'currencyId': currencyId,
      'totalReceived': 100,
      'totalChange': 3.92,
      'totalAmount': totalAmount,
      'lines': const [],
    };

Map<String, Object?> _status(
  String status, {
  int? secondsLeft,
  String? receipt,
  String? rep,
  String? courier,
  String? invoice,
  num totalAmount = 96.08,
}) =>
    {
      'id': 41,
      'status': status,
      'currencyId': 'USD',
      'totalAmount': totalAmount,
      if (secondsLeft != null) 'secondsLeft': secondsLeft,
      if (receipt != null) 'cashTenderNumber': receipt,
      if (rep != null) 'salesRepName': rep,
      if (courier != null) 'deliverName': courier,
      if (invoice != null) 'mixedInvoiceNumber': invoice,
      'qrPayload': null,
      'shareText': null,
      'lines': const [],
    };

const _config = CashQrConfig(
  enabled: true,
  mode: 'OPTIONAL',
  debtCurrencyId: 'USD',
  currencies: ['USD', 'UZS'],
  rate: 12750,
  ttlSeconds: 120,
);

class _Harness {
  _Harness(this.requests, this.paid);

  final List<http.BaseRequest> requests;
  final List<bool> paid;

  Map<String, dynamic> bodyOf(http.BaseRequest r) =>
      jsonDecode((r as http.Request).body) as Map<String, dynamic>;

  http.BaseRequest get lastCreate =>
      requests.lastWhere((r) => r.method == 'POST' && !r.url.path.endsWith('/cancel'));
}

Future<_Harness> _pump(
  WidgetTester tester, {
  CashQrConfig config = _config,
  Map<String, Object?>? createResponse,
  int createStatus = 201,
  Map<String, Object?> Function()? statusResponse,
  Map<String, Object?>? cancelResponse,
  int? mixedInvoiceId,
  /// So'rov tanasiga qarab javob beradi — hujjat rad etilishini sinash
  /// uchun (§9.6, 2026-11-10).
  (Map<String, Object?>, int) Function(Map<String, dynamic> body)?
      createResponseFor,
}) async {
  final requests = <http.BaseRequest>[];
  final paid = <bool>[];

  final api = CashPaymentQrApi(makeClient(await loggedInSession(), (req) async {
    requests.add(req);
    if (req.method == 'POST' && req.url.path.endsWith('/cancel')) {
      return _json(cancelResponse ?? _status('CANCELLED'));
    }
    if (req.method == 'POST') {
      if (createResponseFor != null) {
        final body =
            jsonDecode((req as http.Request).body) as Map<String, dynamic>;
        final (payload, status) = createResponseFor(body);
        return _json(payload, status);
      }
      return _json(createResponse ?? _created(), createStatus);
    }
    return _json(statusResponse?.call() ?? _status('PENDING', secondsLeft: 100));
  }));

  await tester.pumpWidget(localizedApp(
    home: EshopCashQrPage(
      config: config,
      api: api,
      mixedInvoiceId: mixedInvoiceId,
      onPaid: (_) => paid.add(true),
    ),
  ));
  await tester.pump();

  return _Harness(requests, paid);
}

/// Taymerlar tugashi uchun: widget yo'q qilinadi.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

Future<void> _enter(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(ValueKey(key)), text);
  await tester.pump();
}

/// Xato bloki ro'yxatning oxirida — kichik ekranda u ko'rinmay qolishi
/// mumkin, shuning uchun avval suriladi.
Future<String> _failureText(WidgetTester tester) async {
  // `scrollUntilVisible` bu yerda ishlamaydi: har bir `TextField` ichida
  // ham `Scrollable` bor, u esa bittasini kutadi.
  await tester.drag(find.byType(ListView), const Offset(0, -400));
  await tester.pump();
  return tester.widget<Text>(find.byKey(const ValueKey('cashqr-failure'))).data!;
}

Future<void> _tapCreate(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('cashqr-create')));
  await tester.pump();
  await tester.pump();
}

void main() {
  group('forma', () {
    testWidgets('har valyutaga bitta qator va bitta qaytim qatori',
        (tester) async {
      await _pump(tester);

      expect(find.byKey(const ValueKey('cashqr-received-USD')), findsOneWidget);
      expect(find.byKey(const ValueKey('cashqr-received-UZS')), findsOneWidget);
      expect(find.byKey(const ValueKey('cashqr-change')), findsOneWidget);
    });

    testWidgets('summa yozilmaguncha tugma o\'chiq', (tester) async {
      await _pump(tester);

      final button = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('cashqr-create')));
      expect(button.onPressed, isNull);

      await _enter(tester, 'cashqr-received-USD', '100');

      final after = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('cashqr-create')));
      expect(after.onPressed, isNotNull);
    });

    testWidgets('yolg\'iz qaytim — to\'lov emas, tugma yonmaydi',
        (tester) async {
      await _pump(tester);

      await _enter(tester, 'cashqr-change', '50000');

      final button = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('cashqr-create')));
      expect(button.onPressed, isNull);
    });

    testWidgets('`REQUIRED` da maslahat matni chiqadi', (tester) async {
      await _pump(tester,
          config: const CashQrConfig(
            enabled: true,
            mode: 'REQUIRED',
            debtCurrencyId: 'USD',
            currencies: ['USD', 'UZS'],
          ));

      expect(find.byKey(const ValueKey('cashqr-required-hint')), findsOneWidget);
    });

    testWidgets('`OPTIONAL` da maslahat matni yo\'q', (tester) async {
      await _pump(tester);

      expect(find.byKey(const ValueKey('cashqr-required-hint')), findsNothing);
    });

    testWidgets('kurs kelsa taxminiy jami chiziladi', (tester) async {
      await _pump(tester);

      await _enter(tester, 'cashqr-received-USD', '100');
      await _enter(tester, 'cashqr-change', '50000');

      // 100 − 50 000/12 750 = 96.08
      expect(
        find.textContaining('96,08'),
        findsOneWidget,
        reason: 'taxminiy jami kurs bo\'yicha hisoblanadi',
      );
    });

    testWidgets('kurs kelmasa jami umuman chizilmaydi — kurs o\'ylab topilmaydi',
        (tester) async {
      await _pump(tester,
          config: const CashQrConfig(
            enabled: true,
            debtCurrencyId: 'USD',
            currencies: ['USD', 'UZS'],
          ));

      await _enter(tester, 'cashqr-received-USD', '100');

      expect(find.byKey(const ValueKey('cashqr-approx-total')), findsNothing);
    });

    testWidgets('terilgan summa mingliklarga ajratiladi', (tester) async {
      // Mijozning shikoyati (2026-11-12): «1000000» ajratgichsiz turardi va
      // nolni sanab chiqishga to'g'ri kelardi.
      await _pump(tester);

      await _enter(tester, 'cashqr-received-UZS', '1000000');

      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('cashqr-received-UZS')))
            .controller!
            .text,
        '1\u00A0000\u00A0000',
      );
    });

    testWidgets('ajratgichli matn serverga toza son bo\'lib ketadi',
        (tester) async {
      final h = await _pump(tester);

      await _enter(tester, 'cashqr-received-UZS', '1000000');
      await _tapCreate(tester);

      expect(h.bodyOf(h.lastCreate)['lines'], [
        {'currencyId': 'UZS', 'sign': 1, 'amount': 1000000.0},
      ]);

      await _close(tester);
    });

    testWidgets('taxminiy jami ajratgichli summadan hisoblanadi',
        (tester) async {
      await _pump(tester);

      await _enter(tester, 'cashqr-received-UZS', '1275000');

      // 1 275 000 / 12 750 = 100.
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('cashqr-approx-total')))
            .data,
        contains('100'),
      );
    });

    testWidgets('qaytim `-1` belgisi bilan yuboriladi', (tester) async {
      final h = await _pump(tester);

      await _enter(tester, 'cashqr-received-USD', '100');
      await _enter(tester, 'cashqr-change', '50000');
      await _tapCreate(tester);

      expect(h.bodyOf(h.lastCreate)['lines'], [
        {'currencyId': 'USD', 'sign': 1, 'amount': 100.0},
        {'currencyId': 'UZS', 'sign': -1, 'amount': 50000.0},
      ]);

      await _close(tester);
    });
  });

  group('QR', () {
    testWidgets('yaratilgach kod, jami va sanoq ko\'rinadi', (tester) async {
      await _pump(tester);

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);

      expect(find.byKey(const ValueKey('cashqr-image')), findsOneWidget);
      expect(find.byKey(const ValueKey('cashqr-share')), findsOneWidget);
      // `USD` ekranda chizilmaydi (egasining qarori, 2026-11-07).
      expect(find.text('96,08'), findsOneWidget);
      expect(find.textContaining('2:00'), findsOneWidget);

      await _close(tester);
    });

    testWidgets('sanoq har soniyada kamayadi', (tester) async {
      await _pump(tester);

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(find.textContaining('1:59'), findsOneWidget);

      await _close(tester);
    });

    testWidgets('agent skanerlasa «to\'landi» va qayta yuklash chaqiriladi',
        (tester) async {
      var status = _status('PENDING', secondsLeft: 100);
      final h = await _pump(tester, statusResponse: () => status);

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);

      status = _status('REDEEMED', receipt: 'KO-1021', rep: 'Aziz');
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();

      expect(find.byKey(const ValueKey('cashqr-paid-title')), findsOneWidget);
      expect(find.textContaining('KO-1021'), findsOneWidget);
      expect(find.textContaining('Aziz'), findsOneWidget);
      expect(h.paid, hasLength(1));

      await _close(tester);
    });

    testWidgets('to\'langach so\'rash to\'xtaydi', (tester) async {
      var status = _status('REDEEMED', receipt: 'KO-1021');
      final h = await _pump(tester, statusResponse: () => status);

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();

      final afterPaid = h.requests.length;
      await tester.pump(const Duration(seconds: 9));
      await tester.pump();

      expect(h.requests.length, afterPaid,
          reason: 'yakuniy holatdan keyin yangi so\'rov bo\'lmaydi');

      await _close(tester);
    });

    testWidgets('vaqt tugasa «yangi kod» taklif qilinadi', (tester) async {
      await _pump(
        tester,
        createResponse: _created(secondsLeft: 2),
        statusResponse: () => _status('EXPIRED'),
      );

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();

      expect(find.byKey(const ValueKey('cashqr-closed-title')), findsOneWidget);
      expect(find.byKey(const ValueKey('cashqr-again')), findsOneWidget);

      await _close(tester);
    });

    testWidgets('«yangi kod» formaga qaytaradi', (tester) async {
      await _pump(
        tester,
        createResponse: _created(secondsLeft: 2),
        statusResponse: () => _status('EXPIRED'),
      );

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('cashqr-again')));
      await tester.pump();

      expect(find.byKey(const ValueKey('cashqr-create')), findsOneWidget);
      // Yozilgan summa joyida qoladi: «yangi kod» — o'sha qatorlar bilan.
      expect(find.text('100'), findsOneWidget);

      await _close(tester);
    });

    testWidgets('bekor qilish tasdiq so\'raydi va kodni yopadi', (tester) async {
      await _pump(tester);

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);
      await tester.tap(find.byKey(const ValueKey('cashqr-cancel')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('cashqr-cancel-yes')));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const ValueKey('cashqr-closed-title')), findsOneWidget);

      await _close(tester);
    });

    testWidgets('tasdiqlanmasa kod joyida qoladi', (tester) async {
      final h = await _pump(tester);

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);
      final before = h.requests.length;
      await tester.tap(find.byKey(const ValueKey('cashqr-cancel')));
      await tester.pump();
      await tester.tap(find.text('Yo\'q'));
      await tester.pump();

      expect(find.byKey(const ValueKey('cashqr-image')), findsOneWidget);
      expect(h.requests.length, before);

      await _close(tester);
    });
  });

  group('xatolar', () {
    testWidgets('`CASH_QR_OFF` dan keyin qayta urinish taklif qilinmaydi',
        (tester) async {
      await _pump(
        tester,
        createStatus: 409,
        createResponse: const {
          'status': 409,
          'errorCode': 'DOC_BUSINESS_VIOLATION',
          'businessRule': 'CASH_QR_OFF',
          'message': 'Hozir ishlamaydi',
        },
      );

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);

      expect(await _failureText(tester), 'Hozir ishlamaydi');
      final button = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('cashqr-create')));
      expect(button.onPressed, isNull);
    });

    testWidgets('boshqa `409` da serverning matni chiqadi, tugma yonadi',
        (tester) async {
      await _pump(
        tester,
        createStatus: 409,
        createResponse: const {
          'status': 409,
          'errorCode': 'DOC_BUSINESS_VIOLATION',
          'businessRule': 'CASH_TENDER_TOTAL_NOT_POSITIVE',
          'message': 'Qaytim berilgan puldan katta',
        },
      );

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);

      expect(await _failureText(tester), 'Qaytim berilgan puldan katta');
      final button = tester.widget<ElevatedButton>(
          find.byKey(const ValueKey('cashqr-create')));
      expect(button.onPressed, isNotNull);
    });

    testWidgets('holat so\'rovi yiqilsa QR ekranda qoladi', (tester) async {
      await _pump(tester, statusResponse: () => throw Exception('tarmoq'));

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();

      expect(find.byKey(const ValueKey('cashqr-image')), findsOneWidget);
      expect(find.byKey(const ValueKey('cashqr-failure')), findsNothing);

      await _close(tester);
    });
  });

  group('kuryer va hujjat (§9.6, 2026-11-10)', () {
    testWidgets('kuryer skanerlasa uning nomi chiqadi', (tester) async {
      var status = _status('PENDING', secondsLeft: 100);
      await _pump(tester, statusResponse: () => status);

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);
      status = _status('REDEEMED',
          receipt: 'KO-1021', courier: 'Sardor', invoice: 'MI-004410');
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();

      expect(
        tester.widget<Text>(find.byKey(const ValueKey('cashqr-taken-by'))).data,
        contains('Sardor'),
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('cashqr-invoice'))).data,
        contains('MI-004410'),
      );

      await _close(tester);
    });

    testWidgets('kuryer yo\'q bo\'lsa agent nomi qoladi', (tester) async {
      var status = _status('PENDING', secondsLeft: 100);
      await _pump(tester, statusResponse: () => status);

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);
      status = _status('REDEEMED', receipt: 'KO-1021', rep: 'Aziz');
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();

      expect(
        tester.widget<Text>(find.byKey(const ValueKey('cashqr-taken-by'))).data,
        contains('Aziz'),
      );
      // Hujjat kelmasa — qator umuman chizilmaydi.
      expect(find.byKey(const ValueKey('cashqr-invoice')), findsNothing);

      await _close(tester);
    });

    testWidgets('ikkalasi ham yo\'q: ofis kassiri — hech narsa chizilmaydi',
        (tester) async {
      var status = _status('PENDING', secondsLeft: 100);
      await _pump(tester, statusResponse: () => status);

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);
      status = _status('REDEEMED', receipt: 'KO-1021');
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();

      expect(find.byKey(const ValueKey('cashqr-paid-title')), findsOneWidget);
      expect(find.byKey(const ValueKey('cashqr-taken-by')), findsNothing);

      await _close(tester);
    });

    testWidgets('hujjat id yuboriladi', (tester) async {
      final h = await _pump(tester, mixedInvoiceId: 4410);

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);

      expect(h.bodyOf(h.lastCreate)['mixedInvoiceId'], 4410);

      await _close(tester);
    });

    testWidgets('server hujjatni rad etsa — hujjatsiz qayta yuboriladi',
        (tester) async {
      // `409 CASH_QR_INVOICE_NOT_FOUND`: hujjat faqat havola, usiz ham
      // to'lov o'tadi.
      var rejected = false;
      final h = await _pump(
        tester,
        mixedInvoiceId: 999,
        createResponseFor: (body) {
          if (!rejected && body.containsKey('mixedInvoiceId')) {
            rejected = true;
            return (const {
              'status': 409,
              'errorCode': 'DOC_BUSINESS_VIOLATION',
              'businessRule': 'CASH_QR_INVOICE_NOT_FOUND',
              'message': 'server matni',
            }, 409);
          }
          return (_created(), 201);
        },
      );

      await _enter(tester, 'cashqr-received-USD', '100');
      await _tapCreate(tester);

      expect(await _failureText(tester),
          'Bu hujjat sizniki emas. Hujjatsiz to\'lashingiz mumkin.');

      await _tapCreate(tester);

      expect(h.bodyOf(h.lastCreate).containsKey('mixedInvoiceId'), isFalse);
      expect(find.byKey(const ValueKey('cashqr-image')), findsOneWidget);

      await _close(tester);
    });
  });
}
