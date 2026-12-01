import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_djolis/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

/// Tarjimani **sinxron** beradigan delegat (faqat testlar uchun).
///
/// Ilovadagi delegat tarjimani assetdan `await` bilan o'qiydi, ya'ni matn
/// birinchi kadrda hali yo'q. Testlar esa ko'pincha `pumpWidget` dan
/// so'ng darhol tekshiradi — bunda ekran bo'sh chiqib, xato chalg'ituvchi
/// bo'lardi ("spinner topilmadi"), aslida sabab tarjima kutilayotgani
/// bo'lgan bo'lardi.
///
/// Shuning uchun bu yerda fayl diskdan sinxron o'qiladi (test VM da
/// ishlaydi) va [SynchronousFuture] qaytariladi: matn o'sha kadrdayoq
/// joyida bo'ladi va testlar vaqtga bog'lanib qolmaydi.
class _SyncLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _SyncLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      const ['uz', 'ru', 'en', 'ar'].contains(locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) {
    final raw = File('lang/${locale.languageCode}.json').readAsStringSync();
    final map = (json.decode(raw) as Map<String, dynamic>)
        .map((key, value) => MapEntry(key, value.toString()));
    return SynchronousFuture(AppLocalizations(locale)..debugSetStrings(map));
  }

  @override
  bool shouldReload(_SyncLocalizationsDelegate old) => false;
}

/// Tarjima delegatlari bilan `MaterialApp`.
///
/// Ekranlar matnni `AppLocalizations` dan oladi; uni bermagan testda
/// `AppLocalizations.of(context)` `null` qaytaradi va ekran qurilmaydi.
///
/// Til **o'zbekcha**: testlar o'zbekcha matnni tekshiradi va ilova ham
/// shu tilda ochiladi.
MaterialApp localizedApp({
  required Widget home,
  Locale locale = const Locale('uz'),
}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: const [
      _SyncLocalizationsDelegate(),
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [
      Locale('uz'),
      Locale('ru'),
      Locale('en'),
      Locale('ar'),
    ],
    home: home,
  );
}
