import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/promotions_api.dart';
import 'package:flutter_djolis/core/cart_store.dart';
import 'package:flutter_djolis/core/promotion_cart_controller.dart';
import 'package:flutter_djolis/core/promotions_store.dart';
import 'package:flutter_djolis/core/sales_hold_store.dart';
import 'package:flutter_djolis/models/cart_line.dart';
import 'package:flutter_djolis/models/company_info.dart';
import 'package:flutter_djolis/models/customer_profile.dart';
import 'package:flutter_djolis/screens/eshop/eshop_cart_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_free_label.dart';
import 'package:flutter_djolis/screens/eshop/eshop_product_card.dart';
import 'package:flutter_djolis/screens/eshop/eshop_product_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_promotion_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

/// Hisob so'rovi ketmasin: «Итог» qadami faqat ochilishini tekshiramiz.
class _QuietController extends PromotionCartController {
  _QuietController(CartStore cart, PromotionsApi api, PromotionsStore store)
      : super(cart: cart, api: api, promotions: store);

  @override
  void activate() {}

  @override
  void deactivate() {}
}

String _product(int id, String name, {String? category, double? price = 100}) =>
    '{"id":$id,"name":"$name","unitPrice":$price,"currencyId":"UZS",'
    '"stock":50${category == null ? '' : ',"categoryName":"$category"'}}';

String _detail({
  String promotionExtra = '',
  String products = '',
  String files = '',
  bool truncated = false,
  String extra = '',
}) =>
    '{"promotion":{"id":31,"code":"AK31","name":"10+1 Krem",'
    '"summary":"10 ta olsangiz 1 ta bepul","rewardKind":"GIFT",'
    '"dateFrom":"2026-12-01","dateTo":"2026-12-31","standalone":false'
    '$promotionExtra},'
    '"description":"Dekabr davomida har 10 ta kremga 1 ta sovg\'a.",'
    '"conditions":[{"index":0,"measure":"QTY","min":10,'
    '"setText":"Krem A, Krem B"}],'
    '"repeat":true,"giftProductIds":[],'
    '"products":[$products],"productsTruncated":$truncated,'
    '"files":[$files]$extra}';

String _entry(String product, {List<int> idx = const [0]}) =>
    '{"conditionIndexes":$idx,"giftAllowed":true,"product":$product}';

const _notAvailable =
    '{"status":404,"errorCode":"ESHOP_PROMOTION_NOT_AVAILABLE",'
    '"message":"Bu aksiya endi mavjud emas","promotionId":31}';

class _Setup {
  _Setup(this.store, this.cart, this.controller, this.requests);

  final PromotionsStore store;
  final CartStore cart;
  final PromotionCartController controller;
  final List<String> requests;
}

Future<_Setup> _setup({
  required http.Response Function() detail,
  List<CartLine> lines = const [],
  int? promotionId,
}) async {
  SharedPreferences.setMockInitialValues({});
  final cart = CartStore(await SharedPreferences.getInstance());
  for (final line in lines) {
    await cart.addOrUpdate(line);
  }
  if (promotionId != null) await cart.setPromotion(promotionId);
  final requests = <String>[];
  final api = PromotionsApi(makeClient(await loggedInSession(), (req) async {
    requests.add('${req.method} ${req.url.path}');
    if (req.url.path == '/eshop/promotions') {
      return http.Response('[]', 200);
    }
    return detail();
  }));
  final store = PromotionsStore(api);
  return _Setup(store, cart, _QuietController(cart, api, store), requests);
}

const _line = CartLine(
  productId: 1,
  name: 'Shampun Nivea',
  uomId: 7,
  uomName: 'dona',
  factor: 1,
  base: true,
  qty: 2,
  unitPrice: 12000,
  currencyId: 'UZS',
  stock: 100,
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
}

Future<void> _show(
  WidgetTester tester,
  _Setup s, {
  Future<void> Function(Uri)? launcher,
  SalesHoldStore? salesHold,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(localizedApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => EshopPromotionPage(
                promotionId: 31,
                store: s.store,
                cart: s.cart,
                controller: s.controller,
                onCheckout: (_) {},
                salesHold: salesHold,
                launcher: launcher,
              ),
            )),
            child: const Text('ochish'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('ochish'));
  await tester.pump();
  await _settle(tester);
}

void main() {
  testWidgets('1-qadam: summary, shart, fayl', (tester) async {
    final opened = <Uri>[];
    final s = await _setup(
      detail: () => http.Response(
        _detail(
          promotionExtra: ',"limitPerCustomer":2,"limitPeriod":"MONTH",'
              '"timesLeft":1,"daysOfWeekMask":3',
          extra: ',"budgetGiftLeft":480',
          files: '{"id":77,"name":"aksiya.pdf","mimeType":"application/pdf",'
              '"kind":"FILE","url":"https://s3.example/signed"}',
        ),
        200,
      ),
    );
    await _show(tester, s, launcher: (u) async => opened.add(u));

    expect(find.text('10+1 Krem'), findsWidgets);
    expect(find.text('10 ta olsangiz 1 ta bepul'), findsOneWidget);
    expect(find.textContaining('Dekabr davomida'), findsOneWidget);
    // Shart: qiymat belgisi va tovarlar alohida.
    expect(find.text('Kamida 10 dona'), findsOneWidget);
    expect(find.text('Krem A, Krem B'), findsOneWidget);
    // Kunlar: sanalar va hafta kunlari (maska 3 = dushanba, seshanba).
    expect(find.text('01.12.2026 – 31.12.2026'), findsOneWidget);
    expect(find.textContaining('Du, Se'), findsOneWidget);
    // Limit va byudjet.
    expect(find.textContaining('Qoldi: 1 / 2, oyiga'), findsOneWidget);
    expect(find.text('Aksiya byudjeti'), findsOneWidget);
    // Fayl bosilganda url darhol ochiladi.
    await tester.tap(find.text('aksiya.pdf'));
    await tester.pump();
    expect(opened.single.toString(), 'https://s3.example/signed');
  });

  testWidgets('usedUp — Заказать по акции o\'chiq', (tester) async {
    final s = await _setup(
      detail: () => http.Response(
        _detail(promotionExtra: ',"limitPerCustomer":1,"timesLeft":0'),
        200,
      ),
    );
    await _show(tester, s);

    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Aksiya bo\'yicha buyurtma'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('bo\'sh savat — setPromotion(31), 2-qadam', (tester) async {
    final s = await _setup(
      detail: () => http.Response(
        _detail(products: _entry(_product(1001, 'Krem A'))),
        200,
      ),
    );
    await _show(tester, s);

    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await _settle(tester);

    expect(s.cart.promotionId, 31);
    expect(find.byType(EshopProductCard), findsOneWidget);
    expect(find.text('Krem A'), findsOneWidget);
  });

  testWidgets('oddiy savat — Перенести tovarlarni saqlaydi', (tester) async {
    final s = await _setup(
      detail: () => http.Response(_detail(), 200),
      lines: [_line],
    );
    await _show(tester, s);

    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await tester.pumpAndSettle();
    expect(
      find.text('Savatdagi tovarlar aksiya buyurtmasiga o\'tkazilsinmi?'),
      findsOneWidget,
    );
    await tester.tap(find.text('O\'tkazish'));
    await _settle(tester);

    expect(s.cart.promotionId, 31);
    expect(s.cart.lineCount, 1);
  });

  testWidgets('Начать заново — savat bo\'sh, promotionId 31', (tester) async {
    final s = await _setup(
      detail: () => http.Response(_detail(), 200),
      lines: [_line],
    );
    await _show(tester, s);

    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Qaytadan boshlash'));
    await _settle(tester);

    expect(s.cart.promotionId, 31);
    expect(s.cart.isEmpty, isTrue);
  });

  testWidgets('boshqa aksiya savati — almashtirish so\'raladi', (tester) async {
    final s = await _setup(
      detail: () => http.Response(_detail(), 200),
      lines: [_line],
      promotionId: 44,
    );
    await _show(tester, s);

    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await tester.pumpAndSettle();
    expect(find.text('Savat almashtirilsinmi?'), findsOneWidget);
    // Bekor qilinsa hech narsa o'zgarmaydi.
    await tester.tap(find.text('Bekor qilish'));
    await tester.pumpAndSettle();
    expect(s.cart.promotionId, 44);
    expect(s.cart.lineCount, 1);

    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ha'));
    await _settle(tester);

    expect(s.cart.promotionId, 31);
    expect(s.cart.isEmpty, isTrue);
  });

  testWidgets('giftOnly — Подарки ostida, tugmasiz', (tester) async {
    final s = await _setup(
      detail: () => http.Response(
        _detail(
          products: '${_entry(_product(1001, 'Krem A'))},'
              '${_entry(_product(2002, 'Sovg\'a krem'), idx: const [])}',
        ),
        200,
      ),
    );
    await _show(tester, s);
    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await _settle(tester);

    expect(find.text('Sovg\'alar'), findsOneWidget);
    final gift = find.widgetWithText(EshopProductCard, 'Sovg\'a krem');
    expect(gift, findsOneWidget);
    expect(tester.widget<EshopProductCard>(gift).onTap, isNull);
    // Sovg'a kartochkasi bosilganda mahsulot sahifasi ochilmaydi.
    await tester.tap(gift);
    await tester.pump();
    expect(find.byType(EshopProductPage), findsNothing);
    // Pullik tovar esa bosiladi.
    final paid = find.widgetWithText(EshopProductCard, 'Krem A');
    expect(tester.widget<EshopProductCard>(paid).onTap, isNotNull);
    // Kategoriya sarlavhasi yo'q (≤ 10 tovar).
    expect(find.text('Dori'), findsNothing);
  });

  testWidgets('giftOnly — narxsiz/qoldiqsiz ham «Bepul», xiralashmaydi (T11)',
      (tester) async {
    final s = await _setup(
      detail: () => http.Response(
        _detail(
          products: '${_entry(_product(1001, 'Krem A'))},'
              '${_entry('{"id":2002,"name":"Sovg\'a krem","stock":0}', idx: const [])}',
        ),
        200,
      ),
    );
    await _show(tester, s);
    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await _settle(tester);

    final gift = find.widgetWithText(EshopProductCard, 'Sovg\'a krem');
    expect(
      find.descendant(of: gift, matching: find.byType(EshopFreeLabel)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: gift, matching: find.text('Mavjud emas')),
      findsNothing,
    );
    expect(
      find.descendant(of: gift, matching: find.text('Omborda yo\'q')),
      findsNothing,
    );
    expect(
      find.descendant(of: gift, matching: find.byType(Opacity)),
      findsNothing,
    );
    // Pullik tovarda «Bepul» yo'q.
    expect(
      find.descendant(
        of: find.widgetWithText(EshopProductCard, 'Krem A'),
        matching: find.byType(EshopFreeLabel),
      ),
      findsNothing,
    );
  });

  testWidgets('noma\'lum limitPeriod — kalit emas, davrsiz matn (M3)',
      (tester) async {
    final s = await _setup(
      detail: () => http.Response(
        _detail(
          promotionExtra: ',"limitPerCustomer":2,"limitPeriod":"YEAR",'
              '"timesLeft":1',
        ),
        200,
      ),
    );
    await _show(tester, s);

    expect(find.text('Qoldi: 1 / 2'), findsOneWidget);
    expect(find.textContaining('promo_limit_'), findsNothing);
  });

  testWidgets('limitPeriod yo\'q — oxirida vergul qolmaydi (M3)',
      (tester) async {
    final s = await _setup(
      detail: () => http.Response(
        _detail(promotionExtra: ',"limitPerCustomer":2,"timesLeft":2'),
        200,
      ),
    );
    await _show(tester, s);

    expect(find.text('Qoldi: 2 / 2'), findsOneWidget);
  });

  Future<void> leave(WidgetTester tester) async {
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    // 2-qadam -> 1-qadam -> sahifadan chiqish.
    await nav.maybePop();
    await tester.pump();
    await nav.maybePop();
    await tester.pumpAndSettle();
    await _settle(tester);
  }

  testWidgets(
      'bo\'sh savat bilan kartochkadan chiqilsa promotionId tushadi (C1)',
      (tester) async {
    final s = await _setup(detail: () => http.Response(_detail(), 200));
    await _show(tester, s);
    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await _settle(tester);
    expect(s.cart.promotionId, 31);

    await leave(tester);

    expect(find.byType(EshopPromotionPage), findsNothing);
    expect(s.cart.promotionId, isNull);
  });

  testWidgets('qatorli savat bilan chiqilsa promotionId qoladi (C1)',
      (tester) async {
    final s = await _setup(detail: () => http.Response(_detail(), 200));
    await _show(tester, s);
    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await _settle(tester);
    await s.cart.addOrUpdate(_line);

    await leave(tester);

    expect(find.byType(EshopPromotionPage), findsNothing);
    expect(s.cart.promotionId, 31);
  });

  testWidgets(
      'kartochkada oxirgi qator o\'chib, yana qo\'shilsa aksiya qaytadi'
      ' (C1)', (tester) async {
    final s = await _setup(detail: () => http.Response(_detail(), 200));
    await _show(tester, s);
    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await _settle(tester);
    await s.cart.addOrUpdate(_line);
    await s.cart.remove(_line.productId, _line.uomId);
    expect(s.cart.promotionId, isNull);

    await s.cart.addOrUpdate(_line);
    await _settle(tester);
    expect(s.cart.promotionId, 31);
  });

  testWidgets('10 dan ko\'p tovar va bir necha kategoriya — sarlavhalar',
      (tester) async {
    final products = [
      for (var i = 0; i < 11; i++)
        _entry(
            _product(100 + i, 'Tovar $i', category: i < 6 ? 'Krem' : 'Dori')),
    ].join(',');
    final s = await _setup(
      detail: () => http.Response(_detail(products: products), 200),
    );
    await _show(tester, s);
    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await _settle(tester);

    expect(find.text('Krem'), findsOneWidget);
    expect(find.text('Dori'), findsOneWidget);
  });

  testWidgets('productsTruncated — «и другие товары», Далее — Итог',
      (tester) async {
    final s = await _setup(
      detail: () => http.Response(
        _detail(
          products: _entry(_product(1001, 'Krem A')),
          truncated: true,
        ),
        200,
      ),
    );
    await _show(tester, s);
    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await _settle(tester);

    expect(find.text('va boshqa tovarlar'), findsOneWidget);
    await tester.tap(find.text('Keyingi'));
    await _settle(tester);
    expect(find.byType(EshopCartPage), findsOneWidget);
  });

  testWidgets('404 NOT_AVAILABLE — xabar va yopiladi', (tester) async {
    final s = await _setup(detail: () => http.Response(_notAvailable, 404));
    await _show(tester, s);
    await tester.pump();

    expect(find.byType(EshopPromotionPage), findsNothing);
    expect(find.text('Bu aksiya endi mavjud emas'), findsOneWidget);
    // forget ro'yxatni qayta yuklaydi.
    await _settle(tester);
    expect(
      s.requests.where((r) => r == 'GET /eshop/promotions').length,
      1,
    );
  });

  testWidgets('Итог: mijoz blokda — banner va buyurtma tugmasi o\'chiq',
      (tester) async {
    final s = await _setup(
      detail: () => http.Response(_detail(), 200),
      lines: [_line],
      promotionId: 31,
    );
    final hold = SalesHoldStore(
      loadProfile: () async => CustomerProfile.fromJson(
          {'id': 4410, 'debts': <Object>[], 'salesHold': true}),
      loadCompany: () async =>
          CompanyInfo.fromJson(const {'phone': '+998 71 200 00 00'}),
    );
    addTearDown(hold.dispose);
    await tester.runAsync(hold.refresh);
    await _show(tester, s, salesHold: hold);

    await tester.tap(find.text('Aksiya bo\'yicha buyurtma'));
    await _settle(tester);
    await tester.tap(find.text('Keyingi'));
    await _settle(tester);

    expect(find.byType(EshopCartPage), findsOneWidget);
    expect(find.byKey(const Key('sales-hold-banner')), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).enabled,
      isFalse,
    );
  });
}
