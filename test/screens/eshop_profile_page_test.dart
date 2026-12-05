import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_djolis/api/dashboard_api.dart';
import 'package:flutter_djolis/api/payments_api.dart';
import 'package:flutter_djolis/api/promotions_api.dart';
import 'package:flutter_djolis/core/promotions_store.dart';
import 'package:flutter_djolis/core/mysettings.dart';
import 'package:flutter_djolis/screens/eshop/eshop_profile_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_theme.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

/// `GET /eshop/profile` javobi (§7 dagi misol).
///
/// Matn faqat ASCII: `http.Response(String, …)` tanani latin1 bilan kodlaydi,
/// `ApiClient` esa utf8 bilan o'qiydi — kirill harflar shu yerda buzilib
/// ketardi.
///
/// Har maydon alohida o'chiriladigan qilib berilgan: `null` qiymat javobga
/// `null` bo'lib tushadi, ya'ni server «maydon yo'q» degani.
String _profileJson({
  Object? name = '"Nivea Market"',
  Object? phone = '"+998901234567"',
  Object? address = '"Toshkent, Yunusobod 12"',
  Object? tin = '"301234567"',
  Object? priceTypeName = '"Dealer"',
  Object? creditLimit = '1000.00',
  Object? contractNumber = '"D-2026/015"',
  Object? contractDate = '"2026-01-10"',
  Object? contractValidDate = '"2026-12-31"',
  String warehouse = '',
}) =>
    '{"id":4410,"name":$name,"phone":$phone,"address":$address,"tin":$tin,'
    '"priceTypeId":3,"priceTypeName":$priceTypeName,'
    '"creditLimit":$creditLimit,'
    '"debts":[{"currencyId":"USD","amount":190.00}],'
    '"contractNumber":$contractNumber,"contractDate":$contractDate,'
    '"contractValidDate":$contractValidDate$warehouse}';

const _serverDown = '{"status":500,"message":"Server xatosi yuz berdi"}';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  late MySettings settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    settings = MySettings(prefs);

    // Chiqish yo'li `Eshop.instance` ni quradi — unga `PackageInfo` (ilova
    // versiyasi, `X-App-Version` uchun) va xavfsiz saqlagich kerak.
    // Ikkalasi ham plagin: mocksiz `PackageInfo.fromPlatform()` testda
    // **hech qachon tugamaydi** va chiqish yo'li o'rtada osilib qolardi.
    PackageInfo.setMockInitialValues(
      appName: 'djolis',
      packageName: 'uz.djolis.men',
      version: '1.0.5',
      buildNumber: '5',
      buildSignature: '',
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      // Bo'sh saqlagich: sessiya kirmagan holatda tiklanadi, ya'ni
      // `AuthApi.logout` serverga hech narsa yubormaydi.
      (call) async => call.method == 'readAll' ? <String, String>{} : null,
    );
  });

  /// Ekranni `MockClient` ustidagi `DashboardApi` bilan chizadi (bitta
  /// `pump`: yuklanish holati hali tugamagan).
  Future<void> show(
    WidgetTester tester,
    MockClientHandler handler, {
    void Function(BuildContext)? onLoggedOut,
    void Function(BuildContext)? onOpenOrders,
    void Function(BuildContext)? onOpenClients,
    void Function(BuildContext)? onOpenCards,
    PromotionsStore? promotions,
    void Function(BuildContext)? onOpenPromotions,
    TargetPlatform? platform,
  }) async {
    // Ekran endi eski ekrandagidek uzun (avatar + har maydon alohida karta +
    // menyu qatorlari + tugma): 800x600 sinov oynasida pastdagi qatorlarni
    // `ListView` hali qurmaydi. Oyna balandroq qilinadi — assertlar
    // o'zgarmaydi, ular ekran to'liq ko'ringanda tekshiriladi.
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = await loggedInSession();
    final api = DashboardApi(makeClient(session, handler, logs: <String>[]));
    // Karta kitobi qatori `payment-providers` javobiga qarab chiziladi;
    // o'sha ishlov beruvchining o'zi ishlatiladi.
    final payments =
        PaymentsApi(makeClient(session, handler, logs: <String>[]));
    await tester.pumpWidget(
      ChangeNotifierProvider<MySettings>.value(
        value: settings,
        child: localizedApp(
          // Platformani global `debugDefaultTargetPlatformOverride` bilan
          // emas, tema orqali beramiz: u test tugaganda o'zi ketadi va
          // boshqa testlarga ta'sir qilmaydi.
          home: Theme(
            data:
                platform == null ? ThemeData() : ThemeData(platform: platform),
            child: EshopProfilePage(
              api: api,
              paymentsApi: payments,
              onLoggedOut: onLoggedOut,
              onOpenOrders: onOpenOrders,
              onOpenClients: onOpenClients,
              onOpenCards: onOpenCards,
              promotions: promotions,
              onOpenPromotions: onOpenPromotions,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Doim bir xil javob beradigan ishlov beruvchi; chaqirilgan yo'llarni
  /// [calls] ga yozadi.
  MockClientHandler always(String body, {List<String>? calls}) => (req) async {
        calls?.add(req.url.path);
        return http.Response(body, 200);
      };

  testWidgets('avval spinner, keyin mijoz maydonlari', (tester) async {
    final response = Completer<http.Response>();
    await show(tester, (req) => response.future);

    expect(find.byType(SpinKitCircle), findsOneWidget);
    expect(find.text('Profil'), findsOneWidget);

    response.complete(http.Response(_profileJson(), 200));
    await tester.pumpAndSettle();

    expect(find.byType(SpinKitCircle), findsNothing);
    expect(find.text('Nivea Market'), findsOneWidget);
    expect(find.text('+998901234567'), findsOneWidget);
    expect(find.text('Toshkent, Yunusobod 12'), findsOneWidget);
    expect(find.text('301234567'), findsOneWidget);
    expect(find.text('Dealer'), findsOneWidget);
  });

  testWidgets('maydon null bo\'lsa o\'sha qator umuman chizilmaydi',
      (tester) async {
    await show(
      tester,
      always(
          _profileJson(phone: 'null', address: 'null', priceTypeName: 'null')),
    );
    await tester.pumpAndSettle();

    // Bor maydonlar joyida.
    expect(find.byKey(const Key('profile-name')), findsOneWidget);
    expect(find.byKey(const Key('profile-tin')), findsOneWidget);

    // Yo'qlari — qatorsiz, bo'sh qator yoki «—» ham qoldirilmaydi.
    expect(find.byKey(const Key('profile-phone')), findsNothing);
    expect(find.byKey(const Key('profile-address')), findsNothing);
    expect(find.byKey(const Key('profile-price-type')), findsNothing);
    expect(find.text('—'), findsNothing);
  });

  testWidgets('ombor nomi eski «Savdo vakili» kartasida chiqadi (N11)',
      (tester) async {
    await show(
      tester,
      always(_profileJson(
          warehouse: ',"warehouseId":12,"warehouseName":"Asosiy ombor"')),
    );
    await tester.pumpAndSettle();

    final card = find.byKey(const Key('profile-warehouse'));
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('Asosiy ombor')),
        findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('Savdo vakili')),
        findsOneWidget);
  });

  testWidgets('ombor null yoki eski server — karta yo\'q (N11)',
      (tester) async {
    await show(
      tester,
      always(
          _profileJson(warehouse: ',"warehouseId":null,"warehouseName":null')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('profile-warehouse')), findsNothing);
    expect(find.byKey(const Key('profile-name')), findsOneWidget);
  });

  testWidgets('shartnoma uchligi to\'liq bo\'lsa qator chiziladi',
      (tester) async {
    await show(tester, always(_profileJson()));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-contract')), findsOneWidget);
    expect(find.text('№ D-2026/015, 10.01.2026'), findsOneWidget);
    expect(find.byKey(const Key('profile-contract-valid')), findsOneWidget);
    expect(find.text('31.12.2026'), findsOneWidget);
  });

  testWidgets('uchlikdan bittasi yetmasa shartnoma qatori yashiriladi',
      (tester) async {
    // Hujjat bo'yicha uchalasi birga `null` bo'ladi, lekin yarim javob kelsa
    // ekranda «Shartnoma № null» chiqib qolmasligi kerak.
    await show(tester, always(_profileJson(contractValidDate: 'null')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-contract')), findsNothing);
    expect(find.byKey(const Key('profile-contract-valid')), findsNothing);
    expect(find.textContaining('D-2026/015'), findsNothing);
    expect(find.textContaining('null'), findsNothing);
  });

  testWidgets('shartnomasiz mijozda qator yo\'q, qolgan maydonlar bor',
      (tester) async {
    await show(
      tester,
      always(_profileJson(
        contractNumber: 'null',
        contractDate: 'null',
        contractValidDate: 'null',
      )),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-contract')), findsNothing);
    expect(find.text('Nivea Market'), findsOneWidget);
  });

  testWidgets('javobdagi creditLimit hech qayerda ko\'rinmaydi',
      (tester) async {
    // §7 tuzog'i: bu xom, korrektirovkalarsiz limit. Haqiqiysi
    // `GET /eshop/credit-limit` dan keladi va dashboard'da ko'rsatiladi.
    await show(tester, always(_profileJson(creditLimit: '777777')));
    await tester.pumpAndSettle();

    expect(find.textContaining('777'), findsNothing);
    expect(find.textContaining('Kredit'), findsNothing);
    expect(find.textContaining('limit'), findsNothing);
  });

  testWidgets('500 xatosi ko\'rsatiladi, «Qayta urinish» tiklaydi',
      (tester) async {
    var attempt = 0;
    await show(tester, (req) async {
      // Faqat profil chaqiruvi sanaladi: ekran karta kitobi qatori uchun
      // `payment-providers` ni ham so'raydi va u urinish hisoblanmaydi.
      if (req.url.path != '/eshop/profile') {
        return http.Response(_serverDown, 500);
      }
      attempt++;
      return attempt == 1
          ? http.Response(_serverDown, 500)
          : http.Response(_profileJson(), 200);
    });
    await tester.pumpAndSettle();

    expect(find.text('Profil yuklanmadi'), findsOneWidget);
    // Server matni qayta yozilmaydi.
    expect(find.text('Server xatosi yuz berdi'), findsOneWidget);
    expect(find.text('Nivea Market'), findsNothing);

    await tester.tap(find.byKey(const Key('profile-retry')));
    await tester.pumpAndSettle();

    expect(attempt, 2);
    expect(find.text('Profil yuklanmadi'), findsNothing);
    expect(find.text('Nivea Market'), findsOneWidget);
  });

  testWidgets('pastga tortish profilni qayta so\'raydi', (tester) async {
    final calls = <String>[];
    await show(tester, always(_profileJson(), calls: calls));
    await tester.pumpAndSettle();

    expect(calls.where((p) => p == '/eshop/profile').length, 1);

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(calls.where((p) => p == '/eshop/profile').length, 2);
    // Ekrandagi ma'lumot yangilash paytida ham joyida qoldi.
    expect(find.text('Nivea Market'), findsOneWidget);
  });

  testWidgets('til tanlagich settings.locale ni o\'zgartiradi', (tester) async {
    settings.language = 0;
    settings.locale = const Locale('uz', 'UZ');

    await show(tester, always(_profileJson()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile-language')));
    await tester.pumpAndSettle();

    // Eski ro'yxatning o'zi: uz / ru / en / ar.
    expect(find.byKey(const Key('profile-lang-uz')), findsOneWidget);
    expect(find.byKey(const Key('profile-lang-ru')), findsOneWidget);
    expect(find.byKey(const Key('profile-lang-en')), findsOneWidget);
    expect(find.byKey(const Key('profile-lang-ar')), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-lang-ru')));
    await tester.pumpAndSettle();

    // Ikkalasi ham yoziladi: `locale` — `Accept-Language` uchun,
    // `language` — saqlangan indeks.
    expect(settings.locale.languageCode, 'ru');
    expect(settings.locale.countryCode, 'RU');
    expect(settings.language, 1);
    // Tanlangan til ko'rinadi. Eski «Til» qatori faqat ikonka, yorliq va
    // chevrondan iborat (til nomi qatorda yo'q edi), shuning uchun tanlov
    // qayta ochilgan varaqda belgi bilan tekshiriladi.
    await tester.tap(find.byKey(const Key('profile-language')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('profile-lang-ru')),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('profile-lang-uz')),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsNothing,
    );
  });

  testWidgets('chiqish tasdiq so\'raydi; bekor qilinsa hech narsa bo\'lmaydi',
      (tester) async {
    var loggedOut = 0;
    await show(tester, always(_profileJson()), onLoggedOut: (_) => loggedOut++);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile-logout')));
    await tester.pumpAndSettle();

    expect(find.text('Hisobingizdan chiqmoqchimisiz?'), findsOneWidget);
    expect(loggedOut, 0);

    await tester.tap(find.byKey(const Key('profile-logout-cancel')));
    await tester.pumpAndSettle();

    expect(find.text('Hisobingizdan chiqmoqchimisiz?'), findsNothing);
    expect(loggedOut, 0);
  });

  testWidgets('tasdiqlangan chiqish onLoggedOut ni chaqiradi', (tester) async {
    var loggedOut = 0;
    await show(tester, always(_profileJson()), onLoggedOut: (_) => loggedOut++);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile-logout')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-logout-confirm')));
    await tester.pumpAndSettle();

    // FCM tokenini o'qish testda yiqiladi (Firebase ishga tushirilmagan),
    // lekin chiqish shunda ham yakunlanadi: push ro'yxati chiqishning sharti
    // emas.
    expect(loggedOut, 1);
  });

  testWidgets('hisobni o\'chirish — faqat ma\'lumot dialogi', (tester) async {
    await show(tester, always(_profileJson()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile-delete-account')));
    await tester.pumpAndSettle();

    expect(
        find.byKey(const Key('profile-delete-account-dialog')), findsOneWidget);
    expect(find.text('djolis@djolis.com'), findsOneWidget);
    // Endpoint yo'q (N10): dialogda «o'chirish» harakati bo'lmaydi.
    expect(find.byKey(const Key('profile-delete-account-ok')), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'O\'chirish'), findsNothing);
  });

  testWidgets('bekor qilingan menyular qurilmagan', (tester) async {
    await show(tester, always(_profileJson()));
    await tester.pumpAndSettle();

    // Bank kartalari (§9.5), mijozlar (alohida ekran), aksiya (Q139),
    // mijozlardan buyurtmalar (Q136), `payInfo` (N4).
    expect(find.textContaining('karta'), findsNothing);
    expect(find.textContaining('Mijozlarim'), findsNothing);
    expect(find.textContaining('Aksiya'), findsNothing);
    expect(find.textContaining('to\'lov ma\'lumoti'), findsNothing);
  });

  testWidgets('avatar, chiqish ikonkasi AppBar da, menyu qatorlari alohida',
      (tester) async {
    var orders = 0;
    var clients = 0;
    await show(
      tester,
      always(_profileJson()),
      onOpenOrders: (_) => orders++,
      onOpenClients: (_) => clients++,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-avatar')), findsOneWidget);
    // Chiqish tugmasi AppBar ichida, ro'yxatda emas.
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const Key('profile-logout')),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.logout_outlined), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-orders')));
    await tester.tap(find.byKey(const Key('profile-clients')));
    expect(orders, 1);
    expect(clients, 1);
  });

  testWidgets('chaqiruvchi bermagan buyurtmalar/mijozlar qatori chizilmaydi',
      (tester) async {
    await show(tester, always(_profileJson()));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-orders')), findsNothing);
    expect(find.byKey(const Key('profile-clients')), findsNothing);
    // Til qatori esa doim bor.
    expect(find.byKey(const Key('profile-language')), findsOneWidget);
  });
  testWidgets('server telefon bermasa saqlangan raqam ko\'rsatiladi',
      (tester) async {
    // `/eshop/profile` telefonni hamma tenantda ham bermaydi (§7).
    settings.eshopPhone = '+998901234567';
    await show(tester, always(_profileJson(phone: 'null')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-phone')), findsOneWidget);
    expect(find.text('+998901234567'), findsOneWidget);
  });

  testWidgets('serverning telefoni saqlangandan ustun turadi', (tester) async {
    settings.eshopPhone = '+998901234567';
    await show(tester, always(_profileJson(phone: '"+998335557788"')));
    await tester.pumpAndSettle();

    expect(find.text('+998335557788'), findsOneWidget);
    expect(find.text('+998901234567'), findsNothing);
  });

  testWidgets('ikkisi ham yo\'q bo\'lsa qator chizilmaydi', (tester) async {
    await show(tester, always(_profileJson(phone: 'null')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-phone')), findsNothing);
  });

  testWidgets('VIP + iPhone: faqat App Store ko\'rinadi', (tester) async {
    // Egasining qarori: shu akkauntda boshqa platformaning do'koni
    // keraksiz. Qoida **faqat** shu raqamga tegishli.
    settings.eshopPhone = '+998977406675';
    await show(
      tester,
      always(_profileJson()),
      platform: TargetPlatform.iOS,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile-share')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-share-google')), findsNothing);
    expect(find.byKey(const Key('profile-share-apple')), findsOneWidget);
  });

  testWidgets('VIP + Android: faqat Google Play ko\'rinadi', (tester) async {
    settings.eshopPhone = '+998977406675';
    await show(
      tester,
      always(_profileJson()),
      platform: TargetPlatform.android,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile-share')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-share-google')), findsOneWidget);
    expect(find.byKey(const Key('profile-share-apple')), findsNothing);
  });

  testWidgets('oddiy mijozda iPhone\'da ham ikkalasi turadi', (tester) async {
    // Platforma qoidasi faqat VIP akkauntda: qolganlar ilovani boshqa
    // platformadagi hamkasbiga ulashishi mumkin.
    await show(
      tester,
      always(_profileJson()),
      platform: TargetPlatform.iOS,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile-share')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-share-google')), findsOneWidget);
    expect(find.byKey(const Key('profile-share-apple')), findsOneWidget);
  });

  testWidgets('«Ilovani ulashish»: ikki do\'kon va QR', (tester) async {
    await show(tester, always(_profileJson()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile-share')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-share-google')), findsOneWidget);
    expect(find.byKey(const Key('profile-share-apple')), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-share-google')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profile-share-qr')), findsOneWidget);
    expect(find.text('Google Play'), findsOneWidget);
  });

  group('karta kitobi qatori (§8.5.7, Q159)', () {
    /// Profil va provayderlar uchun alohida javob beradigan ishlov beruvchi.
    MockClientHandler routed(String providers, {String? profile}) =>
        (req) async {
          if (req.url.path == '/eshop/payment-providers') {
            return http.Response(providers, 200);
          }
          return http.Response(profile ?? _profileJson(), 200);
        };

    testWidgets('cardApi: true — qator chiqadi va bosiladi', (tester) async {
      var opened = 0;
      await show(
        tester,
        routed('[{"provider":"IPAK_YULI","gatewayId":1,"orderPayment":true,'
            '"accountPayment":true,"savedCards":false,"currencyId":"UZS",'
            '"cardApi":true}]'),
        onOpenCards: (_) => opened++,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile-cards')), findsOneWidget);
      expect(find.text('Bank kartalarim'), findsOneWidget);

      await tester.tap(find.byKey(const Key('profile-cards')));
      await tester.pumpAndSettle();

      expect(opened, 1);
    });

    testWidgets('eski sessiyada telefon profildan to\'ldiriladi',
        (tester) async {
      // Bu versiyadan oldin kirgan mijozda `eshopPhone` bo'sh: qayta
      // kirmaguncha demo qoidasi ishlamay qolardi. Profil baribir
      // yuklanadi, shuning uchun bo'shliq shu yerda yopiladi.
      expect(settings.eshopPhone, isEmpty);

      await show(
        tester,
        routed(
          '[{"provider":"IPAK_YULI","gatewayId":1,"orderPayment":true,'
          '"accountPayment":true,"savedCards":false,"currencyId":"UZS",'
          '"cardApi":true}]',
          profile: _profileJson(phone: '"998977406675"'),
        ),
        onOpenCards: (_) {},
      );
      await tester.pumpAndSettle();

      // Server faqat raqamlarni beradi — kanonga keltiriladi.
      expect(settings.eshopPhone, '+998977406675');
      expect(settings.hidesCardPayment, isTrue);
      expect(find.byKey(const Key('profile-cards')), findsNothing);
    });

    testWidgets('VIP akkauntda qator yo\'q (cardApi: true bo\'lsa ham)',
        (tester) async {
      // `+998977406675` — Q127 bo'yicha haqiqiy mijoz, demo uchun
      // ishlatiladi: karta kitobi ham ochilmasligi kerak.
      settings.eshopPhone = '+998977406675';
      await show(
        tester,
        routed('[{"provider":"IPAK_YULI","gatewayId":1,"orderPayment":true,'
            '"accountPayment":true,"savedCards":false,"currencyId":"UZS",'
            '"cardApi":true}]'),
        onOpenCards: (_) {},
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile-cards')), findsNothing);
      expect(find.text('Bank kartalarim'), findsNothing);
    });

    testWidgets('cardApi: false — qator yo\'q', (tester) async {
      await show(
        tester,
        routed('[{"provider":"IPAK_YULI","gatewayId":1,"orderPayment":true,'
            '"accountPayment":true,"savedCards":false,"currencyId":"UZS",'
            '"cardApi":false}]'),
        onOpenCards: (_) {},
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile-cards')), findsNothing);
    });

    testWidgets('kalit yo\'q (eski server) — qator yo\'q', (tester) async {
      await show(
        tester,
        routed('[{"provider":"IPAK_YULI","gatewayId":1,"orderPayment":true,'
            '"accountPayment":true,"currencyId":"UZS"}]'),
        onOpenCards: (_) {},
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile-cards')), findsNothing);
    });

    testWidgets('provayderlar yiqilsa profil ishlayveradi, qator esa yo\'q',
        (tester) async {
      await show(
        tester,
        (req) async => req.url.path == '/eshop/payment-providers'
            ? http.Response(_serverDown, 500)
            : http.Response(_profileJson(), 200),
        onOpenCards: (_) {},
      );
      await tester.pumpAndSettle();

      // Bayroq noma'lum — qator chizilmaydi (xavfsiz tomon), lekin profil
      // o'zi buzilmaydi.
      expect(find.byKey(const Key('profile-cards')), findsNothing);
      expect(find.text('Nivea Market'), findsOneWidget);
    });

    testWidgets('chaqiruvchi funksiya bermasa qator yo\'q', (tester) async {
      await show(
        tester,
        routed('[{"provider":"IPAK_YULI","gatewayId":1,"orderPayment":true,'
            '"accountPayment":true,"currencyId":"UZS","cardApi":true}]'),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile-cards')), findsNothing);
    });
  });

  group('Mening aksiyalarim qatori', () {
    Future<PromotionsStore> store(http.Response Function() respond) async {
      final api = PromotionsApi(
        makeClient(await loggedInSession(), (req) async => respond()),
      );
      return PromotionsStore(api);
    }

    const item = '{"id":31,"code":"AK","name":"10+1","summary":"s",'
        '"rewardKind":"GIFT","dateFrom":"2026-12-01",'
        '"dateTo":"2026-12-31","standalone":false}';

    testWidgets('unsupported — profil qatori yo\'q', (tester) async {
      final s = await store(() => http.Response('', 404));
      await show(tester, always(_profileJson()),
          promotions: s, onOpenPromotions: (_) {});
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile-promotions')), findsNothing);
    });

    testWidgets('available — qator bor, bosilsa ro\'yxat', (tester) async {
      final s = await store(() => http.Response('[$item]', 200));
      var opened = 0;
      await show(tester, always(_profileJson()),
          promotions: s, onOpenPromotions: (_) => opened++);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();

      final row = find.byKey(const Key('profile-promotions'));
      expect(row, findsOneWidget);
      expect(find.byIcon(Icons.card_giftcard), findsOneWidget);
      // Eski ekrandagidek sariq (legacy-v1.0.40 profile_page).
      final card = tester.widget<GlassCard>(
        find.descendant(of: row, matching: find.byType(GlassCard)).first,
      );
      expect(card.tint, Colors.yellow);
      await tester.ensureVisible(row);
      await tester.tap(row);
      expect(opened, 1);
    });

    testWidgets('chaqiruvchi funksiya bermasa qator yo\'q', (tester) async {
      final s = await store(() => http.Response('[$item]', 200));
      await show(tester, always(_profileJson()), promotions: s);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile-promotions')), findsNothing);
    });
  });
}
