import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_djolis/api/promotions_api.dart';
import 'package:flutter_djolis/core/api_config.dart';
import 'package:flutter_djolis/core/cart_store.dart';
import 'package:flutter_djolis/core/promotion_cart_controller.dart';
import 'package:flutter_djolis/core/promotions_store.dart';
import 'package:flutter_djolis/models/cart_line.dart';
import 'package:flutter_djolis/models/product.dart';
import 'package:flutter_djolis/models/promotion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_client_helpers.dart';

const _item =
    '{"id":31,"code":"AK","name":"10+1","summary":"s","rewardKind":"GIFT",'
    '"dateFrom":"2026-12-01","dateTo":"2026-12-31","standalone":false}';

const _detail = '{"promotion":$_item,"products":['
    '{"conditionIndexes":[],"giftAllowed":true,"product":{"id":1002,"name":"Krem B"}}],'
    '"files":[]}';

/// Krem B (1002) dan 1 dona sovg'a qo'shilishi kerak.
const _giftDue = '{"gifts":[{"promotionId":31,"qtyDue":1,"productId":1002}]}';

const _empty = '{}';

CartLine _paid(int id, double qty) => CartLine(
      productId: id,
      name: 'P$id',
      uomId: 5,
      uomName: 'dona',
      factor: 1,
      base: true,
      qty: qty,
      unitPrice: 1000,
    );

http.Response _ok(String body) => http.Response(body, 200);

/// Savat, API va aksiyalar keshi; `evaluate` javobini test o'zi beradi.
class _H {
  _H(this.cart, this.promotions, this.api);

  final CartStore cart;
  final PromotionsStore promotions;
  final PromotionsApi api;

  /// Har `evaluate` so'rovining tanasi.
  final bodies = <Map<String, dynamic>>[];

  /// Har so'rovning yo'li (evaluate, detail, ro'yxat).
  final paths = <String>[];

  /// `evaluate` ga javob: [n] — 1 dan boshlanadigan tartib raqami.
  Future<http.Response> Function(Map<String, dynamic> body, int n) evaluate =
      (b, n) async => _ok(_empty);

  /// Kartochka (`detail`) javobi.
  http.Response Function() detail = () => _ok(_detail);

  int get evaluateCount => bodies.length;

  PromotionCartController controller() =>
      PromotionCartController(cart: cart, api: api, promotions: promotions);

  /// Qo'lda boshqariladigan javoblar: `slow[i].complete(...)`.
  final slow = <Completer<http.Response>>[];

  void useSlow() => evaluate = (b, n) {
        final c = Completer<http.Response>();
        slow.add(c);
        return c.future;
      };
}

Future<_H> _make({List<CartLine> lines = const [], int? promotionId}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final cart = CartStore(prefs);
  for (final l in lines) {
    await cart.addOrUpdate(l);
  }
  if (promotionId != null) await cart.setPromotion(promotionId);
  late _H h;
  final api = PromotionsApi(makeClient(await loggedInSession(), (req) {
    final path = req.url.path;
    h.paths.add(path);
    if (path.endsWith('/evaluate')) {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      h.bodies.add(body);
      return h.evaluate(body, h.bodies.length);
    }
    if (path.endsWith('/promotions/31')) return Future.value(h.detail());
    return Future.value(_ok('[]'));
  }));
  h = _H(cart, PromotionsStore(api), api);
  return h;
}

CartLine? _gift(CartStore cart) =>
    cart.lineFor(1002, 0, promoRole: 'GIFT', promoId: 31);

void main() {
  late List<String> printed;
  late DebugPrintCallback savedPrint;

  setUp(() {
    printed = [];
    savedPrint = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) => printed.add(m ?? '');
  });

  tearDown(() => debugPrint = savedPrint);

  test(
      'activate — darhol so\'rov; ketma-ket 3 o\'zgarish — 500 ms dan keyin bitta so\'rov',
      () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      expect(h.evaluateCount, 1, reason: 'activate darhol so\'raydi');
      expect(c.status, PromotionCartStatus.ready);
      expect(c.isFresh, isTrue);
      expect(c.resultRevision, h.cart.revision);

      for (final q in [3.0, 4.0, 5.0]) {
        h.cart.addOrUpdate(_paid(1001, q));
        async.flushMicrotasks();
        async.elapse(const Duration(milliseconds: 100));
      }
      expect(c.status, PromotionCartStatus.loading);
      expect(c.isFresh, isFalse);
      async.elapse(const Duration(milliseconds: 399));
      expect(h.evaluateCount, 1, reason: 'debounce hali tugamagan');
      async.elapse(const Duration(milliseconds: 1));
      async.flushMicrotasks();
      expect(h.evaluateCount, 2);
      expect((h.bodies.last['items'] as List).single['qty'], 5);
      expect(c.isFresh, isTrue);
      async.elapse(const Duration(seconds: 5));
      expect(h.evaluateCount, 2);
      c.dispose();
    });
  });

  test('bo\'sh savat — idle, so\'rov yo\'q', () async {
    final h = await _make();
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      expect(c.status, PromotionCartStatus.idle);
      expect(h.evaluateCount, 0);
      c.dispose();
    });
  });

  test('eskirgan javob qo\'llanmaydi (Review Focus 1)', () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    await h.promotions.detail(31);
    h.useSlow();
    fakeAsync((async) {
      final c = h.controller();
      // 1-so'rov sekin: javob hali kelmaydi.
      c.activate();
      async.flushMicrotasks();
      expect(h.evaluateCount, 1);

      // Savat o'zgaradi -> 500 ms dan keyin 2-so'rov.
      h.cart.addOrUpdate(_paid(1001, 3));
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 500));
      async.flushMicrotasks();
      expect(h.evaluateCount, 2);

      // 2-so'rov tez qaytadi: sovg'a qo'shiladi.
      h.slow[1].complete(_ok(_giftDue));
      async.flushMicrotasks();
      expect(_gift(h.cart)!.qty, 1);

      // Endi 1-javob keladi — u ham "1 dona qo'sh" deydi, lekin eskirgan.
      h.slow[0].complete(_ok(_giftDue));
      async.flushMicrotasks();
      expect(_gift(h.cart)!.qty, 1); // 2 emas

      // Sovg'a qo'shilgani uchun 3-so'rov; server endi hech narsa so'ramaydi.
      async.elapse(const Duration(milliseconds: 500));
      async.flushMicrotasks();
      expect(h.evaluateCount, 3);
      h.slow[2].complete(_ok(_empty));
      async.flushMicrotasks();
      expect(_gift(h.cart)!.qty, 1);
      expect(c.isFresh, isTrue);
      c.dispose();
    });
  });

  test('eskirgan javob yangi natijani bosib ketmaydi', () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    h.useSlow();
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      h.cart.addOrUpdate(_paid(1001, 3));
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 500));
      async.flushMicrotasks();
      expect(h.evaluateCount, 2);

      h.slow[1].complete(_ok('{"totalAmount":3000}'));
      async.flushMicrotasks();
      expect(c.result?.totalAmount, 3000);
      expect(c.isFresh, isTrue);

      // 1-so'rovning (2 dona) javobi kech keladi.
      h.slow[0].complete(_ok('{"totalAmount":2000}'));
      async.flushMicrotasks();
      expect(c.result?.totalAmount, 3000);
      expect(c.isFresh, isTrue);
      expect(c.status, PromotionCartStatus.ready);
      c.dispose();
    });
  });

  test('avto-sovg\'a qo\'shiladi va qayta evaluate qilinadi', () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    await h.promotions.detail(31);
    h.evaluate = (b, n) async => _ok(n == 1 ? _giftDue : _empty);
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      expect(_gift(h.cart)!.qty, 1);
      expect(c.isFresh, isFalse,
          reason: 'savat o\'zgardi, javob eski savatniki');
      async.elapse(const Duration(milliseconds: 500));
      async.flushMicrotasks();
      expect(h.evaluateCount, 2);
      final items = h.bodies.last['items'] as List;
      expect(items, hasLength(2));
      expect(items.last['promoRole'], 'GIFT');
      expect(items.last['promoId'], 31);
      expect(c.isFresh, isTrue);
      c.dispose();
    });
  });

  test(
      'sovg\'a tovari keshda yo\'q — kartochka bir marta so\'raladi, so\'ng qo\'shiladi',
      () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    h.evaluate = (b, n) async => _ok(n == 1 ? _giftDue : _empty);
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      expect(h.paths.where((p) => p.endsWith('/promotions/31')), hasLength(1));
      expect(_gift(h.cart)!.qty, 1);
      c.dispose();
    });
  });

  test('kartochka ham yiqilsa — sovg\'a o\'tkazib yuboriladi, holat ready',
      () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    h.evaluate = (b, n) async => _ok(_giftDue);
    h.detail = () => http.Response('', 500);
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      expect(h.paths.where((p) => p.endsWith('/promotions/31')), hasLength(1));
      expect(_gift(h.cart), isNull);
      expect(c.status, PromotionCartStatus.ready);
      expect(c.isFresh, isTrue);
      c.dispose();
    });
  });

  for (final v in [
    (name: 'kartochka 500', detail: () => http.Response('', 500)),
    (
      name: 'kartochkada 1002 yo\'q',
      detail: () => _ok('{"promotion":$_item,"products":[],"files":[]}'),
    ),
  ]) {
    test(
        '${v.name} — kartochka sessiyada bir marta so\'raladi, har evaluate da emas',
        () async {
      final h = await _make(lines: [_paid(1001, 2)]);
      h.evaluate = (b, n) async => _ok(_giftDue);
      h.detail = v.detail;
      fakeAsync((async) {
        final c = h.controller();
        c.activate();
        async.flushMicrotasks();
        h.cart.addOrUpdate(_paid(1001, 3));
        async.flushMicrotasks();
        async.elapse(const Duration(milliseconds: 500));
        async.flushMicrotasks();
        expect(h.evaluateCount, 2);
        expect(
            h.paths.where((p) => p.endsWith('/promotions/31')), hasLength(1));
        expect(_gift(h.cart), isNull);
        expect(c.isFresh, isTrue);
        c.dispose();
      });
    });
  }

  test('aksiya tugagach (409) kartochka yana so\'ralishi mumkin', () async {
    final h = await _make(lines: [_paid(1001, 2)], promotionId: 31);
    h.detail = () => http.Response('', 500);
    h.evaluate = (b, n) async => switch (n) {
          2 => http.Response(
              '{"status":409,"businessRule":"ESHOP_PROMOTION_ENDED",'
              '"message":"Aksiya tugadi","promotionId":31}',
              409),
          _ => _ok(_giftDue),
        };
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      expect(h.paths.where((p) => p.endsWith('/promotions/31')), hasLength(1));
      h.cart.addOrUpdate(_paid(1001, 3));
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 500));
      async.flushMicrotasks();
      // 2-so'rov 409 -> aksiya tushadi, darhol 3-so'rov: kartochka qayta so'raladi.
      expect(h.evaluateCount, 3);
      expect(h.cart.promotionId, isNull);
      expect(h.paths.where((p) => p.endsWith('/promotions/31')), hasLength(2));
      c.dispose();
    });
  });

  test('kartochka kutilayotganda savat o\'zgarsa — javob tashlanadi', () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    h.evaluate = (b, n) async => _ok(n == 1 ? _giftDue : _empty);
    fakeAsync((async) {
      // detail sekin: Completer orqali. U fakeAsync zonasi ichida yaratiladi —
      // tashqarida yaratilsa davomi haqiqiy microtaskda, tekshiruvlardan
      // keyin ishlaydi.
      final detailGate = Completer<http.Response>();
      var detailCalls = 0;
      final c = PromotionCartController(
        cart: h.cart,
        api: h.api,
        promotions: _SlowDetailStore(h.api, detailGate, () => detailCalls++),
      );
      c.activate();
      async.flushMicrotasks();
      expect(detailCalls, 1);
      h.cart.addOrUpdate(_paid(1001, 3));
      async.flushMicrotasks();
      detailGate.complete(_ok(_detail));
      async.flushMicrotasks();
      expect(_gift(h.cart), isNull, reason: 'eski savatga javob qo\'llanmaydi');
      expect(c.status, PromotionCartStatus.loading,
          reason: 'yangi so\'rov navbatda');
      expect(c.result, isNull, reason: 'eski javob natija sifatida olinmaydi');
      async.elapse(const Duration(milliseconds: 500));
      async.flushMicrotasks();
      expect(h.evaluateCount, 2);
      c.dispose();
    });
  });

  test('sikl: 3 avto-o\'zgarishdan keyin to\'xtaydi (Review Focus 2)',
      () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    await h.promotions.detail(31);
    // Server har safar "yana 1 dona" deydi — cheksiz sikl bo'lardi.
    h.evaluate = (b, n) async => _ok(_giftDue);
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      for (var i = 0; i < 10; i++) {
        async.elapse(const Duration(milliseconds: 500));
        async.flushMicrotasks();
      }
      expect(_gift(h.cart)!.qty, 3);
      expect(h.evaluateCount, 4,
          reason: '1 + 3 ta avto-o\'zgarishdan keyingi so\'rov');
      expect(printed.where((m) => m.contains('PromotionCartController')),
          isNotEmpty);
      expect(c.status, PromotionCartStatus.ready);

      // Foydalanuvchi o'zgarishi hisobni nollaydi.
      h.cart.addOrUpdate(_paid(1001, 3));
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 500));
      async.flushMicrotasks();
      expect(h.evaluateCount, 5);
      expect(_gift(h.cart)!.qty, 4);
      c.dispose();
    });
  });

  test(
      '404 kodsiz — unsupported, keyingi o\'zgarishda so\'rov yo\'q (Review Focus 3)',
      () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    h.evaluate = (b, n) async => http.Response('', 404);
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      expect(c.status, PromotionCartStatus.unsupported);
      expect(h.evaluateCount, 1);

      h.cart.addOrUpdate(_paid(1001, 3));
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 2));
      c.refreshNow();
      c.deactivate();
      c.activate();
      async.flushMicrotasks();
      expect(h.evaluateCount, 1);
      expect(c.status, PromotionCartStatus.unsupported);
      c.dispose();
    });
  });

  test(
      'ESHOP_PROMOTION_ENDED — promotionId tushadi, sovg\'alar ketadi, notice bor',
      () async {
    final h = await _make(lines: [_paid(1001, 2)], promotionId: 31);
    await h.promotions.detail(31);
    await h.cart.addOrUpdate(CartLine.gift(
      product: h.promotions.giftProduct(31, 1002)!,
      promotionId: 31,
      qty: 1,
    ));
    h.evaluate = (b, n) async => n == 1
        ? http.Response(
            '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
            '"businessRule":"ESHOP_PROMOTION_ENDED","message":"Aksiya tugadi",'
            '"promotionId":31}',
            409)
        : _ok(_empty);
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      expect(h.bodies.first['promotionId'], 31);
      expect(h.cart.promotionId, isNull);
      expect(_gift(h.cart), isNull);
      expect(h.cart.lines.single.productId, 1001);
      expect(c.notice, 'Aksiya tugadi');
      expect(h.paths.where((p) => p.endsWith('/eshop/promotions')), isNotEmpty,
          reason: 'ro\'yxat qayta olinadi');

      // So'ng qayta evaluate: promotionId siz, faqat pullik qator.
      expect(h.evaluateCount, 2);
      expect(h.bodies.last.containsKey('promotionId'), isFalse);
      expect(h.bodies.last['items'], hasLength(1));
      expect(c.status, PromotionCartStatus.ready);
      expect(c.isFresh, isTrue);

      async.elapse(const Duration(seconds: 2));
      expect(h.evaluateCount, 2,
          reason: 'debounce dagi ikkinchi so\'rov yo\'q');
      c.clearNotice();
      expect(c.notice, isNull);
      c.dispose();
    });
  });

  test('ESHOP_NO_PRICE — rejected, savat o\'zgarmaydi', () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    h.evaluate = (b, n) async => http.Response(
        '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
        '"businessRule":"ESHOP_NO_PRICE","message":"Narx yo\'q"}',
        409);
    fakeAsync((async) {
      final c = h.controller();
      final revision = h.cart.revision;
      c.activate();
      async.flushMicrotasks();
      expect(c.status, PromotionCartStatus.rejected);
      expect(c.rejection?.businessRule, 'ESHOP_NO_PRICE');
      expect(c.rejection?.message, 'Narx yo\'q');
      expect(c.isFresh, isFalse);
      expect(h.cart.revision, revision);
      expect(h.cart.lines.single.qty, 2);
      async.elapse(const Duration(seconds: 2));
      expect(h.evaluateCount, 1);
      c.dispose();
    });
  });

  test('403 CUSTOMER_BLOCKED — rejected', () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    h.evaluate = (b, n) async => http.Response(
        '{"status":403,"errorCode":"CUSTOMER_BLOCKED","message":"Bloklangan"}',
        403);
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      expect(c.status, PromotionCartStatus.rejected);
      expect(c.rejection?.errorCode, 'CUSTOMER_BLOCKED');
      c.dispose();
    });
  });

  test('timeout — failed', () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    h.evaluate = (b, n) => Completer<http.Response>().future;
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      expect(c.status, PromotionCartStatus.loading);
      async.elapse(ApiConfig.defaultTimeout + const Duration(seconds: 1));
      async.flushMicrotasks();
      expect(c.status, PromotionCartStatus.failed);
      expect(c.rejection, isNull);
      expect(c.isFresh, isFalse);
      c.dispose();
    });
  });

  test('5xx — failed; keyingi o\'zgarishda yana so\'raladi', () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    h.evaluate = (b, n) async => n == 1 ? http.Response('', 502) : _ok(_empty);
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      expect(c.status, PromotionCartStatus.failed);
      h.cart.addOrUpdate(_paid(1001, 3));
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 500));
      async.flushMicrotasks();
      expect(c.status, PromotionCartStatus.ready);
      c.dispose();
    });
  });

  test('deactivate — keyingi o\'zgarishda so\'rov yo\'q', () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      c.activate(); // ikkinchi ekran
      async.flushMicrotasks();
      expect(h.evaluateCount, 1);
      c.deactivate();
      h.cart.addOrUpdate(_paid(1001, 3));
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 500));
      async.flushMicrotasks();
      expect(h.evaluateCount, 2, reason: 'bitta ekran hali faol');

      c.deactivate();
      h.cart.addOrUpdate(_paid(1001, 4));
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 2));
      async.flushMicrotasks();
      expect(h.evaluateCount, 2);
      expect(c.isFresh, isFalse);

      c.activate();
      async.flushMicrotasks();
      expect(h.evaluateCount, 3);
      expect(c.isFresh, isTrue);
      c.dispose();
    });
  });

  test('dispose — taymer bekor, kech javob e\'tiborsiz', () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    await h.promotions.detail(31);
    h.useSlow();
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      h.cart.addOrUpdate(_paid(1001, 3));
      async.flushMicrotasks();
      c.dispose();
      async.elapse(const Duration(seconds: 2));
      expect(h.evaluateCount, 1);
      h.slow[0].complete(_ok(_giftDue));
      async.flushMicrotasks();
      expect(_gift(h.cart), isNull);
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('beginOrder evaluate bermaydi, natija eskirmaydi (C2)', () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      expect(h.evaluateCount, 1);
      expect(c.isFresh, isTrue);

      h.cart.beginOrder(fingerprint: 'f');
      async.flushMicrotasks();
      expect(c.status, PromotionCartStatus.ready);
      expect(c.isFresh, isTrue, reason: '«К оплате» brutto ga o\'tmaydi');
      h.cart.discardPendingOrder();
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 2));
      async.flushMicrotasks();
      expect(h.evaluateCount, 1);
      expect(c.isFresh, isTrue);
      c.dispose();
    });
  });

  test('buyurtma yo\'lda — kontroller savatga yozmaydi (C2)', () async {
    const gift = CartLine(
      productId: 1002,
      name: 'Krem B',
      uomId: 0,
      uomName: 'dona',
      factor: 1,
      base: true,
      qty: 1,
      unitPrice: 0,
      promoRole: 'GIFT',
      promoId: 31,
    );
    final h = await _make(lines: [_paid(1001, 2), gift], promotionId: 31);
    await h.promotions.detail(31);
    // Server sovg'ani kesadi (key 1 -> 0) va yana bir sovg'a so'raydi.
    h.evaluate = (b, n) async =>
        _ok('{"lines":[{"key":1,"promoRole":"GIFT","promoId":31,"qty":0}],'
            '"gifts":[{"promotionId":31,"qtyDue":1,"productId":1002}],'
            '"totalAmount":2000}');
    fakeAsync((async) {
      h.cart.beginOrder(fingerprint: 'f');
      final before = CartStore.fingerprintOf(
          lines: h.cart.lines, promotionId: h.cart.promotionId);
      final revision = h.cart.revision;
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 2));
      async.flushMicrotasks();
      expect(h.evaluateCount, 1);
      expect(h.cart.revision, revision);
      expect(
          CartStore.fingerprintOf(
              lines: h.cart.lines, promotionId: h.cart.promotionId),
          before);
      expect(_gift(h.cart)!.qty, 1);
      // Natija baribir saqlanadi va ko'rsatiladi.
      expect(c.result?.totalAmount, 2000);
      expect(c.isFresh, isTrue);
      c.dispose();
    });
  });

  test('buyurtma yo\'lda — ESHOP_PROMOTION_ENDED ham savatga tegmaydi (C2)',
      () async {
    final h = await _make(lines: [_paid(1001, 2)], promotionId: 31);
    h.evaluate = (b, n) async => http.Response(
        '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
        '"businessRule":"ESHOP_PROMOTION_ENDED","message":"Aksiya tugadi",'
        '"promotionId":31}',
        409);
    fakeAsync((async) {
      h.cart.beginOrder(fingerprint: 'f');
      final revision = h.cart.revision;
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 2));
      async.flushMicrotasks();
      expect(h.cart.promotionId, 31);
      expect(h.cart.revision, revision);
      expect(h.evaluateCount, 1);
      c.dispose();
    });
  });

  test('dispose — savat o\'zgarmagan bo\'lsa ham kech javob qo\'llanmaydi',
      () async {
    final h = await _make(lines: [_paid(1001, 2)]);
    await h.promotions.detail(31);
    h.useSlow();
    fakeAsync((async) {
      final c = h.controller();
      c.activate();
      async.flushMicrotasks();
      final revision = h.cart.revision;
      c.dispose();
      h.slow[0].complete(_ok(_giftDue));
      async.flushMicrotasks();
      expect(_gift(h.cart), isNull);
      expect(h.cart.revision, revision);
      expect(async.pendingTimers, isEmpty);
    });
  });
}

/// `detail` javobini test boshqaradigan aksiyalar keshi.
class _SlowDetailStore extends PromotionsStore {
  _SlowDetailStore(super.api, this._gate, this._onCall);

  final Completer<http.Response> _gate;
  final void Function() _onCall;
  bool _loaded = false;

  @override
  Future<PromotionDetail> detail(int id) async {
    _onCall();
    await _gate.future;
    _loaded = true;
    throw UnimplementedError();
  }

  @override
  Product? giftProduct(int promotionId, int productId) =>
      _loaded ? Product.fromJson(const {'id': 1002, 'name': 'Krem B'}) : null;
}
