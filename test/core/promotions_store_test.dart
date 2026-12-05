import 'package:flutter_djolis/api/promotions_api.dart';
import 'package:flutter_djolis/core/promotions_store.dart';
import 'package:flutter_djolis/models/promotion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/api_client_helpers.dart';

const _item = '{"id":31,"code":"AK","name":"10+1","summary":"s","rewardKind":"GIFT",'
    '"dateFrom":"2026-12-01","dateTo":"2026-12-31","standalone":false}';

String _detail(String url) => '{"promotion":$_item,"products":['
    '{"conditionIndexes":[],"giftAllowed":true,"product":{"id":7,"name":"Krem"}}],'
    '"files":[{"id":1,"name":"a.pdf","kind":"DOC","url":"$url"}]}';

const _blocked = '{"status":403,"errorCode":"CUSTOMER_BLOCKED","message":"Bloklangan"}';

Future<({PromotionsStore store, List<String> calls})> _make(
  http.Response Function(http.Request req, int n) respond,
) async {
  final calls = <String>[];
  final api = PromotionsApi(makeClient(await loggedInSession(), (req) async {
    calls.add(req.url.path);
    return respond(req, calls.length);
  }));
  return (store: PromotionsStore(api), calls: calls);
}

class _ThrowingApi extends PromotionsApi {
  _ThrowingApi(super.client);

  @override
  Future<List<PromotionItem>?> list() async =>
      throw const FormatException('buzuq');
}

void main() {
  test('404 kodsiz — unsupported', () async {
    final t = await _make((r, n) => http.Response('', 404));
    await t.store.load();
    expect(t.store.availability, PromotionsAvailability.unsupported);
    expect(t.store.items, isEmpty);
  });

  test('ro\'yxat — available, items', () async {
    final t = await _make((r, n) => http.Response('[$_item]', 200));
    expect(t.store.availability, PromotionsAvailability.unknown);
    await t.store.load();
    expect(t.store.availability, PromotionsAvailability.available);
    expect(t.store.items.single.id, 31);
    expect(t.store.error, isNull);
  });

  test('ikkinchi load serverga bormaydi, force boradi', () async {
    final t = await _make((r, n) => http.Response('[$_item]', 200));
    await t.store.load();
    await t.store.load();
    expect(t.calls, hasLength(1));
    await t.store.load(force: true);
    expect(t.calls, hasLength(2));
  });

  test('detail har safar so\'raydi (signed url)', () async {
    final t = await _make((r, n) => http.Response(_detail('https://x/$n'), 200));
    final a = await t.store.detail(31);
    final b = await t.store.detail(31);
    expect(t.calls, hasLength(2));
    expect(a.files.single.url, 'https://x/1');
    expect(b.files.single.url, 'https://x/2');
  });

  test('giftProduct detail\'dan keyin topiladi, oldin null', () async {
    final t = await _make((r, n) => http.Response(_detail('https://x'), 200));
    expect(t.store.giftProduct(31, 7), isNull);
    await t.store.detail(31);
    expect(t.store.giftProduct(31, 7)?.name, 'Krem');
    expect(t.store.giftProduct(31, 8), isNull);
    expect(t.store.giftProduct(32, 7), isNull);
  });

  test('forget keshni tozalaydi va ro\'yxatni qayta yuklaydi', () async {
    final t = await _make((r, n) => r.url.path == '/eshop/promotions'
        ? http.Response('[$_item]', 200)
        : http.Response(_detail('https://x'), 200));
    await t.store.load();
    await t.store.detail(31);
    t.store.forget(31);
    expect(t.store.giftProduct(31, 7), isNull);
    await Future<void>.delayed(Duration.zero);
    expect(t.calls.where((p) => p == '/eshop/promotions'), hasLength(2));
  });

  for (final status in [500, 403]) {
    test('tarmoq xatosi ($status) — availability o\'zgarmaydi', () async {
      var fail = false;
      final t = await _make((r, n) => fail
          ? http.Response(status == 403 ? _blocked : '', status)
          : http.Response('[$_item]', 200));
      await t.store.load();
      fail = true;
      await t.store.load(force: true);
      expect(t.store.availability, PromotionsAvailability.available);
      expect(t.store.error, isNotNull);
      expect(t.store.items, hasLength(1));
    });
  }

  test('forget: list() kutilmagan xato tashlasa ham tashqariga chiqmaydi',
      () async {
    final store = PromotionsStore(_ThrowingApi(makeClient(
        await loggedInSession(), (req) async => http.Response('[]', 200))));
    store.forget(31);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(store.error, isNotNull);
    expect(store.availability, PromotionsAvailability.unknown);
    expect(store.items, isEmpty);
  });
}
