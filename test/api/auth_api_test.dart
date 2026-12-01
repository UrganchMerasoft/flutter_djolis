import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_djolis/api/auth_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_djolis/core/secure_store.dart';
import 'package:flutter_djolis/core/session.dart';
import 'package:flutter_djolis/models/token_response.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/api_client_helpers.dart';

const _tokenJson = '{"accessToken":"a2","refreshToken":"r2","accessExpiresInMinutes":15,'
    '"customerId":4410,"customerName":"Clinic A"}';

const _companyJson = '{"name":"Djolisman","address":"Toshkent","loginMethods":["PASSWORD"]}';

/// `logout` serverga "yuborib-qo'yadi": so'rov ketishini kutish uchun.
Future<http.Request> _logoutRequest(Completer<http.Request> seen) =>
    seen.future.timeout(const Duration(seconds: 2));

/// `clear()` istisno tashlaydigan sessiya.
class _ThrowingClearSession extends Session {
  _ThrowingClearSession() : super(store: InMemorySecureStore());

  @override
  Future<void> clear({String? expectedRefreshToken, String? endedNotice}) async {
    await super.clear(
        expectedRefreshToken: expectedRefreshToken, endedNotice: endedNotice);
    throw StateError('clear failed');
  }
}

void main() {
  group('company', () {
    test('GET /eshop/auth/company, sessiya kirgan bo\'lsa ham tokensiz', () async {
      late http.BaseRequest seen;
      final session = await loggedInSession(access: 'eski');
      final api = AuthApi(makeClient(session, (req) async {
        seen = req;
        return http.Response(_companyJson, 200);
      }));

      final company = await api.company();

      expect(company.name, 'Djolisman');
      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/auth/company');
      expect(seen.headers.containsKey('Authorization'), isFalse);
    });

    test('sessiyasiz (login oldidan) tenant standart `djolis`', () async {
      late http.BaseRequest seen;
      final api = AuthApi(makeClient(Session(store: InMemorySecureStore()), (req) async {
        seen = req;
        return http.Response(_companyJson, 200);
      }));

      await api.company();

      expect(seen.headers['X-Tenant-ID'], 'djolis');
    });

    test('aniq tenant berilsa, o\'sha ketadi', () async {
      late http.BaseRequest seen;
      final api = AuthApi(makeClient(Session(store: InMemorySecureStore()), (req) async {
        seen = req;
        return http.Response(_companyJson, 200);
      }));

      await api.company(tenant: 'dubai');

      expect(seen.headers['X-Tenant-ID'], 'dubai');
    });

    test('bo\'sh tenant (ApiConfig.tenantDubai hali \'\'): bo\'sh header ketmaydi', () async {
      var calls = 0;
      final api = AuthApi(makeClient(Session(store: InMemorySecureStore()), (req) async {
        calls++;
        return http.Response(_companyJson, 200);
      }));

      await expectLater(api.company(tenant: ''), throwsA(isA<ArgumentError>()));

      expect(calls, 0);
    });

    test('ildizi massiv bo\'lgan 200 xom TypeError emas, ApiException', () async {
      final api = AuthApi(makeClient(
        Session(store: InMemorySecureStore()),
        (req) async => http.Response('[]', 200),
      ));

      await expectLater(
        api.company(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('login', () {
    test('telefonni normalizatsiya qilib yuboradi va sessiyani saqlaydi', () async {
      late http.Request seen;
      final session = Session(store: InMemorySecureStore());
      final api = AuthApi(makeClient(session, (req) async {
        seen = req;
        return http.Response(_tokenJson, 200);
      }));

      await api.login(phone: '+998 90 123-45-67', password: '4821', tenant: 'djolis');

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/auth/login');
      expect(jsonDecode(seen.body), {'login': '+998901234567', 'password': '4821'});
      expect(session.customerId, 4410);
      expect(session.isLoggedIn, isTrue);
      expect(session.tenant, 'djolis');
      expect(session.accessToken, 'a2');
      expect(session.refreshToken, 'r2');
      expect(session.customerName, 'Clinic A');
    });

    test('so\'rovning o\'zi berilgan tenant bilan ketadi, sessiyadagi bilan emas', () async {
      late http.BaseRequest seen;
      final session = await loggedInSession(tenant: 'eski-tenant');
      final api = AuthApi(makeClient(session, (req) async {
        seen = req;
        return http.Response(_tokenJson, 200);
      }));

      await api.login(phone: '+971501234567', password: 'p', tenant: 'dubai');

      expect(seen.headers['X-Tenant-ID'], 'dubai');
      expect(seen.headers.containsKey('Authorization'), isFalse);
      expect(session.tenant, 'dubai');
    });

    test('noto\'g\'ri parol 401: refresh urinilmaydi, mavjud sessiya tegilmaydi', () async {
      var calls = 0;
      final session = await loggedInSession(refresh: 'r1');
      final api = AuthApi(makeClient(session, (req) async {
        calls++;
        return http.Response('{"status":401,"message":"Telefon yoki parol xato"}', 401);
      }));

      await expectLater(
        api.login(phone: '+998901234567', password: 'xato', tenant: 'djolis'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)),
      );

      expect(calls, 1);
      expect(session.refreshToken, 'r1');
      expect(session.isLoggedIn, isTrue);
    });

    test('tokeni bo\'sh 200 ApiException; sessiya almashmaydi', () async {
      final session = await loggedInSession(refresh: 'r1');
      final api = AuthApi(makeClient(
        session,
        (req) async => http.Response('{"accessToken":"","refreshToken":""}', 200),
      ));

      await expectLater(
        api.login(phone: '+998901234567', password: 'p', tenant: 'djolis'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );

      expect(session.refreshToken, 'r1');
    });

    test('ildizi massiv bo\'lgan 200 ApiException', () async {
      final api = AuthApi(makeClient(
        Session(store: InMemorySecureStore()),
        (req) async => http.Response('[]', 200),
      ));

      await expectLater(
        api.login(phone: '+998901234567', password: 'p', tenant: 'djolis'),
        throwsA(isA<ApiException>()),
      );
    });

    test('bo\'sh tenant: so\'rov umuman ketmaydi', () async {
      var calls = 0;
      final session = Session(store: InMemorySecureStore());
      final api = AuthApi(makeClient(session, (req) async {
        calls++;
        return http.Response(_tokenJson, 200);
      }));

      await expectLater(
        api.login(phone: '+998901234567', password: 'p', tenant: ' '),
        throwsA(isA<ArgumentError>()),
      );

      expect(calls, 0);
      expect(session.isLoggedIn, isFalse);
    });

    for (final bad in const ['', 'abc', '+', '  ']) {
      test('yaroqsiz telefon ("$bad"): so\'rov ketmaydi (urinish limitidan bittasi yonmasin)',
          () async {
        var calls = 0;
        final api = AuthApi(makeClient(Session(store: InMemorySecureStore()), (req) async {
          calls++;
          return http.Response(_tokenJson, 200);
        }));

        await expectLater(
          api.login(phone: bad, password: 'p', tenant: 'djolis'),
          throwsA(isA<ArgumentError>()),
        );

        expect(calls, 0);
      });
    }

    test('parol xato bo\'lsa istisnoda ham parol aks-sadosi yo\'q', () async {
      final api = AuthApi(makeClient(
        Session(store: InMemorySecureStore()),
        (req) async => http.Response(
            '{"status":401,"message":"Telefon yoki parol xato","detail":"password=S3cretPwd"}',
            401),
      ));

      await expectLater(
        api.login(phone: '+998901234567', password: 'S3cretPwd', tenant: 'djolis'),
        throwsA(isA<ApiException>()
            .having((e) => e.toString(), 'toString', isNot(contains('S3cretPwd')))
            .having((e) => e.message, 'message', 'Telefon yoki parol xato')),
      );
    });

    test('parol logga tushmaydi (server uni qaytarsa ham)', () async {
      final logs = <String>[];
      final api = AuthApi(makeClient(
        Session(store: InMemorySecureStore()),
        (req) async => http.Response(
            '{"status":401,"message":"xato","detail":"login=+998901234567 password=S3cretPwd"}',
            401),
        logs: logs,
      ));

      await expectLater(
        api.login(phone: '+998901234567', password: 'S3cretPwd', tenant: 'djolis'),
        throwsA(isA<ApiException>()),
      );

      expect(logs, isNotEmpty);
      expect(logs.join('\n'), isNot(contains('S3cretPwd')));
    });
  });

  group('logout', () {
    test('serverga refresh token bilan, sessiyaning tenantida va tokensiz yuboradi', () async {
      final seen = Completer<http.Request>();
      final session = await loggedInSession(access: 'acc', refresh: 'r1', tenant: 'dubai');
      final api = AuthApi(makeClient(session, (req) async {
        seen.complete(req);
        return http.Response('', 204);
      }));

      await api.logout();
      final req = await _logoutRequest(seen);

      expect(req.method, 'POST');
      expect(req.url.path, '/eshop/auth/logout');
      expect(jsonDecode(req.body), {'refreshToken': 'r1'});
      // `clear()` tenantni o'chirgan; so'rov baribir sessiyaning tenantida ketishi shart,
      // aks holda boshqa kompaniya serveri tokenni bekor qila olmaydi.
      expect(req.headers['X-Tenant-ID'], 'dubai');
      expect(req.headers.containsKey('Authorization'), isFalse);
    });

    test('server javobini kutmaydi: sessiya darhol tozalanadi', () async {
      final gate = Completer<http.Response>();
      final seen = Completer<http.Request>();
      final session = await loggedInSession();
      final api = AuthApi(makeClient(session, (req) {
        seen.complete(req);
        return gate.future;
      }));

      final logout = track(api.logout());
      await pumpEventQueue();

      expect(logout.done(), isTrue, reason: 'server javobi kutilmasligi kerak');
      expect(logout.error(), isNull);
      expect(session.isLoggedIn, isFalse);
      expect(session.tenant, isNull);
      await _logoutRequest(seen); // so'rov baribir ketgan
      gate.complete(http.Response('', 204));
      await pumpEventQueue();
    });

    test('server 500 bersa ham sessiya tozalangan, xato yutiladi', () async {
      final session = await loggedInSession();
      final api = AuthApi(makeClient(
        session,
        (req) async => http.Response('{"status":500}', 500),
      ));

      await api.logout();
      await pumpEventQueue();

      expect(session.isLoggedIn, isFalse);
    });

    test('tarmoq uzilsa ham xato tashqariga chiqmaydi', () async {
      final session = await loggedInSession();
      final api = AuthApi(makeClient(
        session,
        (req) async => throw const SocketException('uzildi'),
      ));

      await api.logout();
      await pumpEventQueue(); // ushlanmagan xato bo'lsa, test shu yerda yiqiladi

      expect(session.isLoggedIn, isFalse);
    });

    test('sessiya allaqachon bo\'sh: so\'rov ketmaydi, xato yo\'q', () async {
      var calls = 0;
      final session = Session(store: InMemorySecureStore());
      final api = AuthApi(makeClient(session, (req) async {
        calls++;
        return http.Response('', 204);
      }));

      await api.logout();
      await pumpEventQueue();

      expect(calls, 0);
      expect(session.isLoggedIn, isFalse);
    });

    test('clear() tashlasa ham serverdagi token bekor qilinadi, xato esa yutilmaydi', () async {
      final seen = Completer<http.Request>();
      final session = _ThrowingClearSession();
      await session.signIn(
        const TokenResponse(accessToken: 'a', refreshToken: 'r9', accessExpiresInMinutes: 15),
        tenant: 'djolis',
      );
      final api = AuthApi(makeClient(session, (req) async {
        seen.complete(req);
        return http.Response('', 204);
      }));

      await expectLater(api.logout(), throwsA(isA<StateError>()));

      final req = await _logoutRequest(seen);
      expect(jsonDecode(req.body), {'refreshToken': 'r9'});
    });
  });

  group('qrLogin (§4.1.2)', () {
    const scanned = 'INWENSLOGIN:men:Zk3vR8pQx1LmT7cY2uN9aw';
    const tokenJson = '{"accessToken":"a","tokenType":"Bearer",'
        '"refreshToken":"r","accessExpiresInMinutes":15,'
        '"customerId":4410,"customerName":"Clinic A"}';

    test('POST /eshop/auth/qr-login — tokensiz, skanerlangan matn bilan',
        () async {
      late http.BaseRequest seen;
      final session = Session(store: InMemorySecureStore());
      final api = AuthApi(makeClient(session, (req) async {
        seen = req;
        return http.Response(tokenJson, 200);
      }));

      await api.qrLogin(scanned: scanned, tenant: 'djolis');

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/auth/qr-login');
      expect(seen.headers['X-Tenant-ID'], 'djolis');
      // Kirish chaqiruvi tokensiz ketadi.
      expect(seen.headers.containsKey('Authorization'), isFalse);
      expect(
        jsonDecode((seen as http.Request).body),
        {'token': scanned},
      );
      expect(session.isLoggedIn, isTrue);
      expect(session.tenant, 'djolis');
    });

    test('telefon saqlanmaydi — bu oqimda u yo\'q', () async {
      final session = Session(store: InMemorySecureStore());
      final api = AuthApi(makeClient(session, (req) async {
        return http.Response(tokenJson, 200);
      }));

      await api.qrLogin(scanned: scanned, tenant: 'djolis');

      // `MySettings.hidesCardPayment` keyin `GET /eshop/profile` dan
      // to'ldiriladi (`EshopShell._ensurePhone`).
      expect(session.login, isNull);
    });

    test('bo\'sh matn serverga bormaydi', () async {
      var called = false;
      final api = AuthApi(makeClient(Session(store: InMemorySecureStore()),
          (req) async {
        called = true;
        return http.Response(tokenJson, 200);
      }));

      expect(() => api.qrLogin(scanned: '  ', tenant: 'djolis'),
          throwsArgumentError);
      expect(called, isFalse);
    });

    test('`401 ESHOP_QR_LOGIN_INVALID` chaqiruvchiga o\'tadi', () async {
      final session = Session(store: InMemorySecureStore());
      final api = AuthApi(makeClient(session, (req) async => http.Response(
            '{"status":401,"errorCode":"ESHOP_QR_LOGIN_INVALID",'
            '"message":"Kod yaroqsiz"}',
            401,
          )));

      await expectLater(
        api.qrLogin(scanned: scanned, tenant: 'djolis'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)),
      );
      expect(session.isLoggedIn, isFalse);
    });

    test('tokensiz javob — server xatosi, sessiya ochilmaydi', () async {
      final session = Session(store: InMemorySecureStore());
      final api = AuthApi(makeClient(
          session, (req) async => http.Response('{"customerId":1}', 200)));

      await expectLater(
        api.qrLogin(scanned: scanned, tenant: 'djolis'),
        throwsA(isA<ApiException>()),
      );
      expect(session.isLoggedIn, isFalse);
    });
  });
}
