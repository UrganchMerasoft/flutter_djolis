import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_djolis/core/api_client.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_djolis/core/secure_store.dart';
import 'package:flutter_djolis/core/session.dart';

import '../support/api_client_helpers.dart';

/// Har testda yangi: klient logi shu ro'yxatga tushadi.
late List<String> logs;

Future<Session> _session({String access = 'a1', String refresh = 'r1'}) =>
    loggedInSession(access: access, refresh: refresh);

Future<ApiClient> _client(Future<http.Response> Function(http.Request req) handler) async =>
    makeClient(await _session(), handler, logs: logs);

void main() {
  setUp(() => logs = []);

  group('ApiClient headerlari', () {
    test('har so\'rovda tenant, versiya va til yuboriladi', () async {
      late http.Request seen;
      final client = ApiClient(
        session: await _session(),
        appVersion: '1.0.5+5',
        languageCode: () => 'uz',
        httpClient: MockClient((req) async {
          seen = req;
          return http.Response('{"ok":true}', 200);
        }),
      );

      await client.getJson('/eshop/profile');

      expect(seen.headers['X-Tenant-ID'], 'djolis');
      expect(seen.headers['X-App-Version'], '1.0.5+5');
      expect(seen.headers['Accept-Language'], 'uz');
      expect(seen.headers['Authorization'], 'Bearer a1');
    });

    test('arabcha til en ga almashtiriladi', () async {
      late http.Request seen;
      final client = ApiClient(
        session: await _session(),
        appVersion: '1.0.5+5',
        languageCode: () => 'ar',
        httpClient: MockClient((req) async {
          seen = req;
          return http.Response('{}', 200);
        }),
      );

      await client.getJson('/eshop/profile');

      expect(seen.headers['Accept-Language'], 'en');
    });

    for (final code in ['ru', 'en', 'uz']) {
      test('$code tili o\'zgarishsiz yuboriladi', () async {
        late http.Request seen;
        final client = ApiClient(
          session: await _session(),
          appVersion: '1.0.5+5',
          languageCode: () => code,
          httpClient: MockClient((req) async {
            seen = req;
            return http.Response('{}', 200);
          }),
        );

        await client.getJson('/eshop/profile');

        expect(seen.headers['Accept-Language'], code);
      });
    }

    test('access token yo\'q (sovuq start) bo\'lsa Authorization yuborilmaydi', () async {
      final session = await coldStartSession();
      expect(session.isLoggedIn, isTrue);
      expect(session.accessToken, isNull);

      late http.Request seen;
      final client = ApiClient(
        session: session,
        appVersion: '1.0.5+5',
        languageCode: () => 'uz',
        httpClient: MockClient((req) async {
          seen = req;
          return http.Response('{}', 200);
        }),
      );

      await client.getJson('/eshop/profile');

      expect(seen.headers.containsKey('Authorization'), isFalse,
          reason: 'aks holda "Bearer null" ketadi');
      expect(seen.headers['X-Tenant-ID'], 'djolis');
    });

    test('auth: false bo\'lsa Authorization yuborilmaydi', () async {
      late http.Request seen;
      final client = ApiClient(
        session: await _session(),
        appVersion: '1.0.5+5',
        languageCode: () => 'uz',
        httpClient: MockClient((req) async {
          seen = req;
          return http.Response('{}', 200);
        }),
      );

      await client.getJson('/eshop/auth/company', auth: false);

      expect(seen.headers.containsKey('Authorization'), isFalse);
      expect(seen.headers['X-Tenant-ID'], 'djolis');
    });
  });

  group('ApiClient gate\'lari', () {
    test('426 APP_VERSION_UNSUPPORTED ni chiqaradi', () async {
      final client = ApiClient(
        session: await _session(),
        appVersion: '1.0.5+5',
        languageCode: () => 'uz',
        httpClient: MockClient((req) async => http.Response(
            '{"status":426,"errorCode":"APP_VERSION_UNSUPPORTED","message":"Yangilang","minVersion":"2.0.0"}',
            426)),
      );

      await expectLater(
        client.getJson('/eshop/profile'),
        throwsA(isA<ApiException>().having((e) => e.isAppVersionUnsupported, 'gate', isTrue)),
      );
    });

    test('426 da `onVersionUnsupported` chaqiriladi', () async {
      // Bu xatoni ekranlar emas, ilova ildizi ishlaydi: server endi hech
      // bir so'rovni qabul qilmaydi, ya'ni javob qaysi ekrandan kelgani
      // ahamiyatsiz.
      final seen = <ApiException>[];
      final client = ApiClient(
        session: await _session(),
        appVersion: '1.0.5+5',
        languageCode: () => 'uz',
        httpClient: MockClient((req) async => http.Response(
            '{"status":426,"errorCode":"APP_VERSION_UNSUPPORTED",'
            '"message":"Yangilang","minVersion":"2.0.0"}',
            426)),
        onVersionUnsupported: seen.add,
      );

      await expectLater(
        client.getJson('/eshop/profile'),
        throwsA(isA<ApiException>()),
      );

      expect(seen, hasLength(1));
      expect(seen.single.message, 'Yangilang');
    });

    test('boshqa xatoda `onVersionUnsupported` chaqirilmaydi', () async {
      var calls = 0;
      final client = ApiClient(
        session: await _session(),
        appVersion: '1.0.5+5',
        languageCode: () => 'uz',
        httpClient: MockClient((req) async => http.Response(
            '{"status":403,"errorCode":"ESHOP_DISABLED","message":"O\'chiq"}',
            403)),
        onVersionUnsupported: (_) => calls++,
      );

      await expectLater(client.getJson('/eshop/profile'), throwsA(isA<ApiException>()));
      expect(calls, 0);
    });

    test('403 ESHOP_DISABLED ni chiqaradi', () async {
      final client = ApiClient(
        session: await _session(),
        appVersion: '1.0.5+5',
        languageCode: () => 'uz',
        httpClient: MockClient((req) async => http.Response(
            '{"status":403,"errorCode":"ESHOP_DISABLED","message":"Eshop o\'chirilgan"}', 403)),
      );

      await expectLater(
        client.getJson('/eshop/profile'),
        throwsA(isA<ApiException>().having((e) => e.isEshopDisabled, 'gate', isTrue)),
      );
    });

    test('409 biznes xatosi businessRule bilan chiqadi', () async {
      final client = ApiClient(
        session: await _session(),
        appVersion: '1.0.5+5',
        languageCode: () => 'uz',
        httpClient: MockClient((req) async => http.Response(
            '{"status":409,"businessRule":"ESHOP_NO_ROUTE_WAREHOUSE","message":"Ombor yo\'q"}', 409)),
      );

      await expectLater(
        client.getJson('/eshop/products/all'),
        throwsA(isA<ApiException>()
            .having((e) => e.businessRule, 'rule', 'ESHOP_NO_ROUTE_WAREHOUSE')),
      );
    });
  });

  group('So\'rov qurish va javobni o\'qish', () {
    test('takrorlanuvchi parametr status=A&status=B bo\'lib ketadi', () async {
      late Uri seen;
      final client = await _client((req) async {
        seen = req.url;
        return http.Response('[]', 200);
      });

      await client.getJson('/eshop/orders', query: {
        'status': ['A', 'B'],
        'page': 0,
      });

      expect(seen.queryParametersAll['status'], ['A', 'B']);
      expect(seen.queryParameters['page'], '0');
      expect(seen.query, contains('status=A&status=B'));
    });

    test('null qiymatli parametr tashlanadi, bo\'sh ro\'yxat ham', () async {
      late Uri seen;
      final client = await _client((req) async {
        seen = req.url;
        return http.Response('[]', 200);
      });

      await client.getJson('/eshop/orders', query: {
        'search': null,
        'status': <String>[],
        'size': 20,
      });

      expect(seen.queryParametersAll.keys, ['size']);
    });

    test('faqat bo\'sh ro\'yxat bo\'lsa ham query bo\'sh qoladi (status filtri tanlanmagan)',
        () async {
      late Uri seen;
      final client = await _client((req) async {
        seen = req.url;
        return http.Response('[]', 200);
      });

      await client.getJson('/eshop/orders', query: {'status': <String>[]});

      expect(seen.hasQuery, isFalse);
      expect(seen.toString(), isNot(endsWith('?')));
    });

    test('faqat null parametrlar bo\'lsa query bo\'sh qoladi', () async {
      late Uri seen;
      final client = await _client((req) async {
        seen = req.url;
        return http.Response('[]', 200);
      });

      await client.getJson('/eshop/orders', query: {'search': null});

      expect(seen.hasQuery, isFalse);
    });

    test('2xx bo\'sh tana va 204 null qaytaradi', () async {
      final client = await _client((req) async =>
          req.url.path.endsWith('/204') ? http.Response('', 204) : http.Response('', 200));

      expect(await client.getJson('/eshop/x'), isNull);
      expect(await client.postJson('/eshop/x/204', body: const {'a': 1}), isNull);
    });

    test('POST tanasi JSON bo\'lib, Content-Type bilan ketadi', () async {
      late http.Request seen;
      final client = await _client((req) async {
        seen = req;
        return http.Response('{"id":7}', 201);
      });

      final result = await client.postJson('/eshop/orders', body: const {'a': 1});

      expect(result, {'id': 7});
      expect(seen.body, '{"a":1}');
      expect(seen.headers['Content-Type'], contains('application/json'));
    });

    test('tanasiz POST Content-Type yubormaydi', () async {
      late http.Request seen;
      final client = await _client((req) async {
        seen = req;
        return http.Response('', 204);
      });

      await client.postJson('/eshop/cart/clear');

      expect(seen.body, isEmpty);
      expect(seen.headers.containsKey('Content-Type'), isFalse);
    });
  });

  group('Non-2xx javoblarni log qilish', () {
    test('status va xom tananing boshi log qilinadi (502 HTML)', () async {
      final client = await _client(
          (req) async => http.Response('<html><body>Bad Gateway</body></html>', 502));

      await expectLater(client.getJson('/eshop/profile'), throwsA(isA<ApiException>()));

      expect(logs, hasLength(1));
      expect(logs.single, contains('502'));
      expect(logs.single, contains('/eshop/profile'));
      expect(logs.single, contains('<html><body>Bad Gateway</body></html>'));
    });

    test('tana ~500 belgigacha qirqiladi', () async {
      final client = await _client((req) async => http.Response('x' * 5000, 500));

      await expectLater(client.getJson('/eshop/profile'), throwsA(isA<ApiException>()));

      final xs = RegExp('x+').allMatches(logs.single).map((m) => m.group(0)!.length);
      expect(xs.fold<int>(0, (a, b) => a > b ? a : b), 500);
    });

    test('Problem JSON ham, buzuq maydon ham xom ko\'rinishda log qilinadi', () async {
      final client = await _client(
          (req) async => http.Response('{"status":409,"message":42,"businessRule":["x"]}', 409));

      await expectLater(client.getJson('/eshop/orders'), throwsA(isA<ApiException>()));

      expect(logs.single, contains('"message":42'));
    });

    test('muvaffaqiyatli javob log qilinmaydi', () async {
      final client = await _client((req) async => http.Response('{"ok":true}', 200));

      await client.getJson('/eshop/profile');

      expect(logs, isEmpty);
    });

    for (final path in const [
      '/eshop/auth/login',
      '/eshop/auth/verify-otp',
      '/eshop/auth/refresh',
    ]) {
      test('$path uchun tana log qilinmaydi, status esa qilinadi', () async {
          final client = await _client(
            (req) async => http.Response('{"detail":"echo: parol-123 +998901234567"}', 400));

        await expectLater(
          client.postJson(path, body: const {'password': 'parol-123'}, auth: false),
          throwsA(isA<ApiException>()),
        );

        expect(logs, hasLength(1));
        expect(logs.single, contains('400'));
        expect(logs.single, isNot(contains('echo')));
        expect(logs.single, isNot(contains('parol-123')));
        expect(logs.single, isNot(contains('998901234567')));
      });
    }

    test('/eshop/auth/ xatosida istisno ham serverning texnik matnini ko\'tarmaydi', () async {
      // Log tanasi yashirilgan; istisno esa `debugPrint('$e')` bilan loginga tushishi
      // mumkin: server qaytargan parol aks-sadosi u yerdan ham chiqmasin.
      final client = await _client((req) async => http.Response(
          '{"status":401,"message":"Telefon yoki parol xato","errorCode":"BAD_CREDENTIALS",'
          '"detail":"login=+998901234567 password=parol-123"}',
          401));

      await expectLater(
        client.postObject('/eshop/auth/login', body: const {'password': 'parol-123'}),
        throwsA(isA<ApiException>()
            .having((e) => e.detail, 'detail', isNull)
            .having((e) => e.toString(), 'toString', isNot(contains('parol-123')))
            .having((e) => e.message, 'message', 'Telefon yoki parol xato')
            .having((e) => e.errorCode, 'errorCode', 'BAD_CREDENTIALS')),
      );
    });

    test('auth bo\'lmagan yo\'lda detail saqlanadi (tashxis uchun)', () async {
      final client = await _client(
          (req) async => http.Response('{"status":400,"detail":"texnik sabab"}', 400));

      await expectLater(
        client.getJson('/eshop/profile'),
        throwsA(isA<ApiException>().having((e) => e.detail, 'detail', 'texnik sabab')),
      );
    });

    test('token, header va so\'rov tanasi hech qachon log qilinmaydi', () async {
      final client = ApiClient(
        session: await _session(access: 'maxfiy-access', refresh: 'maxfiy-refresh'),
        appVersion: '1.0.5+5',
        languageCode: () => 'uz',
        httpClient: MockClient((req) async => http.Response('xato', 500)),
        logSink: logs.add,
      );

      await expectLater(
        client.postJson('/eshop/orders', body: const {'note': 'maxfiy-izoh'}),
        throwsA(isA<ApiException>()),
      );

      final all = logs.join('\n');
      expect(all, isNotEmpty);
      for (final secret in [
        'maxfiy-access',
        'maxfiy-refresh',
        'maxfiy-izoh',
        'Bearer',
        'Authorization',
        'X-Tenant-ID',
      ]) {
        expect(all, isNot(contains(secret)), reason: secret);
      }
    });

    test('2xx lekin JSON emas: 503 ApiException va log (captive portal)', () async {
      final client = await _client(
          (req) async => http.Response('<html>Wi-Fi login</html>', 200));

      await expectLater(
        client.getJson('/eshop/profile'),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 503)
            .having((e) => e.detail, 'detail', contains('JSON'))),
      );

      expect(logs, hasLength(1));
      expect(logs.single, contains('200'));
      expect(logs.single, contains('<html>Wi-Fi login</html>'));
    });

    test('2xx JSON emas, lekin redaksiya yo\'lida: tana log qilinmaydi', () async {
      final client = await _client((req) async => http.Response('<html>parol-123</html>', 200));

      await expectLater(
        client.postJson('/eshop/auth/login', body: const {}, auth: false),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );

      expect(logs.single, contains('200'));
      expect(logs.single, isNot(contains('parol-123')));
    });
  });

  group('JSON bo\'lmagan 2xx va transport xatolari', () {
    test('faqat bo\'sh joydan iborat 2xx tana 503 ApiException bo\'ladi', () async {
      final client = await _client((req) async => http.Response('  \n ', 200));

      await expectLater(
        client.getJson('/eshop/profile'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    test('yaroqsiz UTF-8 li 2xx tana 503 ApiException bo\'ladi', () async {
      final client =
          await _client((req) async => http.Response.bytes([0xff, 0xfe, 0x7b], 200));

      await expectLater(
        client.getJson('/eshop/profile'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    test('503 ApiException foydalanuvchiga umumiy matn beradi, sababi detail da', () async {
      final client = await _client((req) async => http.Response('<html/>', 200));

      try {
        await client.getJson('/eshop/profile');
        fail('ApiException kutilgan edi');
      } on ApiException catch (e) {
        expect(e.message, 'Server vaqtincha javob bermayapti');
        expect(e.detail, isNotEmpty);
      }
    });

    final transport = <String, Object Function()>{
      'TimeoutException': () => TimeoutException('25s'),
      'ClientException': () => http.ClientException('connection reset', Uri.parse('https://x/y?q=maxfiy')),
      'SocketException': () => const SocketException('Failed host lookup'),
      // `TlsException` ning avlodlari: `SocketException` emas, klient o'ramaydi.
      // Captive portal, TLS interception va noto'g'ri soat shularni beradi.
      'HandshakeException': () => const HandshakeException('wrong version number'),
      'CertificateException': () => const CertificateException('certificate expired'),
    };

    for (final entry in transport.entries) {
      test('${entry.key}: xom holda chiqmaydi, 503 ApiException bo\'ladi', () async {
        final client = await _client((req) async => throw entry.value());

        await expectLater(
          client.getJson('/eshop/profile'),
          throwsA(isA<ApiException>()
              .having((e) => e.status, 'status', 503)
              .having((e) => e.message, 'message', 'Server vaqtincha javob bermayapti')
              .having((e) => e.detail, 'detail', contains(entry.key))),
        );
        await expectLater(
          client.postJson('/eshop/orders', body: const {'a': 1}),
          throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
        );

        expect(logs, isNotEmpty);
        expect(logs.join('\n'), contains(entry.key));
        // Istisno matnidagi URL/query logga tushmaydi.
        expect(logs.join('\n'), isNot(contains('maxfiy')));
      });
    }

    test('SessionExpired transport xatosi sifatida o\'ralmaydi', () async {
      // 401 + rad etilgan refresh: SessionExpired o'z holicha chiqishi kerak.
      final session = await _session();
      final client = ApiClient(
        session: session,
        appVersion: '1.0.5+5',
        languageCode: () => 'uz',
        httpClient: MockClient((req) async => http.Response('', 401)),
      );

      await expectLater(client.getJson('/eshop/profile'), throwsA(isA<SessionExpired>()));
    });

    test('4xx/5xx javoblar transport xatosi sifatida qayta o\'ralmaydi', () async {
      final client = await _client((req) async => http.Response('{"message":"Yomon"}', 400));

      await expectLater(
        client.getJson('/eshop/profile'),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 400)
            .having((e) => e.message, 'message', 'Yomon')),
      );
    });
  });

  group('Timeout', () {
    // Javob hech qachon kelmaydi; vaqt `fakeAsync` da sun'iy o'tkaziladi.
    Future<ApiClient> hanging() => _client((req) => Completer<http.Response>().future);

    test('standart timeout 25 soniya', () async {
      final client = await hanging();

      fakeAsync((async) {
        final r = track(client.getJson('/eshop/profile'));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 24));
        expect(r.done(), isFalse);
        async.elapse(const Duration(seconds: 2));
        expect(r.done(), isTrue);
        expect(r.error(), isA<ApiException>().having((e) => e.status, 'status', 503));
      });
    });

    test('so\'rovga berilgan timeout hurmat qilinadi (GET va POST)', () async {
      final client = await hanging();

      fakeAsync((async) {
        final get = track(client.getJson('/eshop/profile', timeout: const Duration(seconds: 5)));
        final post = track(client.postJson('/eshop/orders',
            body: const {'a': 1}, timeout: const Duration(seconds: 5)));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 6));
        expect(get.done(), isTrue, reason: '5 soniyalik timeout 25 ga e\'tibor bermasligi kerak');
        expect(post.done(), isTrue);
        expect(get.error(), isA<ApiException>());
      });
    });
  });

  group('Query logga tushmaydi', () {
    test('so\'rovning query qismi log qilinmaydi', () async {
      final client = await _client((req) async => http.Response('xato', 500));

      await expectLater(
        client.getJson('/eshop/products/search', query: {'q': 'maxfiy-qidiruv'}),
        throwsA(isA<ApiException>()),
      );

      expect(logs.single, isNot(contains('maxfiy-qidiruv')));
    });
  });

  group('Metodlar: PUT, DELETE, bytes', () {
    test('putJson: PUT, JSON tana va Content-Type', () async {
      late http.Request seen;
      final client = await _client((req) async {
        seen = req;
        return http.Response('{"id":3}', 200);
      });

      final result = await client.putJson('/eshop/retail-prices', body: const {'p': 1});

      expect(result, {'id': 3});
      expect(seen.method, 'PUT');
      expect(seen.body, '{"p":1}');
      expect(seen.headers['Content-Type'], contains('application/json'));
      expect(seen.headers['Authorization'], 'Bearer a1');
    });

    test('deleteJson: DELETE, tanasiz; 204 null qaytaradi', () async {
      late http.Request seen;
      final client = await _client((req) async {
        seen = req;
        return http.Response('', 204);
      });

      final result = await client.deleteJson('/eshop/saved-cards/7');

      expect(result, isNull);
      expect(seen.method, 'DELETE');
      expect(seen.url.path, '/eshop/saved-cards/7');
      expect(seen.body, isEmpty);
      expect(seen.headers.containsKey('Content-Type'), isFalse);
    });

    test('getBytes: PDF baytlari o\'zgarishsiz qaytadi, Accept sozlanadi', () async {
      // %PDF- va UTF-8 bo'lmagan baytlar: JSON sifatida o'qilsa yiqiladi.
      final pdf = [0x25, 0x50, 0x44, 0x46, 0x2d, 0xff, 0xfe, 0x00, 0x80];
      late http.Request seen;
      final client = await _client((req) async {
        seen = req;
        return http.Response.bytes(pdf, 200, headers: {'content-type': 'application/pdf'});
      });

      final bytes =
          await client.getBytes('/eshop/mixed-invoice/5/print', accept: 'application/pdf');

      expect(bytes, pdf);
      expect(seen.method, 'GET');
      expect(seen.headers['Accept'], 'application/pdf');
      expect(seen.headers['Authorization'], 'Bearer a1');
    });

    test('getBytes: standart Accept */*, JSON metodlarniki application/json', () async {
      final accepts = <String?>[];
      final client = await _client((req) async {
        accepts.add(req.headers['Accept']);
        return http.Response('{}', 200);
      });

      await client.getBytes('/eshop/x');
      await client.getJson('/eshop/x');
      await client.putJson('/eshop/x', body: const {});
      await client.deleteJson('/eshop/x');

      expect(accepts, ['*/*', 'application/json', 'application/json', 'application/json']);
    });

    test('getBytes: xato javob ApiException bo\'ladi (bayt sifatida qaytmaydi)', () async {
      final client = await _client((req) async =>
          http.Response('{"status":409,"businessRule":"X","message":"Yomon"}', 409));

      await expectLater(
        client.getBytes('/eshop/mixed-invoice/5/print'),
        throwsA(isA<ApiException>().having((e) => e.businessRule, 'rule', 'X')),
      );
      expect(logs.single, contains('GET /eshop/mixed-invoice/5/print -> 409'));
    });
  });

  group('Ildiz turi: getObject / getList / postObject / postList', () {
    Future<ApiClient> replying(String body, [int status = 200]) =>
        _client((req) async => http.Response(body, status));

    test('to\'g\'ri tur qaytadi', () async {
      expect(await (await replying('{"a":1}')).getObject('/x'), {'a': 1});
      expect(await (await replying('[1,2]')).getList('/x'), [1, 2]);
      expect(await (await replying('{"a":1}')).postObject('/x', body: const {}), {'a': 1});
      expect(await (await replying('[1,2]')).postList('/x', body: const {}), [1, 2]);
    });

    test('massiv o\'rniga obyekt va aksincha: xom TypeError emas, 503 ApiException', () async {
      final object = await replying('{"a":1}');
      final list = await replying('[1]');

      for (final call in <Future<Object?> Function()>[
        () => list.getObject('/x'),
        () => list.postObject('/x', body: const {}),
        () => object.getList('/x'),
        () => object.postList('/x', body: const {}),
      ]) {
        await expectLater(
          call(),
          throwsA(isA<ApiException>()
              .having((e) => e.status, 'status', 503)
              .having((e) => e.detail, 'detail', contains('kutilganday emas'))),
        );
      }
    });

    for (final body in ['null', '"matn"', '42', 'true', '']) {
      test('2xx tana `$body` obyekt yoki massiv kutilganda 503 ApiException', () async {
        await expectLater(
          (await replying(body)).getObject('/x'),
          throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
        );
        await expectLater(
          (await replying(body)).getList('/x'),
          throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
        );
      });
    }

    // To'g'ri JSON, noto'g'ri tur: bu muvaffaqiyatli javob, ya'ni mijozning
    // shaxsiy ma'lumoti. Logga faqat turlar tushadi (release da ham logcat va
    // keyin AppMetrica ga ketadi).
    const pii = '"name":"Ali Valiyev","phone":"+998901234567","tin":"123456789"';

    test('noto\'g\'ri tur log qilinadi: status va turlar, lekin tana emas', () async {
      await expectLater(
          (await replying('[{$pii}]')).getObject('/eshop/profile'),
          throwsA(isA<ApiException>()));
      await expectLater(
          (await replying('{$pii}')).getList('/eshop/payment-cards'),
          throwsA(isA<ApiException>()));

      expect(logs, hasLength(2));
      expect(logs[0], contains('GET /eshop/profile -> 200'));
      expect(logs[0], contains('kutilgan obyekt, kelgan massiv'));
      expect(logs[1], contains('GET /eshop/payment-cards -> 200'));
      expect(logs[1], contains('kutilgan massiv, kelgan obyekt'));
      for (final value in ['Ali', 'Valiyev', '998901234567', '123456789']) {
        expect(logs.join('\n'), isNot(contains(value)), reason: value);
      }
    });

    test('noto\'g\'ri tur: ApiException.detail ham tanasiz', () async {
      try {
        await (await replying('[{$pii}]')).getObject('/eshop/profile');
        fail('ApiException kutilgan edi');
      } on ApiException catch (e) {
        expect(e.detail, contains('kutilgan obyekt, kelgan massiv'));
        expect(e.toString(), isNot(contains('Valiyev')));
        expect(e.detail, isNot(contains('Valiyev')));
      }
    });

    test('tugallanmagan JSON (uzilgan ulanish) tanasi ham logga tushmaydi', () async {
      // JSON sifatida o'qilmaydi, lekin ichida mijoz ma'lumoti bor.
      await expectLater(
        (await replying('{$pii,"address":"Toshkent, Chilonzor 5')).getObject('/eshop/profile'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );

      expect(logs.single, contains('GET /eshop/profile -> 200'));
      expect(logs.single, isNot(contains('Valiyev')));
      expect(logs.single, isNot(contains('Chilonzor')));
    });

    test('JSON emas (HTML) tanasining boshi log qilinadi, 500 belgigacha', () async {
      final html = '<html>${'x' * 1000}</html>';
      await expectLater(
          (await replying(html)).getObject('/eshop/profile'), throwsA(isA<ApiException>()));

      expect(logs.single, contains('<html>xxxx'));
      final longest = RegExp('x+').allMatches(logs.single).map((m) => m.group(0)!.length);
      expect(longest.fold<int>(0, (a, b) => a > b ? a : b), lessThan(500));
    });

    test('getJson ildiz turini tekshirmaydi', () async {
      expect(await (await replying('[1]')).getJson('/x'), [1]);
      expect(await (await replying('"matn"')).getJson('/x'), 'matn');
      expect(await (await replying('null')).getJson('/x'), isNull);
    });

    test('non-2xx obyekt metodlarida ham o\'z statusi bilan ApiException', () async {
      await expectLater(
        (await replying('{"status":409,"message":"Yomon"}', 409)).getObject('/x'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
      );
    });
  });

  group('auth ning standart qiymati', () {
    test('/eshop/auth/** da Authorization yuborilmaydi va 401 refresh boshlamaydi', () async {
      var refreshCalls = 0;
      late http.Request seen;
      final session = await _session();
      final client = makeClient(session, (req) async {
        if (req.url.path.endsWith('/auth/refresh')) refreshCalls++;
        seen = req;
        return http.Response('{"status":401,"message":"Parol noto\'g\'ri"}', 401);
      }, logs: logs);

      await expectLater(
        client.postJson('/eshop/auth/login', body: const {'phone': '+998901234567'}),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)),
      );

      expect(seen.headers.containsKey('Authorization'), isFalse);
      expect(refreshCalls, 0);
      expect(session.isLoggedIn, isTrue);
    });

    test('boshqa yo\'llarda Authorization yuboriladi', () async {
      late http.Request seen;
      final client = await _client((req) async {
        seen = req;
        return http.Response('{}', 200);
      });

      await client.getJson('/eshop/profile');

      expect(seen.headers['Authorization'], 'Bearer a1');
    });

    test('auth: true bilan /eshop/auth/** da ham token yuboriladi', () async {
      late http.Request seen;
      final client = await _client((req) async {
        seen = req;
        return http.Response('{}', 200);
      });

      await client.postJson('/eshop/auth/change-password', body: const {}, auth: true);

      expect(seen.headers['Authorization'], 'Bearer a1');
    });

    test('auth: false bilan oddiy yo\'lda token yuborilmaydi', () async {
      late http.Request seen;
      final client = await _client((req) async {
        seen = req;
        return http.Response('{}', 200);
      });

      await client.getJson('/eshop/products', auth: false);

      expect(seen.headers.containsKey('Authorization'), isFalse);
    });
  });

  group('tenant', () {
    for (final blank in const ['', ' ', '\t']) {
      test('bo\'sh tenant ("${blank.replaceAll('\t', r'\t')}") so\'rovni umuman yubormaydi', () async {
        // `ApiConfig.tenantDubai` hozir `''`: login oldidagi chaqiruvlar uni shundayligicha
        // uzatadi. Jimgina bo'sh `X-Tenant-ID` ketmasligi kerak.
        var calls = 0;
        final client = makeClient(Session(store: InMemorySecureStore()), (req) async {
          calls++;
          return http.Response('{}', 200);
        }, logs: logs);

        await expectLater(
            client.getJson('/eshop/auth/company', tenant: blank), throwsA(isA<ArgumentError>()));
        await expectLater(client.postObject('/eshop/auth/login', tenant: blank, body: const {}),
            throwsA(isA<ArgumentError>()));

        expect(calls, 0);
      });
    }

    test('tenant berilmagan (null) bo\'lsa bu xato emas', () async {
      final client = makeClient(Session(store: InMemorySecureStore()),
          (req) async => http.Response('{}', 200),
          logs: logs);

      await client.getJson('/eshop/auth/company', tenant: null);
    });

    test('so\'rovdagi tenant sessiyadagisini almashtiradi', () async {
      final seen = <String?>[];
      final client = await _client((req) async {
        seen.add(req.headers['X-Tenant-ID']);
        return http.Response('{}', 200);
      }); // sessiya tenanti: djolis

      await client.postJson('/eshop/auth/login', body: const {}, tenant: 'dubai');
      await client.getJson('/eshop/profile', tenant: 'dubai');
      await client.getJson('/eshop/profile');

      expect(seen, ['dubai', 'dubai', 'djolis']);
    });

    test('sessiya ham, tenant ham yo\'q bo\'lsa standart tenant', () async {
      final seen = <String?>[];
      final client = makeClient(Session(store: InMemorySecureStore()), (req) async {
        seen.add(req.headers['X-Tenant-ID']);
        return http.Response('{}', 200);
      }, logs: logs);

      await client.getJson('/eshop/auth/company');
      await client.getJson('/eshop/auth/company', tenant: 'dubai');

      expect(seen, ['djolis', 'dubai']);
    });
  });

  group('Redaksiya va log manzili', () {
    test('/eshop/auth/company tanasi log qilinadi, login ning tanasi esa yo\'q', () async {
      // `company` — tokensiz, sirsiz GET; shartnoma o'zgarishini aynan shu log
      // ushlaydi. Prefiks ostidagi qolgani yopiq.
      final client = await _client((req) async => http.Response(
          req.url.path.endsWith('/company')
              ? '{"message":"company-xato-tanasi"}'
              : '{"message":"login-xato-tanasi"}',
          400));

      await expectLater(client.getJson('/eshop/auth/company'), throwsA(isA<ApiException>()));
      await expectLater(
          client.postJson('/eshop/auth/login', body: const {}), throwsA(isA<ApiException>()));

      expect(logs, hasLength(2));
      expect(logs[0], contains('GET /eshop/auth/company -> 400'));
      expect(logs[0], contains('company-xato-tanasi'));
      expect(logs[1], contains('POST /eshop/auth/login -> 400'));
      expect(logs[1], isNot(contains('login-xato-tanasi')));
    });

    test('company dan boshqa, unga o\'xshash yo\'l (companyX, yo\'l oxiri) yopiq qoladi', () async {
      final client = await _client((req) async => http.Response('echo: parol-123', 400));

      await expectLater(client.getJson('/eshop/auth/company-secret'), throwsA(isA<ApiException>()));
      await expectLater(
          client.getJson('/eshop/auth/x/eshop/auth/company'), throwsA(isA<ApiException>()));

      expect(logs.join('\n'), isNot(contains('parol-123')));
    });

    test('/eshop/auth/ ostidagi ro\'yxatda yo\'q endpointning tanasi ham log qilinmaydi', () async {
      final client = await _client((req) async => http.Response('echo: parol-123', 400));

      await expectLater(
        client.postJson('/eshop/auth/yangi-endpoint', body: const {}),
        throwsA(isA<ApiException>()),
      );

      expect(logs.single, contains('400'));
      expect(logs.single, isNot(contains('parol-123')));
    });

    test('yo\'lga qo\'shilgan ?x= logga tushmaydi va redaksiyani chetlab o\'tmaydi', () async {
      final client = await _client((req) async => http.Response('echo: parol-123', 400));

      await expectLater(
        client.postJson('/eshop/auth/login?x=maxfiy', body: const {}),
        throwsA(isA<ApiException>()),
      );

      expect(logs.single, contains('POST /eshop/auth/login -> 400'));
      expect(logs.single, isNot(contains('maxfiy')));
      expect(logs.single, isNot(contains('parol-123')));
    });

    test('yo\'ldagi ?x= oddiy endpointda ham logga tushmaydi', () async {
      final client = await _client((req) async => http.Response('xato', 500));

      await expectLater(
        client.getJson('/eshop/orders?token=maxfiy'),
        throwsA(isA<ApiException>()),
      );

      expect(logs.single, contains('GET /eshop/orders -> 500'));
      expect(logs.single, isNot(contains('maxfiy')));
    });

    test('logSink berilmasa log debugPrint ga tushadi', () async {
      final printed = <String>[];
      final original = debugPrint;
      debugPrint = (String? m, {int? wrapWidth}) => printed.add(m ?? '');
      addTearDown(() => debugPrint = original);
      final client = ApiClient(
        session: await _session(),
        appVersion: '1.0.5+5',
        languageCode: () => 'uz',
        httpClient: MockClient((req) async => http.Response('xato', 500)),
      );

      await expectLater(client.getJson('/eshop/profile'), throwsA(isA<ApiException>()));

      expect(printed.single, contains('GET /eshop/profile -> 500'));
    });

    test('logSink berilsa debugPrint ishlatilmaydi', () async {
      final printed = <String>[];
      final original = debugPrint;
      debugPrint = (String? m, {int? wrapWidth}) => printed.add(m ?? '');
      addTearDown(() => debugPrint = original);
      final client = await _client((req) async => http.Response('xato', 500));

      await expectLater(client.getJson('/eshop/profile'), throwsA(isA<ApiException>()));

      expect(logs, hasLength(1));
      expect(printed, isEmpty);
    });
  });
}
