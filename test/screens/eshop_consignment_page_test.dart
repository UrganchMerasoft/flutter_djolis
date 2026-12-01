import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/consignment_api.dart';
import 'package:flutter_djolis/models/consignment.dart';
import 'package:flutter_djolis/screens/eshop/eshop_consignment_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, Object?> _row({
  int id = 4120,
  String direction = 'IN',
  String status = 'DISPATCHED',
  bool canConfirm = true,
  String? confirmedAt,
}) =>
    {
      'id': id,
      'transferNumber': 'TRN-00$id',
      'direction': direction,
      'status': status,
      'transferDate': '2026-11-07',
      'storeName': 'Konsignatsiya — Chilonzor',
      'storeAddress': 'Chilonzor 12',
      'lineCount': 2,
      'totalQty': 120.0,
      'driverName': 'Bekzod',
      'vehicle': '01A123BC',
      'customerConfirmedAt': confirmedAt,
      'canConfirm': canConfirm,
    };

Map<String, Object?> _page(List<Object> rows) => {
      'page': 0,
      'size': 20,
      'totalElements': rows.length,
      'content': rows,
    };

Map<String, Object?> _detail({
  String status = 'DISPATCHED',
  bool canConfirm = true,
  String? confirmedAt,
  String? myNote,
}) =>
    {
      'head': _row(
          status: status, canConfirm: canConfirm, confirmedAt: confirmedAt),
      'notes': '2 ta quti, siniluvchan',
      'customerConfirmNote': myNote,
      'lines': [
        {
          'productId': 1204,
          'productName': 'Shampun 400 ml',
          'productCode': 'SH-400',
          'qty': 24.0,
          'uomName': 'dona',
        },
        {
          'productId': 1560,
          'productName': 'Sovun 90 g',
          'productCode': 'SV-90',
          'qty': 96.0,
          'uomName': 'dona',
          'batchNo': 'L2409',
        },
      ],
    };

class _Harness {
  _Harness(this.requests);

  final List<http.BaseRequest> requests;

  Map<String, dynamic> lastBody() => jsonDecode(
      (requests.lastWhere((r) => r.method == 'POST') as http.Request).body)
      as Map<String, dynamic>;
}

Future<_Harness> _pumpList(
  WidgetTester tester, {
  List<Object>? rows,
  ConsignmentConfig config = const ConsignmentConfig(enabled: true),
  Map<String, Object?> Function()? detail,
  http.Response Function()? confirmResponse,
}) async {
  final requests = <http.BaseRequest>[];
  final api = ConsignmentApi(makeClient(await loggedInSession(), (req) async {
    requests.add(req);
    if (req.url.path.endsWith('/confirm')) {
      return confirmResponse?.call() ?? _json(detail?.call() ?? _detail());
    }
    if (RegExp(r'/transfers/\d+$').hasMatch(req.url.path)) {
      return _json(detail?.call() ?? _detail());
    }
    return _json(_page(rows ?? [_row()]));
  }));

  await tester.pumpWidget(localizedApp(
    home: EshopConsignmentPage(api: api, config: config),
  ));
  await tester.pumpAndSettle();
  return _Harness(requests);
}

void main() {
  group('ro\'yxat', () {
    testWidgets('kutayotgan yetkazma chiziladi', (tester) async {
      await _pumpList(tester);

      expect(find.byKey(const ValueKey('cons-row-4120')), findsOneWidget);
      expect(find.text('TRN-004120'), findsOneWidget);
      expect(find.text('Konsignatsiya — Chilonzor'), findsOneWidget);
      expect(find.text('Tasdiqlang'), findsOneWidget);
    });

    testWidgets('bo\'sh ro\'yxat — tushuntirish matni', (tester) async {
      await _pumpList(tester, rows: <Object>[]);

      expect(find.text('Tasdiqlashingizni kutayotgan yetkazma yo\'q.'),
          findsOneWidget);
    });

    testWidgets('«Hammasi» ga o\'tilsa `scope=all` so\'raladi', (tester) async {
      final h = await _pumpList(tester);

      await tester.tap(find.byKey(const ValueKey('cons-scope-all')));
      await tester.pumpAndSettle();

      expect(h.requests.last.url.queryParameters['scope'], 'all');
    });

    testWidgets('qaytarib olish qatori boshqacha belgilanadi', (tester) async {
      // `OUT` — kompaniya tovarni qaytarib olyapti; tasdiqlanmaydi.
      await _pumpList(tester, rows: [
        _row(direction: 'OUT', canConfirm: false),
      ]);

      expect(find.text('Qaytarib olinmoqda'), findsOneWidget);
      expect(find.text('Tasdiqlang'), findsNothing);
    });

    testWidgets('qabul qilingan yetkazma holati bilan ko\'rinadi',
        (tester) async {
      await _pumpList(tester, rows: [
        _row(status: 'RECEIVED', canConfirm: false, confirmedAt: '2026-11-08T10:00:00'),
      ]);

      expect(find.text('Qabul qilindi'), findsOneWidget);
    });

    testWidgets('noma\'lum status o\'zgarishsiz chiziladi', (tester) async {
      await _pumpList(tester, rows: [
        _row(status: 'QANDAYDIR', canConfirm: false),
      ]);

      expect(find.text('QANDAYDIR'), findsOneWidget);
    });
  });

  group('detal', () {
    Future<_Harness> openDetail(
      WidgetTester tester, {
      Map<String, Object?> Function()? detail,
      ConsignmentConfig config = const ConsignmentConfig(enabled: true),
      http.Response Function()? confirmResponse,
    }) async {
      final h = await _pumpList(
        tester,
        detail: detail,
        config: config,
        confirmResponse: confirmResponse,
      );
      await tester.tap(find.byKey(const ValueKey('cons-row-4120')));
      await tester.pumpAndSettle();
      return h;
    }

    testWidgets('qatorlar miqdor bilan, narxsiz chiziladi', (tester) async {
      await openDetail(tester);

      expect(find.byKey(const ValueKey('cons-detail-number')), findsOneWidget);
      expect(find.text('Shampun 400 ml'), findsOneWidget);
      expect(find.text('24 dona'), findsOneWidget);
      expect(find.text('96 dona'), findsOneWidget);
      // Partiya raqami kod bilan birga.
      expect(find.text('SV-90 · L2409'), findsOneWidget);
      // Konsignatsiyada pul yo'q: hech qayerda valyuta kodi chiqmasin.
      expect(find.textContaining('UZS'), findsNothing);
      expect(find.textContaining('USD'), findsNothing);
    });

    testWidgets('kompaniya izohi ko\'rinadi', (tester) async {
      await openDetail(tester);

      expect(find.text('2 ta quti, siniluvchan'), findsOneWidget);
    });

    testWidgets('`canConfirm: false` da tugma yo\'q', (tester) async {
      await openDetail(
        tester,
        detail: () => _detail(status: 'RECEIVED', canConfirm: false),
      );

      expect(find.byKey(const ValueKey('cons-confirm')), findsNothing);
    });

    testWidgets('`REQUIRED` da maslahat matni chiqadi', (tester) async {
      await openDetail(
        tester,
        config: const ConsignmentConfig(enabled: true, mode: 'REQUIRED'),
      );

      expect(find.byKey(const ValueKey('cons-required-hint')), findsOneWidget);
    });

    testWidgets('`OPTIONAL` da maslahat matni yo\'q', (tester) async {
      await openDetail(tester);

      expect(find.byKey(const ValueKey('cons-required-hint')), findsNothing);
    });
  });

  group('tasdiqlash', () {
    Future<_Harness> confirmFlow(
      WidgetTester tester, {
      http.Response Function()? confirmResponse,
      Map<String, Object?> Function()? detail,
    }) async {
      final requests = <http.BaseRequest>[];
      var confirmed = false;
      final api = ConsignmentApi(makeClient(await loggedInSession(), (req) async {
        requests.add(req);
        if (req.url.path.endsWith('/confirm')) {
          confirmed = true;
          return confirmResponse?.call() ??
              _json(_detail(
                status: 'RECEIVED',
                canConfirm: false,
                confirmedAt: '2026-11-09T10:00:00',
                myNote: 'Bitta quti shikastlangan',
              ));
        }
        if (RegExp(r'/transfers/\d+$').hasMatch(req.url.path)) {
          return _json(detail?.call() ??
              (confirmed
                  ? _detail(status: 'RECEIVED', canConfirm: false)
                  : _detail()));
        }
        return _json(_page([_row()]));
      }));

      await tester.pumpWidget(localizedApp(
        home: EshopConsignmentPage(api: api),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cons-row-4120')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cons-confirm')));
      await tester.pumpAndSettle();
      return _Harness(requests);
    }

    testWidgets('tasdiqlagach qator qabul qilingan bo\'ladi', (tester) async {
      final h = await confirmFlow(tester);

      await tester.tap(find.byKey(const ValueKey('cons-confirm-send')));
      await tester.pumpAndSettle();

      expect(h.requests.last.url.path, '/eshop/consignment/transfers/4120/confirm');
      expect(find.byKey(const ValueKey('cons-confirm')), findsNothing);
      expect(find.textContaining('Tasdiqlangan'), findsOneWidget);
    });

    testWidgets('izoh yozilsa tanaga tushadi', (tester) async {
      final h = await confirmFlow(tester);

      await tester.enterText(
          find.byKey(const ValueKey('cons-note')), 'Bitta quti shikastlangan');
      await tester.tap(find.byKey(const ValueKey('cons-confirm-send')));
      await tester.pumpAndSettle();

      expect(h.lastBody()['note'], 'Bitta quti shikastlangan');
      // Sana har doim yuboriladi — oyna uni bugun bilan to'ldiradi.
      expect(h.lastBody()['receiveDate'], isA<String>());
    });

    testWidgets('`TRANSFER_NOT_CONFIRMABLE` — o\'z matnimiz va qayta o\'qish',
        (tester) async {
      await confirmFlow(
        tester,
        confirmResponse: () => _json({
          'status': 409,
          'errorCode': 'DOC_BUSINESS_VIOLATION',
          'businessRule': 'TRANSFER_NOT_CONFIRMABLE',
          'message': 'server matni',
        }, 409),
      );

      await tester.tap(find.byKey(const ValueKey('cons-confirm-send')));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(const ValueKey('cons-failure'))).data,
        'Bu yetkazmani endi tasdiqlab bo\'lmaydi. Holati yangilandi.',
      );
      // Holat serverdan qayta o'qildi: tugma yo'qoldi.
      expect(find.byKey(const ValueKey('cons-confirm')), findsNothing);
    });

    testWidgets('`RECEIVE_DATE_INVALID` — sana haqida aytiladi',
        (tester) async {
      await confirmFlow(
        tester,
        confirmResponse: () => _json({
          'status': 409,
          'errorCode': 'DOC_BUSINESS_VIOLATION',
          'businessRule': 'RECEIVE_DATE_INVALID',
          'message': 'server matni',
        }, 409),
      );

      await tester.tap(find.byKey(const ValueKey('cons-confirm-send')));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(const ValueKey('cons-failure'))).data,
        contains('jo\'natilgan kun'),
      );
      // Bu xato tuzatiladigan: tugma joyida qoladi.
      expect(find.byKey(const ValueKey('cons-confirm')), findsOneWidget);
    });

    testWidgets('noma\'lum `409` da serverning matni ko\'rsatiladi',
        (tester) async {
      await confirmFlow(
        tester,
        confirmResponse: () => _json({
          'status': 409,
          'errorCode': 'DOC_BUSINESS_VIOLATION',
          'businessRule': 'BOSHQA_QOIDA',
          'message': 'Server nimadir dedi',
        }, 409),
      );

      await tester.tap(find.byKey(const ValueKey('cons-confirm-send')));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(const ValueKey('cons-failure'))).data,
        'Server nimadir dedi',
      );
    });
  });
}
