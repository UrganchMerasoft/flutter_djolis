import 'dart:convert';

import 'package:flutter_djolis/api/promotions_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_djolis/models/cart_line.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';

const _item = '{"id":31,"code":"AK-10+1","name":"10 ta olsangiz 1 ta bepul",'
    '"summary":"10 dona -> 1 dona bepul","rewardKind":"GIFT",'
    '"giftText":"Krem A dan bittasi","dateFrom":"2026-12-01","dateTo":"2026-12-31",'
    '"standalone":false}';

const _blocked = '{"status":403,"errorCode":"CUSTOMER_BLOCKED","message":"Bloklangan"}';

const _notAvailable = '{"status":404,"errorCode":"ESHOP_PROMOTION_NOT_AVAILABLE",'
    '"message":"Bu aksiya endi mavjud emas","promotionId":31}';

const _ended = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"ESHOP_PROMOTION_ENDED","message":"Aksiya tugagan","promotionId":31}';

const _evaluation = '{"applied":[],"notApplied":[],"hints":[],"lines":[],'
    '"adjustments":[],"gifts":[],"subtotalAmount":100,"discountAmount":0,'
    '"totalAmount":100,"currencyId":"UZS"}';

Future<PromotionsApi> _api(MockClientHandler handler) async =>
    PromotionsApi(makeClient(await loggedInSession(), handler));

Map<String, dynamic> _body(http.BaseRequest request) =>
    jsonDecode((request as http.Request).body) as Map<String, dynamic>;

CartLine _line({
  required int productId,
  required int uomId,
  required bool base,
  required double qty,
  String? promoRole,
  int? promoId,
}) =>
    CartLine(
      productId: productId,
      name: 'Krem',
      uomId: uomId,
      uomName: 'kor',
      factor: 1,
      base: base,
      qty: qty,
      unitPrice: 1000,
      promoRole: promoRole,
      promoId: promoId,
    );

void main() {
  group('list', () {
    test('GET /eshop/promotions, ro\'yxat', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response('[$_item]', 200);
      });

      final items = await api.list();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/promotions');
      expect(seen.url.hasQuery, isFalse);
      expect(items!.single.id, 31);
    });

    test('404 kodsiz (deploydan oldin) — null', () async {
      final api = await _api((req) async => http.Response('', 404));
      expect(await api.list(), isNull);
    });

    test('403 CUSTOMER_BLOCKED — ApiException otiladi', () async {
      final api = await _api((req) async => http.Response(_blocked, 403));
      await expectLater(
        api.list(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 403)),
      );
    });
  });

  group('detail', () {
    test('404 ESHOP_PROMOTION_NOT_AVAILABLE — isPromotionNotAvailable', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_notAvailable, 404);
      });

      await expectLater(
        api.detail(31),
        throwsA(isA<ApiException>()
            .having((e) => e.isPromotionNotAvailable, 'notAvailable', true)
            .having((e) => e.isEndpointMissing, 'endpointMissing', false)),
      );
      expect(seen.url.path, '/eshop/promotions/31');
    });

    test('promotion yaroqsiz — FormatException emas, ApiException', () async {
      final api = await _api((req) async => http.Response('{"promotion":{}}', 200));
      await expectLater(api.detail(31), throwsA(isA<ApiException>()));
    });

    test('yaroqli kartochka o\'qiladi', () async {
      final api =
          await _api((req) async => http.Response('{"promotion":$_item}', 200));
      expect((await api.detail(31)).promotion.id, 31);
    });
  });

  group('evaluate', () {
    final lines = [
      _line(productId: 1001, uomId: 902, base: false, qty: 2),
      _line(
          productId: 1002,
          uomId: 0,
          base: true,
          qty: 1,
          promoRole: 'GIFT',
          promoId: 31),
    ];

    test('tana', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_evaluation, 200);
      });

      final result = await api.evaluate(promotionId: 31, lines: lines);

      expect(seen.method, 'POST');
      expect(seen.url.path, '/eshop/promotions/evaluate');
      expect(seen.url.hasQuery, isFalse);
      final body = _body(seen);
      expect(body['promotionId'], 31);
      expect(body['items'], [
        {'key': 0, 'productId': 1001, 'qty': 2, 'uomId': 902},
        {'key': 1, 'productId': 1002, 'qty': 1, 'promoRole': 'GIFT', 'promoId': 31},
      ]);
      expect(result.totalAmount, 100);
    });

    test('promotionId null — tanada kalit yo\'q', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_evaluation, 200);
      });

      await api.evaluate(lines: lines);

      expect(_body(seen).containsKey('promotionId'), isFalse);
    });

    test('409 ESHOP_PROMOTION_ENDED — isPromotionGone', () async {
      final api = await _api((req) async => http.Response(_ended, 409));
      await expectLater(
        api.evaluate(promotionId: 31, lines: lines),
        throwsA(isA<ApiException>().having((e) => e.isPromotionGone, 'gone', true)),
      );
    });
  });
}
