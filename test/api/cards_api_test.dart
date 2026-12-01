import 'dart:convert';

import 'package:flutter_djolis/api/cards_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';

const _cards = '[{"id":12,"maskedPan":"561468******2486","expiry":"12/29",'
    '"holderName":"ALISHER KARIMOV","label":"Ish kartasi","isDefault":true,'
    '"expired":false,"lastUsedAt":"2026-10-30T14:05:00",'
    '"insertAt":"2026-10-30T13:50:00"}]';

const _one = '{"id":12,"maskedPan":"561468******2486","expiry":"12/29",'
    '"label":"Ish kartasi","isDefault":true,"expired":false}';

/// Muddati o'tgan karta saqlanmaydi (§8.5.7).
const _expired = '{"status":400,"errorCode":"VALIDATION_ERROR",'
    '"message":"Kartaning amal muddati o\'tgan"}';

Future<CardsApi> _api(MockClientHandler handler, {List<String>? logs}) async =>
    CardsApi(makeClient(await loggedInSession(), handler, logs: logs));

Map<String, dynamic> _body(http.BaseRequest request) =>
    jsonDecode((request as http.Request).body) as Map<String, dynamic>;

void main() {
  group('list', () {
    test('GET /eshop/cards, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_cards, 200);
      });

      final list = await api.cards();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/cards');
      expect(seen.url.hasQuery, isFalse);
      expect(list.single.id, 12);
      expect(list.single.expiry, '12/29');
      expect(list.single.isDefault, isTrue);
    });

    test('bo\'sh ro\'yxat — xato emas', () async {
      final api = await _api((req) async => http.Response('[]', 200));

      expect(await api.cards(), isEmpty);
    });

    test('id siz qator tashlab ketiladi, massiv bo\'lmasa xato', () async {
      final api = await _api((req) async => http.Response(
            '[{"maskedPan":"5614"},"buzuq",{"id":12},{"id":0}]',
            200,
          ));

      expect((await api.cards()).map((c) => c.id), [12]);

      final broken = await _api((req) async => http.Response('{}', 200));
      await expectLater(broken.cards(), throwsA(isA<ApiException>()));
    });
  });

  group('add', () {
    test('POST /eshop/cards — pan va expiry tanada, URLda emas', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_one, 200);
      });

      final card = await api.addCard(
        pan: '5614 6812 3456 2486',
        expiry: '12/29',
        holderName: 'ALISHER KARIMOV',
        label: 'Ish kartasi',
      );

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/cards');
      // **Karta raqami hech qachon URL yoki query'da emas** (§8.5.6.5 p.2).
      expect(seen.url.hasQuery, isFalse);
      expect(seen.url.toString(), isNot(contains('5614')));

      final body = _body(seen);
      // Bo'shliqlar olib tashlanadi: server ham qabul qiladi, lekin
      // tanadagi qiymat kartadagidek toza bo'lgani ma'qul.
      expect(body['pan'], '5614681234562486');
      expect(body['expiry'], '12/29');
      expect(body['holderName'], 'ALISHER KARIMOV');
      expect(body['label'], 'Ish kartasi');
      expect(card.id, 12);
    });

    test('ixtiyoriy maydonlar berilmasa tanaga qo\'shilmaydi', () async {
      final bodies = <Map<String, dynamic>>[];
      final api = await _api((req) async {
        bodies.add(_body(req));
        return http.Response(_one, 200);
      });

      await api.addCard(pan: '5614681234562486', expiry: '1229');
      await api.addCard(
        pan: '5614681234562486',
        expiry: '1229',
        holderName: '   ',
        label: '  ',
        makeDefault: true,
      );

      expect(bodies.first.keys, unorderedEquals(['pan', 'expiry']));
      // Bo'sh satr serverda «nom berildi, u ham bo'sh» bo'lib qolardi.
      expect(bodies.last.containsKey('holderName'), isFalse);
      expect(bodies.last.containsKey('label'), isFalse);
      expect(bodies.last['makeDefault'], isTrue);
    });

    test('ilovaning o\'z tekshiruvi: so\'rov ketmaydi', () async {
      var calls = 0;
      final api = await _api((req) async {
        calls++;
        return http.Response(_one, 200);
      });

      // Raqam 16–19 xona bo'lishi kerak, muddat esa bo'sh bo'lmasligi.
      await expectLater(
        api.addCard(pan: '5614', expiry: '12/29'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        api.addCard(pan: '5614681234562486', expiry: '  '),
        throwsA(isA<ArgumentError>()),
      );

      expect(calls, 0);
    });

    test('400 (muddati o\'tgan karta) chaqiruvchiga o\'tadi', () async {
      final api = await _api((req) async => http.Response(_expired, 400));

      await expectLater(
        api.addCard(pan: '5614681234562486', expiry: '01/20'),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 400)
            .having((e) => e.message, 'message', 'Kartaning amal muddati o\'tgan')),
      );
    });
  });

  group('update / delete', () {
    test('PUT /eshop/cards/{id} — berilgan maydonlargina', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_one, 200);
      });

      await api.updateCard(12, label: 'Oila kartasi', makeDefault: true);

      expect(seen.method, 'PUT');
      expect(seen.url.path, '/eshop/cards/12');
      final body = _body(seen);
      expect(body['label'], 'Oila kartasi');
      expect(body['makeDefault'], isTrue);
      // Berilmagan maydon **yuborilmaydi**: `null` serverda «qiymatni
      // saqlab qol» degani, lekin uni ataylab yubormaslik aniqroq.
      expect(body.containsKey('holderName'), isFalse);
    });

    test('bo\'sh satr maydonni tozalaydi (null bilan aralashmaydi)', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_one, 200);
      });

      await api.updateCard(12, label: '');

      expect(_body(seen)['label'], '');
    });

    test('DELETE /eshop/cards/{id} — bo\'sh 204 xato emas', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('', 204);
      });

      await api.deleteCard(12);

      expect(seen.method, 'DELETE');
      expect(seen.url.path, '/eshop/cards/12');
    });

    test('id tekshiriladi: so\'rov ketmaydi', () async {
      var calls = 0;
      final api = await _api((req) async {
        calls++;
        return http.Response('', 204);
      });

      for (final id in [0, -3]) {
        await expectLater(api.deleteCard(id), throwsA(isA<ArgumentError>()));
        await expectLater(
          api.updateCard(id, label: 'x'),
          throwsA(isA<ArgumentError>()),
        );
      }

      expect(calls, 0);
    });
  });

  group('Log', () {
    test('karta raqami hech qachon logga tushmaydi', () async {
      final logs = <String>[];
      final api = await _api(
        (req) async => http.Response(
          '{"status":500,"message":"Server xatosi"}',
          500,
        ),
        logs: logs,
      );

      await expectLater(
        api.addCard(
          pan: '5614681234562486',
          expiry: '12/29',
          holderName: 'ALISHER KARIMOV',
        ),
        throwsA(isA<ApiException>()),
      );

      final joined = logs.join('\n');
      // §8.5.6.5 p.1: raqam na logga, na crash hisobotiga tushmaydi.
      expect(joined, isNot(contains('5614681234562486')));
      expect(joined, isNot(contains('5614')));
      expect(joined, isNot(contains('2486')));
      expect(joined, isNot(contains('12/29')));
      expect(joined, isNot(contains('ALISHER')));
    });
  });
}
