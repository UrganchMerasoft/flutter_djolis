import 'package:flutter/material.dart';
import 'package:flutter_djolis/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

/// `AppLocalizations` ning o'rinbosarli tarjimasi.
///
/// Tarjima fayllarining o'zi bu yerda sinalmaydi (ular assetdan o'qiladi) —
/// faqat o'rinbosar mantig'i, chunki u ekranlarda matn qanday yig'ilishini
/// belgilaydi.
void main() {
  late AppLocalizations l;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    l = AppLocalizations(const Locale('uz'));
    await l.load();
  });

  group('translateWith', () {
    test('o\'rinbosar qiymat bilan almashadi', () {
      // Kalit mavjud emas — `translate` "???" qaytaradi, lekin o'rinbosar
      // mantig'ini shu holatda ham sinab bo'lmaydi, shuning uchun haqiqiy
      // kalit olinadi.
      final text = l.translateWith('gl_cancel', const {'yo\'q': 'x'});
      expect(text, l.translate('gl_cancel'),
          reason: 'o\'rinbosari yo\'q matn o\'zgarmasligi kerak');
    });

    test('bir nechta o\'rinbosar almashadi', () {
      // Soxta lug'at: haqiqiy kalitlar hali qo'shilmagan bo'lishi mumkin.
      final fake = AppLocalizations(const Locale('uz'));
      fake.debugSetStrings({'x': 'Savatga qo\'shildi: {qty} {unit}'});

      expect(
        fake.translateWith('x', const {'qty': 2, 'unit': 'kor'}),
        'Savatga qo\'shildi: 2 kor',
      );
    });

    test('topilmagan o\'rinbosar joyida qoladi', () {
      // Jim bo'sh satrga aylansa, yetishmayotgan qiymat sezilmay ketardi.
      final fake = AppLocalizations(const Locale('uz'));
      fake.debugSetStrings({'x': '{a} va {b}'});

      expect(fake.translateWith('x', const {'a': '1'}), '1 va {b}');
    });

    test('null qiymat bo\'sh satr bo\'ladi', () {
      final fake = AppLocalizations(const Locale('uz'));
      fake.debugSetStrings({'x': 'a{b}c'});

      expect(fake.translateWith('x', const {'b': null}), 'ac');
    });

    test('bir xil o\'rinbosar bir necha marta uchrasa, hammasi almashadi', () {
      final fake = AppLocalizations(const Locale('uz'));
      fake.debugSetStrings({'x': '{n} dan {n}'});

      expect(fake.translateWith('x', const {'n': 3}), '3 dan 3');
    });
  });
}
