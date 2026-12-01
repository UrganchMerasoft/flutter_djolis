import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/auth_api.dart';
import 'package:flutter_djolis/core/mysettings.dart';
import 'package:flutter_djolis/core/secure_store.dart';
import 'package:flutter_djolis/core/session.dart';
import 'package:flutter_djolis/screens/eshop/eshop_login_page.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

/// Javob matnlari faqat ASCII: `http.Response(String, …)` tanani latin1 bilan
/// kodlaydi, `ApiClient` esa utf8 bilan o'qiydi.
const _company = '{"name":"Djolisman","address":"Toshkent",'
    '"loginMethods":["PASSWORD"]}';

/// E-shop o'chirilgan: **haqiqiy** bo'sh ro'yxat (`CompanyInfo.isShopOff`).
const _companyOff = '{"name":"Djolisman","loginMethods":[]}';

/// Faqat SMS — ilovada bu oqim yo'q.
const _companySms = '{"name":"Djolisman","loginMethods":["SMS"]}';

const _tokens = '{"accessToken":"a2","refreshToken":"r2",'
    '"accessExpiresInMinutes":15,"customerId":4410,"customerName":"Clinic A"}';

const _wrongPassword = '{"status":401,"message":"Telefon yoki parol xato"}';

const _disabled = '{"status":403,"errorCode":"ESHOP_DISABLED",'
    '"message":"Onlayn do\'kon o\'chirilgan"}';

const _tooOld = '{"status":426,"errorCode":"APP_VERSION_UNSUPPORTED",'
    '"message":"Ilovaning yangi versiyasi kerak","minVersion":"2.0.0"}';

/// Noma'lum `X-Tenant-ID` (N17, 2026-11-26) — ilova yoki QR xatosi.
const _unknownTenant = '{"status":400,"errorCode":"ESHOP_UNKNOWN_TENANT",'
    '"message":"Bunday kompaniya topilmadi.","tenantId":"mens"}';

const _rateLimited = '{"status":429,"errorCode":"RATE_LIMITED",'
    '"message":"Juda ko\'p urinish"}';

const _serverDown = '{"status":500,"message":"Server xatosi yuz berdi"}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MySettings settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    settings = MySettings(await SharedPreferences.getInstance());
  });

  /// Ekranni `MockClient` ustidagi `AuthApi` bilan chizadi.
  ///
  /// [logs] berilsa klientning log satrlari shu ro'yxatga tushadi.
  Future<void> show(
    WidgetTester tester,
    MockClientHandler handler, {
    void Function(BuildContext)? onLoggedIn,
    List<String>? logs,
    Widget Function(BuildContext)? qrLoginBuilder,
    String? sessionEndedNotice,
  }) async {
    final api = AuthApi(
      makeClient(await loggedInSession(), handler, logs: logs),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<MySettings>.value(
        value: settings,
        child: localizedApp(
          home: EshopLoginPage(
            auth: api,
            onLoggedIn: onLoggedIn,
            qrLoginBuilder: qrLoginBuilder,
            sessionEndedNotice: sessionEndedNotice,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  final phoneField = find.byKey(const ValueKey('eshop-login-phone'));
  final passwordField = find.byKey(const ValueKey('eshop-login-password'));
  final submitButton = find.byKey(const ValueKey('eshop-login-submit'));
  final retryButton = find.byKey(const ValueKey('eshop-login-retry'));
  final companyRetry = find.byKey(const ValueKey('eshop-login-company-retry'));

  /// Telefon + parolni kiritib, «Kirish» ni bosadi.
  Future<void> signIn(
    WidgetTester tester, {
    String phone = '+998901234567',
    String password = 'S3cretPwd',
  }) async {
    await tester.enterText(phoneField, phone);
    await tester.enterText(passwordField, password);
    await tester.tap(submitButton);
    await tester.pumpAndSettle();
  }

  /// Faqat kompaniya javobini beradigan, login'ni sanaydigan handler.
  MockClientHandler companyThen(
    String loginBody,
    int loginStatus, {
    required List<http.BaseRequest> seen,
    String companyBody = _company,
  }) =>
      (req) async {
        seen.add(req);
        if (req.url.path == '/eshop/auth/company') {
          return http.Response(companyBody, 200);
        }
        return http.Response(loginBody, loginStatus);
      };

  // --- Kompaniya chaqiruvi ---------------------------------------------------

  testWidgets('kompaniya nomi yuklangandan keyin ko\'rinadi', (tester) async {
    final response = Completer<http.Response>();
    late http.BaseRequest seen;
    await show(tester, (req) {
      seen = req;
      return response.future;
    });

    // Javob kelmaguncha forma chizilmaydi: javob uni umuman ko'rsatish
    // kerakmi degan savolga javob beradi (`isShopOff`).
    expect(find.byType(SpinKitCircle), findsWidgets);
    expect(phoneField, findsNothing);

    response.complete(http.Response(_company, 200));
    await tester.pumpAndSettle();

    expect(seen.url.path, '/eshop/auth/company');
    expect(seen.headers['X-Tenant-ID'], 'djolis');
    // Kompaniya nomi ekranda ko'rsatilmaydi (logotipning o'zi yetarli),
    // lekin chaqiruv `loginMethods` uchun baribir yuboriladi.
    expect(find.text('Djolisman'), findsNothing);
    expect(phoneField, findsOneWidget);
    expect(passwordField, findsOneWidget);
  });

  testWidgets('kompaniya chaqiruvi yiqilsa ham forma ko\'rinadi, '
      'yonida jimgina qayta urinish', (tester) async {
    var calls = 0;
    await show(tester, (req) async {
      calls++;
      return calls == 1
          ? http.Response(_serverDown, 500)
          : http.Response(_company, 200);
    });
    await tester.pumpAndSettle();

    // Kirish bloklanmaydi: kompaniya nomi bezak, mijozga esa kirish kerak.
    expect(phoneField, findsOneWidget);
    expect(submitButton, findsOneWidget);
    expect(find.text('Kompaniya ma\'lumoti yuklanmadi'), findsOneWidget);
    // Server matni chiqarilmaydi — bu mijozning muammosi emas.
    expect(find.text('Server xatosi yuz berdi'), findsNothing);

    await tester.tap(companyRetry);
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('Djolisman'), findsNothing);
    // Qayta urinish muvaffaqiyatli: xato qatori yo'qoladi.
    expect(companyRetry, findsNothing);
    expect(phoneField, findsOneWidget);
  });

  testWidgets('isShopOff (bo\'sh loginMethods): forma umuman chizilmaydi',
      (tester) async {
    await show(tester, (req) async => http.Response(_companyOff, 200));
    await tester.pumpAndSettle();

    expect(phoneField, findsNothing);
    expect(passwordField, findsNothing);
    expect(submitButton, findsNothing);
    expect(find.text('Do\'kon yopiq'), findsOneWidget);
  });

  testWidgets('kompaniya 403 ESHOP_DISABLED: do\'kon yopiq xabari, '
      'umumiy xato qatori yo\'q', (tester) async {
    await show(tester, (req) async => http.Response(_disabled, 403));
    await tester.pumpAndSettle();

    expect(find.text('Do\'kon yopiq'), findsOneWidget);
    expect(find.text('Kompaniya ma\'lumoti yuklanmadi'), findsNothing);
    expect(companyRetry, findsNothing);
    expect(phoneField, findsNothing);
  });

  testWidgets('faqat SMS: o\'lik forma o\'rniga ochiq gap', (tester) async {
    await show(tester, (req) async => http.Response(_companySms, 200));
    await tester.pumpAndSettle();

    // Ilovada SMS oqimi yo'q — forma ko'rsatilsa u hech qachon ishlamasdi.
    expect(phoneField, findsNothing);
    expect(find.text('Parol bilan kirish yopiq'), findsOneWidget);
  });

  // --- Tekshiruv va kirish ---------------------------------------------------

  testWidgets('qo\'llab-quvvatlanmaydigan raqam: so\'rov ketmaydi',
      (tester) async {
    final seen = <http.BaseRequest>[];
    await show(tester, companyThen(_tokens, 200, seen: seen));
    await tester.pumpAndSettle();

    // `+971` — Dubai: `ApiConfig.tenantDubai` bo'sh, demak tenant yo'q (Q138).
    await signIn(tester, phone: '+971501234567');

    expect(
      seen.map((r) => r.url.path),
      ['/eshop/auth/company'],
      reason: 'server urinishlar limitini telefon bo\'yicha sanaydi — aniq '
          'yaroqsiz raqam bilan so\'rov yuborilmaydi',
    );
    expect(find.text('Telefon raqami noto\'g\'ri'), findsOneWidget);
    // Forma joyida: mijoz raqamni to'g'rilashi kerak.
    expect(phoneField, findsOneWidget);
  });

  testWidgets('bo\'sh maydonlar: so\'rov ketmaydi', (tester) async {
    final seen = <http.BaseRequest>[];
    await show(tester, companyThen(_tokens, 200, seen: seen));
    await tester.pumpAndSettle();

    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(seen.map((r) => r.url.path), ['/eshop/auth/company']);
    expect(find.text('Telefon va parolni kiriting'), findsOneWidget);
  });

  testWidgets('muvaffaqiyatli kirish: onLoggedIn chaqiriladi', (tester) async {
    final seen = <http.BaseRequest>[];
    var entered = 0;
    await show(
      tester,
      companyThen(_tokens, 200, seen: seen),
      onLoggedIn: (_) => entered++,
    );
    await tester.pumpAndSettle();

    await signIn(tester);

    expect(entered, 1);
    final login = seen.last;
    expect(login.url.path, '/eshop/auth/login');
    expect(login.headers['X-Tenant-ID'], 'djolis');
    // Xato bannerisiz.
    expect(find.byKey(const ValueKey('eshop-login-error')), findsNothing);
    // Telefon saqlanadi: u sessiyada ham, token javobida ham yo'q, lekin
    // ekranlar unga qarab qaror qiladi (`hidesCardPayment`).
    expect(settings.eshopPhone, '+998901234567');
  });

  testWidgets('sahifa almashtirilsa ham telefon saqlanadi', (tester) async {
    // Ilovada `api.login` sessiyani o'rnatishi bilan `Wrapper` login
    // ekranini `EshopShell` ga almashtiradi. Saqlash shu almashuvdan
    // keyin ham ishlashi kerak — shuning uchun u `mounted` tekshiruvidan
    // oldin turadi va `context` ga tegmaydi.
    // Chiqqan sessiya: login ekrani ko'rinishi uchun shart.
    final session = Session(store: InMemorySecureStore());
    final api = AuthApi(makeClient(session, companyThen(_tokens, 200,
        seen: <http.BaseRequest>[])));

    await tester.pumpWidget(
      ChangeNotifierProvider<MySettings>.value(
        value: settings,
        child: ChangeNotifierProvider<Session>.value(
          value: session,
          child: localizedApp(
            // `Wrapper` ning o'zi: sessiya paydo bo'lishi bilan login
            // ekrani daraxtdan chiqib ketadi.
            home: Consumer<Session>(
              builder: (_, s, __) => s.isLoggedIn
                  ? const Scaffold(body: Text('shell'))
                  : EshopLoginPage(auth: api),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(phoneField, '+998977406675');
    await tester.enterText(passwordField, '12345');
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    // Sahifa haqiqatan almashdi.
    expect(find.text('shell'), findsOneWidget);
    // Va telefon baribir saqlandi.
    expect(settings.eshopPhone, '+998977406675');
    expect(settings.isVipAccount, isTrue);
  });

  testWidgets('telefon kanonlashgan holda saqlanadi', (tester) async {
    await show(
      tester,
      companyThen(_tokens, 200, seen: <http.BaseRequest>[]),
      onLoggedIn: (_) {},
    );
    await tester.pumpAndSettle();

    // Mijoz bo'shliq va qavs bilan kiritdi.
    await signIn(tester, phone: '+998 (90) 123-45-67');

    expect(settings.eshopPhone, '+998901234567');
    expect(settings.hidesCardPayment, isFalse);
  });

  testWidgets('VIP raqam bilan kirilsa to\'lov yo\'llari yopiladi',
      (tester) async {
    await show(
      tester,
      companyThen(_tokens, 200, seen: <http.BaseRequest>[]),
      onLoggedIn: (_) {},
    );
    await tester.pumpAndSettle();

    await signIn(tester, phone: '+998 97 740 66 75');

    expect(settings.eshopPhone, '+998977406675');
    expect(settings.hidesCardPayment, isTrue);
  });

  testWidgets('401: serverning matni, forma ishlashda qoladi', (tester) async {
    final seen = <http.BaseRequest>[];
    var entered = 0;
    await show(
      tester,
      companyThen(_wrongPassword, 401, seen: seen),
      onLoggedIn: (_) => entered++,
    );
    await tester.pumpAndSettle();

    await signIn(tester);

    expect(entered, 0);
    expect(find.text('Telefon yoki parol xato'), findsOneWidget);
    // Parolni to'g'rilab, yana urinish mumkin: maydonlar ham, tugma ham joyida.
    expect(phoneField, findsOneWidget);
    expect(passwordField, findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(submitButton).onPressed,
      isNotNull,
      reason: 'tugma bloklanib qolmasligi kerak',
    );
    // Parol xato bo'lsa darhol qayta yuborish hech narsa bermaydi.
    expect(retryButton, findsNothing);

    await signIn(tester);
    expect(seen.where((r) => r.url.path == '/eshop/auth/login'), hasLength(2));
  });

  testWidgets('403 ESHOP_DISABLED: serverning matni', (tester) async {
    final seen = <http.BaseRequest>[];
    await show(tester, companyThen(_disabled, 403, seen: seen));
    await tester.pumpAndSettle();

    await signIn(tester);

    expect(find.text('Onlayn do\'kon o\'chirilgan'), findsOneWidget);
    // Qayta yuborish do'konni yoqmaydi.
    expect(retryButton, findsNothing);
  });

  // --- Ofis sessiyani yopgan (N15) --------------------------------------------

  group('sessiya ofis tomonidan yopilgan (N15)', () {
    const notice = 'Kirish muddati tugadi: parol o\'zgartirildi yoki sessiyalar '
        'yopildi. Qaytadan kiring.';
    final banner = find.byKey(const ValueKey('login-session-ended'));

    testWidgets('serverning matni forma ustida chiqadi, forma joyida',
        (tester) async {
      await show(tester, companyThen(_tokens, 200, seen: []),
          sessionEndedNotice: notice);
      await tester.pumpAndSettle();

      expect(banner, findsOneWidget);
      expect(find.text(notice), findsOneWidget);
      expect(phoneField, findsOneWidget);
      expect(passwordField, findsOneWidget);
    });

    testWidgets('matn berilmasa hech narsa chizilmaydi', (tester) async {
      await show(tester, companyThen(_tokens, 200, seen: []));
      await tester.pumpAndSettle();

      expect(banner, findsNothing);
    });

    testWidgets('yangi urinish xatosi chiqsa eski matn yo\'qoladi',
        (tester) async {
      await show(tester, companyThen(_wrongPassword, 401, seen: []),
          sessionEndedNotice: notice);
      await tester.pumpAndSettle();

      await tester.enterText(phoneField, '+998901234567');
      await tester.enterText(passwordField, 'S3cretPwd');
      await tester.ensureVisible(submitButton);
      await tester.tap(submitButton);
      await tester.pumpAndSettle();

      expect(banner, findsNothing);
      expect(find.text('Telefon yoki parol xato'), findsOneWidget);
    });
  });

  testWidgets('400 ESHOP_UNKNOWN_TENANT kompaniya chaqiruvida: ekran '
      'yopiladi, qayta urinish yo\'q (N17)', (tester) async {
    await show(tester, (req) async => http.Response(_unknownTenant, 400));
    await tester.pumpAndSettle();

    expect(find.text('Ilova sozlamasida xato'), findsOneWidget);
    expect(find.text('Bunday kompaniya topilmadi.'), findsOneWidget);
    expect(phoneField, findsNothing);
    expect(companyRetry, findsNothing);
    expect(find.text('Qayta urinish'), findsNothing);
  });

  testWidgets('400 ESHOP_UNKNOWN_TENANT kirishda: qayta yuborish '
      'taklif qilinmaydi (N17)', (tester) async {
    final seen = <http.BaseRequest>[];
    await show(tester, companyThen(_unknownTenant, 400, seen: seen));
    await tester.pumpAndSettle();

    await signIn(tester);

    expect(find.text('Ilova sozlamasida xato'), findsOneWidget);
    expect(find.text('Bunday kompaniya topilmadi.'), findsOneWidget);
    expect(retryButton, findsNothing);
    expect(submitButton, findsNothing);
  });

  testWidgets('426: yangilash holati, qayta urinish tugmasi yo\'q',
      (tester) async {
    final seen = <http.BaseRequest>[];
    await show(tester, companyThen(_tooOld, 426, seen: seen));
    await tester.pumpAndSettle();

    await signIn(tester);

    expect(find.text('Ilovani yangilang'), findsOneWidget);
    expect(find.text('Ilovaning yangi versiyasi kerak'), findsOneWidget);
    // Eski ilova bilan qayta urinish hech narsani o'zgartirmaydi.
    expect(find.text('Qayta urinish'), findsNothing);
    expect(phoneField, findsNothing);
    expect(submitButton, findsNothing);
  });

  testWidgets('426 kompaniya chaqiruvida ham ekranni yopadi', (tester) async {
    await show(tester, (req) async => http.Response(_tooOld, 426));
    await tester.pumpAndSettle();

    // Bu yagona holat: qolgan kompaniya xatolari formani to'smaydi, lekin
    // eskirgan ilovada login chaqiruvi ham xuddi shu darvozaga urilardi.
    expect(find.text('Ilovani yangilang'), findsOneWidget);
    expect(phoneField, findsNothing);
    expect(find.text('Qayta urinish'), findsNothing);
  });

  testWidgets('429: serverning matni va «kutib turing»', (tester) async {
    final seen = <http.BaseRequest>[];
    await show(tester, companyThen(_rateLimited, 429, seen: seen));
    await tester.pumpAndSettle();

    await signIn(tester);

    expect(find.text('Juda ko\'p urinish'), findsOneWidget);
    expect(find.text('Biroz kutib, qaytadan urinib ko\'ring.'), findsOneWidget);
    // Darhol qayta yuborish limitdan yana bitta urinish yeb qo'yardi.
    expect(retryButton, findsNothing);
  });

  testWidgets('500: serverning matni va «qayta urinish» qayta yuboradi',
      (tester) async {
    final seen = <http.BaseRequest>[];
    var fail = true;
    var entered = 0;
    await show(
      tester,
      (req) async {
        seen.add(req);
        if (req.url.path == '/eshop/auth/company') {
          return http.Response(_company, 200);
        }
        if (fail) {
          fail = false;
          return http.Response(_serverDown, 500);
        }
        return http.Response(_tokens, 200);
      },
      onLoggedIn: (_) => entered++,
    );
    await tester.pumpAndSettle();

    await signIn(tester);
    expect(find.text('Server xatosi yuz berdi'), findsOneWidget);
    expect(retryButton, findsOneWidget);

    // Banner pastda — test oynasi (800x600) ga sig'maydi.
    await tester.ensureVisible(retryButton);
    await tester.pumpAndSettle();
    await tester.tap(retryButton);
    await tester.pumpAndSettle();

    expect(entered, 1);
    expect(seen.where((r) => r.url.path == '/eshop/auth/login'), hasLength(2));
  });

  // --- Sir saqlash -----------------------------------------------------------

  testWidgets('parol hech qaysi log satriga tushmaydi', (tester) async {
    final logs = <String>[];
    await show(
      tester,
      (req) async {
        if (req.url.path == '/eshop/auth/company') {
          return http.Response(_company, 200);
        }
        // Server texnik `detail` da kiritilganini qaytarsa ham.
        return http.Response(
          '{"status":401,"message":"Telefon yoki parol xato",'
          '"detail":"login=+998901234567 password=S3cretPwd"}',
          401,
        );
      },
      logs: logs,
    );
    await tester.pumpAndSettle();

    await signIn(tester, password: 'S3cretPwd');

    expect(find.text('Telefon yoki parol xato'), findsOneWidget);
    expect(logs, isNotEmpty, reason: 'xato logga tushishi kerak');
    expect(logs.join('\n'), isNot(contains('S3cretPwd')));
  });

  // --- Til va versiya --------------------------------------------------------

  testWidgets('til tanlash settings\'ga yoziladi', (tester) async {
    await show(tester, (req) async => http.Response(_company, 200));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('eshop-login-lang')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Русский'));
    await tester.pumpAndSettle();

    expect(settings.language, 1);
    expect(settings.locale.languageCode, 'ru');
    expect(find.text('RU'), findsOneWidget);
  });

  testWidgets('pastda ilova versiyasi ko\'rinadi', (tester) async {
    await show(tester, (req) async => http.Response(_company, 200));
    await tester.pumpAndSettle();

    expect(
      find.text('Version: ${MySettings.version}'),
      findsOneWidget,
    );
  });

  testWidgets('fon splashscreen.jpg, logo djolis_logo.png (legacy ko\'rinish)',
      (tester) async {
    await show(tester, (req) async => http.Response(_company, 200));
    await tester.pumpAndSettle();

    final names = <String>[];
    for (final w in tester.widgetList<DecoratedBox>(find.byType(DecoratedBox))) {
      final d = w.decoration;
      if (d is BoxDecoration && d.image != null) {
        final p = d.image!.image;
        if (p is AssetImage) names.add(p.assetName);
      }
    }
    for (final w in tester.widgetList<Image>(find.byType(Image))) {
      final p = w.image;
      if (p is AssetImage) names.add(p.assetName);
    }
    expect(names, contains('assets/images/splashscreen.jpg'));
    expect(names, contains('assets/images/djolis_logo.png'));
    expect(names, isNot(contains('assets/images/back_wallpaper.png')));
  });

  testWidgets('til belgisi o\'ng yuqori burchakda (legacy joylashuvi)',
      (tester) async {
    await show(tester, (req) async => http.Response(_company, 200));
    await tester.pumpAndSettle();

    final screenWidth = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final lang = tester.getRect(find.byKey(const ValueKey('eshop-login-lang')));
    // Faqat belgi va matn kengligida, ekranning o'ng yarmida.
    expect(lang.width, lessThan(screenWidth / 2));
    expect(lang.left, greaterThan(screenWidth / 2));
  });

  group('QR orqali kirish (§4.1.2)', () {
    final qrButton = find.byKey(const ValueKey('login-qr'));

    testWidgets('forma yonida har doim chiqadi', (tester) async {
      // Bayroq olib tashlandi (2026-11-11): endpoint jonli serverda
      // ishlayotgani tekshirilgan, server o'chsa ekran `404` ni o'zi
      // tushuntiradi.
      await show(tester, (req) async => http.Response(_company, 200));
      await tester.pumpAndSettle();

      expect(qrButton, findsOneWidget);
      expect(passwordField, findsOneWidget);
    });

    testWidgets('faqat SMS bo\'lsa ham tugma qoladi', (tester) async {
      // Parol formasi yo'q, lekin QR bilan kirish mumkin — mijozni
      // butunlay yo'lsiz qoldirmaslik kerak.
      await show(tester, (req) async => http.Response(_companySms, 200));
      await tester.pumpAndSettle();

      expect(qrButton, findsOneWidget);
      expect(passwordField, findsNothing);
    });

    testWidgets('do\'kon yopiq bo\'lsa tugma ham yo\'q', (tester) async {
      await show(tester, (req) async => http.Response(_companyOff, 200));
      await tester.pumpAndSettle();

      expect(qrButton, findsNothing);
    });

    testWidgets('skanerlash muvaffaqiyatli tugasa `onLoggedIn` chaqiriladi',
        (tester) async {
      var entered = 0;
      await show(
        tester,
        (req) async => http.Response(_company, 200),
        onLoggedIn: (_) => entered += 1,
        qrLoginBuilder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const Key('fake-scan-ok'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('ok'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(qrButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fake-scan-ok')));
      await tester.pumpAndSettle();

      expect(entered, 1);
    });

    testWidgets('skanerlash bekor qilinsa hech narsa bo\'lmaydi',
        (tester) async {
      var entered = 0;
      await show(
        tester,
        (req) async => http.Response(_company, 200),
        onLoggedIn: (_) => entered += 1,
        qrLoginBuilder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const Key('fake-scan-cancel'),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('bekor'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(qrButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fake-scan-cancel')));
      await tester.pumpAndSettle();

      expect(entered, 0);
    });
  });
}
