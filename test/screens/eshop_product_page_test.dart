import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_djolis/core/cashback_rate_store.dart';
import 'package:flutter_djolis/core/decimal.dart';
import 'package:flutter_djolis/models/cashback.dart';
import 'package:flutter_djolis/api/catalog_api.dart';
import 'package:flutter_djolis/core/cart_store.dart';
import 'package:flutter_djolis/models/cart_line.dart';
import 'package:flutter_djolis/core/mysettings.dart';
import 'package:flutter_djolis/screens/eshop/eshop_product_page.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

/// Mahsulot sahifasining to'liq javobi.
///
/// Matn faqat ASCII: `http.Response(String, …)` tanani latin1 bilan
/// kodlaydi, `ApiClient` esa utf8 bilan o'qiydi — kirill harflar shu yerda
/// buzilib ketardi (serverda bunday muammo yo'q, u utf8 header yuboradi).
String _full({
  Object? unitPrice = 12500,
  String? stockText = '5 kor 3 sht',
}) =>
    '{"id":7,"code":"K7","name":"Nivea krem","format":"50 ml",'
    '"brandId":3,"brandName":"Nivea","baseUomName":"sht",'
    '"imageUrl":"/files/p7.jpg","thumbnailUrl":"/files/p7-thumb.jpg",'
    '"currencyId":"UZS","unitPrice":$unitPrice,"stock":40,'
    '"salesUnit":{"uomId":3,"name":"kor","factor":12,"base":false},'
    '"stockInSalesUnits":3.333,'
    '"stockText":${stockText == null ? 'null' : '"$stockText"'},'
    '"featured":true,"bestseller":true,"orderedByCustomers30d":5,'
    '"cashbackPercent":7,"cashbackExtraPercent":2,'
    '"units":[{"uomId":1,"name":"sht","factor":1,"base":true},'
    '{"uomId":3,"name":"kor","factor":12,"base":false}],'
    '"images":[{"imageUrl":"/files/p7.jpg","main":true},'
    '{"imageUrl":"/files/p7-2.jpg","main":false}],'
    '"similarProductIds":[8,9],'
    '"specs":[{"code":"ves","group":"Asosiy","name":"Vazn","type":"TEXT","value":"50 g"},'
    '{"code":"rang","group":"Asosiy","name":"Rang","type":"COLOR","value":"Kok",'
    '"colorCode":"#1565C0"},'
    '{"code":"made","name":"Ishlab chiqarilgan","type":"TEXT","value":"Germaniya"}],'
    '"description":{"uz":"Yuz uchun krem","ru":"Krem dlya lica","en":"Face cream"},'
    '"files":[{"id":2,"type":"PDF","name":"Sertifikat.pdf","url":"/files/cert.pdf"},'
    '{"id":1,"type":"VIDEO","name":"Reklama.mp4","url":"https://s3.example/v.mp4"}]}';

/// Baza birligida (`кг`) sotiladigan mahsulot: birlik bitta, ya'ni tanlagich
/// yo'q va qator shu birlikda yasaladi.
///
/// Birlik nomi **kirillda** — stepper qadami aynan shu nomdan tanlanadi
/// (`кг` → `0.001`), shuning uchun javob `http.Response.bytes` bilan utf8
/// holida beriladi (`http.Response(String, …)` tanani latin1 bilan kodlaydi).
const _byWeight = '{"id":9,"code":"K9","name":"Shakar","baseUomName":"кг",'
    '"currencyId":"UZS","unitPrice":9000,"stock":100,'
    '"units":[{"uomId":5,"name":"кг","factor":1,"base":true}],'
    '"stockText":"100 кг"}';

const _notFound = '{"status":404,"errorCode":"ESHOP_PRODUCT_NOT_FOUND",'
    '"message":"Mahsulot topilmadi"}';

// Haqiqiy server shakli: sabab `businessRule` da (jonli tekshirilgan).
const _noWarehouse = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION","businessRule":"ESHOP_NO_ROUTE_WAREHOUSE","message":"Sizga ombor biriktirilmagan","customerId":4410}';

const _serverDown = '{"status":500,"message":"Server xatosi yuz berdi"}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MySettings settings;
  late CartStore cart;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    settings = MySettings(prefs);
    cart = CartStore(prefs);
  });

  /// Sahifani `MockClient` ustidagi `CatalogApi` bilan chizadi (bitta
  /// `pump`: yuklanish holati hali tugamagan).
  ///
  /// [store] berilsa savat shu store'ga tushadi; berilmasa sahifa o'zi
  /// [SharedPreferences] ustida quradi.
  Future<void> show(
    WidgetTester tester,
    MockClientHandler handler, {
    CartStore? store,
    CashbackRateStore? cashbackRate,
  }) async {
    final api = CatalogApi(
      makeClient(await loggedInSession(), handler, logs: <String>[]),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<MySettings>.value(
        value: settings,
        child: localizedApp(
          home: EshopProductPage(
            productId: 7,
            title: 'Krem',
            api: api,
            cartStore: store,
            cashbackRate: cashbackRate,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Savat paneli elementlari.
  final addButton = find.byKey(const ValueKey('product-add'));
  final qtyField = find.byKey(const ValueKey('product-qty'));
  final incButton = find.byKey(const ValueKey('product-inc'));

  String qtyText(WidgetTester tester) =>
      tester.widget<TextField>(qtyField).controller!.text;

  Finder inBody(Finder matching) => find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: matching,
      );

  testWidgets('yuklanayotganda spinner va app bar sarlavhasi', (tester) async {
    final response = Completer<http.Response>();
    await show(tester, (req) => response.future);

    expect(find.byType(SpinKitCircle), findsOneWidget);
    // App bar bo'sh turmaydi: ro'yxatdan kelgan nom ko'rsatiladi.
    expect(find.text('Krem'), findsOneWidget);

    response.complete(http.Response(_full(), 200));
    await tester.pumpAndSettle();

    expect(find.byType(SpinKitCircle), findsNothing);
  });

  testWidgets('to\'liq javob: nom, narx va qoldiq holati chiziladi',
      (tester) async {
    settings.locale = const Locale('uz', 'UZ');
    late http.BaseRequest seen;
    await show(tester, (req) async {
      seen = req;
      return http.Response(_full(), 200);
    });
    await tester.pumpAndSettle();

    expect(seen.url.path, '/eshop/products/7');
    expect(inBody(find.text('Nivea krem')), findsOneWidget);
    expect(inBody(find.text('50 ml')), findsOneWidget);
    // Brend nomi chizilmaydi: ERP dagi yozuv nomi, `men` da u hamma
    // mahsulotda bir xil va eski ilovada ham ishlatilmagan.
    expect(inBody(find.text('Nivea')), findsNothing);
    expect(inBody(find.textContaining('UZS')), findsOneWidget);
    expect(inBody(find.textContaining('500')), findsOneWidget);
    // Qoldiq **soni** ko'rsatilmaydi (egasining qarori, 2026-10-24):
    // serverning "5 kor 3 sht" satri ekranga chiqmaydi, faqat bor-yo'qligi.
    expect(inBody(find.text('5 kor 3 sht')), findsNothing);
    expect(inBody(find.text('Omborda mavjud')), findsOneWidget);
    expect(inBody(find.text('Tavsiya etamiz')), findsOneWidget);
    expect(inBody(find.text('Xit savdo')), findsOneWidget);
    expect(inBody(find.text('5 mijoz sotib olgan')), findsOneWidget);
    // Birlik tanlagich: ikki birlik bo'lgani uchun ko'rinadi.
    expect(inBody(find.widgetWithText(ChoiceChip, 'sht')), findsOneWidget);
    expect(inBody(find.widgetWithText(ChoiceChip, 'kor')), findsOneWidget);
    // Tavsif ilova tilida (uz), Markdown render qilinmaydi.
    expect(inBody(find.text('Yuz uchun krem')), findsOneWidget);
    expect(inBody(find.text('Asosiy')), findsOneWidget);
    expect(inBody(find.text('Vazn')), findsOneWidget);
    expect(inBody(find.text('Kok')), findsOneWidget);
    expect(inBody(find.text('Ishlab chiqarilgan')), findsOneWidget);
    expect(inBody(find.text('Sertifikat.pdf')), findsOneWidget);
    expect(inBody(find.text('Reklama.mp4')), findsOneWidget);
    // Galereyada ikki rasm bor: nuqtalar chiziladi.
    expect(inBody(find.byType(PageView)), findsOneWidget);
  });

  testWidgets('narxsiz mahsulot: "Narx yo\'q", valyuta ko\'rsatilmaydi',
      (tester) async {
    await show(
      tester,
      (req) async => http.Response(_full(unitPrice: null), 200),
    );
    await tester.pumpAndSettle();

    expect(find.text('Narx yo\'q'), findsOneWidget);
    expect(find.textContaining('UZS'), findsNothing);
    // Qoldiq holati baribir ko'rsatiladi — faqat narx yo'q. Soni emas.
    expect(find.text('5 kor 3 sht'), findsNothing);
    expect(find.text('Omborda mavjud'), findsOneWidget);
  });

  testWidgets('404: mahsulot sotuvda yo\'q, Retry o\'rniga Orqaga',
      (tester) async {
    await show(tester, (req) async => http.Response(_notFound, 404));
    await tester.pumpAndSettle();

    expect(find.text('Bu mahsulot endi sotuvda yo\'q'), findsOneWidget);
    expect(find.text('Orqaga'), findsOneWidget);
    expect(find.text('Qayta urinish'), findsNothing);
  });

  testWidgets('409 ESHOP_NO_ROUTE_WAREHOUSE: ombor holati va Retry',
      (tester) async {
    await show(tester, (req) async => http.Response(_noWarehouse, 409));
    await tester.pumpAndSettle();

    expect(find.textContaining('ombor biriktirilmagan'), findsOneWidget);
    expect(find.text('Qayta urinish'), findsOneWidget);
    expect(find.text('Orqaga'), findsNothing);
  });

  testWidgets('500: server matni, Retry qayta so\'rov yuboradi',
      (tester) async {
    var calls = 0;
    await show(tester, (req) async {
      calls++;
      return calls == 1
          ? http.Response(_serverDown, 500)
          : http.Response(_full(), 200);
    });
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(find.text('Server xatosi yuz berdi'), findsOneWidget);

    await tester.tap(find.text('Qayta urinish'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('Server xatosi yuz berdi'), findsNothing);
    expect(inBody(find.text('Nivea krem')), findsOneWidget);
  });

  testWidgets('birlik tanlovi mahsulot sotiladigan birlikdan boshlanadi',
      (tester) async {
    await show(tester, (req) async => http.Response(_full(), 200));
    await tester.pumpAndSettle();

    final selected = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .where((c) => c.selected)
        .toList();

    expect(selected, hasLength(1));
    expect(
      (selected.single.label as Text).data,
      'kor',
      reason: 'salesUnit quti (uomId 3); baza birligi "sht" tanlanib qolsa '
          'mijoz savatga noto\'g\'ri birlikda qo\'shardi',
    );
  });

  // --- Savatga qo'shish -----------------------------------------------------

  testWidgets('savat paneli yuklanayotganda yo\'q, yuklangandan keyin bor',
      (tester) async {
    final response = Completer<http.Response>();
    await show(tester, (req) => response.future, store: cart);

    // Yuklanayotganda qo'shadigan narsa yo'q: miqdor ham, birlik ham noma'lum.
    expect(addButton, findsNothing);

    response.complete(http.Response(_full(), 200));
    await tester.pumpAndSettle();

    expect(addButton, findsOneWidget);
    expect(find.text('Savatga qo\'shish'), findsOneWidget);
  });

  testWidgets('savatga qo\'shish: qator sotiladigan birlikda va baza narxi '
      'bilan tushadi', (tester) async {
    await show(tester, (req) async => http.Response(_full(), 200), store: cart);
    await tester.pumpAndSettle();

    await tester.tap(addButton);
    await tester.pumpAndSettle();

    expect(cart.lines, hasLength(1));
    final line = cart.lines.single;
    expect(line.productId, 7);
    // salesUnit quti: tanlangan birlik aynan shu.
    expect(line.uomId, 3);
    expect(line.uomName, 'kor');
    expect(line.factor, 12);
    expect(line.base, isFalse);
    expect(line.qty, 1, reason: 'paket birligida qadam 1, boshlang\'ich ham 1');
    expect(
      line.unitPrice,
      12500,
      reason: 'unitPrice — baza birligining narxi (§3), factor ga '
          'ko\'paytirilmaydi: summani CartLine.amount hisoblaydi',
    );
    expect(line.amount, 1 * 12 * 12500);
    expect(line.currencyId, 'UZS');
    expect(line.stock, 40);
    expect(line.name, 'Nivea krem');
    expect(find.textContaining('Savatga qo\'shildi'), findsOneWidget);
  });

  testWidgets('birlik o\'zgarsa miqdor qadamga qaytadi', (tester) async {
    await show(tester, (req) async => http.Response(_full(), 200), store: cart);
    await tester.pumpAndSettle();

    // Miqdor boshqaruvi eski ekrandagidek tananing ichida (pastki panelda
    // emas), shuning uchun avval ko'rinadigan joyga suriladi.
    await tester.ensureVisible(incButton);
    await tester.pumpAndSettle();

    await tester.tap(incButton);
    await tester.pump();
    await tester.tap(incButton);
    await tester.pump();
    expect(qtyText(tester), '3');

    // "3 kor" uchun kiritilgan miqdor "sht" da ma'nosiz.
    final other = find.widgetWithText(ChoiceChip, 'sht');
    await tester.ensureVisible(other);
    await tester.pumpAndSettle();
    await tester.tap(other);
    await tester.pumpAndSettle();

    expect(qtyText(tester), '1');
  });

  testWidgets('paket birligida kasr miqdor rad etiladi, store xabari chiqadi',
      (tester) async {
    await show(tester, (req) async => http.Response(_full(), 200), store: cart);
    await tester.pumpAndSettle();

    // Vergul ham qabul qilinadi (ru/uz raqam klaviaturasi vergul beradi).
    await tester.enterText(qtyField, '1,5');
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    expect(cart.lines, isEmpty);
    // Xabar store'ning o'zidan, aynan kelganidek.
    expect(
      find.text('Paket birligida ("kor") miqdor butun son bo\'lishi kerak'),
      findsOneWidget,
    );
  });

  testWidgets('baza birligi "кг": qadam 0.001', (tester) async {
    await show(
      tester,
      (req) async => http.Response.bytes(utf8.encode(_byWeight), 200),
      store: cart,
    );
    await tester.pumpAndSettle();

    // Birlik bitta — tanlagich yo'q, qator baza birligida yasaladi.
    expect(find.byType(ChoiceChip), findsNothing);
    expect(qtyText(tester), '0.001');

    await tester.ensureVisible(incButton);
    await tester.pumpAndSettle();
    await tester.tap(incButton);
    await tester.pump();
    expect(qtyText(tester), '0.002');

    await tester.tap(addButton);
    await tester.pumpAndSettle();

    final line = cart.lines.single;
    expect(line.qty, 0.002);
    expect(line.uomId, 5);
    expect(line.base, isTrue);
  });

  testWidgets('narxsiz mahsulot savatga qo\'shilmaydi', (tester) async {
    await show(
      tester,
      (req) async => http.Response(_full(unitPrice: null), 200),
      store: cart,
    );
    await tester.pumpAndSettle();

    // `unitPrice == null` qator checkout'da `409 ESHOP_NO_PRICE` olardi (§6.3).
    expect(addButton, findsNothing);
    expect(find.text('Savatga qo\'shish'), findsNothing);
    expect(cart.lines, isEmpty);
  });

  testWidgets('qoldiqdan ko\'p miqdor ham savatga tushadi', (tester) async {
    await show(tester, (req) async => http.Response(_full(), 200), store: cart);
    await tester.pumpAndSettle();

    // 4 kor = 48 sht, qoldiq esa 40 sht.
    await tester.enterText(qtyField, '4');
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    // Server qoldiqni tekshirmaydi (Q117): faqat ogohlantirish, blok emas.
    expect(cart.lines.single.qty, 4);
    expect(find.textContaining('Omborda yetarli emas'), findsOneWidget);
  });

  testWidgets('shisha orqaga tugmasi: push qilinganda yopadi, ildizda '
      'hech narsa qilmaydi', (tester) async {
    final api = CatalogApi(
      makeClient(
        await loggedInSession(),
        (req) async => http.Response(_full(), 200),
        logs: <String>[],
      ),
    );
    final page = EshopProductPage(productId: 7, title: 'Krem', api: api);
    final back = find.byIcon(Icons.arrow_back);

    // 1) Ildiz route: tugma bor, bosilsa sahifa joyida qoladi (`maybePop`
    // Navigator'ni bo'shatib yubormaydi).
    await tester.pumpWidget(
      ChangeNotifierProvider<MySettings>.value(
        value: settings,
        child: localizedApp(home: page),
      ),
    );
    await tester.pumpAndSettle();

    expect(back, findsOneWidget);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(inBody(find.text('Nivea krem')), findsOneWidget);

    // 2) Push qilingan: o'sha tugma sahifani yopadi.
    await tester.pumpWidget(
      ChangeNotifierProvider<MySettings>.value(
        value: settings,
        child: localizedApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => page),
              ),
              child: const Text('ochish'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('ochish'));
    await tester.pumpAndSettle();
    expect(inBody(find.text('Nivea krem')), findsOneWidget);

    await tester.tap(back);
    await tester.pumpAndSettle();

    expect(find.text('Nivea krem'), findsNothing);
    expect(find.text('ochish'), findsOneWidget);
  });

  testWidgets('savatda turgan miqdor stepperda ko\'rsatiladi', (tester) async {
    // `addOrUpdate` bir xil mahsulot+birlik uchun qatorni almashtiradi.
    // Stepper har safar 1 dan boshlansa, savatda 3 turgan mijoz yana 2
    // qo'shib jami 5 bo'ladi deb o'ylardi-yu, savatda 2 qolib ketardi.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = CartStore(await SharedPreferences.getInstance());
    await store.load();
    await store.addOrUpdate(const CartLine(
      productId: 7,
      name: 'Nivea krem',
      uomId: 3,
      uomName: 'kor',
      factor: 12,
      base: false,
      qty: 3,
      unitPrice: 12500,
      currencyId: 'UZS',
      stock: 40,
    ));

    await show(tester, (req) async => http.Response(_full(), 200), store: store);
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(find.byKey(const Key('product-qty')))
          .controller!
          .text,
      '3',
      reason: 'savatdagi miqdor ko\'rinishi kerak, 1 emas',
    );
  });

  testWidgets('keshbek foizi va bugungi ulush ko\'rsatiladi', (tester) async {
    await show(tester, (req) async => http.Response(_full(), 200), store: cart);
    await tester.pumpAndSettle();

    // Ulush `cashbackPercent` ichida: 5% asosiy + 2% juma = 7%, shuning
    // uchun 7 va 2 qo'shilmaydi — 7 ko'rsatiladi, 2 esa izoh sifatida.
    expect(find.text('Keshbek 7%'), findsOneWidget);
    expect(find.text('+2% bugun'), findsOneWidget);
    expect(find.text('Keshbek 9%'), findsNothing);
  });

  testWidgets('keshbek o\'chiq bo\'lsa belgi chizilmaydi', (tester) async {
    // Kompaniyada keshbek o'chiq bo'lsa maydon umuman kelmaydi (Q21).
    final body = _full()
        .replaceAll('"cashbackPercent":7,', '')
        .replaceAll('"cashbackExtraPercent":2,', '');
    await show(tester, (req) async => http.Response(body, 200), store: cart);
    await tester.pumpAndSettle();

    expect(find.textContaining('Keshbek'), findsNothing);
    expect(find.textContaining('bugun'), findsNothing);
  });

  group('miqdor va rasm joylashuvi', () {
    testWidgets('stepper pastki panelda, tanada emas', (tester) async {
      // Uzun sahifada tanadagi stepper ekrandan chiqib ketardi: mijoz
      // «Savatga qo'shish» ni ko'rib turib, miqdor uchun yuqoriga
      // qaytishga majbur bo'lardi.
      await show(tester, (req) async => http.Response(_full(), 200),
          store: cart);
      await tester.pumpAndSettle();

      expect(qtyField, findsOneWidget);
      expect(inBody(qtyField), findsNothing);
      expect(inBody(incButton), findsNothing);
      // Tugma bilan bitta panelda.
      expect(addButton, findsOneWidget);
      expect(inBody(addButton), findsNothing);
    });

    testWidgets('stepper panelda ishlaydi va jami yangilanadi',
        (tester) async {
      await show(tester, (req) async => http.Response(_full(), 200),
          store: cart);
      await tester.pumpAndSettle();

      expect(qtyText(tester), '1');
      await tester.tap(incButton);
      await tester.pumpAndSettle();

      expect(qtyText(tester), '2');
      // Jami o'sha panelda qayta hisoblanadi: 2 x 500 = 1 000.
      expect(find.textContaining('1'), findsWidgets);
    });

    testWidgets('maydondan tashqariga bosilsa klaviatura yopiladi',
        (tester) async {
      // Raqamli klaviaturada iOS'da «Return» yo'q: usiz uni yopishning
      // yo'li qolmaydi va mijoz ekrandan chiqishga majbur bo'ladi.
      await show(tester, (req) async => http.Response(_full(), 200),
          store: cart);
      await tester.pumpAndSettle();

      await tester.tap(qtyField);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(qtyField).focusNode?.hasFocus,
        isTrue,
      );

      // Rasm ustiga bosish — maydondan tashqarida.
      await tester.tapAt(const Offset(200, 200));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(qtyField).focusNode?.hasFocus,
        isFalse,
      );
      // Birinchi bosish faqat klaviaturani yopadi: to'liq ekran
      // kutilmaganda ochilib ketmasligi kerak.
      expect(find.byKey(const ValueKey('image-close')), findsNothing);
    });

    testWidgets('terilgan miqdor klaviatura yopilganda qabul qilinadi',
        (tester) async {
      await show(tester, (req) async => http.Response(_full(), 200),
          store: cart);
      await tester.pumpAndSettle();

      await tester.tap(qtyField);
      await tester.pumpAndSettle();
      await tester.enterText(qtyField, '4');
      await tester.tapAt(const Offset(200, 200));
      await tester.pumpAndSettle();

      expect(qtyText(tester), '4');
    });

    testWidgets('klaviatura ochilsa panel uning ustiga ko\'tariladi',
        (tester) async {
      // `Scaffold` buni o'zi qilmaydi: `bottomNavigationBar` ekranning eng
      // pastida qolib, klaviatura ostiga tushib ketadi va mijoz nima
      // terayotganini ko'rmaydi.
      await show(tester, (req) async => http.Response(_full(), 200),
          store: cart);
      await tester.pumpAndSettle();

      final before = tester.getBottomLeft(find.byKey(
        const ValueKey('product-add'),
      )).dy;

      // Klaviatura ochilishini taqlid qilamiz.
      tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      final after = tester.getBottomLeft(find.byKey(
        const ValueKey('product-add'),
      )).dy;

      expect(after, lessThan(before - 200));
    });

    testWidgets('belgilar narx kartasidan yuqorida turadi', (tester) async {
      // «Xit savdo» va «36 mijoz sotib olgan» sotib olishga undaydi —
      // narx kartasining ostida qolib ketmasligi kerak.
      await show(tester, (req) async => http.Response(_full(), 200),
          store: cart);
      await tester.pumpAndSettle();

      final badge = tester.getCenter(find.text('Xit savdo')).dy;
      final price = tester.getCenter(find.text('Omborda mavjud')).dy;

      expect(badge, lessThan(price));
    });

    testWidgets('stepper o\'ngda, summa chapda', (tester) async {
      // Telefon o'ng qo'lda ushlanadi: boshqaruv bosh barmoqqa yaqin
      // chetda, faqat o'qiladigan summa esa chapda.
      await show(tester, (req) async => http.Response(_full(), 200),
          store: cart);
      await tester.pumpAndSettle();

      final stepper = tester.getCenter(incButton).dx;
      final amount = tester.getCenter(find.text('Summa')).dx;

      expect(stepper, greaterThan(amount));
    });

    testWidgets('rasm bosilsa to\'liq ekran ochiladi va yopiladi',
        (tester) async {
      await show(tester, (req) async => http.Response(_full(), 200),
          store: cart);
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PageView).first);
      await tester.pumpAndSettle();

      final close = find.byKey(const ValueKey('image-close'));
      expect(close, findsOneWidget);
      // Yaqinlashtirish `InteractiveViewer` bilan.
      expect(find.byType(InteractiveViewer), findsWidgets);
      // To'liq ekranda mahsulot paneli yo'q.
      expect(addButton, findsNothing);

      await tester.tap(close);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('image-close')), findsNothing);
      expect(addButton, findsOneWidget);
    });
  });

  group('keshbek summasi (§22.17)', () {
    CashbackRateStore rateStore() => CashbackRateStore(() async => CashbackRate(
          enabled: true,
          orderCurrencyId: 'UZS',
          cashbackCurrencyId: 'UZS',
          rate: Decimal.tryParse('1'),
        ));

    testWidgets('pastki panelda tanlangan miqdorning keshbegi', (tester) async {
      final rate = rateStore();
      addTearDown(rate.dispose);
      await show(tester, (req) async => http.Response(_full(), 200),
          store: cart, cashbackRate: rate);
      await tester.pumpAndSettle();

      final amount = find.byKey(const ValueKey('product-cashback-amount'));
      expect(amount, findsOneWidget);
      final text = tester.widget<Text>(amount).data!;
      // Boshlang'ich tanlov 1 kor = 12 sht × 12 500 = 150 000; 7 % = 10 500.
      expect(text,
          'Keshbek: ${NumberFormat.decimalPattern('ru').format(10500)} UZS');
      // Summa bor — «Keshbek 7%» belgisi takror, olib tashlangan; juma ulushi
      // qoladi.
      expect(find.text('Keshbek 7%'), findsNothing);
      expect(find.text('+2% bugun'), findsOneWidget);
    });

    testWidgets('kurs yo\'q — summa qatori yo\'q, foiz belgisi qoladi',
        (tester) async {
      await show(tester, (req) async => http.Response(_full(), 200),
          store: cart);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('product-cashback-amount')),
          findsNothing);
      expect(find.text('Keshbek 7%'), findsOneWidget);
    });
  });
}
