import 'dart:async';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/catalog_api.dart';
import 'package:flutter_djolis/core/catalog_store.dart';
import 'package:flutter_djolis/models/product.dart';
import 'package:flutter_djolis/screens/eshop/eshop_catalog_page.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

/// `/all`, `/categories`, `/brands` uchun javob beruvchi mock.
///
/// [onAll] nechanchi chaqiruv ekanini oladi: shunda test birinchi yuklash
/// muvaffaqiyatli, keyingisi xato bo'lgan holatni yoza oladi.
MockClientHandler handler({
  required FutureOr<http.Response> Function(int call) onAll,
  void Function()? countAll,
}) {
  var calls = 0;
  return (request) async {
    final path = request.url.path;
    if (path == '/eshop/products/all') {
      calls += 1;
      countAll?.call();
      return onAll(calls);
    }
    if (path == '/eshop/categories') {
      return _json([
        {'id': 10, 'name': 'Parfyumeriya', 'productCount': 3},
        {'id': 11, 'name': 'Gigiyena', 'productCount': 1},
        // Mahsuloti yo'q kategoriya ro'yxatda ko'rinmaydi.
        {'id': 12, 'name': 'Bo\'sh bo\'lim', 'productCount': 0},
      ]);
    }
    if (path == '/eshop/brands') {
      return _json([
        {'id': 5, 'name': 'Nivea', 'productCount': 1},
        {'id': 6, 'name': 'Palmolive', 'productCount': 1},
      ]);
    }
    return http.Response('yo\'q', 404);
  };
}

http.Response _json(Object body) => http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json'},
    );

/// To'rt mahsulot. «Parfyumeriya» da uchtasi — brendli-narxli, valyutasi
/// yo'q (katalog valyutasiga tushadi) va narxsiz (savatga tushmaydi,
/// xiralashadi); «Gigiyena» da bittasi, kategoriya filtri uchun.
http.Response okCatalog() => _json({
      'generatedAt': '2026-10-22T12:00:00',
      'currencyId': 'UZS',
      'total': 4,
      'truncated': false,
      'items': [
        {
          'id': 1,
          'name': 'Shampun Nivea',
          'subcategoryId': 10,
          'brandId': 5,
          'brandName': 'Nivea',
          'currencyId': 'UZS',
          'unitPrice': 12000,
          'stock': 40,
          'stockText': '5 кор 3 шт',
        },
        {
          'id': 2,
          'name': 'Sovun Palmolive',
          'subcategoryId': 10,
          'brandId': 6,
          'brandName': 'Palmolive',
          'unitPrice': 8000,
        },
        {
          'id': 3,
          'name': 'Krem narxsiz',
          'subcategoryId': 10,
        },
        {
          'id': 4,
          'name': 'Pasta Gigiyena',
          'subcategoryId': 11,
          'brandId': 6,
          'brandName': 'Palmolive',
          'currencyId': 'UZS',
          'unitPrice': 5000,
        },
      ],
    });

/// Jonli serverdagi shakl: `businessRule` aniq sababni, `errorCode` esa
/// umumiy `DOC_BUSINESS_VIOLATION` ni beradi.
http.Response problem(int status, String rule, String message) => http.Response(
      jsonEncode({
        'status': status,
        'errorCode': 'DOC_BUSINESS_VIOLATION',
        'businessRule': rule,
        'message': message,
      }),
      status,
      headers: {'content-type': 'application/problem+json'},
    );

Future<CatalogStore> makeStore(MockClientHandler h) async {
  final session = await loggedInSession();
  return CatalogStore(CatalogApi(makeClient(session, h)));
}

Future<void> pumpPage(
  WidgetTester tester,
  CatalogStore store, {
  void Function(BuildContext context, Product product)? onProductTap,
}) {
  return tester.pumpWidget(localizedApp(
    home: EshopCatalogPage(store: store, onProductTap: onProductTap),
  ));
}

/// Katalog eski ilovadagidek kategoriyalar ro'yxatidan boshlanadi —
/// mahsulotlarni ko'rish uchun avval kategoriyaga kiriladi.
Future<void> openCategory(WidgetTester tester, String name) async {
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('kartada 600 px mediumUrl yuklanadi, to\'liq rasm emas (N24)',
      (tester) async {
    final store = await makeStore(handler(
      onAll: (_) => _json({
        'currencyId': 'UZS',
        'total': 1,
        'truncated': false,
        'items': [
          {
            'id': 1,
            'name': 'Shampun Nivea',
            'subcategoryId': 10,
            'unitPrice': 12000,
            'imageUrl': '/files/products/1.jpg',
            'mediumUrl': '/files/products/1_m.jpg',
            'thumbnailUrl': '/files/products/1_t.jpg',
          },
        ],
      }),
    ));

    await pumpPage(tester, store);
    await tester.pumpAndSettle();
    await openCategory(tester, 'Parfyumeriya');

    final image =
        tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(image.imageUrl, endsWith('/files/products/1_m.jpg'));
  });

  testWidgets('birinchi yuklashda spinner ko\'rinadi', (tester) async {
    final gate = Completer<http.Response>();
    final store = await makeStore(handler(onAll: (_) => gate.future));

    await pumpPage(tester, store);

    expect(find.byType(SpinKitCircle), findsOneWidget);
    expect(find.text('Shampun Nivea'), findsNothing);

    gate.complete(okCatalog());
    // `pumpAndSettle` ishlatilmaydi: spinner animatsiyasi kadr so'rab turadi.
    await tester.pump();
    await tester.pump();

    expect(find.byType(SpinKitCircle), findsNothing);
    // Yuklangandan keyin kategoriyalar chiqadi, mahsulotlar emas.
    expect(find.text('Parfyumeriya'), findsOneWidget);
  });

  testWidgets('katalog kategoriyalar ro\'yxatidan boshlanadi', (tester) async {
    final store = await makeStore(handler(onAll: (_) => okCatalog()));

    await pumpPage(tester, store);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('catalog-categories')), findsOneWidget);
    expect(find.text('Parfyumeriya'), findsOneWidget);
    expect(find.text('Gigiyena'), findsOneWidget);
    // Mahsulot soni kategoriya kartasida ko'rsatiladi.
    expect(find.text('3'), findsOneWidget);
    // Mahsuloti yo'q kategoriya ro'yxatda yo'q (§21.3).
    expect(find.text('Bo\'sh bo\'lim'), findsNothing);
    // Mahsulotlar hali ko'rinmaydi.
    expect(find.text('Shampun Nivea'), findsNothing);
  });

  testWidgets('kategoriyaga kirilganda mahsulotlar chiqadi', (tester) async {
    final store = await makeStore(handler(onAll: (_) => okCatalog()));

    await pumpPage(tester, store);
    await tester.pumpAndSettle();
    await openCategory(tester, 'Parfyumeriya');

    expect(find.text('Shampun Nivea'), findsOneWidget);
    expect(find.text('Sovun Palmolive'), findsOneWidget);
    expect(find.text('Krem narxsiz'), findsOneWidget);

    // Qoldiq **soni** ko'rsatilmaydi (egasining qarori, 2026-10-24):
    // serverning "5 кор 3 шт" satri ekranga chiqmaydi.
    expect(find.text('5 кор 3 шт'), findsNothing);

    // Omborda **bor** mahsulotda chip umuman chizilmaydi (egasining
    // qarori): u deyarli hamma qatorda turgani uchun ma'lumot bermasdi.
    expect(find.text('Omborda mavjud'), findsNothing);

    // Qoldiq maydoni kelmagan mahsulotda ham chizilmaydi: holat noma'lum,
    // "Omborda yo'q" deb yozish yolg'on bo'lardi.
    expect(find.text('Omborda yo\'q'), findsNothing);

    // Narxli ikki mahsulot: biri o'z valyutasi, biri katalog valyutasi bilan.
    expect(find.textContaining('UZS'), findsNWidgets(2));

    // Narxsiz mahsulotda narx o'rniga yorliq va xiralashgan kartochka.
    expect(find.text('Mavjud emas'), findsOneWidget);
    expect(find.byType(Opacity), findsWidgets);
  });

  testWidgets('qidiruv ro\'yxatni toraytiradi va yangi so\'rov yubormaydi',
      (tester) async {
    var calls = 0;
    final store = await makeStore(
      handler(onAll: (_) => okCatalog(), countAll: () => calls += 1),
    );

    await pumpPage(tester, store);
    await tester.pumpAndSettle();
    expect(calls, 1);

    await tester.enterText(find.byType(TextField), 'sovun');
    await tester.pumpAndSettle();

    expect(find.text('Sovun Palmolive'), findsOneWidget);
    expect(find.text('Shampun Nivea'), findsNothing);
    expect(calls, 1, reason: 'har harf uchun so\'rov yuborilmasligi kerak');
  });

  testWidgets('kategoriya faqat o\'z mahsulotlarini ko\'rsatadi, orqaga '
      'qaytsa ro\'yxat tiklanadi', (tester) async {
    final store = await makeStore(handler(onAll: (_) => okCatalog()));

    await pumpPage(tester, store);
    await tester.pumpAndSettle();
    await openCategory(tester, 'Gigiyena');

    expect(find.text('Pasta Gigiyena'), findsOneWidget);
    expect(find.text('Shampun Nivea'), findsNothing);
    expect(find.text('Krem narxsiz'), findsNothing);

    // Sarlavhada kategoriya nomi va orqaga tugmasi.
    expect(find.byKey(const Key('catalog-category-header')), findsOneWidget);
    await tester.tap(find.byKey(const Key('catalog-category-back')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('catalog-categories')), findsOneWidget);
    expect(find.text('Pasta Gigiyena'), findsNothing);
  });

  testWidgets('qidiruv kategoriyadan qat\'i nazar butun katalog bo\'ylab '
      'ishlaydi', (tester) async {
    final store = await makeStore(handler(onAll: (_) => okCatalog()));

    await pumpPage(tester, store);
    await tester.pumpAndSettle();
    await openCategory(tester, 'Gigiyena');

    // «Gigiyena» ichida turibmiz, lekin qidiruv boshqa kategoriyadagi
    // mahsulotni ham topadi — eski ekranda ham shunday edi.
    await tester.enterText(find.byType(TextField), 'shampun');
    await tester.pumpAndSettle();

    expect(find.text('Shampun Nivea'), findsOneWidget);
    expect(find.text('Pasta Gigiyena'), findsNothing);
  });

  testWidgets('brend tanlanganda ro\'yxat filtrlanadi', (tester) async {
    final store = await makeStore(handler(onAll: (_) => okCatalog()));

    await pumpPage(tester, store);
    await tester.pumpAndSettle();
    await openCategory(tester, 'Parfyumeriya');

    // Brend filtri yuqori paneldagi ikonka ortida: eski ilovada bu filtr
    // umuman yo'q edi, shuning uchun u qatorni band qilmaydi.
    await tester.tap(find.byKey(const Key('catalog-brand')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nivea'));
    await tester.pumpAndSettle();

    expect(find.text('Shampun Nivea'), findsOneWidget);
    expect(find.text('Sovun Palmolive'), findsNothing);

    await tester.tap(find.byKey(const Key('catalog-brand')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Barcha brendlar'));
    await tester.pumpAndSettle();

    expect(find.text('Sovun Palmolive'), findsOneWidget);
  });

  testWidgets('pastga tortish katalogni majburan qayta yuklaydi',
      (tester) async {
    var calls = 0;
    final store = await makeStore(
      handler(onAll: (_) => okCatalog(), countAll: () => calls += 1),
    );

    await pumpPage(tester, store);
    await tester.pumpAndSettle();
    expect(calls, 1);
    await openCategory(tester, 'Parfyumeriya');

    await tester.fling(find.text('Shampun Nivea'), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(calls, 2, reason: 'pull-to-refresh force bilan yuklashi kerak');
    expect(find.text('Shampun Nivea'), findsOneWidget);
  });

  testWidgets('ombor biriktirilmagan mijozga maxsus holat ko\'rsatiladi',
      (tester) async {
    final store = await makeStore(
      handler(
        onAll: (_) => problem(409, 'ESHOP_NO_ROUTE_WAREHOUSE', 'server matni'),
      ),
    );

    await pumpPage(tester, store);
    await tester.pumpAndSettle();

    expect(find.text('Ombor biriktirilmagan'), findsOneWidget);
    expect(find.textContaining('kompaniya bilan bog\'laning'), findsOneWidget);
    expect(find.text('Qayta urinish'), findsOneWidget);

    // Bu bo'sh katalog emas — bo'sh natija holatiga o'xshamasligi kerak.
    expect(find.text('Hech narsa topilmadi'), findsNothing);
  });

  testWidgets('yuklashdan keyingi xato keshni saqlaydi va banner chiqaradi',
      (tester) async {
    final store = await makeStore(
      handler(
        onAll: (call) =>
            call == 1 ? okCatalog() : problem(500, 'SERVER', 'Server yiqildi'),
      ),
    );

    await pumpPage(tester, store);
    await tester.pumpAndSettle();
    await openCategory(tester, 'Parfyumeriya');
    expect(find.text('Shampun Nivea'), findsOneWidget);

    await store.load(force: true);
    await tester.pumpAndSettle();

    expect(find.text('Shampun Nivea'), findsOneWidget,
        reason: 'keshdagi katalog ekranda qolishi kerak');
    expect(find.text('Server yiqildi'), findsOneWidget);
    expect(find.text('Katalog yuklanmadi'), findsNothing);

    // Banner yopiladi, katalog joyida qoladi.
    await tester.tap(find.byTooltip('Yopish'));
    await tester.pumpAndSettle();

    expect(find.text('Server yiqildi'), findsNothing);
    expect(find.text('Shampun Nivea'), findsOneWidget);
  });

  testWidgets('bo\'sh natija uchun holat ko\'rsatiladi', (tester) async {
    final store = await makeStore(handler(onAll: (_) => okCatalog()));

    await pumpPage(tester, store);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'bunday mahsulot yo\'q');
    await tester.pumpAndSettle();

    expect(find.text('Hech narsa topilmadi'), findsOneWidget);
    expect(find.text('Shampun Nivea'), findsNothing);
    expect(find.textContaining('faqat serverda qidiriladi'), findsNothing);
  });

  testWidgets('brend kodi so\'rovida serverda qidirish haqida aytiladi',
      (tester) async {
    final store = await makeStore(handler(onAll: (_) => okCatalog()));

    await pumpPage(tester, store);
    await tester.pumpAndSettle();

    // `*` tashlanganda ham hech narsaga mos kelmaydigan kod: ro'yxat bo'sh
    // qoladi va shundagina serverdagi qidiruv haqida aytish o'rinli.
    await tester.enterText(find.byType(TextField), '*zzz');
    await tester.pumpAndSettle();

    expect(find.text('Hech narsa topilmadi'), findsOneWidget);
    expect(find.textContaining('faqat serverda qidiriladi'), findsOneWidget);
  });

  testWidgets('kartochka bosilganda onProductTap chaqiriladi', (tester) async {
    final store = await makeStore(handler(onAll: (_) => okCatalog()));
    final tapped = <Product>[];

    await pumpPage(tester, store,
        onProductTap: (_, product) => tapped.add(product));
    await tester.pumpAndSettle();
    await openCategory(tester, 'Parfyumeriya');

    await tester.tap(find.text('Sovun Palmolive'));
    await tester.pumpAndSettle();

    expect(tapped, hasLength(1));
    expect(tapped.single.id, 2);
    expect(tapped.single.name, 'Sovun Palmolive');
  });
}
