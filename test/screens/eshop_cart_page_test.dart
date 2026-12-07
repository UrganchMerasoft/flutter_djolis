import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/catalog_api.dart';
import 'package:flutter_djolis/api/promotions_api.dart';
import 'package:flutter_djolis/core/promotion_cart_controller.dart';
import 'package:flutter_djolis/core/promotions_store.dart';
import 'package:flutter_djolis/models/promotion_evaluation.dart';
import 'package:flutter_djolis/screens/eshop/eshop_promotion_panel.dart';
import 'package:flutter_djolis/core/cart_store.dart';
import 'package:flutter_djolis/core/cashback_rate_store.dart';
import 'package:flutter_djolis/core/decimal.dart';
import 'package:flutter_djolis/models/cashback.dart';
import 'package:flutter_djolis/core/catalog_store.dart';
import 'package:flutter_djolis/core/sales_hold_store.dart';
import 'package:flutter_djolis/models/company_info.dart';
import 'package:flutter_djolis/models/customer_profile.dart';
import 'package:flutter_djolis/models/cart_line.dart';
import 'package:flutter_djolis/screens/eshop/eshop_cart_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

/// Savat ekrani testlari.
///
/// Store **haqiqiy** [CartStore]: miqdor qoidalari va summalar ekranda emas,
/// store'da yashaydi — mock store bilan tekshirilsa, qator rad etilganda
/// ekran aynan store'ning xabarini ko'rsatishini sinab bo'lmasdi.
Future<CartStore> makeStore(List<CartLine> lines) async {
  SharedPreferences.setMockInitialValues({});
  final store = CartStore(await SharedPreferences.getInstance());
  for (final line in lines) {
    await store.addOrUpdate(line);
  }
  return store;
}

/// Paket qatori: `кор`, 12 ta baza birlik, miqdor butun bo'lishi shart.
CartLine packLine({double qty = 2, double? stock = 100}) => CartLine(
      productId: 1,
      name: 'Shampun Nivea',
      uomId: 7,
      uomName: 'кор',
      factor: 12,
      base: false,
      qty: qty,
      unitPrice: 12000,
      currencyId: 'UZS',
      stock: stock,
    );

/// Baza birligidagi og'irlik qatori: `кг` → stepper qadami 0.001.
CartLine kgLine({double qty = 1.5}) => const CartLine(
      productId: 2,
      name: 'Guruch Lazer',
      uomId: 1,
      uomName: 'кг',
      factor: 1,
      base: true,
      qty: 1.5,
      unitPrice: 9000,
      currencyId: 'UZS',
      stock: 50,
    ).copyWith(qty: qty);

/// Qoldiqdan oshgan qator: `qty × factor = 5 > stock = 2`.
CartLine overStockLine() => const CartLine(
      productId: 3,
      name: 'Shakar qop',
      uomId: 1,
      uomName: 'шт',
      factor: 1,
      base: true,
      qty: 5,
      unitPrice: 1000,
      currencyId: 'UZS',
      stock: 2,
    );

Future<void> pumpPage(
  WidgetTester tester,
  CartStore store, {
  void Function(BuildContext context)? onCheckout,
  CatalogStore? catalogStore,
  SalesHoldStore? salesHold,
  PromotionCartController? promotions,
  CashbackRateStore? cashbackRate,
}) async {
  await tester.pumpWidget(localizedApp(
    home: EshopCartPage(
      store: store,
      onCheckout: onCheckout,
      catalogStore: catalogStore,
      salesHold: salesHold,
      promotions: promotions,
      cashbackRate: cashbackRate,
    ),
  ));
  await tester.pumpAndSettle();
}

/// Holatni test o'zi beradi; haqiqiy so'rov ketmaydi.
class FakePromotions extends PromotionCartController {
  FakePromotions._(CartStore cart, PromotionsApi api)
      : super(cart: cart, api: api, promotions: PromotionsStore(api));

  static Future<FakePromotions> make(CartStore cart) async {
    final api = PromotionsApi(makeClient(
      await loggedInSession(),
      (req) async => http.Response('{}', 200),
    ));
    return FakePromotions._(cart, api);
  }

  PromotionCartStatus fakeStatus = PromotionCartStatus.ready;
  PromotionEvaluation? fakeResult;
  bool fakeFresh = true;
  String? fakeNotice;
  int activated = 0;
  int deactivated = 0;

  @override
  PromotionCartStatus get status => fakeStatus;
  @override
  PromotionEvaluation? get result => fakeResult;
  @override
  bool get isFresh => fakeFresh;
  @override
  String? get notice => fakeNotice;
  @override
  void activate() => activated++;
  @override
  void deactivate() => deactivated++;
  @override
  void clearNotice() => fakeNotice = null;

  void changed() => notifyListeners();
}

/// Bepul qator: Krem B (1002), narxi bor, lekin ekranda ko'rinmasligi kerak.
CartLine giftLine({int productId = 1002}) => CartLine(
      productId: productId,
      name: 'Krem B',
      uomId: 0,
      uomName: 'dona',
      factor: 1,
      base: true,
      qty: 1,
      unitPrice: 5000,
      currencyId: 'UZS',
      promoRole: 'GIFT',
      promoId: 31,
    );

/// Bitta mahsulotli katalog — savat keshbek foizini shundan o'qiydi.
Future<CatalogStore> makeCatalog(
    {double? cashbackPercent, double? cashbackExtraPercent}) async {
  final session = await loggedInSession();
  final store = CatalogStore(CatalogApi(makeClient(session, (request) async {
    if (request.url.path == '/eshop/products/all') {
      return http.Response(
        jsonEncode({
          'generatedAt': '2026-10-24T12:00:00',
          'currencyId': 'UZS',
          'total': 1,
          'truncated': false,
          'items': [
            {
              'id': 1,
              'name': 'Shampun Nivea',
              'currencyId': 'UZS',
              'unitPrice': 12000,
              if (cashbackPercent != null) 'cashbackPercent': cashbackPercent,
              if (cashbackExtraPercent != null)
                'cashbackExtraPercent': cashbackExtraPercent,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response(jsonEncode(const <Object>[]), 200,
        headers: {'content-type': 'application/json'});
  })));
  await store.load();
  return store;
}

/// Ekrandagi summa formati bilan bir xil (butun summa kasrsiz, `ru`
/// guruhlash): kutilgan matn qo'lda yozilmasligi kerak — `ru` da ajratgich
/// uzilmaydigan probel.
final NumberFormat _money = NumberFormat.decimalPattern('ru');

Finder qtyField(int productId, int uomId) =>
    find.byKey(ValueKey('cart-qty-$productId-$uomId'));
Finder incButton(int productId, int uomId) =>
    find.byKey(ValueKey('cart-inc-$productId-$uomId'));
Finder decButton(int productId, int uomId) =>
    find.byKey(ValueKey('cart-dec-$productId-$uomId'));
Finder delButton(int productId, int uomId) =>
    find.byKey(ValueKey('cart-del-$productId-$uomId'));

/// Maydonga miqdor kiritib tasdiqlaydi (klaviaturadagi «done»).
Future<void> typeQty(WidgetTester tester, Finder field, String text) async {
  await tester.enterText(field, text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('bo\'sh savatda summalar paneli ko\'rinmaydi', (tester) async {
    final store = await makeStore(const []);

    await pumpPage(tester, store, onCheckout: (_) {});

    expect(find.text('Savat bo\'sh'), findsOneWidget);
    expect(find.byIcon(Icons.shopping_cart_outlined), findsOneWidget);
    expect(find.text('Buyurtma berish'), findsNothing);
    expect(find.textContaining('qator'), findsNothing);
  });

  testWidgets('qatorlar nom, birlik, narx, summa va umumiy summa bilan chiqadi',
      (tester) async {
    final store = await makeStore([packLine(), kgLine()]);

    await pumpPage(tester, store, onCheckout: (_) {});

    expect(find.text('Shampun Nivea'), findsOneWidget);
    expect(find.text('Guruch Lazer'), findsOneWidget);

    // Birlik nomi va baza birlik narxi.
    expect(find.text('кор'), findsOneWidget);
    expect(find.text('кг'), findsOneWidget);
    expect(find.text('${_money.format(12000)} UZS'), findsOneWidget);
    expect(find.text('${_money.format(9000)} UZS'), findsOneWidget);

    // Qator summasi: qty × factor × unitPrice.
    expect(find.text('${_money.format(288000)} UZS'), findsOneWidget);
    expect(find.text('${_money.format(13500)} UZS'), findsOneWidget);

    // Pastdagi panel: qator soni va savat summasi.
    expect(find.text('2 qator'), findsOneWidget);
    expect(find.text('${_money.format(301500)} UZS'), findsOneWidget);

    // Miqdorlar maydonlarda.
    expect(tester.widget<TextField>(qtyField(1, 7)).controller!.text, '2');
    expect(tester.widget<TextField>(qtyField(2, 1)).controller!.text, '1.5');
  });

  testWidgets('aralash valyutali savatda summa kodsiz chiqadi', (tester) async {
    final store = await makeStore([
      packLine(),
      const CartLine(
        productId: 9,
        name: 'Boshqa valyuta',
        uomId: 1,
        uomName: 'шт',
        factor: 1,
        base: true,
        qty: 1,
        unitPrice: 5,
        currencyId: 'USD',
      ),
    ]);

    await pumpPage(tester, store, onCheckout: (_) {});

    expect(store.currencyId, isNull);
    expect(find.text(_money.format(288005)), findsOneWidget);
  });

  testWidgets('«+» miqdorni store\'da oshiradi', (tester) async {
    final store = await makeStore([packLine()]);

    await pumpPage(tester, store);
    await tester.tap(incButton(1, 7));
    await tester.pumpAndSettle();

    expect(store.lineFor(1, 7)!.qty, 3);
    expect(tester.widget<TextField>(qtyField(1, 7)).controller!.text, '3');
    // Bitta qatorli savatda qator summasi va savat summasi bir xil: ikkisi
    // ham yangilanishi kerak.
    expect(find.text('${_money.format(432000)} UZS'), findsNWidgets(2));
  });

  testWidgets('«−» miqdorni store\'da kamaytiradi', (tester) async {
    final store = await makeStore([packLine(qty: 3)]);

    await pumpPage(tester, store);
    await tester.tap(decButton(1, 7));
    await tester.pumpAndSettle();

    expect(store.lineFor(1, 7)!.qty, 2);
    expect(tester.widget<TextField>(qtyField(1, 7)).controller!.text, '2');
  });

  testWidgets('oxirgi birlikda «−» o\'chirilgan bo\'ladi', (tester) async {
    final store = await makeStore([packLine(qty: 1)]);

    await pumpPage(tester, store);

    expect(tester.widget<IconButton>(decButton(1, 7)).onPressed, isNull);
    expect(tester.widget<IconButton>(incButton(1, 7)).onPressed, isNotNull);
  });

  testWidgets('paket qatori kasr miqdorni store xabari bilan rad etadi',
      (tester) async {
    final store = await makeStore([packLine()]);

    await pumpPage(tester, store);
    await typeQty(tester, qtyField(1, 7), '2.5');

    // Xabar store'dan: ekran o'z matnini o'ylab topmaydi.
    expect(find.textContaining('butun son bo\'lishi kerak'), findsOneWidget);
    expect(find.textContaining('кор'), findsWidgets);

    // Qator o'zgarmaydi, maydon eski miqdorga qaytadi.
    expect(store.lineFor(1, 7)!.qty, 2);
    expect(tester.widget<TextField>(qtyField(1, 7)).controller!.text, '2');
  });

  testWidgets('baza birligidagi `кг` qatori 0.001 qadam bilan yuradi',
      (tester) async {
    final store = await makeStore([kgLine()]);

    await pumpPage(tester, store);
    await tester.tap(incButton(2, 1));
    await tester.pumpAndSettle();

    expect(store.lineFor(2, 1)!.qty, closeTo(1.501, 1e-9));
    expect(tester.widget<TextField>(qtyField(2, 1)).controller!.text, '1.501');

    await tester.tap(decButton(2, 1));
    await tester.pumpAndSettle();

    expect(store.lineFor(2, 1)!.qty, closeTo(1.5, 1e-9));
  });

  testWidgets('`шт` baza birligida qadam 1 bo\'lib qoladi', (tester) async {
    final store = await makeStore([overStockLine()]);

    await pumpPage(tester, store);
    await tester.tap(incButton(3, 1));
    await tester.pumpAndSettle();

    expect(store.lineFor(3, 1)!.qty, 6);
  });

  testWidgets('kasr miqdor baza birligida qabul qilinadi', (tester) async {
    final store = await makeStore([kgLine()]);

    await pumpPage(tester, store);
    await typeQty(tester, qtyField(2, 1), '0,75');

    // Vergul ham o'qiladi: raqam klaviaturasi uni beradi.
    expect(store.lineFor(2, 1)!.qty, closeTo(0.75, 1e-9));
    expect(find.textContaining('kerak'), findsNothing);
  });

  testWidgets('bo\'sh va o\'qilmaydigan maydon miqdorni o\'zgartirmaydi',
      (tester) async {
    final store = await makeStore([packLine()]);

    await pumpPage(tester, store);

    await typeQty(tester, qtyField(1, 7), '');
    expect(store.lineFor(1, 7)!.qty, 2);
    expect(tester.widget<TextField>(qtyField(1, 7)).controller!.text, '2');

    await typeQty(tester, qtyField(1, 7), ',');
    expect(store.lineFor(1, 7)!.qty, 2);
    expect(tester.widget<TextField>(qtyField(1, 7)).controller!.text, '2');

    // Hech qanday xato xabari chiqmaydi: mijoz shunchaki tahrirni tugatmagan.
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('qoldiqdan oshgan qator ogohlantiradi, lekin ishlaydi',
      (tester) async {
    final store = await makeStore([packLine(), overStockLine()]);

    await pumpPage(tester, store, onCheckout: (_) {});

    // Bittasi: qoldiqda yetadigan paket qatorida ogohlantirish yo'q.
    expect(find.textContaining('Omborda yetarli emas'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);

    // Qator ham, checkout ham bloklanmaydi (Q117).
    expect(tester.widget<IconButton>(incButton(3, 1)).onPressed, isNotNull);
    expect(tester.widget<IconButton>(decButton(3, 1)).onPressed, isNotNull);
    final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(button.enabled, isTrue);

    // Miqdorni oshirish ham mumkin: qator to'liq ishlaydigan holatda qoladi.
    await tester.tap(incButton(3, 1));
    await tester.pumpAndSettle();
    expect(store.lineFor(3, 1)!.qty, 6);
    expect(find.textContaining('Omborda yetarli emas'), findsOneWidget);
  });

  testWidgets('qator o\'chiriladi va «Qaytarish» taklif qilinadi',
      (tester) async {
    final store = await makeStore([packLine(), kgLine()]);

    await pumpPage(tester, store);
    await tester.tap(delButton(2, 1));
    await tester.pumpAndSettle();

    expect(store.lineFor(2, 1), isNull);
    expect(store.lineCount, 1);
    expect(find.text('Guruch Lazer'), findsNothing);
    expect(find.textContaining('o\'chirildi'), findsOneWidget);

    await tester.tap(find.text('Qaytarish'));
    await tester.pumpAndSettle();

    expect(store.lineFor(2, 1)!.qty, 1.5);
    expect(find.text('Guruch Lazer'), findsOneWidget);
  });

  testWidgets('oxirgi qatorni o\'chirish tasdiq so\'raydi', (tester) async {
    final store = await makeStore([packLine()]);

    await pumpPage(tester, store);
    await tester.tap(delButton(1, 7));
    await tester.pumpAndSettle();

    expect(find.text('Savat bo\'shatilsinmi?'), findsOneWidget);

    await tester.tap(find.text('Bekor qilish'));
    await tester.pumpAndSettle();
    expect(store.lineCount, 1, reason: 'bekor qilinganda qator qolishi kerak');

    await tester.tap(delButton(1, 7));
    await tester.pumpAndSettle();
    await tester.tap(find.text('O\'chirish'));
    await tester.pumpAndSettle();

    expect(store.isEmpty, isTrue);
    expect(find.text('Savat bo\'sh'), findsOneWidget);
  });

  testWidgets('«Buyurtma berish» onCheckout ni chaqiradi', (tester) async {
    final store = await makeStore([packLine()]);
    var calls = 0;

    await pumpPage(tester, store, onCheckout: (_) => calls += 1);
    await tester.tap(find.text('Buyurtma berish'));
    await tester.pumpAndSettle();

    expect(calls, 1);
  });

  testWidgets('onCheckout null bo\'lsa tugma o\'chirilgan', (tester) async {
    final store = await makeStore([packLine()]);

    await pumpPage(tester, store);

    final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(button.enabled, isFalse);
  });

  testWidgets(
      'mijoz blokda: banner telefon bilan, tugma o\'chadi; blok olinsa'
      ' qaytadi (2026-12-03)', (tester) async {
    final store = await makeStore([packLine()]);
    var held = true;
    final hold = SalesHoldStore(
      loadProfile: () async => CustomerProfile.fromJson(
          {'id': 4410, 'debts': <Object>[], 'salesHold': held}),
      loadCompany: () async =>
          CompanyInfo.fromJson(const {'phone': '+998 71 200 00 00'}),
    );
    addTearDown(hold.dispose);
    await hold.refresh();
    await tester.pump();

    await pumpPage(tester, store, onCheckout: (_) {}, salesHold: hold);

    expect(find.byKey(const Key('sales-hold-banner')), findsOneWidget);
    expect(find.text('Yangi buyurtmalar to\'xtatilgan'), findsOneWidget);
    expect(find.text('+998 71 200 00 00'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).enabled,
      isFalse,
    );
    // Savat o'zi tahrirlanaveradi.
    expect(store.lineCount, 1);

    held = false;
    await hold.refresh();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sales-hold-banner')), findsNothing);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).enabled,
      isTrue,
    );
  });

  group('keshbek foizi', () {
    testWidgets('katalogdagi foiz qatorda ko\'rsatiladi', (tester) async {
      final store = await makeStore([packLine()]);
      final catalog = await makeCatalog(cashbackPercent: 7);

      await pumpPage(tester, store, catalogStore: catalog);

      expect(find.text('7%'), findsOneWidget);
    });

    testWidgets('kurs yo\'q — faqat foiz, summa emas', (tester) async {
      // Kurs (`GET /eshop/cashback/rate`, §22.17) ma'lum bo'lmasa summani
      // hisoblashga asos yo'q: ekran uni o'ylab topmasligi kerak.
      final store = await makeStore([packLine()]);
      final catalog = await makeCatalog(cashbackPercent: 7);

      await pumpPage(tester, store, catalogStore: catalog);

      // 2 кор x 12 x 12000 = 288000; uning 7% i = 20160.
      expect(find.textContaining('20'), findsNothing);
      expect(find.text('7%'), findsOneWidget);
    });

    testWidgets('kompaniyada keshbek yo\'q — foiz chizilmaydi', (tester) async {
      // `cashbackPercent` umuman kelmaydi (Q21).
      final store = await makeStore([packLine()]);
      final catalog = await makeCatalog();

      await pumpPage(tester, store, catalogStore: catalog);

      expect(find.textContaining('%'), findsNothing);
    });

    testWidgets('katalog berilmasa foiz chizilmaydi', (tester) async {
      // Eskirgan yoki taxminiy foiz ko'rsatishdan ko'ra ko'rsatmaslik.
      final store = await makeStore([packLine()]);

      await pumpPage(tester, store);

      expect(find.textContaining('%'), findsNothing);
    });
  });

  group('keshbek summasi (§22.17, kurs bilan)', () {
    Future<CashbackRateStore> rateStore({String? campaign}) async {
      final store = CashbackRateStore(
        () async => CashbackRate(
          enabled: true,
          orderCurrencyId: 'UZS',
          cashbackCurrencyId: 'UZS',
          rate: Decimal.tryParse('1'),
        ),
        loadCampaignName: () async => campaign,
      );
      await store.refresh();
      return store;
    }

    testWidgets('qatorda summa, panelda jami valyuta bilan', (tester) async {
      final store = await makeStore([packLine()]);
      final catalog = await makeCatalog(cashbackPercent: 7);
      final rate = await rateStore();
      addTearDown(rate.dispose);

      await pumpPage(tester, store, catalogStore: catalog, cashbackRate: rate);

      // 2 кор × 12 × 12 000 = 288 000; 7 % = 20 160.
      expect(find.byKey(const ValueKey('cart-line-cashback-1-7')), findsOneWidget);
      expect(find.text(_money.format(20160)), findsOneWidget);
      expect(find.text('Keshbek: ${_money.format(20160)} UZS'), findsOneWidget);
      expect(find.text('7%'), findsNothing);
      expect(find.byKey(const ValueKey('cart-cashback-bonus')), findsNothing);
    });

    testWidgets('juma ulushi jami ichida, kampaniya nomi bilan', (tester) async {
      final store = await makeStore([packLine()]);
      final catalog =
          await makeCatalog(cashbackPercent: 9, cashbackExtraPercent: 2);
      final rate = await rateStore(campaign: 'Juma bonusi');
      addTearDown(rate.dispose);

      await pumpPage(tester, store, catalogStore: catalog, cashbackRate: rate);

      // 288 000 × 9 % = 25 920; shundan 2 % = 5 760.
      expect(find.text('Keshbek: ${_money.format(25920)} UZS'), findsOneWidget);
      expect(find.text('shundan Juma bonusi: ${_money.format(5760)} UZS'),
          findsOneWidget);
    });

    testWidgets('kampaniya nomi kelmasa umumiy «bugungi bonus»', (tester) async {
      final store = await makeStore([packLine()]);
      final catalog =
          await makeCatalog(cashbackPercent: 9, cashbackExtraPercent: 2);
      final rate = await rateStore();
      addTearDown(rate.dispose);

      await pumpPage(tester, store, catalogStore: catalog, cashbackRate: rate);

      expect(find.text('shundan bugungi bonus: ${_money.format(5760)} UZS'),
          findsOneWidget);
    });

    testWidgets('aksiya chegirmasi bor — summa o\'ylab topilmaydi, faqat foiz',
        (tester) async {
      final store = await makeStore([packLine()]);
      final catalog = await makeCatalog(cashbackPercent: 7);
      final rate = await rateStore();
      addTearDown(rate.dispose);
      final promo = await FakePromotions.make(store);
      promo.fakeResult = PromotionEvaluation.fromJson({
        'subtotalAmount': 288000,
        'discountAmount': 38000,
        'totalAmount': 250000,
        'currencyId': 'UZS',
      });

      await pumpPage(tester, store,
          catalogStore: catalog, cashbackRate: rate, promotions: promo);

      expect(find.text('7%'), findsOneWidget);
      expect(find.text('Keshbek 7%'), findsOneWidget);
      expect(find.text(_money.format(20160)), findsNothing);
    });
  });

  group('aksiyalar', () {
    testWidgets('sovg\'a qatori — Бесплатно, summa yo\'q', (tester) async {
      final store = await makeStore([packLine(), giftLine()]);
      final catalog = await makeCatalog(cashbackPercent: 3);
      await pumpPage(tester, store, onCheckout: (_) {}, catalogStore: catalog);

      expect(find.text('🎁 Bepul'), findsOneWidget);
      expect(find.text('${_money.format(5000)} UZS'), findsNothing);
      // Pullik qator hamon o'z summasini ko'rsatadi.
      expect(find.text('${_money.format(288000)} UZS'), findsWidgets);
      // Sovg'ani kamaytirish va o'chirish mumkin.
      expect(delButton(1002, 0), findsOneWidget);
      expect(decButton(1002, 0), findsOneWidget);
    });

    testWidgets('sovg\'a qatorida keshbek foizi yo\'q', (tester) async {
      final store = await makeStore([
        giftLine(productId: 1),
      ]);
      final catalog = await makeCatalog(cashbackPercent: 3);
      await pumpPage(tester, store, catalogStore: catalog);

      expect(find.text('3%'), findsNothing);
    });

    testWidgets('К оплате — evaluate totalAmount', (tester) async {
      final store = await makeStore([packLine()]);
      final promo = await FakePromotions.make(store);
      promo.fakeResult = PromotionEvaluation.fromJson({
        'subtotalAmount': 288000,
        'discountAmount': 38000,
        'totalAmount': 250000,
        'currencyId': 'UZS',
        'applied': [
          {
            'applied': {'promotionId': 31, 'value': 45000, 'currencyId': 'UZS'},
            'text': 'x',
          },
        ],
      });
      await pumpPage(tester, store, onCheckout: (_) {}, promotions: promo);

      expect(promo.activated, 1);
      expect(find.text('To\'lov uchun'), findsOneWidget);
      expect(find.text('${_money.format(250000)} UZS'), findsOneWidget);
      expect(find.text('Aksiya chegirmasi'), findsOneWidget);
      expect(find.text('${_money.format(38000)} UZS'), findsOneWidget);
      expect(find.text('Sizning foydangiz'), findsOneWidget);
      expect(find.text('${_money.format(45000)} UZS'), findsOneWidget);
      // Yalpi summa endi pastki panelda yo'q (qator summasi bor, xolos).
      expect(find.text('Buyurtma summasi'), findsNothing);
    });

    testWidgets('eskirgan natija — yalpi summa', (tester) async {
      final store = await makeStore([packLine()]);
      final promo = await FakePromotions.make(store);
      promo.fakeFresh = false;
      promo.fakeStatus = PromotionCartStatus.loading;
      promo.fakeResult =
          PromotionEvaluation.fromJson({'totalAmount': 1, 'currencyId': 'UZS'});
      await pumpPage(tester, store, onCheckout: (_) {}, promotions: promo);

      expect(find.text('To\'lov uchun'), findsNothing);
      expect(find.text('${_money.format(1)} UZS'), findsNothing);
    });

    testWidgets('evaluate yiqildi — ≈ yalpi summa', (tester) async {
      final store = await makeStore([packLine()]);
      final promo = await FakePromotions.make(store);
      promo.fakeStatus = PromotionCartStatus.failed;
      promo.fakeFresh = false;
      await pumpPage(tester, store, onCheckout: (_) {}, promotions: promo);

      expect(find.text('≈ ${_money.format(288000)} UZS'), findsOneWidget);
      expect(find.byType(EshopPromotionPanel), findsOneWidget);
    });

    testWidgets('eski server — avvalgi jami, panel yo\'q', (tester) async {
      final store = await makeStore([packLine()]);
      final promo = await FakePromotions.make(store);
      promo.fakeStatus = PromotionCartStatus.unsupported;
      promo.fakeFresh = false;
      await pumpPage(tester, store, onCheckout: (_) {}, promotions: promo);

      expect(find.text('${_money.format(288000)} UZS'), findsWidgets);
      expect(find.textContaining('≈'), findsNothing);
      expect(find.text('To\'lov uchun'), findsNothing);
      expect(find.text('Aksiyalar'), findsNothing);
    });

    testWidgets('sahifa yopilganda deactivate', (tester) async {
      final store = await makeStore([packLine()]);
      final promo = await FakePromotions.make(store);
      promo.fakeStatus = PromotionCartStatus.unsupported;
      await pumpPage(tester, store, promotions: promo);
      await tester.pumpWidget(const SizedBox());

      expect(promo.deactivated, 1);
    });

    testWidgets('aksiya tugadi — snackbar', (tester) async {
      final store = await makeStore([packLine()]);
      final promo = await FakePromotions.make(store);
      promo.fakeStatus = PromotionCartStatus.unsupported;
      await pumpPage(tester, store, promotions: promo);

      promo.fakeNotice = 'Aksiya tugadi';
      promo.changed();
      await tester.pump();

      expect(find.text('Aksiya tugadi'), findsOneWidget);
      expect(promo.notice, isNull);
    });
  });
}
