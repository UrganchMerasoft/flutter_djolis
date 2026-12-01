import 'package:flutter/services.dart';

/// Guruh ajratgichi — **ajratilmaydigan bo'shliq** (NBSP, U+00A0).
///
/// Bu `NumberFormat.decimalPattern('ru')` ishlatadigan belgining o'zi:
/// maydonda terilayotgan summa va ekranda chizilgan summa bir xil
/// ko'rinsin. `test/core/money_input_test.dart` shu bog'liqlikni ushlab
/// turadi — intl ajratgichni o'zgartirsa test yiqiladi.
const String moneyGroupSeparator = ' ';

/// Kasr ajratgichi — `ru` dagidek vergul.
const String moneyDecimalSeparator = ',';

/// Summa maydoni uchun formatter: terilgan raqamni «1 000 000,50» qiladi.
///
/// Mijoz qarzini yoki naqd pulni teradi — bu yerdagi raqamlar yetti-sakkiz
/// xonali bo'ladi, ajratgichsiz esa ularni o'qib bo'lmaydi va bitta ortiqcha
/// nolni ko'rmaslik oson.
///
/// ## Nima qiladi
///
/// * raqam bo'lmagan hamma belgini tashlaydi (klaviaturadan harf ham kelishi
///   mumkin, chet eldagi klaviatura esa bo'shliq qo'yadi);
/// * birinchi `.` yoki `,` ni kasr ajratgichi deb oladi, keyingilarini
///   tashlaydi;
/// * kasrni [decimalDigits] xonaga qisqartiradi;
/// * boshidagi ortiqcha nollarni olib tashlaydi («05» → «5»), lekin yolg'iz
///   nolni qoldiradi («0,5» terilishi uchun);
/// * kursorni mijoz tergan raqamning yonida ushlab turadi.
///
/// ## Oxirgi vergul saqlanadi
///
/// «96,» holati — mijoz tiyin terishni boshlagan. Vergul olib tashlansa
/// maydon o'zini qaytarib yozgan bo'lardi va tiyin kiritish imkonsiz
/// bo'lardi.
class MoneyInputFormatter extends TextInputFormatter {
  const MoneyInputFormatter({this.decimalDigits = 2});

  /// Kasrda nechta xona ruxsat etiladi. `0` — faqat butun son.
  final int decimalDigits;

  static bool _isDigit(String ch) {
    final code = ch.codeUnitAt(0);
    return code >= 0x30 && code <= 0x39;
  }

  static bool _isSeparator(String ch) => ch == '.' || ch == ',';

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var text = newValue.text;
    var caret = newValue.selection.baseOffset;
    if (caret < 0 || caret > text.length) caret = text.length;

    // «Backspace» ajratgich ustida bosilgan: ajratgich formatterda qaytib
    // qo'yiladi, ya'ni tugma ishlamayotganga o'xshaydi. Shuning uchun
    // ajratgichdan oldingi raqam o'chiriladi — mijoz aynan shuni kutadi.
    final deletedOne = oldValue.text.length - text.length == 1;
    if (deletedOne &&
        newValue.selection.isCollapsed &&
        caret > 0 &&
        caret < oldValue.text.length &&
        oldValue.text[caret] == moneyGroupSeparator) {
      text = text.substring(0, caret - 1) + text.substring(caret);
      caret -= 1;
    }

    // Kursorgacha nechta «ma'noli» belgi bor: raqamlar va kasr ajratgichi.
    // Guruh ajratgichlari sanalmaydi — ular qayta chiziladi.
    var significantBefore = 0;
    var seenSeparator = false;
    final digits = StringBuffer();
    final fraction = StringBuffer();

    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      final before = i < caret;
      if (_isDigit(ch)) {
        if (seenSeparator) {
          if (fraction.length >= decimalDigits) continue;
          fraction.write(ch);
        } else {
          digits.write(ch);
        }
      } else if (_isSeparator(ch) && !seenSeparator) {
        seenSeparator = true;
        // Butun sonli maydonda ajratgich ham, undan keyingi raqamlar ham
        // qabul qilinmaydi (`fraction` sig'imi nol).
        if (decimalDigits == 0) continue;
      } else {
        continue;
      }
      if (before) significantBefore += 1;
    }

    var whole = digits.toString();
    // «05» → «5», lekin «0» va «0,5» o'z holicha qoladi.
    whole = whole.replaceFirst(RegExp(r'^0+(?=\d)'), '');

    final withFraction = seenSeparator && decimalDigits > 0;

    if (whole.isEmpty && !withFraction) {
      return const TextEditingValue(
        selection: TextSelection.collapsed(offset: 0),
      );
    }
    if (whole.isEmpty) whole = '0';

    final out = StringBuffer(_group(whole));
    if (withFraction) {
      out
        ..write(moneyDecimalSeparator)
        ..write(fraction);
    }
    final formatted = out.toString();

    // Kursorni o'sha ma'noli belgidan keyin qo'yish.
    var offset = formatted.length;
    var counted = 0;
    for (var i = 0; i < formatted.length; i++) {
      if (counted == significantBefore) {
        offset = i;
        break;
      }
      if (formatted[i] != moneyGroupSeparator) counted += 1;
    }
    // Kursor ajratgich ustida turmasin: terilgan raqamning yonida qolsin.
    while (offset < formatted.length &&
        formatted[offset] == moneyGroupSeparator) {
      offset += 1;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
      composing: TextRange.empty,
    );
  }

  /// Butun qismni uchlik guruhlarga ajratadi.
  static String _group(String digits) {
    final out = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        out.write(moneyGroupSeparator);
      }
      out.write(digits[i]);
    }
    return out.toString();
  }
}

/// Maydondagi matnni songa o'giradi.
///
/// Ajratgichlar (NBSP, oddiy bo'shliq, vergul) tashlanadi — ya'ni serverga
/// ketadigan son mijoz ko'rgan ko'rinishga bog'liq emas. Son chiqmasa
/// `null`.
double? parseMoneyInput(String text) {
  final buffer = StringBuffer();
  var seenSeparator = false;
  var hasDigit = false;

  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (MoneyInputFormatter._isDigit(ch)) {
      buffer.write(ch);
      hasDigit = true;
    } else if (MoneyInputFormatter._isSeparator(ch) && !seenSeparator) {
      seenSeparator = true;
      buffer.write('.');
    }
  }
  if (!hasDigit) return null;

  final parsed = double.tryParse(buffer.toString().endsWith('.')
      ? buffer.toString().substring(0, buffer.length - 1)
      : buffer.toString());
  return parsed != null && parsed.isFinite ? parsed : null;
}
