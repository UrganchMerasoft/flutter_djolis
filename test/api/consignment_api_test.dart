import 'dart:convert';

import 'package:flutter_djolis/api/consignment_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';

const _config =
    '{"mode":"OPTIONAL","enabled":true,"canConfirm":true,"openCount":1}';

const _row = '{"id":4120,"transferNumber":"TRN-004120","direction":"IN",'
    '"status":"DISPATCHED","transferDate":"2026-11-09","receiveDate":null,'
    '"whId":512,"storeName":"Konsignatsiya — Akmal savdo","storeAddress":"Chilonzor 12",'
    '"lineCount":7,"totalQty":120.0,"driverName":"Bekzod Karimov",'
    '"vehicle":"01A123BC","customerConfirmedAt":null,"canConfirm":true}';

String _page(String content, {int size = 20}) =>
    '{"page":0,"size":$size,"totalElements":1,"totalPages":1,"first":true,'
    '"last":true,"sort":"transferDate,desc","content":[$content]}';

const _detail = '{"head":$_row,"notes":"2 ta quti","customerConfirmNote":null,'
    '"lines":[{"productId":1204,"productName":"Shampun 400 ml",'
    '"productCode":"SH-400","qty":24.0,"uomName":"dona","batchNo":null},'
    '{"productId":1560,"productName":"Sovun 90 g","productCode":"SV-90",'
    '"qty":96.0,"uomName":"dona","batchNo":"L2409"}]}';

const _notConfirmable = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"TRANSFER_NOT_CONFIRMABLE",'
    '"message":"Yetkazmani tasdiqlab bo\'lmaydi","documentType":"TRANSFER"}';

const _dateInvalid = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"RECEIVE_DATE_INVALID","message":"Sana noto\'g\'ri"}';

/// `http.Response` sukut bo'yicha Latin-1 bilan kodlaydi — o'zbekcha va
/// ruscha matn shunda yiqiladi. Content-type UTF-8 ni ko'rsatadi.
http.Response _res(String body, [int status = 200]) => http.Response(
      body,
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Future<ConsignmentApi> _api(MockClientHandler handler) async =>
    ConsignmentApi(makeClient(await loggedInSession(), handler));

Map<String, dynamic> _body(http.BaseRequest request) =>
    jsonDecode((request as http.Request).body) as Map<String, dynamic>;

void main() {
  group('config', () {
    test('GET /eshop/consignment/config', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return _res(_config, 200);
      });

      final config = await api.config();

      expect(seen.url.path, '/eshop/consignment/config');
      expect(config.enabled, isTrue);
      expect(config.canConfirm, isTrue);
      expect(config.openCount, 1);
      expect(config.isRequired, isFalse);
    });

    test('deploygacha `404` — bu «o\'chiq», xato emas', () async {
      final api = await _api((req) async => _res('{"status":404}', 404));

      expect((await api.config()).enabled, isFalse);
    });

    test('har qanday xato bo\'limni yashiradi', () async {
      final api = await _api((req) async => _res('shart emas', 500));

      expect((await api.config()).enabled, isFalse);
    });

    test('`REQUIRED` — maslahat matni uchun', () async {
      final api = await _api((req) async =>
          _res('{"mode":"REQUIRED","enabled":true}', 200));

      expect((await api.config()).isRequired, isTrue);
    });
  });

  group('transfers', () {
    test('`scope=open` — kutayotganlar', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return _res(_page(_row), 200);
      });

      final rows = await api.transfers();

      expect(seen.url.path, '/eshop/consignment/transfers');
      expect(seen.url.queryParameters['scope'], 'open');
      expect(rows, hasLength(1));
      expect(rows.single.transferNumber, 'TRN-004120');
      expect(rows.single.isAwaiting, isTrue);
      expect(rows.single.isPickup, isFalse);
      expect(rows.single.canConfirm, isTrue);
      expect(rows.single.totalQty, 120.0);
    });

    test('`scope=all` — tarix', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return _res(_page(_row), 200);
      });

      await api.transfers(openOnly: false, page: 2, size: 50);

      expect(seen.url.queryParameters['scope'], 'all');
      expect(seen.url.queryParameters['page'], '2');
      expect(seen.url.queryParameters['size'], '50');
    });

    test('buzuq qator tashlab ketiladi', () async {
      final api = await _api((req) async => _res(
            '{"content":[{"id":0},"buzuq",{"noId":1},$_row]}',
            200,
          ));

      expect(await api.transfers(), hasLength(1));
    });

    test('`content` massiv bo\'lmasa — xato, jim bo\'sh ro\'yxat emas',
        () async {
      final api = await _api(
          (req) async => _res('{"content":{"a":1}}', 200));

      await expectLater(api.transfers(), throwsA(isA<ApiException>()));
    });

    test('yaroqsiz sahifa serverga bormaydi', () async {
      var called = false;
      final api = await _api((req) async {
        called = true;
        return _res(_page(_row), 200);
      });

      expect(() => api.transfers(page: -1), throwsArgumentError);
      expect(() => api.transfers(size: 0), throwsArgumentError);
      expect(() => api.transfers(size: 201), throwsArgumentError);
      expect(called, isFalse);
    });
  });

  group('detal', () {
    test('sarlavha va qatorlar o\'qiladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return _res(_detail, 200);
      });

      final detail = await api.transfer(4120);

      expect(seen.url.path, '/eshop/consignment/transfers/4120');
      expect(detail.head.id, 4120);
      expect(detail.notes, '2 ta quti');
      expect(detail.lines, hasLength(2));
      expect(detail.lines.first.productName, 'Shampun 400 ml');
      expect(detail.lines.last.batchNo, 'L2409');
      expect(detail.lines.last.qty, 96.0);
    });

    test('nomsiz yoki miqdorsiz qator tashlanadi', () async {
      final api = await _api((req) async => _res(
            '{"head":$_row,"lines":[{"productName":"A"},{"qty":5},'
            '{"productName":"B","qty":1}]}',
            200,
          ));

      final detail = await api.transfer(4120);

      expect(detail.lines, hasLength(1));
      expect(detail.lines.single.productName, 'B');
    });

    test('`head` kelmasa ham yiqilmaydi', () async {
      final api = await _api(
          (req) async => _res('{"lines":[]}', 200));

      final detail = await api.transfer(4120);

      expect(detail.head.id, 0);
      expect(detail.head.canConfirm, isFalse);
    });
  });

  group('tasdiqlash', () {
    test('POST .../confirm — sana va izoh bilan', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return _res(_detail, 200);
      });

      await api.confirm(
        4120,
        receiveDate: DateTime.utc(2026, 11, 9),
        note: '  Bitta quti shikastlangan  ',
      );

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/consignment/transfers/4120/confirm');
      expect(_body(seen), {
        'receiveDate': '2026-11-09',
        'note': 'Bitta quti shikastlangan',
      });
    });

    test('bo\'sh izoh va sanasiz — tana bo\'sh', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return _res(_detail, 200);
      });

      await api.confirm(4120, note: '   ');

      expect(_body(seen), isEmpty);
    });

    test('500 belgidan uzun izoh serverga bormaydi', () async {
      var called = false;
      final api = await _api((req) async {
        called = true;
        return _res(_detail, 200);
      });

      expect(
        () => api.confirm(4120, note: 'a' * 501),
        throwsArgumentError,
      );
      expect(called, isFalse);
    });

    test('`TRANSFER_NOT_CONFIRMABLE` chaqiruvchiga o\'tadi', () async {
      final api =
          await _api((req) async => _res(_notConfirmable, 409));

      await expectLater(
        api.confirm(4120),
        throwsA(isA<ApiException>().having((e) => e.businessRule,
            'businessRule', 'TRANSFER_NOT_CONFIRMABLE')),
      );
    });

    test('`RECEIVE_DATE_INVALID` chaqiruvchiga o\'tadi', () async {
      final api = await _api((req) async => _res(_dateInvalid, 409));

      await expectLater(
        api.confirm(4120, receiveDate: DateTime.utc(2020, 1, 1)),
        throwsA(isA<ApiException>().having(
            (e) => e.businessRule, 'businessRule', 'RECEIVE_DATE_INVALID')),
      );
    });

    test('yaroqsiz id serverga bormaydi', () async {
      var called = false;
      final api = await _api((req) async {
        called = true;
        return _res(_detail, 200);
      });

      expect(() => api.transfer(0), throwsArgumentError);
      expect(() => api.confirm(-5), throwsArgumentError);
      expect(called, isFalse);
    });
  });

  group('sana formati', () {
    test('`YYYY-MM-DD`, zona qo\'shilmaydi', () {
      // `toIso8601String()` `Z` qo'shib yuborardi va server `LocalDate` ni
      // o'qiy olmasdi.
      expect(formatDate(DateTime.utc(2026, 1, 5)), '2026-01-05');
      expect(formatDate(DateTime(2026, 12, 31)), '2026-12-31');
    });
  });
}
