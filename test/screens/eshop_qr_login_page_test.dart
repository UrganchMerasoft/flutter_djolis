import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/auth_api.dart';
import 'package:flutter_djolis/core/secure_store.dart';
import 'package:flutter_djolis/core/session.dart';
import 'package:flutter_djolis/screens/eshop/eshop_qr_login_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

const _scanned = 'INWENSLOGIN:djolis:Zk3vR8pQx1LmT7cY2uN9aw';

const _tokenJson = '{"accessToken":"a","tokenType":"Bearer",'
    '"refreshToken":"r","accessExpiresInMinutes":15,'
    '"customerId":4410,"customerName":"Clinic A"}';

http.Response _res(String body, [int status = 200]) => http.Response(
      body,
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

class _Harness {
  _Harness(this.requests, this.popped, this.scan);

  final List<http.BaseRequest> requests;
  final List<bool?> popped;

  /// Kamera o'rnida: testning «skanerlandi» tugmasi.
  final void Function(String raw) Function() scan;

  Map<String, dynamic> lastBody() =>
      jsonDecode((requests.last as http.Request).body) as Map<String, dynamic>;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  http.Response Function()? response,
  String tenant = 'djolis',
}) async {
  final requests = <http.BaseRequest>[];
  final popped = <bool?>[];
  void Function(String raw)? onScan;

  final api = AuthApi(makeClient(Session(store: InMemorySecureStore()),
      (req) async {
    requests.add(req);
    return response?.call() ?? _res(_tokenJson);
  }));

  await tester.pumpWidget(localizedApp(
    home: Builder(
      builder: (context) => ElevatedButton(
        onPressed: () async {
          final result = await Navigator.of(context).push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => EshopQrLoginPage(
                api: api,
                tenant: tenant,
                scannerBuilder: (scan) {
                  onScan = scan;
                  return const ColoredBox(color: Colors.black);
                },
              ),
            ),
          );
          popped.add(result);
        },
        child: const Text('och'),
      ),
    ),
  ));
  await tester.tap(find.text('och'));
  await tester.pumpAndSettle();

  return _Harness(requests, popped, () => onScan!);
}

Future<void> _scan(WidgetTester tester, _Harness h, String raw) async {
  h.scan()(raw);
  await tester.pumpAndSettle();
}

String _failure(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('qr-login-failure'))).data!;

void main() {
  testWidgets('ochilganda maslahat matni turadi', (tester) async {
    await _pump(tester);

    expect(find.byKey(const ValueKey('qr-login-hint')), findsOneWidget);
    expect(find.byKey(const ValueKey('qr-login-failure')), findsNothing);
  });

  testWidgets('to\'g\'ri kod: so\'rov ketadi va ekran yopiladi',
      (tester) async {
    final h = await _pump(tester);

    await _scan(tester, h, _scanned);

    expect(h.requests.single.url.path, '/eshop/auth/qr-login');
    expect(h.lastBody(), {'token': _scanned});
    expect(h.popped, [true]);
  });

  testWidgets('to\'lov kodi: alohida matn, so\'rov yo\'q', (tester) async {
    final h = await _pump(tester);

    await _scan(tester, h, 'INWENSPAY:djolis:Vb3xg0yS1QXJ2e1cH8m9zA');

    expect(_failure(tester),
        'Bu to\'lov kodi. Kirish uchun xodimdan boshqa kod so\'rang.');
    expect(h.requests, isEmpty);
  });

  testWidgets('boshqa kompaniya kodi: so\'rov yo\'q', (tester) async {
    final h = await _pump(tester);

    await _scan(tester, h, 'INWENSLOGIN:mois:Zk3vR8pQx1LmT7cY2uN9aw');

    expect(_failure(tester), 'Bu kod boshqa ilova uchun.');
    expect(h.requests, isEmpty);
  });

  testWidgets('begona matn: so\'rov yo\'q', (tester) async {
    final h = await _pump(tester);

    await _scan(tester, h, 'https://djolis.com');

    expect(_failure(tester), 'Bu kirish kodi emas.');
    expect(h.requests, isEmpty);
  });

  testWidgets('`401`: o\'z matnimiz va qayta skanerlash taklifi',
      (tester) async {
    final h = await _pump(
      tester,
      response: () => _res(
        '{"status":401,"errorCode":"ESHOP_QR_LOGIN_INVALID",'
        '"message":"server matni"}',
        401,
      ),
    );

    await _scan(tester, h, _scanned);

    expect(_failure(tester),
        'Kod endi yaroqsiz. Xodimdan yangisini so\'rang.');
    expect(find.byKey(const ValueKey('qr-login-again')), findsOneWidget);
    expect(h.popped, isEmpty);
  });

  testWidgets('deploygacha `404`: «hali yoqilmagan»', (tester) async {
    final h = await _pump(
      tester,
      response: () => _res('{"status":404,"message":"Topilmadi"}', 404),
    );

    await _scan(tester, h, _scanned);

    expect(_failure(tester), 'QR orqali kirish hali yoqilmagan.');
  });

  testWidgets('`400 ESHOP_UNKNOWN_TENANT`: serverning matni, «kod emas» '
      'emas (N17)', (tester) async {
    final h = await _pump(
      tester,
      response: () => _res(
          '{"status":400,"errorCode":"ESHOP_UNKNOWN_TENANT",'
          '"message":"Bunday kompaniya topilmadi.","tenantId":"djolis"}',
          400),
    );

    await _scan(tester, h, _scanned);

    expect(_failure(tester), 'Bunday kompaniya topilmadi.');
  });

  testWidgets('boshqa xatoda serverning matni ko\'rsatiladi', (tester) async {
    final h = await _pump(
      tester,
      response: () => _res(
          '{"status":429,"errorCode":"RATE_LIMITED","message":"Keyinroq urining"}',
          429),
    );

    await _scan(tester, h, _scanned);

    expect(_failure(tester), 'Keyinroq urining');
  });

  testWidgets('«qayta skanerlash» xatoni tozalaydi', (tester) async {
    final h = await _pump(tester);

    await _scan(tester, h, 'salom');
    await tester.tap(find.byKey(const ValueKey('qr-login-again')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('qr-login-failure')), findsNothing);
    expect(find.byKey(const ValueKey('qr-login-hint')), findsOneWidget);
  });

  testWidgets('bitta kod ishlanayotganda ikkinchisi e\'tiborsiz qoladi',
      (tester) async {
    // Kamera soniyasiga o'nlab marta o'qiydi: har biri so'rov yubormasligi
    // kerak.
    final h = await _pump(tester);

    h.scan()(_scanned);
    h.scan()(_scanned);
    await tester.pumpAndSettle();

    expect(h.requests, hasLength(1));
  });
}
