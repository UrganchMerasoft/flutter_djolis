import 'dart:io';

import 'package:appmetrica_plugin/appmetrica_plugin.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_djolis/screens/eshop/eshop_notifications_page.dart';
import 'package:flutter_djolis/services/utils.dart';
import 'package:flutter_djolis/wrapper.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_localizations.dart';
import 'core/app_version.dart';
import 'core/eshop_runtime.dart';
import 'core/mysettings.dart';
import 'core/prefs_migration.dart';
import 'core/update_gate.dart';
import 'core/web_safe_area.dart';
import 'core/secure_store.dart';
import 'core/session.dart';
import 'firebase_options.dart';


final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Webda `Platform.isX` chaqiruvining o'zi `UnsupportedError` tashlaydi,
  // shuning uchun har tekshiruv oldidan `kIsWeb` turadi.
  if(!kIsWeb && Platform.isIOS){
    AppMetrica.activate(
        AppMetricaConfig(
          "a072637e-f5bc-451d-952e-0c288b2bc22d",
          appOpenTrackingEnabled: true,
          anrMonitoring: true,
          crashReporting: true,
          flutterCrashReporting: true,
          dataSendingEnabled: true,
          appBuildNumber: 1,
          appVersion: MySettings.version,
          nativeCrashReporting: true,
          locationTracking: true,
          logs: true,
          location: AppMetricaLocation(MySettings.userLatitude, MySettings.userLongitude),
          revenueAutoTrackingEnabled: true,
          deviceType: MySettings.deviceType,
          firstActivationAsUpdate: true,
          sessionsAutoTrackingEnabled: true,
        ));
  }

  final SharedPreferences prefs = await SharedPreferences.getInstance();
  // Firebase faqat push (FCM) uchun. Web versiya vaqtinchalik va unda push
  // yo'q: bildirishnomalar sahifasi ro'yxatni ochilganda serverdan oladi.
  // Shuning uchun webda Firebase umuman ishga tushirilmaydi.
  if (!kIsWeb) {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  }
  await setInitialData();

  final settings = MySettings(prefs);

  // Eski `prefs` kalitlarini bir martalik tozalash: savat eski mahsulot
  // id'lari bilan saqlangan va ular yangi ERP da boshqa narsani anglatadi.
  await migrateLegacyPrefs(prefs);

  // `/eshop` sessiyasi ilova ildizida bir marta tiklanadi: `Wrapper` endi
  // eski `settings.token` ga emas, shunga qarab yo'naltiradi.
  //
  // Qurish yiqilsa ilova baribir ochiladi — login ekrani ko'rsatiladi va
  // qayta urinish mumkin. Bu yerda `await` ni yutish ataylab: tarmoqsiz
  // ishga tushish ilovani umuman ochilmay qoldirmasligi kerak.
  Session? session;
  try {
    final eshop = await Eshop.instance(
      languageCode: () => settings.locale.languageCode,
    );
    session = eshop.session;
  } catch (e) {
    debugPrint('eshop ishga tushmadi: $e');
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<MySettings>.value(value: settings),
        // Yangilash to'sig'i: `ApiClient` uni so'rov yo'lidan yoqadi,
        // `Wrapper` ildizda kuzatadi.
        ChangeNotifierProvider<UpdateGate>.value(value: updateGate),
        ChangeNotifierProvider<Session>.value(
          value: session ?? Session(store: InMemorySecureStore()),
        ),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  static String appName = "D";
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<MySettings>(context);
    ThemeData themeDataLight = FlexThemeData.light(useMaterial3: false, scheme: FlexScheme.custom, colorScheme: const ColorScheme.light(primary: Colors.black), fontFamily: "Inter");
    // ThemeData themeDataLight = FlexThemeData.light(scheme: FlexScheme.custom, colorScheme: const ColorScheme.light(primary: Color.fromRGBO(215, 167, 57, 1)), fontFamily: "Inter");
    ThemeData themeDataDark = FlexThemeData.dark(scheme: FlexScheme.custom, colorScheme: const ColorScheme.dark(brightness: Brightness.dark, primary:  Colors.black), fontFamily: "Inter");

    ThemeData themeLight = themeDataLight.copyWith(textTheme: themeDataLight.textTheme.copyWith(
      displayLarge: themeDataLight.textTheme.displayLarge!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      displayMedium: themeDataLight.textTheme.displayMedium!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      displaySmall: themeDataLight.textTheme.displaySmall!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      bodyLarge: themeDataLight.textTheme.bodyLarge!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      bodyMedium: themeDataLight.textTheme.bodyMedium!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      bodySmall: themeDataLight.textTheme.bodySmall!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      titleLarge: themeDataLight.textTheme.titleLarge!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      titleMedium: themeDataLight.textTheme.titleMedium!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      titleSmall: themeDataLight.textTheme.titleSmall!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      labelLarge: themeDataLight.textTheme.labelLarge!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      labelMedium: themeDataLight.textTheme.labelMedium!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      labelSmall: themeDataLight.textTheme.labelSmall!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
    ));

    ThemeData themeDark = themeDataDark.copyWith(textTheme: themeDataDark.textTheme.copyWith(
      displayLarge: themeDataDark.textTheme.displayLarge!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      displayMedium: themeDataDark.textTheme.displayMedium!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      displaySmall: themeDataDark.textTheme.displaySmall!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      bodyLarge: themeDataDark.textTheme.bodyLarge!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      bodyMedium: themeDataDark.textTheme.bodyMedium!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      bodySmall: themeDataDark.textTheme.bodySmall!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      titleLarge: themeDataDark.textTheme.titleLarge!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      titleMedium: themeDataDark.textTheme.titleMedium!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      titleSmall: themeDataDark.textTheme.titleSmall!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      labelLarge: themeDataDark.textTheme.labelLarge!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      labelMedium: themeDataDark.textTheme.labelMedium!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
      labelSmall: themeDataDark.textTheme.labelSmall!.copyWith(letterSpacing: -0.2, fontFamily: "Inter"),
    ));

    return MaterialApp(
      theme: themeLight,
      darkTheme: themeDark,
      themeMode: ThemeMode.light,
      // themeMode: settings.theme == MySettings.THEME_AUTO ? ThemeMode.system : (settings.theme == MySettings.THEME_LIGHT ? ThemeMode.light : ThemeMode.dark),
      title: "Djolis",
      locale: settings.locale,
      debugShowCheckedModeBanner: false,
      supportedLocales: const [
        Locale("en", "US"),
        Locale("uz", "UZ"),
        Locale("ru", "RU"),
        Locale("ar", "AR"),
      ],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate
      ],
      localeResolutionCallback: (locale, supportedLocales) {
        for (var supportedLocale in supportedLocales) {
          if (supportedLocale.languageCode == locale!.languageCode && supportedLocale.countryCode == locale.countryCode) {
            return supportedLocale;
          }
        }
        return supportedLocales.first;
      },
      navigatorKey: navigatorKey,
      // Webda iPhone'ning pastki xavfsiz zonasi Flutter'ga yetib kelmaydi;
      // mobil ilovada o'zgarish yo'q.
      builder: kIsWeb
          ? (context, child) => WebSafeAreaInsets(child: child ?? const SizedBox())
          : null,
      // home: settings.token.isEmpty ? const LoginPage() : const HomePage(),
      home: const Wrapper(),

      routes: {
        EshopNotificationsPage.route: (context) => const EshopNotificationsPage(),
      },
    );
  }

}

Future<void> setInitialData() async {
  await Utils.getDeviceName();
  Utils.numFormatCurrent = Utils.numFormat0;

  final PackageInfo packageInfo = await PackageInfo.fromPlatform();
  // Serverga ketadigan `X-App-Version` bilan **bir xil** ko'rinish: mijoz
  // ekranda o'qigan raqam server logidagi bilan mos tushadi.
  //
  // Eski `intVersion` olib tashlandi. U versiyaning faqat **patch** qismini
  // o'qirdi (`1.0.5` -> 5), shuning uchun `1.1.0` ga chiqilganda `0` bo'lib
  // qolardi va eski `min_version` kill-switch'i ilovani o'zini o'zi bloklab
  // qo'yardi. Yangi backendda versiya nazorati serverning `426` javobi
  // orqali (§4), ya'ni bu mantiq umuman kerak emas.
  MySettings.version = formatAppVersion(packageInfo.version, packageInfo.buildNumber);

  if (!kIsWeb) Permission.storage.shouldShowRequestRationale;
}