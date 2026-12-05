import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_djolis/core/parsing.dart';

void main() {
  group('parseString', () {
    test('satrni o\'zgarishsiz qaytaradi', () {
      expect(parseString('Djolisman'), 'Djolisman');
      expect(parseString(''), '');
    });

    test('null uchun null', () {
      expect(parseString(null), isNull);
    });

    test('noto\'g\'ri turdagi qiymat uchun exception emas, null', () {
      expect(parseString(123), isNull);
      expect(parseString(1.5), isNull);
      expect(parseString(true), isNull);
      expect(parseString(<String>['a']), isNull);
      expect(parseString(<String, dynamic>{'a': 1}), isNull);
    });
  });

  group('parseNonBlank', () {
    test('oddiy satrni qaytaradi', () {
      expect(parseNonBlank('+998 71 200 00 00'), '+998 71 200 00 00');
    });

    test('atrofidagi bo\'shliqlarni olib tashlaydi', () {
      expect(parseNonBlank('  Toshkent  '), 'Toshkent');
      expect(parseNonBlank('\tx\n'), 'x');
    });

    test('bo\'sh va faqat bo\'shliqdan iborat satr uchun null', () {
      expect(parseNonBlank(''), isNull);
      expect(parseNonBlank('   '), isNull);
      expect(parseNonBlank('\t\n'), isNull);
    });

    test('null va noto\'g\'ri turdagi qiymat uchun null', () {
      expect(parseNonBlank(null), isNull);
      expect(parseNonBlank(123), isNull);
      expect(parseNonBlank(<String>['a']), isNull);
    });
  });

  group('parseMoney', () {
    test('butun va kasr sonlarni o\'qiydi', () {
      expect(parseMoney(1000), 1000.0);
      expect(parseMoney(10.5), 10.5);
    });

    test('JSON dagi 1E+3 ni o\'qiydi', () {
      final decoded = jsonDecode('{"amount": 1E+3}') as Map<String, dynamic>;
      expect(parseMoney(decoded['amount']), 1000.0);
    });

    test('satr ko\'rinishidagi sonni o\'qiydi', () {
      expect(parseMoney('1E+3'), 1000.0);
      expect(parseMoney('10.50'), 10.5);
    });

    test('null va yaroqsiz qiymat uchun null qaytaradi', () {
      expect(parseMoney(null), isNull);
      expect(parseMoney('abc'), isNull);
      expect(parseMoney(<String, dynamic>{}), isNull);
    });

    test('NaN va Infinity uchun null qaytaradi', () {
      expect(parseMoney('NaN'), isNull);
      expect(parseMoney('Infinity'), isNull);
      expect(parseMoney(double.nan), isNull);
      expect(parseMoney(double.infinity), isNull);
    });
  });

  group('parseServerDateTime', () {
    test('zonasiz satrni maydonma-maydon o\'qiydi, siljitmaydi', () {
      final d = parseServerDateTime('2026-10-21T15:06:55')!;
      expect(d.year, 2026);
      expect(d.month, 10);
      expect(d.day, 21);
      expect(d.hour, 15);
      expect(d.minute, 6);
      expect(d.second, 55);
    });

    test('Java nol soniyani tushirib qoldirsa ham o\'qiydi', () {
      final d = parseServerDateTime('2026-10-21T15:06')!;
      expect(d.hour, 15);
      expect(d.minute, 6);
      expect(d.second, 0);
    });

    test('natija UTC-bayroqli devor-soat', () {
      expect(parseServerDateTime('2026-10-21T15:06:55')!.isUtc, isTrue);
    });

    test('ofsetli satrni Toshkent devor-soatiga o\'giradi, jim siljitmaydi', () {
      final z = parseServerDateTime('2026-10-21T10:06:55Z')!;
      expect(z.hour, 15);
      expect(z.day, 21);
      final plus5 = parseServerDateTime('2026-10-21T15:06:55+05:00')!;
      expect(plus5.hour, 15);
      final late = parseServerDateTime('2026-10-21T20:30:00Z')!;
      expect(late.day, 22);
      expect(late.hour, 1);
    });

    test('qurilma zonasidagi DST bo\'shlig\'ida maydonlar buzilmaydi', () {
      // Nyu-Yorkda 2026-03-08 02:30 mavjud emas; maydonlar 03:30 ga surilmasin.
      final d = parseServerDateTime('2026-03-08T02:30:00')!;
      expect(d.hour, 2);
      expect(d.minute, 30);
    });

    test('faqat sanani ham o\'qiydi', () {
      final d = parseServerDateTime('2026-10-21')!;
      expect(d.hour, 0);
    });

    test('null va bo\'sh satr uchun null', () {
      expect(parseServerDateTime(null), isNull);
      expect(parseServerDateTime(''), isNull);
    });
  });

  group('tashkentWallClock', () {
    test('UTC instantni UTC+5 wall-clock ga o\'giradi', () {
      final utc = DateTime.utc(2026, 10, 21, 10, 6, 55);
      final t = tashkentWallClock(utc);
      expect(t.hour, 15);
      expect(t.day, 21);
      expect(t.isUtc, isTrue); // DST'siz freym belgisi, haqiqiy UTC emas
    });

    test('kun chegarasidan o\'tadi', () {
      final utc = DateTime.utc(2026, 10, 21, 20, 30);
      final t = tashkentWallClock(utc);
      expect(t.day, 22);
      expect(t.hour, 1);
    });
  });

  group('remainingUntil', () {
    test('qolgan vaqtni Toshkent wall-clock bo\'yicha hisoblaydi', () {
      final now = DateTime.utc(2026, 10, 21, 10, 0); // Toshkentda 15:00
      final left = remainingUntil('2026-10-21T15:30:00', nowInstant: now);
      expect(left, const Duration(minutes: 30));
    });

    test('o\'tib ketgan vaqt uchun manfiy', () {
      final now = DateTime.utc(2026, 10, 21, 10, 0);
      final left = remainingUntil('2026-10-21T14:00:00', nowInstant: now);
      expect(left!.isNegative, isTrue);
    });

    test('null kirish uchun null', () {
      expect(remainingUntil(null), isNull);
    });

    test('DST chegarasini kesib o\'tganda ham devor-soat farqini beradi', () {
      // Toshkentda 2026-03-07 15:00
      final now = DateTime.utc(2026, 3, 7, 10, 0);
      final left = remainingUntil('2026-03-08T15:00:00', nowInstant: now);
      expect(left, const Duration(hours: 24));
    });
  });

  group('parseList', () {
    test('ro\'yxat bo\'lmasa bo\'sh', () {
      expect(parseList<int>(null, parseIntField), isEmpty);
      expect(parseList<int>('x', parseIntField), isEmpty);
      expect(parseList<int>({'a': 1}, parseIntField), isEmpty);
    });

    test('null qaytargan elementlar tashlanadi, tartib saqlanadi', () {
      expect(parseList<int>([1, 'x', null, 3], parseIntField), [1, 3]);
    });
  });
}
