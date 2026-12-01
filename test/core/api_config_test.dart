import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_djolis/core/api_config.dart';

void main() {
  group('normalizePhone', () {
    test('ajratgichlarni olib tashlaydi va + qo\'yadi', () {
      expect(normalizePhone('+998 90 123-45-67'), '+998901234567');
      expect(normalizePhone('998901234567'), '+998901234567');
      expect(normalizePhone('+998901234567'), '+998901234567');
    });

    test('bo\'sh kirish uchun bo\'sh satr', () {
      expect(normalizePhone(''), '');
      expect(normalizePhone('   '), '');
    });
  });

  group('tenantForPhone', () {
    test('+998 uchun djolis', () {
      expect(tenantForPhone('+998 90 123-45-67'), 'djolis');
      expect(tenantForPhone('998901234567'), 'djolis');
    });

    test('+971 uchun null — Dubai tenanti hali yo\'q', () {
      expect(tenantForPhone('+971 50 123 4567'), isNull);
    });

    test('boshqa prefiks uchun null', () {
      expect(tenantForPhone('+7 495 1234567'), isNull);
      expect(tenantForPhone('901234567'), isNull);
      expect(tenantForPhone('salom'), isNull);
    });
  });

  group('tenantForPhone qat\'iy tekshiruv', () {
    test('to\'liq bo\'lmagan +998 raqami tenant bermaydi', () {
      expect(tenantForPhone('+998'), isNull);
      expect(tenantForPhone('+998abc'), isNull);
      expect(tenantForPhone('+99890123456'), isNull); // 8 ta raqam
      expect(tenantForPhone('+9989012345678'), isNull); // 10 ta raqam
    });

    test('mahalliy 9 xonali raqam tenant bermaydi, buzib yuborilmaydi', () {
      // 99 — amaldagi operator kodi, ya'ni bu haqiqiy mahalliy raqam.
      // Uni +998 deb o'qish boshqa abonentning raqamini yasab qo'yadi.
      expect(tenantForPhone('99 812 34 56'), isNull);
      expect(tenantForPhone('901234567'), isNull);
    });

    test('00 xalqaro prefiksi + ga aylanadi', () {
      expect(normalizePhone('00998901234567'), '+998901234567');
      expect(tenantForPhone('00998901234567'), 'djolis');
    });
  });

  group('ApiConfig', () {
    test('base URL va tenant qiymatlari', () {
      expect(ApiConfig.baseUrl, 'https://api.inwens.djolis.com');
      expect(ApiConfig.tenantUz, 'djolis');
      expect(ApiConfig.tenantDubai, isEmpty);
    });
  });
}
