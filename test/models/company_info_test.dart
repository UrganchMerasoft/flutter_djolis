import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_djolis/models/company_info.dart';
import 'package:flutter_djolis/models/token_response.dart';

void main() {
  group('CompanyInfo', () {
    test('men serverining haqiqiy javobini o\'qiydi', () {
      const body = '''
      {"name":"Djolisman","phone":null,"phone2":null,"telegram":null,"instagram":null,
       "email":null,"website":null,"address":"Toshkent shahar drujba","workingHours":null,
       "tin":null,"bankName":null,"bankAccount":null,"bankMfo":null,"logoUrl":null,
       "loginMethods":["PASSWORD"]}
      ''';
      final c = CompanyInfo.fromJson(jsonDecode(body) as Map<String, dynamic>);

      expect(c.name, 'Djolisman');
      expect(c.address, 'Toshkent shahar drujba');
      expect(c.phone, isNull);
      expect(c.loginMethods, ['PASSWORD']);
      expect(c.hasPasswordLogin, isTrue);
      expect(c.hasSmsLogin, isFalse);
    });

    test('loginMethods bo\'sh bo\'lsa ikkala usul ham yo\'q', () {
      final c = CompanyInfo.fromJson({'name': 'X', 'loginMethods': <String>[]});
      expect(c.hasPasswordLogin, isFalse);
      expect(c.hasSmsLogin, isFalse);
    });

    test('loginMethods yo\'q bo\'lsa PASSWORD deb hisoblanadi', () {
      final c = CompanyInfo.fromJson({'name': 'X'});
      expect(c.hasPasswordLogin, isTrue);
    });

    test('noto\'g\'ri turdagi maydon exception tashlamaydi, null bo\'ladi', () {
      // Har bir satr maydoniga satr bo'lmagan qiymat beriladi.
      final c = CompanyInfo.fromJson({
        'name': 123,
        'phone': ['998901234567'],
        'phone2': {'a': 1},
        'telegram': true,
        'instagram': 1.5,
        'email': 7,
        'website': false,
        'address': 42,
        'workingHours': [],
        'tin': 305000000,
        'bankName': {},
        'bankAccount': 20208000,
        'bankMfo': 123,
        'logoUrl': 0,
        'loginMethods': ['PASSWORD'],
      });

      expect(c.name, isNull);
      expect(c.phone, isNull);
      expect(c.phone2, isNull);
      expect(c.telegram, isNull);
      expect(c.instagram, isNull);
      expect(c.email, isNull);
      expect(c.website, isNull);
      expect(c.address, isNull);
      expect(c.workingHours, isNull);
      expect(c.tin, isNull);
      expect(c.bankName, isNull);
      expect(c.bankAccount, isNull);
      expect(c.bankMfo, isNull);
      expect(c.logoUrl, isNull);
      expect(c.hasBankDetails, isFalse);
    });

    test('loginMethods ichidagi satr bo\'lmagan elementlar tashlab yuboriladi', () {
      final c = CompanyInfo.fromJson({
        'loginMethods': ['SMS', 5, null, true, ['PASSWORD'], 'PASSWORD'],
      });
      expect(c.loginMethods, ['SMS', 'PASSWORD']);
      expect(c.hasSmsLogin, isTrue);
      expect(c.hasPasswordLogin, isTrue);
    });

    test('haqiqiy bo\'sh loginMethods bo\'sh qoladi — e-shop o\'chirilgan', () {
      final c = CompanyInfo.fromJson({'loginMethods': []});
      expect(c.loginMethods, isEmpty);
      expect(c.hasPasswordLogin, isFalse);
      expect(c.hasSmsLogin, isFalse);
    });

    test('bo\'sh emas, lekin yaroqli satr bermaydigan loginMethods PASSWORD ga tushadi', () {
      final c = CompanyInfo.fromJson({
        'loginMethods': [1, 2, null],
      });
      expect(c.loginMethods, ['PASSWORD']);
      expect(c.hasPasswordLogin, isTrue);
    });

    test('loginMethods ro\'yxat emas yoki null bo\'lsa PASSWORD deb hisoblanadi', () {
      expect(CompanyInfo.fromJson({'loginMethods': null}).loginMethods, ['PASSWORD']);
      expect(CompanyInfo.fromJson({'loginMethods': 'SMS'}).loginMethods, ['PASSWORD']);
      expect(CompanyInfo.fromJson({'loginMethods': {'a': 1}}).loginMethods, ['PASSWORD']);
    });

    test('bo\'sh JSON ham exception tashlamaydi', () {
      final c = CompanyInfo.fromJson(<String, dynamic>{});
      expect(c.name, isNull);
      expect(c.loginMethods, ['PASSWORD']);
    });

    test('bo\'sh va faqat bo\'shliqdan iborat satrlar null bo\'ladi — qatorlar yashirinadi', () {
      final c = CompanyInfo.fromJson({
        'name': '',
        'phone': '',
        'phone2': '   ',
        'telegram': '\t',
        'instagram': '',
        'email': ' ',
        'website': '',
        'address': '\n',
        'workingHours': '',
        'tin': ' ',
        'bankName': '',
        'bankAccount': '',
        'bankMfo': ' ',
        'logoUrl': '',
        'loginMethods': ['PASSWORD'],
      });

      expect(c.name, isNull);
      expect(c.phone, isNull);
      expect(c.phone2, isNull);
      expect(c.telegram, isNull);
      expect(c.instagram, isNull);
      expect(c.email, isNull);
      expect(c.website, isNull);
      expect(c.address, isNull);
      expect(c.workingHours, isNull);
      expect(c.tin, isNull);
      expect(c.bankName, isNull);
      expect(c.bankAccount, isNull);
      expect(c.bankMfo, isNull);
      expect(c.logoUrl, isNull);
      expect(c.hasBankDetails, isFalse);
    });

    test('qiymatlarning atrofidagi bo\'shliqlar olib tashlanadi', () {
      final c = CompanyInfo.fromJson({
        'phone': ' +998712000000 ',
        'address': '\tToshkent\n',
        'bankAccount': ' 20208000 ',
      });
      expect(c.phone, '+998712000000');
      expect(c.address, 'Toshkent');
      expect(c.bankAccount, '20208000');
      expect(c.hasBankDetails, isTrue);
    });

    group('kirish usullari (login ekrani qoidasi)', () {
      CompanyInfo withMethods(List<Object?> methods) =>
          CompanyInfo.fromJson({'loginMethods': methods});

      test('[] — e-shop o\'chirilgan, hech qanday forma yo\'q', () {
        final c = withMethods([]);
        expect(c.isShopOff, isTrue);
        expect(c.showsPasswordForm, isFalse);
      });

      test('[PASSWORD] — parol formasi', () {
        final c = withMethods(['PASSWORD']);
        expect(c.isShopOff, isFalse);
        expect(c.showsPasswordForm, isTrue);
      });

      test('[SMS] — parol formasi yo\'q', () {
        final c = withMethods(['SMS']);
        expect(c.isShopOff, isFalse);
        expect(c.showsPasswordForm, isFalse);
        expect(c.hasSmsLogin, isTrue);
      });

      test('[PASSWORD, SMS] — ikkalasi ham', () {
        final c = withMethods(['PASSWORD', 'SMS']);
        expect(c.isShopOff, isFalse);
        expect(c.showsPasswordForm, isTrue);
        expect(c.hasSmsLogin, isTrue);
      });

      test('[EMAIL] — tanilmagan usul: do\'kon yopiq emas, parol formasi ko\'rsatiladi', () {
        final c = withMethods(['EMAIL']);
        // Parse sodiq qoladi: ro'yxat o'zgartirilmaydi.
        expect(c.loginMethods, ['EMAIL']);
        expect(c.hasPasswordLogin, isFalse);
        expect(c.hasSmsLogin, isFalse);
        expect(c.isShopOff, isFalse);
        expect(c.showsPasswordForm, isTrue);
      });

      test('[""] — bo\'sh satr ham tanilmagan usul, forma bor', () {
        final c = withMethods(['']);
        expect(c.isShopOff, isFalse);
        expect(c.showsPasswordForm, isTrue);
      });
    });
  });

  group('TokenResponse', () {
    test('login javobini o\'qiydi', () {
      const body = '''
      {"accessToken":"a.b.c","tokenType":"Bearer","refreshToken":"r1",
       "accessExpiresInMinutes":15,"refreshExpiresAt":"2026-11-13T10:15:00",
       "customerId":4410,"customerName":"Clinic A"}
      ''';
      final t = TokenResponse.fromJson(jsonDecode(body) as Map<String, dynamic>);

      expect(t.accessToken, 'a.b.c');
      expect(t.refreshToken, 'r1');
      expect(t.accessExpiresInMinutes, 15);
      expect(t.customerId, 4410);
      expect(t.customerName, 'Clinic A');
      expect(t.refreshExpiresAt!.year, 2026);
    });

    test('accessExpiresInMinutes yo\'q bo\'lsa 15 ga tushadi', () {
      final t = TokenResponse.fromJson({'accessToken': 'a', 'refreshToken': 'r'});
      expect(t.accessExpiresInMinutes, 15);
    });

    test('accessExpiresInMinutes kompaniya sozlamasidan o\'qiladi', () {
      final t = TokenResponse.fromJson({
        'accessToken': 'a',
        'refreshToken': 'r',
        'accessExpiresInMinutes': 60,
      });
      expect(t.accessExpiresInMinutes, 60);
    });

    test('refreshExpiresAt devor-soat qoidasiga amal qiladi', () {
      final t = TokenResponse.fromJson({
        'accessToken': 'a',
        'refreshToken': 'r',
        'refreshExpiresAt': '2026-11-13T10:15:00',
      });
      // Maydonlar o'zgarmaydi: zona konvertatsiyasi yo'q.
      expect(t.refreshExpiresAt, DateTime.utc(2026, 11, 13, 10, 15));
    });

    test('noto\'g\'ri turdagi maydon exception tashlamaydi', () {
      final t = TokenResponse.fromJson({
        'accessToken': 5,
        'refreshToken': ['r'],
        'accessExpiresInMinutes': '15',
        'refreshExpiresAt': 20261113,
        'customerId': '4410',
        'customerName': 7,
      });

      expect(t.accessToken, '');
      expect(t.refreshToken, '');
      expect(t.accessExpiresInMinutes, 15);
      expect(t.refreshExpiresAt, isNull);
      expect(t.customerId, isNull);
      expect(t.customerName, isNull);
    });

    test('cheksiz son (1e999) exception tashlamaydi', () {
      // jsonDecode `1e999` ni Infinity qilib beradi; `Infinity.toInt()` esa
      // UnsupportedError tashlaydi.
      final t = TokenResponse.fromJson(jsonDecode(
        '{"accessToken":"a","refreshToken":"r",'
        '"accessExpiresInMinutes":1e999,"customerId":1e999}',
      ) as Map<String, dynamic>);

      expect(t.accessExpiresInMinutes, 15);
      expect(t.customerId, isNull);
    });

    test('isUsable: to\'liq javob yaroqli', () {
      final t = TokenResponse.fromJson({'accessToken': 'a', 'refreshToken': 'r'});
      expect(t.isUsable, isTrue);
    });

    test('isUsable: refreshToken bo\'sh yoki yo\'q bo\'lsa yaroqsiz', () {
      expect(
        TokenResponse.fromJson({'accessToken': 'a', 'refreshToken': ''}).isUsable,
        isFalse,
      );
      expect(TokenResponse.fromJson({'accessToken': 'a'}).isUsable, isFalse);
      // Noto'g'ri turdagi refreshToken ham bo'sh satrga tushadi.
      expect(
        TokenResponse.fromJson({'accessToken': 'a', 'refreshToken': 5}).isUsable,
        isFalse,
      );
    });

    test('isUsable: accessToken bo\'sh yoki yo\'q bo\'lsa yaroqsiz', () {
      expect(
        TokenResponse.fromJson({'accessToken': '', 'refreshToken': 'r'}).isUsable,
        isFalse,
      );
      expect(TokenResponse.fromJson({'refreshToken': 'r'}).isUsable, isFalse);
      expect(
        TokenResponse.fromJson({'accessToken': 5, 'refreshToken': 'r'}).isUsable,
        isFalse,
      );
    });

    test('customerId: butun bo\'lmagan yoki haddan katta son jimgina noto\'g\'ri id bermaydi', () {
      TokenResponse parse(String id) => TokenResponse.fromJson(jsonDecode(
            '{"accessToken":"a","refreshToken":"r","customerId":$id}',
          ) as Map<String, dynamic>);

      expect(parse('1.5').customerId, isNull); // 1 emas
      expect(parse('4410.25').customerId, isNull);
      expect(parse('1e300').customerId, isNull); // int64 max emas
      expect(parse('-1e300').customerId, isNull);
      expect(parse('9007199254740993').customerId, isNull); // 2^53 dan katta
      expect(parse('0').customerId, isNull);
      expect(parse('-5').customerId, isNull);
      expect(parse('"4410"').customerId, isNull);
      expect(parse('null').customerId, isNull);
    });

    test('customerId: oddiy va "butun" kasr qiymatlar o\'qiladi', () {
      TokenResponse parse(String id) => TokenResponse.fromJson(jsonDecode(
            '{"accessToken":"a","refreshToken":"r","customerId":$id}',
          ) as Map<String, dynamic>);

      expect(parse('1').customerId, 1);
      expect(parse('4410').customerId, 4410);
      expect(parse('4410.0').customerId, 4410);
      expect(parse('4.41e3').customerId, 4410);
      expect(parse('9007199254740991').customerId, 9007199254740991);
    });

    test('kasr ko\'rinishidagi butun son (15.0) o\'qiladi', () {
      final t = TokenResponse.fromJson(jsonDecode(
        '{"accessToken":"a","refreshToken":"r",'
        '"accessExpiresInMinutes":15.0,"customerId":4410.0}',
      ) as Map<String, dynamic>);

      expect(t.accessExpiresInMinutes, 15);
      expect(t.customerId, 4410);
    });
  });
}
