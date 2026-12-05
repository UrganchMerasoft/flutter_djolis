import 'dart:convert';

import 'package:flutter_djolis/core/cart_store.dart';
import 'package:flutter_djolis/models/cart_line.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Paket birligidagi qator (`кор`, `base` emas) — savatdagi eng tipik holat.
CartLine pack({
  int productId = 9120,
  double factor = 12,
  double qty = 2,
  double unitPrice = 126000,
  String? currencyId = 'UZS',
  double? stock,
}) =>
    CartLine(
      productId: productId,
      name: 'Djolis shampun 500 ml',
      uomId: 12,
      uomName: 'кор',
      factor: factor,
      base: false,
      qty: qty,
      unitPrice: unitPrice,
      currencyId: currencyId,
      stock: stock,
    );

/// Baza birligidagi qator (`дона` / `кг`): 3 kasrgacha ruxsat.
CartLine base({
  int productId = 9120,
  int uomId = 1,
  String uomName = 'дона',
  double qty = 1,
  double unitPrice = 12000,
  String? currencyId = 'UZS',
}) =>
    CartLine(
      productId: productId,
      name: 'Djolis shampun 500 ml',
      uomId: uomId,
      uomName: uomName,
      factor: 1,
      base: true,
      qty: qty,
      unitPrice: unitPrice,
      currencyId: currencyId,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  /// O'sha prefs ustida yangi store: "ilova qayta ishga tushdi" holati.
  Future<CartStore> restarted() async {
    // `beginOrder` yozuvi fonda ketadi — diskka tushishini kutamiz.
    await Future<void>.delayed(Duration.zero);
    final store = CartStore(prefs);
    await store.load();
    return store;
  }

  group('CartStore qatorlari', () {
    test('qator qo\'shiladi, summa va soni yangilanadi', () async {
      final store = CartStore(prefs);
      var notifications = 0;
      store.addListener(() => notifications++);

      await store.addOrUpdate(pack(qty: 2));

      expect(store.isEmpty, isFalse);
      expect(store.lineCount, 1);
      expect(store.total, 3024000);
      expect(store.currencyId, 'UZS');
      expect(notifications, 1);
    });

    test('bo\'sh savat: summa 0, valyuta null', () {
      final store = CartStore(prefs);
      expect(store.isEmpty, isTrue);
      expect(store.lineCount, 0);
      expect(store.total, 0);
      expect(store.currencyId, isNull);
    });

    test('total hamma qator summasini qo\'shadi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 2)); // 2 × 12 × 126 000
      await store.addOrUpdate(base(productId: 9121, qty: 3)); // 3 × 1 × 12 000

      expect(store.total, 3024000 + 36000);
    });

    test('o\'sha mahsulot+birlik almashtiriladi, miqdor qo\'shilmaydi',
        () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 2));
      await store.addOrUpdate(pack(qty: 5));

      expect(store.lineCount, 1);
      expect(store.lines.single.qty, 5);
    });

    test('o\'sha mahsulotning boshqa birligi alohida qator bo\'ladi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 2));
      await store.addOrUpdate(base(qty: 3));

      expect(store.lineCount, 2);
      expect(store.lineFor(9120, 12)!.qty, 2);
      expect(store.lineFor(9120, 1)!.qty, 3);
    });

    test('lineFor yo\'q qator uchun null', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack());

      expect(store.lineFor(9120, 99), isNull);
      expect(store.lineFor(1, 12), isNull);
    });

    test('remove faqat shu mahsulot+birlikni o\'chiradi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 2));
      await store.addOrUpdate(base(qty: 3));

      await store.remove(9120, 12);

      expect(store.lineCount, 1);
      expect(store.lines.single.uomId, 1);
    });

    test('clear savatni bo\'shatadi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack());
      await store.clear();

      expect(store.isEmpty, isTrue);
      expect(store.total, 0);
    });

    test('valyutalar aralash bo\'lsa currencyId null', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 1));
      await store.addOrUpdate(base(productId: 9121, currencyId: 'USD'));

      expect(store.currencyId, isNull);
    });

    test('valyuta kelmagan qator bo\'lsa currencyId null', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(currencyId: null));

      expect(store.currencyId, isNull);
    });

    test('lines o\'zgartirilmaydi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack());

      expect(() => store.lines.add(base()), throwsUnsupportedError);
    });
  });

  group('CartStore miqdor qoidalari', () {
    test('qty 0 yoki manfiy bo\'lsa rad etiladi', () async {
      final store = CartStore(prefs);

      await expectLater(
        store.addOrUpdate(base(qty: 0)),
        throwsA(isArgumentError),
      );
      await expectLater(
        store.addOrUpdate(base(qty: -1)),
        throwsA(isArgumentError),
      );
      expect(store.isEmpty, isTrue);
    });

    test('paket birligida kasr miqdor rad etiladi (409 oldini oladi)',
        () async {
      final store = CartStore(prefs);

      await expectLater(
        store.addOrUpdate(pack(qty: 1.5)),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('butun son'),
          ),
        ),
      );
      expect(store.isEmpty, isTrue);
    });

    test('factor 1 ga teng paket birligida ham kasr miqdor rad etiladi',
        () async {
      // Qoida `base` ga tayanadi: `factor == 1` ni "baza birligi" deb o'ylash
      // kasr miqdorni o'tkazib yuborib, checkout'da
      // `409 ESHOP_QTY_NOT_WHOLE_UNIT` berardi.
      final store = CartStore(prefs);

      await expectLater(
        store.addOrUpdate(pack(factor: 1, qty: 1.5)),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('butun son'),
          ),
        ),
      );
      expect(store.isEmpty, isTrue);

      await store.addOrUpdate(pack(factor: 1, qty: 2));
      expect(store.lines.single.qty, 2);
    });

    test('baza birligida (factor 1) 3 kasr o\'tadi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(base(uomName: 'кг', qty: 1.125));

      expect(store.lines.single.qty, 1.125);
      expect(store.lines.single.isWholeUnit, isFalse);
    });

    test('paket birligida butun miqdor qabul qilinadi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 3));

      expect(store.lines.single.qty, 3);
    });

    test('baza birligida 3 kasr qabul qilinadi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(base(uomName: 'кг', qty: 0.001));
      expect(store.lines.single.qty, 0.001);

      await store.addOrUpdate(base(uomName: 'кг', qty: 2.345));
      expect(store.lines.single.qty, 2.345);
    });

    test('baza birligida 4 kasr rad etiladi', () async {
      final store = CartStore(prefs);

      await expectLater(
        store.addOrUpdate(base(uomName: 'кг', qty: 2.3456)),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('3 kasr'),
          ),
        ),
      );
      expect(store.isEmpty, isTrue);
    });

    test('miqdor 1 000 000 dan oshsa rad etiladi, chegaraning o\'zi o\'tadi',
        () async {
      final store = CartStore(prefs);

      await expectLater(
        store.addOrUpdate(base(qty: 1000001)),
        throwsA(isArgumentError),
      );
      await store.addOrUpdate(base(qty: 1000000));
      expect(store.lines.single.qty, 1000000);
    });

    test('qoldiqdan oshgan qator qabul qilinadi — faqat ogohlantirish',
        () async {
      // Server qoldiqni tekshirmaydi (Q117), shuning uchun savat ham to'smaydi.
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 100, stock: 24));

      expect(store.lineCount, 1);
      expect(store.lines.single.exceedsStock, isTrue);
    });

    test('200 qatordan keyin yangi qator rad etiladi', () async {
      final store = CartStore(prefs);
      for (var i = 0; i < CartStore.maxLines; i++) {
        await store.addOrUpdate(base(productId: 1000 + i));
      }
      expect(store.lineCount, 200);

      await expectLater(
        store.addOrUpdate(base(productId: 9999)),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('200'),
          ),
        ),
      );
      expect(store.lineCount, 200);
    });

    test('savat to\'lgan bo\'lsa ham mavjud qator miqdori o\'zgaradi',
        () async {
      final store = CartStore(prefs);
      for (var i = 0; i < CartStore.maxLines; i++) {
        await store.addOrUpdate(base(productId: 1000 + i));
      }

      await store.addOrUpdate(base(productId: 1000, qty: 7));

      expect(store.lineCount, 200);
      expect(store.lineFor(1000, 1)!.qty, 7);
    });
  });

  group('CartStore saqlanishi', () {
    test('savat ilova qayta ishga tushganda tiklanadi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 2, stock: 24));
      await store.addOrUpdate(base(productId: 9121, qty: 1.5));

      final restored = await restarted();

      expect(restored.lineCount, 2);
      expect(restored.total, store.total);
      final line = restored.lineFor(9120, 12)!;
      expect(line.qty, 2);
      expect(line.name, 'Djolis shampun 500 ml');
      expect(line.uomName, 'кор');
      expect(line.factor, 12);
      expect(line.base, isFalse);
      expect(line.isWholeUnit, isTrue);
      expect(line.stock, 24);
      final baseLine = restored.lineFor(9121, 1)!;
      expect(baseLine.qty, 1.5);
      // Baza birligi qayta ishga tushgandan keyin ham kasr miqdorni saqlaydi.
      expect(baseLine.base, isTrue);
      expect(baseLine.isWholeUnit, isFalse);
    });

    test('base yozilmagan eski qator baza birligi deb o\'qilmaydi', () async {
      final old = pack(factor: 1, qty: 2).toJson()..remove('base');
      SharedPreferences.setMockInitialValues({
        CartStore.cartKey: jsonEncode([old]),
      });
      prefs = await SharedPreferences.getInstance();

      final store = CartStore(prefs);
      await store.load();

      final line = store.lines.single;
      expect(line.base, isFalse);
      expect(line.isWholeUnit, isTrue);
      // Ya'ni unga kasr miqdor berib bo'lmaydi.
      await expectLater(
        store.addOrUpdate(line.copyWith(qty: 1.5)),
        throwsA(isArgumentError),
      );
    });

    test('o\'chirilgan qator saqlangan savatda ham qolmaydi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack());
      await store.remove(9120, 12);

      expect((await restarted()).isEmpty, isTrue);
    });

    test('buzuq qator tashlab ketiladi, savat ochilaveradi', () async {
      SharedPreferences.setMockInitialValues({
        CartStore.cartKey: jsonEncode([
          pack(qty: 2).toJson(),
          {'productId': null, 'qty': 3}, // id yo'q
          {...base(productId: 9122).toJson(), 'factor': 0}, // factor buzuq
          'umuman qator emas',
          base(productId: 9123, qty: 4).toJson(),
        ]),
      });
      prefs = await SharedPreferences.getInstance();

      final store = CartStore(prefs);
      await store.load();

      expect(store.lineCount, 2);
      expect(store.lineFor(9120, 12)!.qty, 2);
      expect(store.lineFor(9123, 1)!.qty, 4);
    });

    test('saqlangan satr JSON bo\'lmasa savat bo\'sh ochiladi', () async {
      SharedPreferences.setMockInitialValues({CartStore.cartKey: 'buzuq{'});
      prefs = await SharedPreferences.getInstance();

      final store = CartStore(prefs);
      await store.load();

      expect(store.isEmpty, isTrue);
    });

    test('faqat ikki kalit yoziladi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack());
      store.beginOrder(fingerprint: 'x');
      await Future<void>.delayed(Duration.zero);

      expect(prefs.getKeys(), {CartStore.cartKey, CartStore.pendingOrderKey});
    });
  });

  group('CartStore.fingerprintOf', () {
    test('qatorlar tartibiga bog\'liq emas', () {
      final a = pack(productId: 9120);
      final b = base(productId: 9121, qty: 3);

      expect(
        CartStore.fingerprintOf(lines: [a, b]),
        CartStore.fingerprintOf(lines: [b, a]),
      );
    });

    test('miqdor, manzil, sana va izohlar o\'zgarsa boshqa bo\'ladi', () {
      final lines = [pack(qty: 2)];
      final asIs = CartStore.fingerprintOf(
        lines: lines,
        locationId: 7,
        deliveryDate: '2026-10-23',
        notes: 'eshik oldiga',
        paymentMethod: 'CASH_ON_DELIVERY',
      );

      expect(
          CartStore.fingerprintOf(
              lines: [pack(qty: 3)],
              locationId: 7,
              deliveryDate: '2026-10-23',
              notes: 'eshik oldiga',
              paymentMethod: 'CASH_ON_DELIVERY'),
          isNot(asIs));
      expect(
          CartStore.fingerprintOf(
              lines: lines,
              locationId: 8,
              deliveryDate: '2026-10-23',
              notes: 'eshik oldiga',
              paymentMethod: 'CASH_ON_DELIVERY'),
          isNot(asIs));
      expect(
          CartStore.fingerprintOf(
              lines: lines,
              locationId: 7,
              deliveryDate: '2026-10-24',
              notes: 'eshik oldiga',
              paymentMethod: 'CASH_ON_DELIVERY'),
          isNot(asIs));
      expect(
          CartStore.fingerprintOf(
              lines: lines,
              locationId: 7,
              deliveryDate: '2026-10-23',
              notes: 'boshqa izoh',
              paymentMethod: 'CASH_ON_DELIVERY'),
          isNot(asIs));
      expect(
          CartStore.fingerprintOf(
              lines: lines,
              locationId: 7,
              deliveryDate: '2026-10-23',
              notes: 'eshik oldiga',
              paymentMethod: 'CREDIT'),
          isNot(asIs));
      expect(
          CartStore.fingerprintOf(
              lines: lines,
              locationId: 7,
              deliveryDate: '2026-10-23',
              notes: 'eshik oldiga',
              paymentMethod: 'CREDIT',
              creditUntilDate: '2026-11-25'),
          isNot(asIs));
      expect(
          CartStore.fingerprintOf(
              lines: lines,
              locationId: 7,
              deliveryDate: '2026-10-23',
              notes: 'eshik oldiga',
              paymentMethod: 'CASH_ON_DELIVERY',
              paymentNotes: 'naqd'),
          isNot(asIs));
    });

    test('nom va narx o\'zgarishi barmoq izini o\'zgartirmaydi', () {
      // Serverga nom ham, narx ham yuborilmaydi (§8.1) — ular boshqa buyurtma
      // yasamaydi.
      expect(
        CartStore.fingerprintOf(lines: [pack(qty: 2, unitPrice: 126000)]),
        CartStore.fingerprintOf(lines: [pack(qty: 2, unitPrice: 130000)]),
      );
    });
  });

  group('CartStore buyurtma UUID si', () {
    test('boshlanmagan buyurtmada pendingOrderId null', () {
      expect(CartStore(prefs).pendingOrderId, isNull);
    });

    test(
        'o\'sha barmoq izida o\'sha UUID qaytadi (retry'
        ' ikkinchi buyurtma yasamaydi)', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 2));
      final fingerprint = CartStore.fingerprintOf(lines: store.lines);

      final first = store.beginOrder(fingerprint: fingerprint);
      final retry = store.beginOrder(fingerprint: fingerprint);

      expect(first, isNotEmpty);
      expect(retry, first);
      expect(store.pendingOrderId, first);
    });

    test('savat o\'zgarsa yangi UUID olinadi (server eskisini abadiy eslaydi)',
        () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 2));
      final first = store.beginOrder(
        fingerprint: CartStore.fingerprintOf(lines: store.lines),
      );

      await store.addOrUpdate(pack(qty: 3));
      final second = store.beginOrder(
        fingerprint: CartStore.fingerprintOf(lines: store.lines),
      );

      expect(second, isNot(first));
      expect(store.pendingOrderId, second);
    });

    test('UUID ilova qayta ishga tushganda ham o\'sha qoladi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 2));
      final fingerprint = CartStore.fingerprintOf(lines: store.lines);
      final first = store.beginOrder(fingerprint: fingerprint);

      final restored = await restarted();

      expect(restored.pendingOrderId, first);
      expect(restored.beginOrder(fingerprint: fingerprint), first);
    });

    test('qayta ishga tushgandan keyin savat o\'zgarsa yana yangi UUID',
        () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 2));
      final first = store.beginOrder(
        fingerprint: CartStore.fingerprintOf(lines: store.lines),
      );

      final restored = await restarted();
      await restored.addOrUpdate(base(productId: 9121, qty: 1));
      final second = restored.beginOrder(
        fingerprint: CartStore.fingerprintOf(lines: restored.lines),
      );

      expect(second, isNot(first));
    });

    test('completeOrder savatni ham, UUID ni ham tozalaydi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 2));
      store.beginOrder(
          fingerprint: CartStore.fingerprintOf(lines: store.lines));

      await store.completeOrder();

      expect(store.isEmpty, isTrue);
      expect(store.pendingOrderId, isNull);
      expect(prefs.getString(CartStore.pendingOrderKey), isNull);

      final restored = await restarted();
      expect(restored.isEmpty, isTrue);
      expect(restored.pendingOrderId, isNull);
    });

    test('completeOrder dan keyingi buyurtma eski UUID ni qayta ishlatmaydi',
        () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 2));
      final fingerprint = CartStore.fingerprintOf(lines: store.lines);
      final first = store.beginOrder(fingerprint: fingerprint);

      await store.completeOrder();
      await store.addOrUpdate(pack(qty: 2));

      expect(store.beginOrder(fingerprint: fingerprint), isNot(first));
    });

    test('buzuq saqlangan yozuv UUID bermaydi (barmoq izisiz ishlatilmaydi)',
        () async {
      SharedPreferences.setMockInitialValues({
        CartStore.pendingOrderKey: jsonEncode({'id': 'uuid-1'}),
      });
      prefs = await SharedPreferences.getInstance();

      final store = CartStore(prefs);
      await store.load();

      expect(store.pendingOrderId, isNull);
      // Barmoq izi bilmagan UUID qayta ishlatilmaydi.
      expect(store.beginOrder(fingerprint: 'x'), isNot('uuid-1'));
    });

    test(
        'discardPendingOrder: savat qoladi, o\'sha savat yangi UUID oladi'
        ' (409 CUSTOMER_ON_SALES_HOLD, 2026-12-03)', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(pack(qty: 2));
      final fingerprint = CartStore.fingerprintOf(lines: store.lines);
      final first = store.beginOrder(fingerprint: fingerprint);

      await store.discardPendingOrder();

      expect(store.lineCount, 1);
      expect(store.pendingOrderId, isNull);
      expect(prefs.getString(CartStore.pendingOrderKey), isNull);
      expect(store.beginOrder(fingerprint: fingerprint), isNot(first));
    });
  });

  group('CartStore aksiya', () {
    CartLine paid(int id, {int uom = 0, double qty = 1}) => CartLine(
          productId: id,
          name: 'p$id',
          uomId: uom,
          uomName: 'дона',
          factor: 1,
          base: true,
          qty: qty,
          unitPrice: 1000,
        );
    CartLine gift(int id, {required int promo, double qty = 1, int uom = 0}) =>
        CartLine(
          productId: id,
          name: 'p$id',
          uomId: uom,
          uomName: 'дона',
          factor: 1,
          base: true,
          qty: qty,
          unitPrice: 1000,
          promoRole: 'GIFT',
          promoId: promo,
        );

    test('pullik va sovg\'a — bir mahsulot, bir birlik — ikki qator', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(paid(1001, qty: 10));
      await store.addOrUpdate(gift(1001, promo: 31, qty: 1));
      await store.addOrUpdate(paid(1001, qty: 12));
      expect(store.lines, hasLength(2));
      expect(store.lineFor(1001, 0, promoRole: 'GIFT', promoId: 31)!.qty, 1);
      expect(store.lineFor(1001, 0)!.qty, 12);
      await store.remove(1001, 0);
      expect(store.lines, hasLength(1));
      expect(store.lines.single.isGift, isTrue);
      await store.remove(1001, 0, promoRole: 'GIFT', promoId: 31);
      expect(store.isEmpty, isTrue);
    });

    test('total sovg\'ani qo\'shmaydi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(paid(1, qty: 2));
      await store.addOrUpdate(gift(2, promo: 31, qty: 5));
      expect(store.total, 2000);
    });

    test('promotionId saqlanadi va qayta yuklanadi', () async {
      final store = CartStore(prefs);
      await store.setPromotion(31);
      // Bo'sh savat yuklanganda id tashlanadi (C1) — saqlanish qatorli savatda.
      await store.addOrUpdate(paid(1));
      expect(prefs.getInt(CartStore.promotionKey), 31);
      final again = CartStore(prefs);
      await again.load();
      expect(again.promotionId, 31);
      await again.setPromotion(null);
      expect(prefs.containsKey(CartStore.promotionKey), isFalse);
    });

    test('setPromotion(clearLines) qatorlarni tozalaydi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(paid(1));
      await store.setPromotion(5, clearLines: true);
      expect(store.isEmpty, isTrue);
      expect(store.promotionId, 5);
    });

    test('dropPromotion: sovg\'alar ketadi, pullik qoladi, promotionId null',
        () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(paid(1));
      await store.addOrUpdate(gift(2, promo: 31));
      await store.addOrUpdate(gift(3, promo: 32));
      await store.setPromotion(31);
      await store.dropPromotion(31);
      expect(store.promotionId, isNull);
      expect(store.lines.map((l) => l.productId), [1, 3]);
    });

    test('dropPromotion: promotionId teng bo\'lmasa promotionId qoladi',
        () async {
      final store = CartStore(prefs);
      await store.setPromotion(40);
      await store.addOrUpdate(paid(1));
      await store.addOrUpdate(gift(2, promo: 31));
      await store.dropPromotion(31);
      expect(store.promotionId, 40);
      expect(store.lines.map((l) => l.productId), [1]);
    });

    test('dropPromotion savatni bo\'shatsa promotionId tozalanadi (C1)',
        () async {
      final store = CartStore(prefs);
      await store.setPromotion(40);
      await store.addOrUpdate(gift(2, promo: 31));
      await store.dropPromotion(31);
      expect(store.lines, isEmpty);
      expect(store.promotionId, isNull);
    });

    test('clear promotionId ni ham tozalaydi', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(paid(1));
      await store.setPromotion(31);
      await store.clear();
      expect(store.promotionId, isNull);
      expect(prefs.containsKey(CartStore.promotionKey), isFalse);
    });

    test('oxirgi qator o\'chirilsa promotionId ham tozalanadi (C1)', () async {
      final store = CartStore(prefs);
      await store.setPromotion(31);
      await store.addOrUpdate(paid(1));
      await store.remove(1, 0);
      expect(store.isEmpty, isTrue);
      expect(store.promotionId, isNull);
      expect(prefs.containsKey(CartStore.promotionKey), isFalse);
    });

    test('qator qolsa promotionId qoladi (C1)', () async {
      final store = CartStore(prefs);
      await store.setPromotion(31);
      await store.addOrUpdate(paid(1));
      await store.addOrUpdate(paid(2));
      await store.remove(1, 0);
      expect(store.promotionId, 31);
    });

    test('replaceLines qatorsiz qoldirsa promotionId tozalanadi (C1)',
        () async {
      final store = CartStore(prefs);
      await store.setPromotion(31);
      await store.addOrUpdate(gift(2, promo: 31));
      await store.replaceLines(const []);
      expect(store.promotionId, isNull);
      expect(prefs.containsKey(CartStore.promotionKey), isFalse);
    });

    test('qayta ishga tushganda bo\'sh savatdagi promotionId tashlanadi (C1)',
        () async {
      final store = CartStore(prefs);
      await store.setPromotion(31); // kartochka ochiq, ilova o'ldirildi
      expect(prefs.getInt(CartStore.promotionKey), 31);

      final again = await restarted();
      expect(again.promotionId, isNull);
      expect(prefs.containsKey(CartStore.promotionKey), isFalse);
    });

    test('qayta ishga tushganda qatorli savatda promotionId qoladi (C1)',
        () async {
      final store = CartStore(prefs);
      await store.setPromotion(31);
      await store.addOrUpdate(paid(1));

      final again = await restarted();
      expect(again.promotionId, 31);
    });

    test('currencyId sovg\'a qatorlariga qaramaydi (M2)', () async {
      final store = CartStore(prefs);
      CartLine line(int id, {String? currency, String? role, int? promo}) =>
          CartLine(
            productId: id,
            name: 'p$id',
            uomId: 0,
            uomName: 'дона',
            factor: 1,
            base: true,
            qty: 1,
            unitPrice: 1000,
            currencyId: currency,
            promoRole: role,
            promoId: promo,
          );
      // Sovg'a birinchi bo'lsa ham.
      await store.addOrUpdate(line(2, role: 'GIFT', promo: 31)); // valyutasiz
      await store.addOrUpdate(line(1, currency: 'UZS'));
      await store
          .addOrUpdate(line(3, currency: 'USD', role: 'GIFT', promo: 31));
      expect(store.currencyId, 'UZS');
    });

    test('beginOrder / discardPendingOrder revision ni oshirmaydi (C2)',
        () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(paid(1));
      final rev = store.revision;
      var notes = 0;
      store.addListener(() => notes++);
      store.beginOrder(fingerprint: 'x');
      expect(store.revision, rev);
      await store.discardPendingOrder();
      expect(store.revision, rev);
      expect(notes, 2, reason: 'tinglovchilar baribir xabar oladi');
    });

    test('replaceLines — bitta notify, revision +1', () async {
      final store = CartStore(prefs);
      await store.addOrUpdate(paid(1));
      final rev = store.revision;
      var notes = 0;
      store.addListener(() => notes++);
      await store.replaceLines([paid(2), gift(3, promo: 31)]);
      expect(notes, 1);
      expect(store.revision, rev + 1);
      expect(store.lines.map((l) => l.productId), [2, 3]);
      final again = CartStore(prefs);
      await again.load();
      expect(again.lines, hasLength(2));
    });

    test('revision har o\'zgarishda va yuklashda oshadi', () async {
      final store = CartStore(prefs);
      expect(store.revision, 0);
      await store.addOrUpdate(paid(1));
      expect(store.revision, 1);
      await store.remove(1, 0);
      expect(store.revision, 2);
      await store.load();
      expect(store.revision, 3);
    });

    test('eski saqlangan savat (promoRole yo\'q) — oddiy qatorlar', () async {
      await prefs.setString(
        CartStore.cartKey,
        jsonEncode([paid(1).toJson()]),
      );
      final store = CartStore(prefs);
      await store.load();
      expect(store.lines.single.promoRole, isNull);
      expect(store.promotionId, isNull);
    });

    test('GIFT, promoId yo\'q — yuklashda qator tashlanadi', () async {
      await prefs.setString(
        CartStore.cartKey,
        jsonEncode(
            [paid(1).toJson()..['promoRole'] = 'GIFT', paid(2).toJson()]),
      );
      final store = CartStore(prefs);
      await store.load();
      expect(store.lines.map((l) => l.productId), [2]);
    });

    test('fingerprint: promotionId yoki rol o\'zgarsa boshqa', () {
      final a = CartStore.fingerprintOf(lines: [paid(1)]);
      expect(
          CartStore.fingerprintOf(lines: [paid(1)], promotionId: 31), isNot(a));
      expect(CartStore.fingerprintOf(lines: [gift(1, promo: 31)]), isNot(a));
      expect(CartStore.fingerprintOf(lines: [gift(1, promo: 32)]),
          isNot(CartStore.fingerprintOf(lines: [gift(1, promo: 31)])));
    });
  });
}
