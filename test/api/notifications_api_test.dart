import 'dart:convert';

import 'package:flutter_djolis/api/notifications_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';

/// Tasmaning bitta qatori (§1).
///
/// Matn ataylab ASCII: `http.Response` tanani Latin-1 bilan kodlaydi va
/// kirillcha / tipografik belgi testni javob qurishdayoq yiqitadi.
String _row(int id, {String type = 'BROADCAST', bool isRead = false}) =>
    '{"id":$id,"type":"$type","title":"Yangi aksiya","body":"Oktyabr chegirmasi",'
    '"imageUrl":"/files/broadcast/$id.jpg","mediaUrl":null,"mediaType":null,'
    '"referenceType":"BROADCAST","referenceId":55,"isRead":$isRead,'
    '"insertAt":"2026-10-22T10:15:00","readAt":null}';

String _page(String content) =>
    '{"page":0,"size":20,"totalElements":1,"totalPages":1,'
    '"first":true,"last":true,"sort":"insertAt,desc","content":[$content]}';

String _story(int id, {String mediaType = 'IMAGE'}) =>
    '{"id":$id,"caption":"Yangi mahsulot","mediaType":"$mediaType",'
    '"mediaUrl":"/files/stories/$id.jpg",'
    '"thumbnailUrl":"/files/stories/$id-thumb.jpg",'
    '"durationSeconds":5,"expiresAt":"2026-10-25T23:59:00"}';

// Jonli serverdan olingan haqiqiy shakl: aniq sabab `businessRule` da,
// `errorCode` esa umumiy `DOC_BUSINESS_VIOLATION`.
const _businessViolation =
    '{"type":"https://erp.inwens.com/problems/document/business",'
    '"title":"Document Business Rule Violation","status":409,'
    '"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"ESHOP_NO_ROUTE_WAREHOUSE",'
    '"message":"Sizga ombor biriktirilmagan","customerId":4410}';

Future<NotificationsApi> _api(MockClientHandler handler, {List<String>? logs}) async =>
    NotificationsApi(makeClient(await loggedInSession(), handler, logs: logs));

/// So'rov ketmasligini tekshirish uchun: har qanday chaqiruvni yiqitadi.
Future<http.Response> _neverCalled(http.BaseRequest req) async {
  fail('so\'rov yuborilmasligi kerak edi: ${req.method} ${req.url}');
}

void main() {
  group('list', () {
    test('GET /eshop/notifications?page=&size=', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_row(1201)), 200);
      });

      final rows = await api.list();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/notifications');
      expect(seen.url.queryParameters, {'page': '0', 'size': '20'});
      expect(rows, hasLength(1));
      expect(rows.single.id, 1201);
      expect(rows.single.isBroadcast, isTrue);
    });

    test('page va size uzatiladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_row(1)), 200);
      });

      await api.list(page: 3, size: 50);

      expect(seen.url.queryParameters, {'page': '3', 'size': '50'});
    });

    test('size maxPageSize gacha kesiladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_page(_row(1)), 200);
      });

      await api.list(size: 500);

      expect(seen.url.queryParameters['size'], '${NotificationsApi.maxPageSize}');
    });

    test('server tartibi saqlanadi (eng yangisi birinchi)', () async {
      final api = await _api(
        (req) async => http.Response(
          _page('${_row(1203)},${_row(1202)},${_row(1201)}'),
          200,
        ),
      );

      final rows = await api.list();

      expect(rows.map((r) => r.id), [1203, 1202, 1201]);
    });

    test('buzuq qator tashlanadi, qolgani qoladi', () async {
      final api = await _api(
        (req) async => http.Response(
          _page('${_row(1201)},{"type":"GENERAL"},"qator",${_row(1203)}'),
          200,
        ),
      );

      final rows = await api.list();

      expect(rows.map((r) => r.id), [1201, 1203]);
    });

    test('content massiv bo\'lmasa ApiException (jim bo\'sh tasma emas)', () async {
      final api = await _api(
        (req) async => http.Response('{"page":0,"content":{}}', 200),
      );

      await expectLater(
        api.list(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    test('ildizi massiv bo\'lgan 200 xom TypeError emas, ApiException', () async {
      final api = await _api((req) async => http.Response('[]', 200));

      await expectLater(api.list(), throwsA(isA<ApiException>()));
    });

    test('bo\'sh content — xato emas', () async {
      final api = await _api(
        (req) async => http.Response(
          '{"page":0,"size":20,"totalElements":0,"totalPages":0,'
          '"first":true,"last":true,"sort":"insertAt,desc","content":[]}',
          200,
        ),
      );

      expect(await api.list(), isEmpty);
    });

    test('manfiy page: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(api.list(page: -1), throwsA(isA<ArgumentError>()));
    });

    test('size 0 yoki manfiy: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(api.list(size: 0), throwsA(isA<ArgumentError>()));
      await expectLater(api.list(size: -5), throwsA(isA<ArgumentError>()));
    });
  });

  group('unreadCount', () {
    test('GET /eshop/notifications/unread-count, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('{"count":3}', 200);
      });

      final count = await api.unreadCount();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/notifications/unread-count');
      expect(seen.url.hasQuery, isFalse);
      expect(count, 3);
    });

    test('nol badge o\'qiladi', () async {
      final api = await _api((req) async => http.Response('{"count":0}', 200));

      expect(await api.unreadCount(), 0);
    });

    test('count yo\'q bo\'lsa ApiException, 0 emas', () async {
      final api = await _api((req) async => http.Response('{}', 200));

      await expectLater(
        api.unreadCount(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    test('count satr bo\'lsa ApiException', () async {
      final api = await _api((req) async => http.Response('{"count":"3"}', 200));

      await expectLater(api.unreadCount(), throwsA(isA<ApiException>()));
    });

    test('kasr count jimgina yaxlitlanmaydi', () async {
      final api = await _api((req) async => http.Response('{"count":3.5}', 200));

      await expectLater(api.unreadCount(), throwsA(isA<ApiException>()));
    });

    test('manfiy count serverning nosozligi deb qaraladi', () async {
      final api = await _api((req) async => http.Response('{"count":-1}', 200));

      await expectLater(api.unreadCount(), throwsA(isA<ApiException>()));
    });

    test('xom son (obyektsiz) javob ApiException', () async {
      final api = await _api((req) async => http.Response('3', 200));

      await expectLater(api.unreadCount(), throwsA(isA<ApiException>()));
    });
  });

  group('markRead', () {
    test('POST /eshop/notifications/{id}/read, tanasiz', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('', 204);
      });

      await api.markRead(1201);

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/notifications/1201/read');
      expect(seen.url.hasQuery, isFalse);
      expect(seen.body, isEmpty);
    });

    test('404 (boshqa mijozning id\'si) tarjima qilinmaydi', () async {
      final api = await _api(
        (req) async => http.Response('{"status":404,"message":"Topilmadi"}', 404),
      );

      await expectLater(
        api.markRead(1201),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)),
      );
    });

    test('id 0 yoki manfiy: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(api.markRead(0), throwsA(isA<ArgumentError>()));
      await expectLater(api.markRead(-7), throwsA(isA<ArgumentError>()));
    });
  });

  group('markAllRead', () {
    test('POST /eshop/notifications/read-all, tanasiz', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('{"updated":7}', 200);
      });

      await api.markAllRead();

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/notifications/read-all');
      expect(seen.url.hasQuery, isFalse);
      expect(seen.body, isEmpty);
    });

    test('javob tanasi bo\'sh bo\'lsa ham yiqilmaydi', () async {
      final api = await _api((req) async => http.Response('', 204));

      await api.markAllRead();
    });
  });

  group('stories', () {
    test('GET /eshop/stories, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('[${_story(12)}]', 200);
      });

      final stories = await api.stories();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/stories');
      expect(seen.url.hasQuery, isFalse);
      expect(stories, hasLength(1));
      expect(stories.single.id, 12);
      expect(stories.single.isImage, isTrue);
    });

    test('bo\'sh ro\'yxat — normal holat (blok yashiriladi, Q27)', () async {
      final api = await _api((req) async => http.Response('[]', 200));

      expect(await api.stories(), isEmpty);
    });

    test('buzuq element tashlanadi', () async {
      final api = await _api(
        (req) async => http.Response('[${_story(12)},{"caption":"idsiz"},${_story(14)}]', 200),
      );

      expect((await api.stories()).map((s) => s.id), [12, 14]);
    });

    test('server tartibi saqlanadi', () async {
      final api = await _api(
        (req) async => http.Response('[${_story(14)},${_story(12)},${_story(13)}]', 200),
      );

      expect((await api.stories()).map((s) => s.id), [14, 12, 13]);
    });

    test('ildizi obyekt bo\'lgan 200 ApiException', () async {
      final api = await _api((req) async => http.Response('{}', 200));

      await expectLater(
        api.stories(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('registerFcmToken', () {
    test('POST /eshop/fcm-token/register, uchta maydonli tana', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('', 204);
      });

      await api.registerFcmToken(
        token: 'fYz-token',
        deviceId: 'a1b2c3d4',
        deviceType: 'android',
      );

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/fcm-token/register');
      expect(seen.url.hasQuery, isFalse);
      expect(jsonDecode(seen.body), {
        'token': 'fYz-token',
        'deviceId': 'a1b2c3d4',
        'deviceType': 'android',
      });
    });

    test('ios ham qabul qilinadi', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('', 204);
      });

      await api.registerFcmToken(token: 't', deviceId: 'd', deviceType: 'ios');

      expect((jsonDecode(seen.body) as Map)['deviceType'], 'ios');
    });

    test('atrofidagi bo\'shliqlar olib tashlanadi', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('', 204);
      });

      await api.registerFcmToken(
        token: '  fYz-token  ',
        deviceId: '  a1b2  ',
        deviceType: 'android',
      );

      expect(jsonDecode(seen.body),
          {'token': 'fYz-token', 'deviceId': 'a1b2', 'deviceType': 'android'});
    });

    test('512 belgili token o\'tadi (chegara ichida)', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('', 204);
      });

      final token = 'a' * NotificationsApi.maxFcmTokenLength;
      await api.registerFcmToken(token: token, deviceId: 'd', deviceType: 'ios');

      expect(((jsonDecode(seen.body) as Map)['token'] as String).length, 512);
    });

    test('513 belgili token: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(
        api.registerFcmToken(
          token: 'a' * (NotificationsApi.maxFcmTokenLength + 1),
          deviceId: 'd',
          deviceType: 'ios',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('bo\'sh token: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(
        api.registerFcmToken(token: '  ', deviceId: 'd', deviceType: 'ios'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('bo\'sh deviceId: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(
        api.registerFcmToken(token: 't', deviceId: '', deviceType: 'ios'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('noma\'lum yoki katta harfli deviceType: ArgumentError', () async {
      final api = await _api(_neverCalled);

      await expectLater(
        api.registerFcmToken(token: 't', deviceId: 'd', deviceType: 'Android'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        api.registerFcmToken(token: 't', deviceId: 'd', deviceType: 'web'),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('removeFcmToken', () {
    test('POST /eshop/fcm-token/remove, faqat token tanada', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('', 204);
      });

      await api.removeFcmToken('fYz-token');

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/fcm-token/remove');
      expect(seen.url.hasQuery, isFalse);
      expect(jsonDecode(seen.body), {'token': 'fYz-token'});
    });

    test('uzun token tekshirilmaydi: ro\'yxatdagi tokenni o\'chirish mumkin', () async {
      late http.Request seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('', 204);
      });

      await api.removeFcmToken('a' * 600);

      expect(((jsonDecode(seen.body) as Map)['token'] as String).length, 600);
    });

    test('bo\'sh token: ArgumentError, so\'rov ketmaydi', () async {
      final api = await _api(_neverCalled);

      await expectLater(api.removeFcmToken('   '), throwsA(isA<ArgumentError>()));
    });

    test('xato chaqiruvchiga o\'tadi (chiqishni to\'xtatish qarori uniki)', () async {
      final api = await _api(
        (req) async => http.Response('{"status":500,"message":"Server xatosi"}', 500),
      );

      await expectLater(api.removeFcmToken('t'), throwsA(isA<ApiException>()));
    });
  });

  group('409 jonli shakli', () {
    test('businessRule bo\'yicha tarmoqlanadi, errorCode umumiy qoladi', () async {
      final api = await _api((req) async => http.Response(_businessViolation, 409));

      await expectLater(
        api.list(),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.errorCode, 'errorCode', 'DOC_BUSINESS_VIOLATION')
            .having((e) => e.businessRule, 'businessRule', 'ESHOP_NO_ROUTE_WAREHOUSE')
            .having((e) => e.isNoRouteWarehouse, 'isNoRouteWarehouse', isTrue)
            .having((e) => e.message, 'message', 'Sizga ombor biriktirilmagan')),
      );
    });

    test('hujjat bo\'yicha bu blokda kutilmaydi, lekin kelsa ham yiqilmaydi', () async {
      // Q126: notifications omborsiz mijozda ham ishlaydi. Shunga qaramay
      // javob xom `TypeError` emas, [ApiException] bo'lib chiqadi.
      final api = await _api((req) async => http.Response(_businessViolation, 409));

      await expectLater(api.stories(), throwsA(isA<ApiException>()));
      await expectLater(api.unreadCount(), throwsA(isA<ApiException>()));
    });
  });

  group('Log', () {
    test('FCM token hech qanday log qatoriga tushmaydi', () async {
      final logs = <String>[];
      const secret = 'fYz-MAXFIY-FCM-TOKEN-123';
      final api = NotificationsApi(makeClient(
        await loggedInSession(access: 'maxfiy-token-xyz'),
        (req) async => http.Response('{"status":500,"message":"Server xatosi"}', 500),
        logs: logs,
      ));

      await expectLater(
        api.registerFcmToken(
          token: secret,
          deviceId: 'MAXFIY-DEVICE-ID',
          deviceType: 'android',
        ),
        throwsA(isA<ApiException>()),
      );
      await expectLater(api.removeFcmToken(secret), throwsA(isA<ApiException>()));

      expect(logs, hasLength(2));
      final joined = logs.join('\n');
      // So'rov tanasi umuman log qilinmaydi — token ham, deviceId ham.
      expect(joined, isNot(contains(secret)));
      expect(joined, isNot(contains('MAXFIY-DEVICE-ID')));
      // Sessiya tokeni va headerlar ham.
      expect(joined, isNot(contains('maxfiy-token-xyz')));
      expect(joined, isNot(contains('Bearer')));
      expect(joined, isNot(contains('Authorization')));
      expect(joined, isNot(contains('X-Tenant-ID')));
      expect(joined, isNot(contains('1.0.5+5')));
    });

    test('muvaffaqiyatli FCM chaqiruvi umuman log yozmaydi', () async {
      final logs = <String>[];
      final api = NotificationsApi(makeClient(
        await loggedInSession(),
        (req) async => http.Response('', 204),
        logs: logs,
      ));

      await api.registerFcmToken(
        token: 'fYz-MAXFIY-FCM-TOKEN-123',
        deviceId: 'd',
        deviceType: 'ios',
      );
      await api.removeFcmToken('fYz-MAXFIY-FCM-TOKEN-123');

      expect(logs, isEmpty);
    });

    test('ArgumentError da ham hech narsa log qilinmaydi', () async {
      final logs = <String>[];
      final api = NotificationsApi(makeClient(
        await loggedInSession(),
        _neverCalled,
        logs: logs,
      ));

      await expectLater(
        api.registerFcmToken(
          token: 'fYz-MAXFIY-FCM-TOKEN-123',
          deviceId: 'd',
          deviceType: 'web',
        ),
        throwsA(isA<ArgumentError>()),
      );

      expect(logs, isEmpty);
    });

    test('tasma va stories chaqiruvlari mijoz matnini logga yozmaydi', () async {
      final logs = <String>[];
      final api = NotificationsApi(makeClient(
        await loggedInSession(access: 'maxfiy-token-xyz'),
        (req) async => http.Response('{"status":500,"message":"Server xatosi"}', 500),
        logs: logs,
      ));

      final calls = <Future<Object?> Function()>[
        api.list,
        api.unreadCount,
        () => api.markRead(1201),
        api.markAllRead,
        api.stories,
      ];
      for (final call in calls) {
        await expectLater(call(), throwsA(isA<ApiException>()));
      }

      expect(logs, hasLength(calls.length));
      final joined = logs.join('\n');
      expect(joined, isNot(contains('maxfiy-token-xyz')));
      expect(joined, isNot(contains('Bearer')));
    });
  });
}
