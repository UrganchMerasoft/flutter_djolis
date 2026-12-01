import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppLocalizations {
  late final Locale locale;

  AppLocalizations(this.locale);

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  late Map<String, String> _localizedStrings;

  Future<bool> load() async {
    String jsonString = await rootBundle.loadString("lang/${locale.languageCode}.json");
    Map<String, dynamic> jsonMap = json.decode(jsonString);

    _localizedStrings = jsonMap.map((key, value) {
      return MapEntry(key, value.toString());
    });

    return true;
  }

  /// Testlar uchun lug'atni to'g'ridan-to'g'ri qo'yish: o'rinbosar
  /// mantig'ini sinash uchun haqiqiy tarjima fayli kerak emas.
  @visibleForTesting
  void debugSetStrings(Map<String, String> strings) {
    _localizedStrings = Map.of(strings);
  }

  String translate(String key) {
    return _localizedStrings[key]??"???";
  }

  /// O'rinbosarli tarjima: `{nom}` ko'rinishidagi joylar [params] dagi
  /// qiymatlar bilan almashtiriladi.
  ///
  /// Nega kerak: "2 kor savatga qo'shildi" kabi matnlarda so'z tartibi
  /// tilga qarab o'zgaradi. Agar bo'laklarni kodda ulasak (`translate(a) +
  /// qty + translate(b)`), tarjimon tartibni o'zgartira olmaydi — rus va
  /// arab tilida natija noto'g'ri chiqadi. O'rinbosar bilan butun jumla
  /// tarjima faylida turadi va tartib o'sha yerda hal qilinadi.
  ///
  /// Topilmagan o'rinbosar **o'z joyida qoladi** (`{qty}`): jim bo'sh
  /// satrga aylansa, xato sezilmay ketardi.
  String translateWith(String key, Map<String, Object?> params) {
    var text = translate(key);
    params.forEach((name, value) {
      text = text.replaceAll('{$name}', '${value ?? ''}');
    });
    return text;
  }
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {

  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return ["en", "ru", "uz", "ar"].contains(locale.languageCode);
  }

  @override
  Future<AppLocalizations> load(Locale locale) async {
    AppLocalizations localizations = AppLocalizations(locale);
    await localizations.load();
    return localizations;
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}