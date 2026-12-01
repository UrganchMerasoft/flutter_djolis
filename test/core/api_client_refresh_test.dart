import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_djolis/core/api_client.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_djolis/core/secure_store.dart';
import 'package:flutter_djolis/core/session.dart';
import 'package:flutter_djolis/models/token_response.dart';

import '../support/api_client_helpers.dart';
import '../support/faulty_secure_store.dart';

/// Har testda yangi: klient logi shu ro'yxatga tushadi.
late List<String> logs;

Future<Session> _loggedIn({SecureStore? store}) => loggedInSession(store: store);

ApiClient _clientFor(Session session, MockClientHandler handler) =>
    makeClient(session, handler, logs: logs);

const _fresh = '{"accessToken":"yangi","refreshToken":"r2","accessExpiresInMinutes":15}';

bool _isRefresh(http.Request req) => req.url.path.endsWith('/auth/refresh');

String _refreshTokenIn(http.Request req) =>
    (jsonDecode(req.body) as Map<String, dynamic>)['refreshToken'] as String;

void main() {
  setUp(() => logs = []);

  test('401 dan keyin bir marta refresh qilib qayta uradi', () async {
    final session = await _loggedIn();
    var profileCalls = 0;
    var refreshCalls = 0;

    final client = ApiClient(
      session: session,
      appVersion: '1.0.5+5',
      languageCode: () => 'uz',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/auth/refresh')) {
          refreshCalls++;
          return http.Response(
              '{"accessToken":"yangi","refreshToken":"r2","accessExpiresInMinutes":15}', 200);
        }
        profileCalls++;
        if (req.headers['Authorization'] == 'Bearer yangi') {
          return http.Response('{"id":1}', 200);
        }
        return http.Response('{"status":401,"detail":"expired"}', 401);
      }),
    );

    final result = await client.getJson('/eshop/profile');

    expect(result, {'id': 1});
    expect(refreshCalls, 1);
    expect(profileCalls, 2); // bir marta 401, bir marta qayta urinish
    expect(session.accessToken, 'yangi');
    expect(session.refreshToken, 'r2');
  });

  test('parallel 401 lar uchun refresh faqat bir marta chaqiriladi', () async {
    final session = await _loggedIn();
    var refreshCalls = 0;

    final client = ApiClient(
      session: session,
      appVersion: '1.0.5+5',
      languageCode: () => 'uz',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/auth/refresh')) {
          refreshCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return http.Response(
              '{"accessToken":"yangi","refreshToken":"r2","accessExpiresInMinutes":15}', 200);
        }
        if (req.headers['Authorization'] == 'Bearer yangi') {
          return http.Response('{"ok":true}', 200);
        }
        return http.Response('{"status":401}', 401);
      }),
    );

    await Future.wait([
      client.getJson('/eshop/profile'),
      client.getJson('/eshop/debt'),
      client.getJson('/eshop/cashback'),
    ]);

    expect(refreshCalls, 1);
  });

  test('refresh yiqilsa SessionExpired chiqadi va sessiya tozalanadi', () async {
    final session = await _loggedIn();

    final client = ApiClient(
      session: session,
      appVersion: '1.0.5+5',
      languageCode: () => 'uz',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/auth/refresh')) {
          return http.Response('{"status":401,"detail":"invalid"}', 401);
        }
        return http.Response('{"status":401}', 401);
      }),
    );

    await expectLater(
      client.getJson('/eshop/profile'),
      throwsA(isA<SessionExpired>()),
    );
    expect(session.isLoggedIn, isFalse);
  });

  group('ofis sessiyani yopdi (N15, ESHOP_SESSION_ENDED)', () {
    const ended = '{"status":401,"errorCode":"ESHOP_SESSION_ENDED",'
        '"message":"Kirish muddati tugadi: parol o\'zgartirildi. Qaytadan kiring."}';

    test('serverning matni login ekrani uchun sessiyada qoladi', () async {
      final session = await _loggedIn();
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) return http.Response('{"status":401}', 401);
        return http.Response(ended, 401);
      });

      await expectLater(
          client.getJson('/eshop/profile'), throwsA(isA<SessionExpired>()));
      expect(session.isLoggedIn, isFalse);
      expect(session.endedNotice,
          "Kirish muddati tugadi: parol o'zgartirildi. Qaytadan kiring.");
    });

    test('oddiy 401 da matn yo\'q', () async {
      final session = await _loggedIn();
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) return http.Response('{"status":401}', 401);
        return http.Response('{"status":401,"detail":"expired"}', 401);
      });

      await expectLater(
          client.getJson('/eshop/profile'), throwsA(isA<SessionExpired>()));
      expect(session.endedNotice, isNull);
    });

    test('refresh o\'tsa matn qolmaydi va sessiya tirik', () async {
      final session = await _loggedIn();
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) return http.Response(_fresh, 200);
        if (req.headers['Authorization'] == 'Bearer yangi') {
          return http.Response('{"id":1}', 200);
        }
        return http.Response(ended, 401);
      });

      expect(await client.getJson('/eshop/profile'), {'id': 1});
      expect(session.endedNotice, isNull);
    });
  });

  test('auth: false so\'rov 401 olsa refresh qilinmaydi', () async {
    final session = await _loggedIn();
    var refreshCalls = 0;

    final client = ApiClient(
      session: session,
      appVersion: '1.0.5+5',
      languageCode: () => 'uz',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/auth/refresh')) refreshCalls++;
        return http.Response('{"status":401,"detail":"Login yoki parol noto\'g\'ri"}', 401);
      }),
    );

    await expectLater(
      client.postJson('/eshop/auth/login', body: const {}, auth: false),
      throwsA(isA<ApiException>()),
    );
    expect(refreshCalls, 0);
  });

  group('refresh so\'rovining o\'zi', () {
    test('tenant sessiyadan, refresh token tanada, Authorization yo\'q', () async {
      final session = await _loggedIn();
      late http.Request refreshReq;
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) {
          refreshReq = req;
          return http.Response(_fresh, 200);
        }
        return req.headers['Authorization'] == 'Bearer yangi'
            ? http.Response('{}', 200)
            : http.Response('', 401);
      });

      await client.getJson('/eshop/profile');

      expect(refreshReq.method, 'POST');
      expect(_refreshTokenIn(refreshReq), 'r1');
      expect(refreshReq.headers['X-Tenant-ID'], 'djolis');
      expect(refreshReq.headers['X-App-Version'], '1.0.5+5');
      expect(refreshReq.headers.containsKey('Authorization'), isFalse);
    });

    test('boshqa so\'rov allaqachon yangilagan bo\'lsa refresh qilinmaydi', () async {
      final session = await _loggedIn();
      var refreshCalls = 0;
      final lateGate = Completer<void>();
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) {
          refreshCalls++;
          return http.Response(_fresh, 200);
        }
        if (req.headers['Authorization'] == 'Bearer yangi') {
          return http.Response('{"ok":true}', 200);
        }
        // Ikkinchi so'rovning 401 i birinchisi yangilab bo'lgandan keyin keladi.
        if (req.url.path.endsWith('/late')) await lateGate.future;
        return http.Response('', 401);
      });

      final late = client.getJson('/eshop/late');
      await client.getJson('/eshop/profile'); // refresh shu yerda bo'ladi
      lateGate.complete();

      expect(await late, {'ok': true});
      expect(refreshCalls, 1);
    });
  });

  test('refresh 426 qaytarsa yangilash darvozasi yoqiladi', () async {
    // Eng keng tarqalgan ssenariy: tokeni eskirgan mijozning so'rovi `401`
    // oladi, ilova refresh qiladi, refresh esa `426` qaytaradi (§21.18
    // Q181.3.4). Refresh `_throwFor` dan o'tmaydi, shuning uchun darvoza
    // alohida yoqilishi kerak — aks holda ilova to'silmay qolardi.
    final session = await _loggedIn();
    final seen = <ApiException>[];
    final client = ApiClient(
      session: session,
      appVersion: '1.0.5+5',
      languageCode: () => 'uz',
      logSink: logs.add,
      onVersionUnsupported: seen.add,
      httpClient: MockClient((req) async {
        if (_isRefresh(req)) {
          return http.Response(
            '{"status":426,"errorCode":"APP_VERSION_UNSUPPORTED",'
            '"message":"Ilovani 1.2.0 ga yangilang","minVersion":"1.2.0",'
            '"currentVersion":"1.0.5+5"}',
            426,
          );
        }
        return http.Response('{"status":401}', 401);
      }),
    );

    await expectLater(client.getJson('/eshop/profile'), throwsA(isA<Object>()));

    expect(seen, hasLength(1));
    expect(seen.single.message, 'Ilovani 1.2.0 ga yangilang');
    // Sessiya tozalanmaydi: token yaroqsiz emas, ilova eskirgan.
    expect(session.isLoggedIn, isTrue);
  });

  group('refresh yiqilishi sessiyani o\'chirmaydi', () {
    final transientFailures = <String, Future<http.Response> Function()>{
      '503': () async => http.Response('', 503),
      '502 HTML': () async => http.Response('<html>Bad Gateway</html>', 502),
      '429': () async => http.Response('', 429),
      'timeout': () async => throw TimeoutException('refresh'),
      'ulanish uzildi': () async => throw http.ClientException('connection reset'),
      'SocketException': () async => throw const SocketException('Failed host lookup'),
      'HandshakeException': () async => throw const HandshakeException('wrong version'),
      '200 buzuq JSON': () async => http.Response('<html>captive portal</html>', 200),
      '200 massiv': () async => http.Response('[]', 200),
      '200 bo\'sh tana': () async => http.Response('', 200),
      '200 yaroqsiz token': () async =>
          http.Response('{"accessToken":"","refreshToken":"","accessExpiresInMinutes":15}', 200),
    };

    for (final entry in transientFailures.entries) {
      test('${entry.key}: ApiException, SessionExpired emas, sessiya tirik', () async {
        final session = await _loggedIn();
        var profileCalls = 0;
        final client = _clientFor(session, (req) async {
          if (_isRefresh(req)) return entry.value();
          profileCalls++;
          return http.Response('{"status":401}', 401);
        });

        await expectLater(
          client.getJson('/eshop/profile'),
          throwsA(isA<ApiException>()
              .having((e) => e.status, 'status', 503)
              .having((e) => e.detail, 'detail', contains('Token yangilanmadi'))),
        );

        expect(session.isLoggedIn, isTrue);
        expect(session.refreshToken, 'r1');
        expect(session.accessToken, 'eski');
        expect(profileCalls, 1, reason: 'refresh bo\'lmadi — qayta urinish yo\'q');

        // Har bir nosozlik logga tushadi (jim yutilmaydi), lekin tana va
        // tokenlarsiz.
        final all = logs.join('\n');
        expect(all, contains('POST /eshop/auth/refresh'));
        for (final secret in ['<html>', 'captive', 'r1', 'eski']) {
          expect(all, isNot(contains(secret)), reason: secret);
        }
      });
    }

    test('Error (dastur xatosi) vaqtinchalik nosozlik deb yutilmaydi', () async {
      final session = await _loggedIn();
      var broken = true;
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) {
          if (broken) throw StateError('mock xatosi');
          return http.Response(_fresh, 200);
        }
        return req.headers['Authorization'] == 'Bearer yangi'
            ? http.Response('{"ok":true}', 200)
            : http.Response('', 401);
      });

      await expectLater(client.getJson('/eshop/profile'), throwsA(isA<StateError>()));
      expect(session.isLoggedIn, isTrue);

      // Flight qulfda qolmagan: keyingi so'rov yangi refresh boshlaydi.
      broken = false;
      expect(await client.getJson('/eshop/profile'), {'ok': true});
    });

    test('qayta urinish tanani va yangi tokenni yo\'qotmaydi (POST)', () async {
      final session = await _loggedIn();
      final seen = <(String?, String)>[];
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) return http.Response(_fresh, 200);
        seen.add((req.headers['Authorization'], req.body));
        return req.headers['Authorization'] == 'Bearer yangi'
            ? http.Response('{"id":9}', 201)
            : http.Response('', 401);
      });

      expect(await client.postJson('/eshop/orders', body: const {'items': [1]}), {'id': 9});

      expect(seen, [
        ('Bearer eski', '{"items":[1]}'),
        ('Bearer yangi', '{"items":[1]}'),
      ]);
    });

    test('so\'rovdagi tenant ikkala urinishda saqlanadi, refresh esa sessiya tenanti bilan',
        () async {
      final session = await _loggedIn();
      final tenants = <String>[];
      final client = _clientFor(session, (req) async {
        tenants.add('${req.url.path}:${req.headers['X-Tenant-ID']}');
        if (_isRefresh(req)) return http.Response(_fresh, 200);
        return req.headers['Authorization'] == 'Bearer yangi'
            ? http.Response('{}', 200)
            : http.Response('', 401);
      });

      await client.getJson('/eshop/profile', tenant: 'dubai');

      expect(tenants, [
        '/eshop/profile:dubai',
        '/eshop/auth/refresh:djolis',
        '/eshop/profile:dubai',
      ]);
    });

    test('503 dan keyin server tiklansa keyingi so\'rov muvaffaqiyatli bo\'ladi', () async {
      final session = await _loggedIn();
      var refreshUp = false;
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) {
          return refreshUp ? http.Response(_fresh, 200) : http.Response('', 503);
        }
        return req.headers['Authorization'] == 'Bearer yangi'
            ? http.Response('{"ok":true}', 200)
            : http.Response('', 401);
      });

      await expectLater(client.getJson('/eshop/profile'), throwsA(isA<ApiException>()));
      refreshUp = true;

      expect(await client.getJson('/eshop/profile'), {'ok': true});
      expect(session.refreshToken, 'r2');
    });

    test('keyingi urinishda ham bitta flight: muvaffaqiyatsiz refresh qulfda qolmaydi', () async {
      final session = await _loggedIn();
      var refreshCalls = 0;
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) {
          refreshCalls++;
          return http.Response('', 503);
        }
        return http.Response('', 401);
      });

      for (var i = 0; i < 3; i++) {
        await expectLater(client.getJson('/eshop/profile'), throwsA(isA<ApiException>()));
      }

      expect(refreshCalls, 3);
    });

    test('refresh o\'tdi, qayta urinish timeout berdi: 503 ApiException, yangi tokenlar saqlanadi',
        () async {
      final session = await _loggedIn();
      var profileCalls = 0;
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) return http.Response(_fresh, 200);
        if (++profileCalls == 1) return http.Response('', 401);
        throw TimeoutException('retry');
      });

      await expectLater(
        client.getJson('/eshop/profile'),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 503)
            .having((e) => e.detail, 'detail', contains('TimeoutException'))),
      );

      expect(session.isLoggedIn, isTrue);
      expect(session.refreshToken, 'r2', reason: 'refresh muvaffaqiyatli o\'tgan, yo\'qolmasin');
    });

    test('403 ham aniq rad etish: SessionExpired va sessiya tozalanadi', () async {
      final session = await _loggedIn();
      final client = _clientFor(session, (req) async => _isRefresh(req)
          ? http.Response('{"status":403}', 403)
          : http.Response('', 401));

      await expectLater(client.getJson('/eshop/profile'), throwsA(isA<SessionExpired>()));
      expect(session.isLoggedIn, isFalse);
    });
  });

  group('sessiya almashganda', () {
    const bTokens = TokenResponse(
      accessToken: 'b-eski',
      refreshToken: 'rB',
      accessExpiresInMinutes: 15,
      customerId: 2,
    );

    // A ning refresh'i havoda turganda A chiqib, B kiradi; B ning so'rovi 401
    // oladi. B ning sessiyasi tirik — unga A ning taqdiri tegmasligi kerak.
    for (final aOutcome in ['rad etildi (401)', 'muvaffaqiyatli (200)']) {
      test('B ning 401 i A ning havodagi refresh\'iga qo\'shilsa soxta SessionExpired chiqmaydi '
          '(A: $aOutcome)', () async {
        final session = await _loggedIn();
        final gateA = Completer<void>();
        var refreshCalls = 0;
        final client = _clientFor(session, (req) async {
          if (_isRefresh(req)) {
            refreshCalls++;
            if (_refreshTokenIn(req) == 'r1') {
              await gateA.future;
              return aOutcome.contains('401')
                  ? http.Response('{"status":401}', 401)
                  : http.Response(_fresh, 200);
            }
            return http.Response(
                '{"accessToken":"b-yangi","refreshToken":"rB2","accessExpiresInMinutes":15}', 200);
          }
          return req.headers['Authorization'] == 'Bearer b-yangi'
              ? http.Response('{"mijoz":"B"}', 200)
              : http.Response('{"status":401}', 401);
        });

        // A: 401 → refresh havoda.
        final aRequest = client.getJson('/eshop/profile');
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(refreshCalls, 1);

        // A chiqdi, B kirdi.
        await session.clear();
        await session.signIn(bTokens, tenant: 'djolis');

        // B: 401 → refresh kerak.
        final bRequest = client.getJson('/eshop/profile');
        await Future<void>.delayed(const Duration(milliseconds: 10));

        // A ning refresh'i endi tugaydi.
        gateA.complete();

        await expectLater(aRequest, throwsA(isA<SessionExpired>()));
        expect(await bRequest, {'mijoz': 'B'});
        expect(session.isLoggedIn, isTrue);
        expect(session.customerId, 2);
        expect(session.refreshToken, 'rB2');
        expect(session.accessToken, 'b-yangi');
      });
    }
  });

  group('epoch o\'zgarsa so\'rov qayta yuborilmaydi', () {
    const bTokens = TokenResponse(
      accessToken: 'b-acc',
      refreshToken: 'rB',
      accessExpiresInMinutes: 15,
      customerId: 2,
    );

    test('401 dan darhol keyin: SessionExpired, refresh ham, qayta urinish ham yo\'q', () async {
      final session = await _loggedIn();
      final gate = Completer<void>();
      final sentWith = <String?>[];
      var refreshCalls = 0;
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) {
          refreshCalls++;
          return http.Response(_fresh, 200);
        }
        sentWith.add(req.headers['Authorization']);
        await gate.future;
        return http.Response('{"status":401}', 401);
      });

      // A ning buyurtmasi yo'lda. Shu orada A chiqib, B kirdi.
      final order = client.postJson('/eshop/orders', body: const {'items': []});
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await session.clear();
      await session.signIn(bTokens, tenant: 'djolis');
      gate.complete();

      await expectLater(order, throwsA(isA<SessionExpired>()));
      expect(sentWith, ['Bearer eski'], reason: 'buyurtma B ning tokeni bilan qayta yuborilmasligi kerak');
      expect(refreshCalls, 0);
      expect(session.isLoggedIn, isTrue, reason: 'B chiqarib yuborilmasligi kerak');
      expect(session.accessToken, 'b-acc');
    });

    test('muvaffaqiyatli refreshdan keyin: SessionExpired va qayta urinish yo\'q', () async {
      // `rotate` xotirada tokenni almashtiradi-yu, diskka yozuvni kutadi. Shu
      // oraliqda B kirsa, rotate baribir `true` qaytaradi — epoch tekshiruvi
      // faqat `_send` da.
      final store = FaultySecureStore();
      final session = await _loggedIn(store: store);
      final sentWith = <String?>[];
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) return http.Response(_fresh, 200);
        sentWith.add(req.headers['Authorization']);
        return http.Response('{"status":401}', 401);
      });

      store.writeGate = Completer<void>();
      final order = client.postJson('/eshop/orders', body: const {'items': []});
      // Xato oldindan tinglanadi: u signIn kutilayotganda paydo bo'ladi.
      final expired = expectLater(order, throwsA(isA<SessionExpired>()));
      // rotate xotirada almashtirdi, diskka yozuv kutmoqda.
      while (session.accessToken != 'yangi') {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      final signIn = session.signIn(bTokens, tenant: 'djolis');
      store.writeGate!.complete();
      await signIn;

      await expired;
      expect(sentWith, ['Bearer eski'], reason: 'buyurtma B ning tokeni bilan qayta yuborilmasligi kerak');
      expect(session.isLoggedIn, isTrue);
      expect(session.accessToken, 'b-acc');
      expect(session.refreshToken, 'rB');
    });

    test('refresh havoda turganda A chiqsa: SessionExpired, sessiya qayta tirilmaydi', () async {
      final session = await _loggedIn();
      final gate = Completer<void>();
      final sentWith = <String?>[];
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) {
          await gate.future;
          return http.Response(_fresh, 200);
        }
        sentWith.add(req.headers['Authorization']);
        return http.Response('{"status":401}', 401);
      });

      final request = client.getJson('/eshop/profile');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await session.clear();
      gate.complete();

      await expectLater(request, throwsA(isA<SessionExpired>()));
      expect(sentWith, ['Bearer eski']);
      expect(session.isLoggedIn, isFalse);
      expect(session.accessToken, isNull);
    });
  });

  group('flight identifikatsiyasi', () {
    const bTokens = TokenResponse(
      accessToken: 'b-eski',
      refreshToken: 'rB',
      accessExpiresInMinutes: 15,
      customerId: 2,
    );
    const bFresh = '{"accessToken":"b-yangi","refreshToken":"rB2","accessExpiresInMinutes":15}';

    // A ning refresh'i B ning refresh'idan KEYIN tugaydi. A ning `whenComplete`
    // i B ning tirik flight'ini o'chirib yubormasligi kerak: aks holda B ning
    // sessiyasidagi uchinchi so'rov (C) ikkinchi refresh boshlaydi, u esa
    // `rotate` da `superseded` bo'lib, C ga soxta SessionExpired beradi.
    for (final aOutcome in ['rad etildi (401)', 'muvaffaqiyatli (200)']) {
      test('A kech tugasa B ning tirik refresh\'ini o\'chirmaydi, C unga qo\'shiladi '
          '(A: $aOutcome)', () async {
        final session = await _loggedIn();
        final gateA = Completer<void>();
        final gateB = Completer<void>();
        final refreshesBy = <String, int>{};
        final client = _clientFor(session, (req) async {
          if (_isRefresh(req)) {
            final token = _refreshTokenIn(req);
            refreshesBy[token] = (refreshesBy[token] ?? 0) + 1;
            if (token == 'r1') {
              await gateA.future;
              return aOutcome.contains('401')
                  ? http.Response('{"status":401}', 401)
                  : http.Response(_fresh, 200);
            }
            await gateB.future;
            return http.Response(bFresh, 200);
          }
          return req.headers['Authorization'] == 'Bearer b-yangi'
              ? http.Response('{"mijoz":"B"}', 200)
              : http.Response('{"status":401}', 401);
        });
        Future<void> pause() => Future<void>.delayed(const Duration(milliseconds: 10));

        // A: 401 → refresh (r1) havoda.
        final aRequest = client.getJson('/eshop/profile');
        final aExpired = expectLater(aRequest, throwsA(isA<SessionExpired>()));
        await pause();

        // A chiqdi, B kirdi; B ning so'rovi o'z refresh'ini (rB) boshlaydi.
        await session.clear();
        await session.signIn(bTokens, tenant: 'djolis');
        final bRequest = client.getJson('/eshop/debt');
        await pause();
        expect(refreshesBy, {'r1': 1, 'rB': 1});

        // A endi tugaydi, B ning refresh'i hali havoda.
        gateA.complete();
        await aExpired;
        await pause();

        // C: B sessiyasidagi yana bir 401 — B ning flight'iga qo'shilishi kerak.
        final cRequest = client.getJson('/eshop/cashback');
        await pause();
        gateB.complete();

        expect(await bRequest, {'mijoz': 'B'});
        expect(await cRequest, {'mijoz': 'B'});
        expect(refreshesBy['rB'], 1, reason: 'B sessiyasi uchun bitta flight');
        expect(session.refreshToken, 'rB2');
        expect(session.isLoggedIn, isTrue);
      });
    }
  });

  group('refresh va log', () {
    for (final status in [503, 401, 403]) {
      test('refresh $status bergan: status log qilinadi, tana esa yo\'q', () async {
        final session = await _loggedIn();
        final client = _clientFor(session, (req) async => _isRefresh(req)
            ? http.Response('{"detail":"echo: maxfiy-refresh-echo r1"}', status)
            : http.Response('', 401));

        await expectLater(client.getJson('/eshop/profile'), throwsA(anything));

        final all = logs.join('\n');
        expect(all, contains('/eshop/auth/refresh'));
        expect(all, contains('$status'));
        expect(all, isNot(contains('maxfiy-refresh-echo')));
        expect(all, isNot(contains('echo')));
        expect(all, isNot(contains('r1')));
      });
    }
  });

  group('sovuq start (access token yo\'q)', () {
    test('Authorization yuborilmaydi; 401 dan keyin refresh qilib qayta uradi', () async {
      final session = await coldStartSession();
      final sent = <String?>[];
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) return http.Response(_fresh, 200);
        sent.add(req.headers['Authorization']);
        return req.headers['Authorization'] == 'Bearer yangi'
            ? http.Response('{"id":1}', 200)
            : http.Response('', 401);
      });

      expect(await client.getJson('/eshop/profile'), {'id': 1});

      expect(sent, [null, 'Bearer yangi']);
      expect(session.refreshToken, 'r2');
    });
  });

  group('refresh timeout', () {
    test('osilib qolgan refresh 25 soniyadan keyin to\'xtaydi: 503, sessiya tirik', () async {
      final session = await _loggedIn();
      final client = _clientFor(session, (req) {
        if (_isRefresh(req)) return Completer<http.Response>().future;
        return Future.value(http.Response('', 401));
      });

      fakeAsync((async) {
        final r = track(client.getJson('/eshop/profile'));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 24));
        expect(r.done(), isFalse);
        async.elapse(const Duration(seconds: 2));
        expect(r.done(), isTrue, reason: 'refresh uchun timeout yo\'q — so\'rov abadiy osilib qoladi');
        expect(r.error(), isA<ApiException>().having((e) => e.status, 'status', 503));
      });

      expect(session.isLoggedIn, isTrue);
      expect(session.refreshToken, 'r1');
    });
  });

  group('boshqa so\'rov allaqachon yangilagan tarmoq xatosi', () {
    test('qayta urinishdagi timeout 503 ApiException bo\'ladi', () async {
      final session = await _loggedIn();
      final lateGate = Completer<void>();
      final client = _clientFor(session, (req) async {
        if (_isRefresh(req)) return http.Response(_fresh, 200);
        if (req.url.path.endsWith('/late')) {
          if (req.headers['Authorization'] == 'Bearer yangi') {
            throw TimeoutException('direct retry');
          }
          await lateGate.future;
          return http.Response('', 401);
        }
        return req.headers['Authorization'] == 'Bearer yangi'
            ? http.Response('{"ok":true}', 200)
            : http.Response('', 401);
      });

      final late = client.getJson('/eshop/late');
      final expectation = expectLater(
        late,
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 503)
            .having((e) => e.detail, 'detail', contains('TimeoutException'))),
      );
      await client.getJson('/eshop/profile'); // refresh shu yerda bo'ladi
      lateGate.complete();

      await expectation;
      expect(session.refreshToken, 'r2');
    });
  });

  group('javob yo\'lda turganda sessiya almashsa', () {
    const bTokens = TokenResponse(
      accessToken: 'b-acc',
      refreshToken: 'rB',
      accessExpiresInMinutes: 15,
      customerId: 2,
    );

    // A ning so'rovi yo'lda; A chiqdi, B kirdi; endi javob keladi. A ning
    // tanasi B ning ekraniga yozilmasligi kerak.
    for (final status in [200, 409]) {
      test('A ning $status javobi B ga yetib bormaydi: SessionExpired', () async {
        final session = await _loggedIn();
        final gate = Completer<void>();
        final client = _clientFor(session, (req) async {
          await gate.future;
          return http.Response('{"mijoz":"A","message":"A ning xabari"}', status);
        });

        final request = client.getJson('/eshop/profile');
        final expired = expectLater(request, throwsA(isA<SessionExpired>()));
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await session.clear();
        await session.signIn(bTokens, tenant: 'djolis');
        gate.complete();

        await expired;
        expect(session.isLoggedIn, isTrue);
        expect(session.accessToken, 'b-acc');
      });
    }

    test('ikkilik javob (getBytes) ham', () async {
      final session = await _loggedIn();
      final gate = Completer<void>();
      final client = _clientFor(session, (req) async {
        await gate.future;
        return http.Response.bytes([1, 2, 3], 200);
      });

      final request = client.getBytes('/eshop/mixed-invoice/1/print');
      final expired = expectLater(request, throwsA(isA<SessionExpired>()));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await session.clear();
      await session.signIn(bTokens, tenant: 'djolis');
      gate.complete();

      await expired;
    });

    test('auth: false so\'rov (login) sessiya o\'zgarsa ham javobini oladi', () async {
      // Login `signIn` dan OLDIN ketadi va javobi o'sha `signIn` ni chaqiradi:
      // epoch tekshiruvi uni tushirib yubormasligi kerak.
      final session = await _loggedIn();
      final gate = Completer<void>();
      final client = _clientFor(session, (req) async {
        await gate.future;
        return http.Response('{"accessToken":"x"}', 200);
      });

      final request = client.postJson('/eshop/auth/login', body: const {});
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await session.signIn(bTokens, tenant: 'djolis');
      gate.complete();

      expect(await request, {'accessToken': 'x'});
    });
  });

  group('refresh javobi qo\'llanmadi, lekin sessiya o\'sha', () {
    test('boshqa nusxa tokenni aylantirgan: SessionExpired emas, yangi token bilan qayta uradi',
        () async {
      // Bitta Session ustida ikkita klient (singleton qoidasi buzilgan holat):
      // A ning refresh'i havoda, B esa o'zinikini tugatib tokenni aylantirdi.
      // A ning javobi `rotate` da `superseded` bo'ladi, epoch esa o'zgarmagan.
      final session = await _loggedIn();
      final gate = Completer<void>();
      final clientA = _clientFor(session, (req) async {
        if (_isRefresh(req)) {
          await gate.future;
          return http.Response(
              '{"accessToken":"yangi-a","refreshToken":"r-a","accessExpiresInMinutes":15}', 200);
        }
        return req.headers['Authorization'] == 'Bearer yangi-b'
            ? http.Response('{"ok":true}', 200)
            : http.Response('', 401);
      });
      final clientB = _clientFor(session, (req) async {
        if (_isRefresh(req)) {
          return http.Response(
              '{"accessToken":"yangi-b","refreshToken":"r-b","accessExpiresInMinutes":15}', 200);
        }
        return req.headers['Authorization'] == 'Bearer yangi-b'
            ? http.Response('{"ok":true}', 200)
            : http.Response('', 401);
      });

      final a = clientA.getJson('/eshop/profile'); // 401 → refresh (r1) havoda
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await clientB.getJson('/eshop/debt'); // 401 → refresh → r-b
      expect(session.refreshToken, 'r-b');
      gate.complete();

      expect(await a, {'ok': true});
      expect(session.refreshToken, 'r-b', reason: 'A ning eskirgan javobi qo\'llanmaydi');
      expect(session.isLoggedIn, isTrue);
    });
  });
}
