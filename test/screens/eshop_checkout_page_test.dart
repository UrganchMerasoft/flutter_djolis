import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/catalog_api.dart';
import 'package:flutter_djolis/api/dashboard_api.dart';
import 'package:flutter_djolis/api/orders_api.dart';
import 'package:flutter_djolis/core/api_client.dart';
import 'package:flutter_djolis/core/cart_store.dart';
import 'package:flutter_djolis/core/catalog_store.dart';
import 'package:flutter_djolis/core/sales_hold_store.dart';
import 'package:flutter_djolis/models/customer_profile.dart';
import 'package:flutter_djolis/models/cart_line.dart';
import 'package:flutter_djolis/models/eshop_order.dart';
import 'package:flutter_djolis/screens/eshop/eshop_checkout_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

// --- Mock backend ----------------------------------------------------------

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Jonli serverdagi shakl: aniq sabab `businessRule` da, `errorCode` esa
/// umumiy `DOC_BUSINESS_VIOLATION`.
http.Response _problem(
  int status,
  String rule,
  String message, [
  Map<String, Object?> extra = const {},
]) =>
    _json({
      'status': status,
      'errorCode': 'DOC_BUSINESS_VIOLATION',
      'businessRule': rule,
      'message': message,
      ...extra,
    }, status);

/// `201` javobi (§12): yakuniy raqamlar **shu yerdan** olinadi.
Object _createdOrder = {
  'id': 9012,
  'orderNumber': 'SO-009012',
  'orderDate': '2026-10-22',
  'deliveryDate': '2026-10-24',
  'currencyId': 'UZS',
  'status': 'ACCEPTED',
  'totalAmount': 120000,
  'items': <Object>[],
  'invoiceIds': <Object>[],
  'paymentMethod': 'CASH_ON_DELIVERY',
};

const Map<String, Object?> _noCreditLimit = {
  'hasLimit': false,
  'exceeded': false,
  'enforced': false,
  'currencyId': 'USD',
};

const Map<String, Object?> _warningCreditLimit = {
  'hasLimit': true,
  'creditLimit': 900,
  'currentDebt': 950,
  'openOrders': 0,
  'availableLimit': -50,
  'exceeded': true,
  'enforced': false,
  'currencyId': 'USD',
};

/// Qarzga buyurtma oyning cheklov kunidan keyin yopilgan (§21.17, Q180).
const Map<String, Object?> _creditClosed = {
  'hasLimit': false,
  'exceeded': false,
  'enforced': false,
  'currencyId': 'USD',
  'creditOrderingOpen': false,
  'creditCutoffDay': 25,
  'creditReopensOn': '2026-11-01',
  'serverDate': '2026-10-31',
};

/// Katalogdagi ikki mahsulot: ikkisi ham narxli.
const List<Map<String, Object?>> _freshCatalog = [
  {'id': 1, 'name': 'Shampun', 'currencyId': 'UZS', 'unitPrice': 12000},
  {'id': 2, 'name': 'Sovun', 'currencyId': 'UZS', 'unitPrice': 8000},
];

/// Checkout ochadigan hamma endpointni qoplaydigan mock.
///
/// [orderBodies] berilsa har bir `POST /eshop/orders` tanasi shu ro'yxatga
/// tushadi — `clientRequestId` ni ikki so'rov orasida solishtirish uchun.
MockClientHandler backend({
  List<Map<String, Object?>> locations = const [],
  Map<String, Object?> credit = _noCreditLimit,
  List<Map<String, Object?>> products = _freshCatalog,
  bool truncated = false,
  FutureOr<http.Response> Function(int call)? onLocations,
  FutureOr<http.Response> Function(int call)? onOrder,
  List<Map<String, dynamic>>? orderBodies,
  List<Map<String, Object?>> cashbackWallets = const [],
}) {
  var locationCalls = 0;
  var orderCalls = 0;
  return (request) async {
    switch (request.url.path) {
      case '/eshop/locations':
        locationCalls += 1;
        return onLocations?.call(locationCalls) ?? _json(locations);
      case '/eshop/credit-limit':
        return _json(credit);
      case '/eshop/products/all':
        return _json({
          'generatedAt': '2026-10-22T12:00:00',
          'currencyId': 'UZS',
          'total': products.length,
          'truncated': truncated,
          'items': products,
        });
      case '/eshop/cashback':
        return _json(cashbackWallets);
      case '/eshop/categories':
      case '/eshop/brands':
        return _json(const <Object>[]);
      case '/eshop/orders':
        orderCalls += 1;
        orderBodies?.add(jsonDecode(request.body) as Map<String, dynamic>);
        return onOrder?.call(orderCalls) ?? _json(_createdOrder, 201);
    }
    return http.Response('yo\'q', 404);
  };
}

// --- Savat -----------------------------------------------------------------

/// Baza birligidagi qator: so'rovda `uomId` **bo'lmaydi**.
CartLine get _baseLine => const CartLine(
      productId: 1,
      name: 'Shampun',
      uomId: 7,
      uomName: 'dona',
      factor: 1,
      base: true,
      qty: 2,
      unitPrice: 12000,
      currencyId: 'UZS',
    );

/// Paket qatori: so'rovda `uomId` ketadi.
CartLine get _packLine => const CartLine(
      productId: 2,
      name: 'Sovun',
      uomId: 3,
      uomName: 'kor',
      factor: 12,
      base: false,
      qty: 1,
      unitPrice: 8000,
      currencyId: 'UZS',
    );

Future<CartStore> makeCart(List<CartLine> lines) async {
  SharedPreferences.setMockInitialValues({});
  final cart = CartStore(await SharedPreferences.getInstance());
  for (final line in lines) {
    await cart.addOrUpdate(line);
  }
  return cart;
}

// --- Pump ------------------------------------------------------------------

class Harness {
  Harness({required this.cart, required this.orders, required this.catalog});

  final CartStore cart;
  final List<EshopOrder> orders;
  final CatalogStore catalog;
}

Future<Harness> pumpCheckout(
  WidgetTester tester, {
  required MockClientHandler handler,
  List<CartLine> lines = const [],
  CartStore? cart,
  SalesHoldStore? salesHold,
}) async {
  // Uzun viewport: forma to'liq sig'adi va testlar scroll bilan ovora
  // bo'lmaydi.
  tester.view.physicalSize = const Size(1000, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final store = cart ?? await makeCart(lines);
  final ApiClient client = makeClient(await loggedInSession(), handler);
  final catalog = CatalogStore(CatalogApi(client));
  final placed = <EshopOrder>[];

  await tester.pumpWidget(localizedApp(
    home: EshopCheckoutPage(
      cartStore: store,
      api: OrdersApi(client),
      catalogStore: catalog,
      dashboardApi: DashboardApi(client),
      onOrderPlaced: (_, order) => placed.add(order),
      salesHold: salesHold,
    ),
  ));
  await tester.pumpAndSettle();

  return Harness(cart: store, orders: placed, catalog: catalog);
}

Finder get _submitButton =>
    find.widgetWithText(ElevatedButton, 'Yuborish');

Future<void> tapSubmit(WidgetTester tester) async {
  await tester.tap(_submitButton);
  await tester.pumpAndSettle();
}

/// Sana pickerida bugunni tanlaydi (picker bugundan boshlanadi, Q56).
Future<void> pickToday(WidgetTester tester) async {
  await tester.tap(find.text('Sanani tanlang'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

/// «Yetkazib berishda to'lash» ni tanlab, sanaga bugunni qo'yadi.
///
/// Avval bu testlar `CARD` ni tanlardi — u sana so'ramaydigan yagona
/// usul edi. `CARD` buyurtma ekranidan olib tashlangach (eski ilovada ham
/// u faqat Dubay mijozlarida bor edi) eng qisqa yo'l shu bo'lib qoldi.
Future<void> chooseDelivery(WidgetTester tester) async {
  await tester.tap(find.text('Yetkazib berishda to\u2018lash'));
  await tester.pumpAndSettle();
  await pickToday(tester);
}

String get _todayIso {
  final now = DateTime.now();
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  return '${now.year}-$month-$day';
}

final NumberFormat _money = NumberFormat.decimalPattern('ru');

void main() {
  group('manzil (Q49)', () {
    testWidgets('ro\'yxat bo\'sh — manzil maydoni yo\'q va so\'rovda ham yo\'q',
        (tester) async {
      final bodies = <Map<String, dynamic>>[];
      await pumpCheckout(
        tester,
        handler: backend(orderBodies: bodies),
        lines: [_baseLine],
      );

      expect(find.text('Yetkazib berish manzili'), findsNothing);
      expect(find.byType(DropdownButtonFormField<int>), findsNothing);

      // `CARD` — sana talab qilmaydigan eng qisqa yo'l.
      await chooseDelivery(tester);
      await tapSubmit(tester);

      expect(bodies, hasLength(1));
      expect(bodies.single.containsKey('customerLocationId'), isFalse);
    });

    testWidgets('bitta manzil avtomatik ishlatiladi, picker yo\'q',
        (tester) async {
      final bodies = <Map<String, dynamic>>[];
      await pumpCheckout(
        tester,
        handler: backend(
          locations: const [
            {'id': 55, 'address': 'Drujba 12'},
          ],
          orderBodies: bodies,
        ),
        lines: [_baseLine],
      );

      expect(find.text('Yetkazib berish manzili'), findsOneWidget);
      expect(find.text('Drujba 12'), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<int>), findsNothing);

      await chooseDelivery(tester);
      await tapSubmit(tester);

      expect(bodies.single['customerLocationId'], 55);
    });

    testWidgets('ikki manzil — picker majburiy', (tester) async {
      final bodies = <Map<String, dynamic>>[];
      await pumpCheckout(
        tester,
        handler: backend(
          locations: const [
            {'id': 55, 'address': 'Drujba 12'},
            {'id': 56, 'address': 'Chilonzor 4'},
          ],
          orderBodies: bodies,
        ),
        lines: [_baseLine],
      );

      expect(find.byType(DropdownButtonFormField<int>), findsOneWidget);

      await chooseDelivery(tester);
      await tapSubmit(tester);

      expect(find.text('Yetkazib berish manzilini tanlang'), findsOneWidget);
      expect(bodies, isEmpty, reason: 'manzilsiz so\'rov yuborilmaydi');

      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chilonzor 4').last);
      await tester.pumpAndSettle();
      await tapSubmit(tester);

      expect(bodies.single['customerLocationId'], 56);
    });

    testWidgets('isDefault manzil oldindan tanlanadi, boshqasini tanlash '
        'mumkin (N21)', (tester) async {
      final bodies = <Map<String, dynamic>>[];
      await pumpCheckout(
        tester,
        handler: backend(
          locations: const [
            {'id': 55, 'address': 'Drujba 12', 'isDefault': false},
            {'id': 56, 'address': 'Chilonzor 4', 'isDefault': true},
          ],
          orderBodies: bodies,
        ),
        lines: [_baseLine],
      );

      expect(find.byType(DropdownButtonFormField<int>), findsOneWidget);

      await chooseDelivery(tester);
      await tapSubmit(tester);

      expect(find.text('Yetkazib berish manzilini tanlang'), findsNothing);
      expect(bodies.single['customerLocationId'], 56);
    });
  });

  group('sanalar', () {
    testWidgets('CASH_ON_DELIVERY da deliveryDate majburiy va so\'rovda ketadi',
        (tester) async {
      final bodies = <Map<String, dynamic>>[];
      await pumpCheckout(
        tester,
        handler: backend(orderBodies: bodies),
        lines: [_baseLine, _packLine],
      );

      // Usul boshida tanlanmagan: tanlanmasdan yuborilsa shuni aytadi.
      await tapSubmit(tester);
      expect(find.text('To\'lov usulini tanlang!'), findsOneWidget);
      expect(bodies, isEmpty);

      await tester.tap(find.text('Yetkazib berishda to\u2018lash'));
      await tester.pumpAndSettle();
      await tapSubmit(tester);
      expect(find.text('Yetkazib berish sanasini tanlang'), findsOneWidget);
      expect(bodies, isEmpty);

      await pickToday(tester);
      await tapSubmit(tester);

      expect(bodies.single['deliveryDate'], _todayIso);
      expect(bodies.single['paymentMethod'], 'CASH_ON_DELIVERY');
      // Baza birligida `uomId` yo'q, paketda bor.
      expect(bodies.single['items'], [
        {'productId': 1, 'qty': 2},
        {'productId': 2, 'qty': 1, 'uomId': 3},
      ]);
    });

    testWidgets('CREDIT da creditUntilDate majburiy', (tester) async {
      final bodies = <Map<String, dynamic>>[];
      await pumpCheckout(
        tester,
        handler: backend(orderBodies: bodies),
        lines: [_baseLine],
      );

      await tester.tap(find.text('Qarzga'));
      await tester.pumpAndSettle();
      await tapSubmit(tester);

      expect(find.text('Qarzni qaytarish sanasini tanlang'), findsOneWidget);
      expect(bodies, isEmpty);

      await pickToday(tester);
      await tapSubmit(tester);

      expect(bodies.single['creditUntilDate'], _todayIso);
      expect(bodies.single['paymentMethod'], 'CREDIT');
      // `deliveryDate` boshqa metodda yuborilmaydi.
      expect(bodies.single.containsKey('deliveryDate'), isFalse);
    });
  });

  testWidgets('minimal buyurtma tanasi: narx ham, keraksiz maydon ham yo\'q',
      (tester) async {
    final bodies = <Map<String, dynamic>>[];
    await pumpCheckout(
      tester,
      handler: backend(orderBodies: bodies),
      lines: [_baseLine],
    );

    await chooseDelivery(tester);
    await tapSubmit(tester);

    final body = bodies.single;
    // `deliveryDate` — tanlangan usulning o'z maydoni, «keraksiz» emas:
    // `CASH_ON_DELIVERY` da u majburiy (§11).
    expect(body.keys.toSet(), {
      'clientRequestId',
      'paymentMethod',
      'items',
      'deliveryDate',
    });
    expect(body['items'], [
      {'productId': 1, 'qty': 2}
    ]);
    expect(jsonEncode(body), isNot(contains('unitPrice')));
    expect(jsonEncode(body), isNot(contains('12000')));
  });

  group('eskirgan savat (Q118)', () {
    testWidgets('katalogda yo\'q qator buyurtmani bloklaydi', (tester) async {
      final bodies = <Map<String, dynamic>>[];
      final harness = await pumpCheckout(
        tester,
        handler: backend(
          // Sovun (id 2) katalogdan tushib qolgan.
          products: const [
            {'id': 1, 'name': 'Shampun', 'currencyId': 'UZS', 'unitPrice': 12000},
          ],
          orderBodies: bodies,
        ),
        lines: [_baseLine, _packLine],
      );

      expect(find.text('Bu mahsulotlar hozir buyurtma qilinmaydi'),
          findsOneWidget);
      expect(find.text('Katalogda topilmadi'), findsOneWidget);
      expect(
        tester.widget<ElevatedButton>(_submitButton).onPressed,
        isNull,
        reason: 'eskirgan qator turganda buyurtma yuborilmaydi',
      );

      await tester.tap(find.text('O\'chirish'));
      await tester.pumpAndSettle();

      expect(harness.cart.lineCount, 1);
      expect(tester.widget<ElevatedButton>(_submitButton).onPressed, isNotNull);
      expect(bodies, isEmpty);
    });

    testWidgets(
        'katalog to\'liq bo\'lmasa (truncated) "topilmadi" bloklamaydi',
        (tester) async {
      // truncated: /all 3000 dan oshgani uchun kesilgan (Q113). Mahsulot
      // kesilgan qismda qolgan bo'lishi mumkin, shuning uchun uni "sotuvdan
      // chiqdi" deb hisoblash va buyurtmani to'sish noto'g'ri bo'lardi.
      final bodies = <Map<String, dynamic>>[];
      await pumpCheckout(
        tester,
        handler: backend(
          products: const [
            {'id': 1, 'name': 'Shampun', 'currencyId': 'UZS', 'unitPrice': 12000},
          ],
          truncated: true,
          orderBodies: bodies,
        ),
        lines: [_baseLine, _packLine],
      );

      expect(find.text('Katalogda topilmadi'), findsNothing);
      expect(
        tester.widget<ElevatedButton>(_submitButton).onPressed,
        isNotNull,
        reason: 'to\'liq bo\'lmagan katalog haqiqiy buyurtmani to\'smasligi kerak',
      );
    });

    testWidgets('narxi yo\'qolgan qator ham bloklaydi', (tester) async {
      await pumpCheckout(
        tester,
        handler: backend(
          products: const [
            {'id': 1, 'name': 'Shampun', 'currencyId': 'UZS'},
          ],
        ),
        lines: [_baseLine],
      );

      expect(find.text('Narxi yo\'q — hozir buyurtma qilinmaydi'), findsOneWidget);
      expect(tester.widget<ElevatedButton>(_submitButton).onPressed, isNull);
    });

    testWidgets('narx o\'zgargan qator ikki narx bilan ko\'rsatiladi, lekin '
        'bloklamaydi', (tester) async {
      await pumpCheckout(
        tester,
        handler: backend(
          products: const [
            {'id': 1, 'name': 'Shampun', 'currencyId': 'UZS', 'unitPrice': 15000},
          ],
        ),
        lines: [_baseLine],
      );

      expect(find.textContaining('Narx o\'zgardi'), findsOneWidget);
      expect(tester.widget<ElevatedButton>(_submitButton).onPressed, isNotNull);
    });
  });

  testWidgets('kredit ogohlantirishi ko\'rinadi, lekin bloklamaydi',
      (tester) async {
    final bodies = <Map<String, dynamic>>[];
    await pumpCheckout(
      tester,
      handler: backend(credit: _warningCreditLimit, orderBodies: bodies),
      lines: [_baseLine],
    );

    expect(find.text('Kredit limiti'), findsOneWidget);
    // Ogohlantirish matni bor, lekin `USD` hech qayerda chizilmaydi.
    expect(find.textContaining('Kredit limiti va savat'), findsOneWidget);
    expect(find.textContaining('USD'), findsNothing);
    expect(tester.widget<ElevatedButton>(_submitButton).onPressed, isNotNull);

    await chooseDelivery(tester);
    await tapSubmit(tester);

    expect(bodies, hasLength(1), reason: 'ogohlantirish buyurtmani to\'smaydi');
  });

  testWidgets('muvaffaqiyat: savat tozalanadi, raqam javobdan ko\'rsatiladi',
      (tester) async {
    final harness = await pumpCheckout(
      tester,
      handler: backend(),
      lines: [_baseLine],
    );

    await chooseDelivery(tester);
    await tapSubmit(tester);

    expect(find.text('Buyurtma qabul qilindi'), findsOneWidget);
    // Raqam va summa javobdan, savatdan emas (savatning summasi 24 000).
    expect(find.text('Buyurtma raqami: SO-009012'), findsOneWidget);
    expect(find.textContaining('120'), findsOneWidget);
    expect(harness.cart.isEmpty, isTrue);
    expect(harness.cart.pendingOrderId, isNull);

    await tester.tap(find.text('Yopish'));
    await tester.pumpAndSettle();

    expect(harness.orders.single.orderNumber, 'SO-009012');
    expect(find.text('Savat bo\'sh'), findsOneWidget);
  });

  testWidgets('CREDIT_LIMIT_EXCEEDED: raqamlar dialogda, savat saqlanadi',
      (tester) async {
    final harness = await pumpCheckout(
      tester,
      handler: backend(
        onOrder: (_) => _problem(
          409,
          'CREDIT_LIMIT_EXCEEDED',
          'Kredit limiti oshib ketdi',
          const {
            'creditLimit': 900,
            'currentDebt': 800,
            'openOrders': 150,
            'thisOrder': 200,
            'availableLimit': 50,
            'currencyId': 'USD',
          },
        ),
      ),
      lines: [_baseLine],
    );

    await chooseDelivery(tester);
    await tapSubmit(tester);

    expect(find.text('Kredit limiti oshib ketdi'), findsWidgets);
    expect(find.text('900'), findsOneWidget);
    expect(find.text('800'), findsOneWidget);
    expect(find.text('150'), findsOneWidget);
    expect(find.text('200'), findsOneWidget);
    expect(find.text('50'), findsOneWidget);
    // «Summalar USD da ko'rsatilgan» izohi olib tashlandi.
    expect(find.textContaining('USD'), findsNothing);

    await tester.tap(find.text('Yopish'));
    await tester.pumpAndSettle();

    // Savat saqlanadi — mijoz metodni yoki savatni o'zgartirib qayta uradi.
    expect(harness.cart.lineCount, 1);
    expect(harness.orders, isEmpty);
  });

  testWidgets('xatodan keyingi retry o\'sha clientRequestId ni yuboradi',
      (tester) async {
    final bodies = <Map<String, dynamic>>[];
    final harness = await pumpCheckout(
      tester,
      handler: backend(
        orderBodies: bodies,
        // Birinchi urinish yiqiladi, ikkinchisi o'tadi.
        onOrder: (call) => call == 1
            ? _json({'status': 503, 'message': 'Server band'}, 503)
            : _json(_createdOrder, 201),
      ),
      lines: [_baseLine],
    );

    await chooseDelivery(tester);
    await tapSubmit(tester);

    expect(find.text('Buyurtma o\'tmadi'), findsOneWidget);
    expect(find.text('Server band'), findsOneWidget);

    await tester.tap(find.text('Qayta yuborish'));
    await tester.pumpAndSettle();

    expect(bodies, hasLength(2));
    expect(
      bodies[1]['clientRequestId'],
      bodies[0]['clientRequestId'],
      reason: 'retry\'da yangi UUID generatsiya qilinmaydi (§19, Q120)',
    );
    expect(find.text('Buyurtma qabul qilindi'), findsOneWidget);
    expect(harness.cart.isEmpty, isTrue);
  });

  testWidgets('ESHOP_NO_PRICE: qatorlar belgilanadi va tugma bloklanadi',
      (tester) async {
    await pumpCheckout(
      tester,
      handler: backend(
        // Deploydan OLDINGI shakl: id'lar `message` da emas, `detail`
        // oxiridagi ro'yxatda (Q131 — §8.1 avval xato yozilgan edi).
        onOrder: (_) => _problem(
          409,
          'ESHOP_NO_PRICE',
          'Ayrim mahsulotlar hozir buyurtma qilinmaydi',
          const {
            'detail': 'These products have no sell price in UZS: [2]',
          },
        ),
      ),
      lines: [_baseLine, _packLine],
    );

    await chooseDelivery(tester);
    await tapSubmit(tester);

    expect(find.text('Server hozir buyurtma qabul qilmadi'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(_submitButton).onPressed, isNull);
  });

  testWidgets('ESHOP_NO_PRICE: productIds maydoni ustun turadi',
      (tester) async {
    // Deploydan KEYINGI shakl. `detail` ataylab boshqa id ko'rsatadi:
    // strukturali maydon bo'lsa matn umuman o'qilmasligi kerak.
    await pumpCheckout(
      tester,
      handler: backend(
        onOrder: (_) => _problem(
          409,
          'ESHOP_NO_PRICE',
          'Ayrim mahsulotlar hozir buyurtma qilinmaydi',
          const {
            'productIds': [2],
            'detail': 'no sell price: [1]',
          },
        ),
      ),
      lines: [_baseLine, _packLine],
    );

    await chooseDelivery(tester);
    await tapSubmit(tester);

    // Faqat bitta qator belgilanadi — `detail` dagi 1 emas, `productIds` dagi 2.
    expect(find.text('Server hozir buyurtma qabul qilmadi'), findsOneWidget);
  });

  testWidgets('ESHOP_NO_PRICE: message dagi sonlar qator belgilamaydi',
      (tester) async {
    // Eski kod `message` dan raqam qidirardi: "2 ta mahsulot" yozuvi
    // 2-id'li qatorni tasodifan bloklab qo'yardi.
    await pumpCheckout(
      tester,
      handler: backend(
        onOrder: (_) => _problem(
          409,
          'ESHOP_NO_PRICE',
          '2 ta mahsulot hozir buyurtma qilinmaydi',
        ),
      ),
      lines: [_baseLine, _packLine],
    );

    await chooseDelivery(tester);
    await tapSubmit(tester);

    expect(find.text('Server hozir buyurtma qabul qilmadi'), findsNothing);
  });

  // N22 (2026-11-26): ikki birlik xatosi ham `productIds` va `lines` beradi.
  group('birlik xatolari qatorni belgilaydi (N22)', () {
    const unitReason =
        'Bu birlik endi sotilmaydi — o\'chirib, mahsulotni qayta qo\'shing';
    const qtyReason = 'Paketlar soni butun bo\'lishi kerak';

    testWidgets('ESHOP_UNIT_NOT_ALLOWED: lines dagi qator bloklanadi, '
        'o\'chirilgach tugma ochiladi', (tester) async {
      final harness = await pumpCheckout(
        tester,
        handler: backend(
          onOrder: (_) => _problem(
            409,
            'ESHOP_UNIT_NOT_ALLOWED',
            'Действие противоречит правилам документа и не было выполнено.',
            const {
              'productIds': [2],
              'lines': [
                {'line': 2, 'productId': 2, 'uomId': 3, 'qty': 1},
              ],
            },
          ),
        ),
        lines: [_baseLine, _packLine],
      );

      await chooseDelivery(tester);
      await tapSubmit(tester);

      expect(find.text(unitReason), findsOneWidget);
      expect(tester.widget<ElevatedButton>(_submitButton).onPressed, isNull);

      await tester.tap(find.text('O\'chirish'));
      await tester.pumpAndSettle();

      expect(harness.cart.lineCount, 1);
      expect(harness.cart.lines.single.productId, 1);
      expect(find.text(unitReason), findsNothing);
      expect(tester.widget<ElevatedButton>(_submitButton).onPressed, isNotNull);
    });

    testWidgets('baza birligidagi qator: lines da uomId yo\'q', (tester) async {
      // Baza birligida `uomId` yuborilmaydi, server esa qatorni "yuborilgan
      // holida" qaytaradi — ya'ni `uomId` siz.
      await pumpCheckout(
        tester,
        handler: backend(
          onOrder: (_) => _problem(
            409,
            'ESHOP_UNIT_NOT_ALLOWED',
            'Действие противоречит правилам документа и не было выполнено.',
            const {
              'productIds': [1],
              'lines': [
                {'line': 1, 'productId': 1, 'qty': 2},
              ],
            },
          ),
        ),
        lines: [_baseLine, _packLine],
      );

      await chooseDelivery(tester);
      await tapSubmit(tester);

      expect(find.text(unitReason), findsOneWidget);
      final blockedName = find.descendant(
        of: find.ancestor(of: find.text(unitReason), matching: find.byType(Row)),
        matching: find.text('Shampun'),
      );
      expect(blockedName, findsOneWidget);
    });

    testWidgets('ESHOP_QTY_NOT_WHOLE_UNIT: faqat productIds bo\'lsa ham '
        'qator belgilanadi', (tester) async {
      await pumpCheckout(
        tester,
        handler: backend(
          onOrder: (_) => _problem(
            409,
            'ESHOP_QTY_NOT_WHOLE_UNIT',
            'Действие противоречит правилам документа и не было выполнено.',
            const {
              'productIds': [2],
            },
          ),
        ),
        lines: [_baseLine, _packLine],
      );

      await chooseDelivery(tester);
      await tapSubmit(tester);

      expect(find.text(qtyReason), findsOneWidget);
      expect(tester.widget<ElevatedButton>(_submitButton).onPressed, isNull);
    });

    testWidgets('deploydan oldingi javob: hech qaysi qator belgilanmaydi',
        (tester) async {
      // Eski server `productIds` ham, `lines` ham bermaydi: umumiy matn
      // qoladi va mijoz qayta yubora oladi — avvalgidek.
      await pumpCheckout(
        tester,
        handler: backend(
          onOrder: (_) => _problem(
            409,
            'ESHOP_UNIT_NOT_ALLOWED',
            'Действие противоречит правилам документа и не было выполнено.',
          ),
        ),
        lines: [_baseLine, _packLine],
      );

      await chooseDelivery(tester);
      await tapSubmit(tester);

      expect(find.text(unitReason), findsNothing);
      expect(find.textContaining('Savat eskirgan'), findsOneWidget);
      expect(tester.widget<ElevatedButton>(_submitButton).onPressed, isNotNull);
    });
  });

  testWidgets('enforced && exceeded: checkout bloklanadi', (tester) async {
    await pumpCheckout(
      tester,
      handler: backend(
        credit: const {
          'hasLimit': true,
          'creditLimit': 900,
          'currentDebt': 950,
          'openOrders': 0,
          'availableLimit': -50,
          'exceeded': true,
          'enforced': true,
          'currencyId': 'USD',
        },
      ),
      lines: [_baseLine],
    );

    expect(find.text('Kredit limiti to\'lgan'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(_submitButton).onPressed,
      isNull,
      reason: 'enforced bo\'lsa server har qanday buyurtmani rad etadi (Q132)',
    );
  });

  testWidgets('enforced: false bo\'lsa faqat ogohlantiradi', (tester) async {
    await pumpCheckout(
      tester,
      handler: backend(credit: _warningCreditLimit),
      lines: [_baseLine],
    );

    expect(find.text('Kredit limiti'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(_submitButton).onPressed, isNotNull);
  });

  group('qarzga buyurtma cheklovi (§21.17, Q180)', () {
    testWidgets('yopiq bo\'lsa «Qarzga» kulrang va bosilmaydi', (tester) async {
      await pumpCheckout(
        tester,
        handler: backend(credit: _creditClosed),
        lines: [_baseLine],
      );

      // Qator o'z joyida qoladi — mijoz nega yo'qolganini o'ylamasin.
      expect(find.text('Qarzga'), findsOneWidget);
      expect(find.byKey(const Key('checkout-credit-closed')), findsOneWidget);
      // Qachon ochilishi aytiladi.
      expect(find.textContaining('01.11.2026'), findsOneWidget);

      await tester.tap(find.text('Qarzga'));
      await tester.pumpAndSettle();

      // Tanlanmaydi: sana maydoni ochilmaydi.
      expect(find.text('Sanani tanlang'), findsNothing);
    });

    testWidgets('ochiq bo\'lsa hech narsa o\'zgarmaydi', (tester) async {
      await pumpCheckout(
        tester,
        handler: backend(
          credit: const {
            'hasLimit': false,
            'exceeded': false,
            'enforced': false,
            'currencyId': 'USD',
            'creditOrderingOpen': true,
            'creditCutoffDay': 25,
            'creditReopensOn': null,
            'serverDate': '2026-10-20',
          },
        ),
        lines: [_baseLine],
      );

      expect(find.byKey(const Key('checkout-credit-closed')), findsNothing);
      await tester.tap(find.text('Qarzga'));
      await tester.pumpAndSettle();
      expect(find.text('Sanani tanlang'), findsOneWidget);
    });

    testWidgets('maydon yo\'q bo\'lsa ochiq deb olinadi', (tester) async {
      // Deploygacha eski server bu maydonlarni umuman bermaydi va o'shanda
      // qoida ham yo'q: yo'qlikni "yopiq" deb o'qish mijozni sababsiz
      // qarzga buyurtma berolmaydigan qilib qo'yardi.
      await pumpCheckout(
        tester,
        handler: backend(),
        lines: [_baseLine],
      );

      expect(find.byKey(const Key('checkout-credit-closed')), findsNothing);
      await tester.tap(find.text('Qarzga'));
      await tester.pumpAndSettle();
      expect(find.text('Sanani tanlang'), findsOneWidget);
    });

    testWidgets('409 CREDIT_CLOSED_FOR_PERIOD — tanlov bekor, savat joyida',
        (tester) async {
      // Ekran yarim tunni ochiq holda o'tkazgan bo'lishi mumkin: bayroq
      // hali "ochiq" turganda ham server rad etadi.
      var creditCalls = 0;
      final harness = await pumpCheckout(
        tester,
        handler: (request) async {
          if (request.url.path == '/eshop/credit-limit') {
            creditCalls += 1;
            // Birinchi javob ochiq, `409` dan keyingisi yopiq.
            return _json(creditCalls == 1 ? _noCreditLimit : _creditClosed);
          }
          if (request.url.path == '/eshop/orders' &&
              request.method == 'POST') {
            return _json({
              'status': 409,
              'errorCode': 'DOC_BUSINESS_VIOLATION',
              'businessRule': 'CREDIT_CLOSED_FOR_PERIOD',
              'message': 'Oyning shu kunidan keyin qarzga buyurtma berib '
                  'bo\'lmaydi.',
              'cutoffDay': 25,
              'serverDate': '2026-10-28',
              'reopensOn': '2026-11-01',
            }, 409);
          }
          return backend()(request);
        },
        lines: [_baseLine],
      );

      await tester.tap(find.text('Qarzga'));
      await tester.pumpAndSettle();
      await pickToday(tester);
      await tapSubmit(tester);

      // Serverning o'z matni ko'rsatiladi.
      expect(
        find.textContaining('qarzga buyurtma berib bo\'lmaydi'),
        findsWidgets,
      );
      // Savat saqlanadi, buyurtma yaratilmaydi.
      expect(harness.orders, isEmpty);
      // Limit qayta o'qiladi va qator kulrangga aylanadi.
      expect(creditCalls, greaterThan(1));
      expect(find.byKey(const Key('checkout-credit-closed')), findsOneWidget);
    });
  });

  testWidgets('karta usuli buyurtma ekranida umuman taklif qilinmaydi',
      (tester) async {
    // Eski ilovada karta bloki `clientPhone.startsWith("+971")` ostida
    // edi — O'zbekistonda buyurtma ekranida hech qachon ko'rinmagan.
    // Karta bilan to'lov asosiy tabdagi «Karta bilan to'lov» qatoridan.
    await pumpCheckout(
      tester,
      handler: backend(),
      lines: [_baseLine],
    );

    expect(find.text('Karta'), findsNothing);
  });

  testWidgets('cashback o\'chiq kompaniyada CASHBACK usuli yashiriladi',
      (tester) async {
    // Katalog elementlarida `cashbackPercent` kaliti umuman yo'q (Q133).
    await pumpCheckout(
      tester,
      handler: backend(),
      lines: [_baseLine],
    );

    expect(find.text('Keshbek orqali to\'lash'), findsNothing);
    // Qolgan usullar o'z joyida.
    expect(find.text('Yetkazib berishda to\u2018lash'), findsOneWidget);
    expect(find.text('Qarzga'), findsOneWidget);
  });

  testWidgets('cashback yoqilgan bo\'lsa CASHBACK usuli ko\'rinadi',
      (tester) async {
    await pumpCheckout(
      tester,
      handler: backend(
        products: const [
          {
            'id': 1,
            'name': 'Shampun',
            'currencyId': 'UZS',
            'unitPrice': 12000,
            'cashbackPercent': 2,
          },
          {'id': 2, 'name': 'Sovun', 'currencyId': 'UZS', 'unitPrice': 8000},
        ],
        cashbackWallets: const [
          {'currencyId': 'UZS', 'balance': 90000, 'available': 84630},
        ],
      ),
      lines: [_baseLine],
    );

    expect(find.text('Keshbek orqali to\'lash'), findsOneWidget);
  });

  testWidgets('ESHOP_DELIVERY_DATE_REQUIRED sana maydoniga qaytaradi',
      (tester) async {
    await pumpCheckout(
      tester,
      handler: backend(
        onOrder: (_) => _problem(
          409,
          'ESHOP_DELIVERY_DATE_REQUIRED',
          'Sana tanlanishi shart',
        ),
      ),
      lines: [_baseLine],
    );

    await tester.tap(find.text('Yetkazib berishda to\u2018lash'));
    await tester.pumpAndSettle();
    await pickToday(tester);
    await tapSubmit(tester);

    // Serverning matni ham bannerda, ham sana maydoni ostida.
    expect(find.text('Sana tanlanishi shart'), findsNWidgets(2));
    expect(find.text('Buyurtma o\'tmadi'), findsOneWidget);
  });

  testWidgets('locations yiqilsa xato va Qayta urinish ko\'rsatiladi',
      (tester) async {
    await pumpCheckout(
      tester,
      handler: backend(
        locations: const [
          {'id': 55, 'address': 'Drujba 12'},
        ],
        onLocations: (call) => call == 1
            ? _json({'status': 503, 'message': 'Server band'}, 503)
            : _json(const [
                {'id': 55, 'address': 'Drujba 12'},
              ]),
      ),
      lines: [_baseLine],
    );

    expect(find.text('Checkout ochilmadi'), findsOneWidget);
    expect(find.text('Server band'), findsOneWidget);
    expect(_submitButton, findsNothing);

    await tester.tap(find.text('Qayta urinish'));
    await tester.pumpAndSettle();

    expect(find.text('Drujba 12'), findsOneWidget);
    expect(_submitButton, findsOneWidget);
  });

  group('eski ekran qoidalari', () {
    /// Keshbek usuli ko'rinishi uchun katalogda `cashbackPercent` bo'lishi
    /// shart (Q133), shuning uchun bu guruh o'z katalogini beradi.
    const cashbackCatalog = [
      {
        'id': 1,
        'name': 'Shampun',
        'currencyId': 'UZS',
        'unitPrice': 12000,
        'cashbackPercent': 2,
      },
    ];

    testWidgets('hamyon qoldig\'i usul yonida qavs ichida ko\'rsatiladi',
        (tester) async {
      await pumpCheckout(
        tester,
        handler: backend(
          products: cashbackCatalog,
          cashbackWallets: const [
            {'currencyId': 'UZS', 'balance': 90000, 'available': 84630},
          ],
        ),
        lines: [_baseLine],
      );

      // Format savat ekranidagi bilan bir xil (ru guruhlash).
      expect(
        find.text('  ( ${_money.format(84630)} UZS )'),
        findsOneWidget,
      );
    });

    testWidgets('hamyon bo\'sh bo\'lsa usul umuman taklif qilinmaydi',
        (tester) async {
      // Keshbek kompaniyada yoqilgan (katalogda foiz bor), lekin hamyonda
      // sarflanadigan qoldiq yo'q: usul `409` dan boshqa narsaga olib
      // bormasdi (2026-10-24 javobi, 3-band).
      await pumpCheckout(
        tester,
        handler: backend(products: cashbackCatalog),
        lines: [_baseLine],
      );

      expect(find.text('Keshbek orqali to\'lash'), findsNothing);
    });

    testWidgets('qoldiq nol bo\'lsa ham taklif qilinmaydi', (tester) async {
      await pumpCheckout(
        tester,
        handler: backend(
          products: cashbackCatalog,
          cashbackWallets: const [
            {'currencyId': 'UZS', 'balance': 0, 'available': 0},
          ],
        ),
        lines: [_baseLine],
      );

      expect(find.text('Keshbek orqali to\'lash'), findsNothing);
    });

    testWidgets('keshbek yetmasa tanlangan zahoti aytiladi va yuborilmaydi',
        (tester) async {
      final bodies = <Map<String, dynamic>>[];
      await pumpCheckout(
        tester,
        handler: backend(
          products: cashbackCatalog,
          orderBodies: bodies,
          // Savatda 2 × 12 000 = 24 000, hamyonda esa 1 000.
          cashbackWallets: const [
            {'currencyId': 'UZS', 'balance': 1000, 'available': 1000},
          ],
        ),
        lines: [_baseLine],
      );

      await tester.tap(find.text('Keshbek orqali to\'lash'));
      await tester.pumpAndSettle();

      expect(
        find.text('Cashback yetarli emas! To\'lov usulini o\'zgartiring'),
        findsOneWidget,
      );

      await tapSubmit(tester);
      expect(bodies, isEmpty);
    });

    testWidgets(
        'hamyon boshqa valyutada bo\'lsa taqqoslanmaydi — qaror serverniki',
        (tester) async {
      final bodies = <Map<String, dynamic>>[];
      await pumpCheckout(
        tester,
        handler: backend(
          products: cashbackCatalog,
          orderBodies: bodies,
          // Qoldiq savat summasidan kichik, lekin boshqa valyutada: kurs
          // yo'q, ya'ni "yetmaydi" deyish o'ylab topish bo'lardi.
          cashbackWallets: const [
            {'currencyId': 'USD', 'balance': 10, 'available': 10},
          ],
        ),
        lines: [_baseLine],
      );

      await tester.tap(find.text('Keshbek orqali to\'lash'));
      await tester.pumpAndSettle();

      expect(
        find.text('Cashback yetarli emas! To\'lov usulini o\'zgartiring'),
        findsNothing,
      );

      await tapSubmit(tester);
      expect(bodies.single['paymentMethod'], 'CASHBACK');
    });

    testWidgets('qarz izohi faqat Qarzga ichida va faqat u bilan ketadi',
        (tester) async {
      final bodies = <Map<String, dynamic>>[];
      await pumpCheckout(
        tester,
        handler: backend(orderBodies: bodies),
        lines: [_baseLine],
      );

      // Usul tanlanmaganda izoh maydoni umuman yo'q.
      expect(find.widgetWithText(TextField, 'To\'lov izohi'), findsNothing);

      await tester.tap(find.text('Qarzga'));
      await tester.pumpAndSettle();
      final notes = find.widgetWithText(TextField, 'To\'lov izohi');
      expect(notes, findsOneWidget);

      await tester.enterText(notes, 'Oyning oxirida');
      await tester.pumpAndSettle();

      // Boshqa usulga o'tilsa maydon ham, matni ham ketadi.
      await chooseDelivery(tester);
      expect(find.widgetWithText(TextField, 'To\'lov izohi'), findsNothing);

      await tapSubmit(tester);
      expect(bodies.single.containsKey('paymentNotes'), isFalse);
    });

    testWidgets('sarlavha eski ekranniki, orqaga strelkasi yo\'q',
        (tester) async {
      await pumpCheckout(
        tester,
        handler: backend(),
        lines: [_baseLine],
      );

      expect(find.text('Buyurtmani tasdiqlash'), findsOneWidget);
      // Qaytish faqat pastki paneldagi tugma orqali: AppBar da strelka yo'q.
      expect(find.byType(BackButton), findsNothing);
      expect(
        tester
            .widget<ElevatedButton>(
                find.widgetWithText(ElevatedButton, 'Orqaga'))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('ESHOP_CASHBACK_NOT_ENOUGH: raqamlar serverdan olinadi',
        (tester) async {
      await pumpCheckout(
        tester,
        handler: backend(
          products: cashbackCatalog,
          cashbackWallets: const [
            {'currencyId': 'UZS', 'balance': 90000, 'available': 84630},
          ],
          // Server rad etadi: raqamlar keshbek valyutasida keladi.
          onOrder: (_) => _problem(
            409,
            'ESHOP_CASHBACK_NOT_ENOUGH',
            'Keshbek yetmaydi',
            const {
              'cashbackBalance': 84630,
              'orderTotal': 120000,
              'currencyId': 'UZS',
            },
          ),
        ),
        lines: [_baseLine],
      );

      await tester.tap(find.text('Keshbek orqali to\'lash'));
      await tester.pumpAndSettle();
      await tapSubmit(tester);

      expect(
        find.text('Keshbek yetarli emas: hamyonda ${_money.format(84630)} UZS,'
            ' buyurtma ${_money.format(120000)} UZS.'),
        findsWidgets,
      );
    });

    testWidgets('CASHBACK_CURRENCY_NOT_CONFIGURED: usul tanlovi bekor qilinadi',
        (tester) async {
      await pumpCheckout(
        tester,
        handler: backend(
          products: cashbackCatalog,
          cashbackWallets: const [
            {'currencyId': 'UZS', 'balance': 90000, 'available': 84630},
          ],
          onOrder: (_) => _problem(
            409,
            'CASHBACK_CURRENCY_NOT_CONFIGURED',
            'Keshbek valyutasi sozlanmagan',
          ),
        ),
        lines: [_baseLine],
      );

      await tester.tap(find.text('Keshbek orqali to\'lash'));
      await tester.pumpAndSettle();
      await tapSubmit(tester);

      expect(
        find.text('Bu kompaniyada keshbek o\'chiq.'
            ' Boshqa to\'lov usulini tanlang.'),
        findsWidgets,
      );
      // Tanlov bekor qilindi: hech bir usul belgilanmagan.
      expect(find.byIcon(Icons.check_circle), findsNothing);
    });
  });

  group('mijoz blokda (409 CUSTOMER_ON_SALES_HOLD, 2026-12-03)', () {
    http.Response hold(int _) => _problem(
          409,
          'CUSTOMER_ON_SALES_HOLD',
          'Yangi sotuv vaqtincha to\'xtatilgan (mijoz blokda)',
          const {'customerId': 4410},
        );

    testWidgets('ilova matni, savat qoladi, qayta yuborish yo\'q, UUID tashlanadi',
        (tester) async {
      final bodies = <Map<String, dynamic>>[];
      final harness = await pumpCheckout(
        tester,
        handler: backend(orderBodies: bodies, onOrder: hold),
        lines: [_baseLine],
      );

      await chooseDelivery(tester);
      await tapSubmit(tester);

      expect(bodies, hasLength(1));
      // Server matni (ofis tilida) emas, ilovaniki.
      expect(find.textContaining('mijoz blokda'), findsNothing);
      expect(
        find.text('Yangi buyurtmalar vaqtincha to\'xtatilgan. Savat saqlandi'
            ' — savdo vakilingiz bilan bog\'laning.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('sales-hold-banner')), findsOneWidget);
      expect(find.text('Qayta yuborish'), findsNothing);
      // Yuborish tugmasi o'chdi.
      expect(
        tester.widget<ElevatedButton>(_submitButton).onPressed,
        isNull,
      );
      expect(harness.cart.lineCount, 1);
      expect(harness.orders, isEmpty);
      expect(harness.cart.pendingOrderId, isNull,
          reason: 'blok olingach o\'sha savat yangi clientRequestId bilan'
              ' ketishi kerak (§8.1)');
    });

    testWidgets('holat ulangan bo\'lsa: darhol blok, profil qayta o\'qiladi',
        (tester) async {
      var profileReads = 0;
      final store = SalesHoldStore(loadProfile: () async {
        profileReads++;
        return CustomerProfile.fromJson(
            const {'id': 4410, 'debts': <Object>[], 'salesHold': true});
      });
      addTearDown(store.dispose);

      await pumpCheckout(
        tester,
        handler: backend(onOrder: hold),
        lines: [_baseLine],
        salesHold: store,
      );
      expect(find.byKey(const Key('sales-hold-banner')), findsNothing);

      await chooseDelivery(tester);
      await tapSubmit(tester);

      expect(store.onHold, isTrue);
      expect(profileReads, 1);
      expect(find.byKey(const Key('sales-hold-banner')), findsOneWidget);
      expect(
        tester.widget<ElevatedButton>(_submitButton).onPressed,
        isNull,
      );
    });

    testWidgets('profil blok desa forma ochiladi, lekin yuborib bo\'lmaydi',
        (tester) async {
      final store = SalesHoldStore(
        loadProfile: () async => CustomerProfile.fromJson(
            const {'id': 4410, 'debts': <Object>[], 'salesHold': true}),
      );
      addTearDown(store.dispose);
      await store.refresh();

      await pumpCheckout(
        tester,
        handler: backend(),
        lines: [_baseLine],
        salesHold: store,
      );

      expect(find.byKey(const Key('sales-hold-banner')), findsOneWidget);
      expect(
        tester.widget<ElevatedButton>(_submitButton).onPressed,
        isNull,
      );
    });
  });
}
