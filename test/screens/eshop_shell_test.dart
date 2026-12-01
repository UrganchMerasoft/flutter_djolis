import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/catalog_api.dart';
import 'package:flutter_djolis/core/cart_store.dart';
import 'package:flutter_djolis/core/catalog_store.dart';
import 'package:flutter_djolis/core/mysettings.dart';
import 'package:flutter_djolis/models/cart_line.dart';
import 'package:flutter_djolis/screens/eshop/eshop_cart_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_catalog_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_product_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_profile_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Katalog uchun minimal backend: bitta narxli mahsulot.
MockClientHandler get _backend => (request) async {
      switch (request.url.path) {
        case '/eshop/products/all':
          return _json({
            'generatedAt': '2026-10-22T12:00:00',
            'currencyId': 'UZS',
            'total': 1,
            'truncated': false,
            'items': [
              {
                'id': 1,
                'name': 'Shampun',
                'subcategoryId': 10,
                'currencyId': 'UZS',
                'unitPrice': 12000,
              },
            ],
          });
        // Katalog kategoriyalardan boshlanadi, shuning uchun mahsulotga
        // yetib borish uchun kamida bitta kategoriya kerak.
        case '/eshop/categories':
          return _json([
            {'id': 10, 'name': 'Parfyumeriya', 'productCount': 1},
          ]);
        case '/eshop/brands':
          return _json(const <Object>[]);
      }
      return http.Response('yo\'q', 404);
    };

CartLine get _line => const CartLine(
      productId: 1,
      name: 'Shampun',
      uomId: 7,
      uomName: 'dona',
      factor: 1,
      base: true,
      qty: 2,
      unitPrice: 12000,
      currencyId: 'UZS',
      stock: 40,
    );

void main() {
  late CartStore cart;
  late CatalogStore catalog;
  late MySettings settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    settings = MySettings(await SharedPreferences.getInstance());
    cart = CartStore(await SharedPreferences.getInstance());
    await cart.load();
    catalog = CatalogStore(
      CatalogApi(makeClient(await loggedInSession(), _backend)),
    );
  });

  /// Qobiq eski ilovadagidek "Asosiy" bo'limida ochiladi. U yerda
  /// `api` berilmagani uchun ekran o'z mijozini quradi va test muhitida
  /// yuklanish tugamaydi — shuning uchun bu yerda `pumpAndSettle`
  /// chaqirilmaydi, faqat bir necha kadr suriladi.
  Future<void> show(WidgetTester tester) async {
    // Mahsulot ekrani `MySettings` ni (til uchun) provayderdan oladi — haqiqiy
    // ilovada u `main.dart` dagi `MultiProvider` da turadi.
    await tester.pumpWidget(
      ChangeNotifierProvider<MySettings>.value(
        value: settings,
        child: localizedApp(
          home: EshopShell(cartStore: cart, catalogStore: catalog),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// Katalog bo'limiga o'tadi. "Asosiy" yashiringandan keyin uning
  /// spinneri `TickerMode` bilan to'xtaydi, shuning uchun bu yerdan
  /// keyin `pumpAndSettle` ishlaydi.
  Future<void> openCatalog(WidgetTester tester) async {
    await show(tester);
    await tester.tap(find.text('Katalog'));
    await tester.pumpAndSettle();
  }

  /// Katalog kategoriyalardan boshlanadi — mahsulotgacha bir qadam ko'proq.
  Future<void> openProducts(WidgetTester tester) async {
    await openCatalog(tester);
    await tester.tap(find.text('Parfyumeriya'));
    await tester.pumpAndSettle();
  }

  testWidgets('qobiq eski ilovadagidek «Asosiy» bo\'limida ochiladi',
      (tester) async {
    await show(tester);

    // Pastki panel va uning to'rt bo'limi — eski `home.dart` tartibida.
    expect(find.byKey(const Key('shell-tabs')), findsOneWidget);
    final bar = tester.widget<BottomNavigationBar>(
      find.byType(BottomNavigationBar),
    );
    expect(bar.currentIndex, 0);
    expect(
      bar.items.map((i) => i.label).toList(),
      ['Asosiy', 'Katalog', 'Savat', 'Chat', 'Profil'],
    );
  });

  testWidgets('katalog qobiq ichida ochiladi', (tester) async {
    await openProducts(tester);

    expect(find.byType(EshopCatalogPage), findsOneWidget);
    expect(find.text('Shampun'), findsWidgets);
  });

  testWidgets('savat bo\'sh bo\'lsa tab ikonkasida sanoq yo\'q',
      (tester) async {
    await show(tester);

    // Sanoq pastki paneldagi savat bo'limida: eski ilovada ham shunday edi,
    // katalog AppBar'ida savat ikonkasi yo'q.
    expect(find.byType(Badge), findsNothing);
  });

  testWidgets('savatga qator qo\'shilsa tabdagi sanoq yangilanadi',
      (tester) async {
    await show(tester);

    await cart.addOrUpdate(_line);
    await tester.pump();

    expect(find.byType(Badge), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('savat bo\'limi savat ekranini ochadi', (tester) async {
    await cart.addOrUpdate(_line);
    await show(tester);

    await tester.tap(find.text('Savat'));
    await tester.pumpAndSettle();

    expect(find.byType(EshopCartPage), findsOneWidget);
    // Savat ekrani o'z AppBar'ini beradi; qobiq ustiga ikkinchisini
    // qo'shmaydi, shuning uchun sarlavha bilan tab yorlig'i — ikkitagina.
    expect(find.text('Savat'), findsNWidgets(2));
  });

  testWidgets('savat va mahsulot ekrani bitta saqlagichni ko\'radi',
      (tester) async {
    await openProducts(tester);

    // Katalogdan mahsulotga o'tamiz: mahsulot ekrani qobiqning savatini
    // olishi kerak, aks holda qo'shilgan qator sanoqda ko'rinmasdi.
    await tester.tap(find.text('Shampun').first);
    // `pumpAndSettle` emas: mahsulot ekrani `api` berilmagani uchun o'z
    // mijozini quradi va u test muhitida tugamaydi. Bizga faqat qurilgan
    // widget kerak, uning yuklanishi emas.
    await tester.pump();
    await tester.pump();

    final page = tester.widget<EshopProductPage>(find.byType(EshopProductPage));
    expect(identical(page.cartStore, cart), isTrue);
  });

  testWidgets('profil chiqishdan keyin marshrutlar yopiladi', (tester) async {
    // Sessiya tozalangani bilan `Wrapper` faqat pastda almashadi; ochilgan
    // profil marshruti stek tepasida qolsa, mijozga "chiqish ishlamadi"
    // bo'lib ko'rinardi.
    await show(tester);

    await tester.tap(find.text('Profil'));
    await tester.pump();
    await tester.pump();

    final page = tester.widget<EshopProfilePage>(find.byType(EshopProfilePage));
    expect(
      page.onLoggedOut,
      isNotNull,
      reason: 'qobiq chiqishdan keyin marshrutlarni yopishi kerak',
    );
  });

  testWidgets('buyurtmalar va mijozlar profil ichidan ochiladi',
      (tester) async {
    // Eski `profile_page.dart` da ular aynan shu yerda edi; bir vaqtlar
    // qobiqdagi "..." menyusiga ko'chirilgan va shunda ilovaning
    // navigatsiyasi tanib bo'lmas holga kelgan.
    await show(tester);

    await tester.tap(find.text('Profil'));
    await tester.pump();
    await tester.pump();

    final page = tester.widget<EshopProfilePage>(find.byType(EshopProfilePage));
    expect(page.onOpenOrders, isNotNull);
    expect(page.onOpenClients, isNotNull);
  });
}
