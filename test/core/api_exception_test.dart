import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_djolis/core/api_exception.dart';

void main() {
  group('ApiException.fromResponse', () {
    test('biznes xatosini businessRule va qo\'shimcha maydonlar bilan o\'qiydi', () {
      const body = '''
      { "status": 409, "errorCode": "DOC_BUSINESS_VIOLATION",
        "businessRule": "CREDIT_LIMIT_EXCEEDED",
        "message": "Mijozning kredit limiti oshib ketadi.",
        "detail": "tech text",
        "creditLimit": 1000.00, "availableLimit": 72.00, "currencyId": "USD" }
      ''';
      final e = ApiException.fromResponse(409, body);

      expect(e.status, 409);
      expect(e.businessRule, 'CREDIT_LIMIT_EXCEEDED');
      expect(e.message, 'Mijozning kredit limiti oshib ketadi.');
      expect(e.extra['creditLimit'], 1000.0);
      expect(e.extra['currencyId'], 'USD');
      expect(e.violations, isEmpty);
    });

    test('validatsiya xatosidan maydon nomlarini oladi, matnini olmaydi', () {
      const body = '''
      { "status": 400, "errorCode": "VALIDATION_FAILED",
        "violations": [ { "field": "phone", "message": "must not be blank" } ],
        "message": "Kiritilgan ma'lumotlarda xatolik bor - maydonlarni tekshiring." }
      ''';
      final e = ApiException.fromResponse(400, body);

      expect(e.errorCode, 'VALIDATION_FAILED');
      expect(e.violations, ['phone']);
      expect(e.message, contains('maydonlarni tekshiring'));
    });

    test('faqat detail bo\'lgan auth xatosida detail foydalanuvchiga chiqmaydi', () {
      const body = '''
      { "status": 401, "errorCode": "AUTHENTICATION_ERROR",
        "detail": "Login yoki parol noto'g'ri" }
      ''';
      final e = ApiException.fromResponse(401, body);

      expect(e.message, isNot(contains('Login yoki parol')));
      expect(e.message, isNotEmpty);
      expect(e.detail, "Login yoki parol noto'g'ri");
    });

    test('500 javobidagi detail foydalanuvchiga chiqmaydi', () {
      final e = ApiException.fromResponse(
          500, '{"detail": "java.lang.NullPointerException at X"}');
      expect(e.message, isNot(contains('NullPointer')));
      expect(e.message, isNotEmpty);
      expect(e.detail, contains('NullPointer')); // log uchun saqlanadi
    });

    test('bo\'sh message detail bilan almashtirilmaydi', () {
      final e = ApiException.fromResponse(409, '{"message": "  ", "detail": "tech"}');
      expect(e.message, isNot('tech'));
    });

    test('violations dagi takror va bo\'sh maydon nomlari tashlanadi', () {
      const body = '''
      { "errorCode": "VALIDATION_FAILED", "message": "x",
        "violations": [ {"field": "phone"}, {"field": "phone"}, {"field": ""},
                        {"field": "name"} ] }
      ''';
      final e = ApiException.fromResponse(400, body);

      expect(e.violations, ['phone', 'name']);
    });

    test('isValidation faqat VALIDATION_FAILED uchun', () {
      final v = ApiException.fromResponse(
          400, '{"errorCode": "VALIDATION_FAILED", "message": "x"}');
      final o = ApiException.fromResponse(
          409, '{"errorCode": "DOC_BUSINESS_VIOLATION", "message": "x"}');

      expect(v.isValidation, isTrue);
      expect(o.isValidation, isFalse);
    });

    test('toString message va violations ni ham o\'z ichiga oladi', () {
      final e = ApiException.fromResponse(400,
          '{"errorCode": "VALIDATION_FAILED", "message": "Maydonlarni tekshiring", "violations": [{"field": "phone"}]}');
      final text = e.toString();

      expect(text, contains('Maydonlarni tekshiring'));
      expect(text, contains('phone'));
      expect(text, contains('400'));
    });

    test('hech qanday chiqindi tanada exception tashlamaydi', () {
      const junk = <String>[
        '',
        'not json',
        'null',
        '"str"',
        '[1,2]',
        '42',
        'true',
        '{',
        '{"violations":"x"}',
        '{"violations":[null,{"field":null},{"field":5}]}',
        '{"message": 1, "detail": 2, "errorCode": 3, "businessRule": 4}',
      ];
      for (final body in junk) {
        final e = ApiException.fromResponse(418, body);
        expect(e, isA<ApiException>(), reason: body);
        expect(e.status, 418, reason: body);
        expect(e.message, isNotEmpty, reason: body);
      }
    });

    test('404 va 5xx uchun aniq zahira matn', () {
      expect(ApiException.fromResponse(404, '').message, 'Topilmadi');
      expect(ApiException.fromResponse(500, '').message,
          'Server vaqtincha javob bermayapti');
      expect(ApiException.fromResponse(503, '{}').message,
          'Server vaqtincha javob bermayapti');
    });

    test('errorCode siz 429 ham rate-limit hisoblanadi', () {
      final e = ApiException.fromResponse(429, '{"message": "Kuting"}');

      expect(e.errorCode, isNull);
      expect(e.isRateLimited, isTrue);
    });

    test('JSON bo\'lmagan javob uchun ham xato obyekti qaytaradi', () {
      final e = ApiException.fromResponse(502, '<html>Bad Gateway</html>');

      expect(e.status, 502);
      expect(e.message, isNotEmpty);
      expect(e.businessRule, isNull);
    });

    test('maydon turi noto\'g\'ri bo\'lsa ham exception tashlamaydi', () {
      final e = ApiException.fromResponse(409, '{"message": 123, "businessRule": true}');
      expect(e.status, 409);
      expect(e.message, isNotEmpty);
      expect(e.businessRule, isNull);
    });

    test('detail soni bo\'lsa status bo\'yicha zahira matn ishlatiladi', () {
      final e = ApiException.fromResponse(500, '{"detail": 42}');
      expect(e.message, isNotEmpty);
    });

    test('turi noto\'g\'ri maydon bo\'lsa ham extra noma\'lum kalitlarni yig\'adi', () {
      const body = '''
      { "status": 409, "message": 123, "errorCode": 7, "businessRule": true,
        "detail": ["x"], "creditLimit": 1000.00, "availableLimit": 72.00,
        "currencyId": "USD" }
      ''';
      final e = ApiException.fromResponse(409, body);

      expect(e.errorCode, isNull);
      expect(e.detail, isNull);
      expect(e.extra['creditLimit'], 1000.0);
      expect(e.extra['availableLimit'], 72.0);
      expect(e.extra['currencyId'], 'USD');
      expect(e.extra.containsKey('message'), isFalse);
      expect(e.extra.containsKey('businessRule'), isFalse);
    });

    test('ESHOP_UNKNOWN_TENANT ESHOP_DISABLED dan ajratiladi (N17)', () {
      const body = '{ "status": 400, "errorCode": "ESHOP_UNKNOWN_TENANT", '
          '"message": "Bunday kompaniya topilmadi.", "tenantId": "mens" }';
      final e = ApiException.fromResponse(400, body);

      expect(e.isUnknownTenant, isTrue);
      expect(e.isEshopDisabled, isFalse);
      expect(e.extra['tenantId'], 'mens');
    });

    test('ESHOP_DISABLED ni aniqlaydi', () {
      const body = '{ "status": 403, "errorCode": "ESHOP_DISABLED", "message": "Eshop o\'chirilgan" }';
      final e = ApiException.fromResponse(403, body);

      expect(e.isEshopDisabled, isTrue);
      expect(e.isAppVersionUnsupported, isFalse);
    });

    test('APP_VERSION_UNSUPPORTED ni aniqlaydi va minVersion ni beradi', () {
      const body = '''
      { "status": 426, "errorCode": "APP_VERSION_UNSUPPORTED",
        "message": "Ilovani yangilang", "minVersion": "2.1.0", "currentVersion": "1.0.5" }
      ''';
      final e = ApiException.fromResponse(426, body);

      expect(e.isAppVersionUnsupported, isTrue);
      expect(e.extra['minVersion'], '2.1.0');
    });

    test('RATE_LIMITED ni aniqlaydi', () {
      const body = '{ "status": 429, "errorCode": "RATE_LIMITED", "message": "Juda ko\'p urinish" }';
      final e = ApiException.fromResponse(429, body);

      expect(e.isRateLimited, isTrue);
    });

    test('keepDetail: false texnik matnni tashlaydi, qolganini saqlaydi', () {
      const body = '{"status":429,"errorCode":"RATE_LIMITED","message":"Juda ko\'p urinish",'
          '"detail":"password=S3cret","retryAfter":30}';
      final e = ApiException.fromResponse(429, body, keepDetail: false);

      expect(e.detail, isNull);
      expect(e.toString(), isNot(contains('S3cret')));
      expect(e.message, 'Juda ko\'p urinish');
      expect(e.errorCode, 'RATE_LIMITED');
      expect(e.extra['retryAfter'], 30);
    });

    test('keepDetail standart holatda matn saqlanadi', () {
      final e = ApiException.fromResponse(400, '{"detail":"tech"}');

      expect(e.detail, 'tech');
    });
  });

  group('ApiException.serverFault', () {
    test('503, umumiy matn, sabab faqat detail da', () {
      final e = ApiException.serverFault('Javob tanasi kutilganday emas');

      expect(e.status, 503);
      expect(e.message, 'Server vaqtincha javob bermayapti');
      expect(e.detail, 'Javob tanasi kutilganday emas');
      expect(e.errorCode, isNull);
      expect(e.violations, isEmpty);
    });

    test('detail JSON sifatida o\'qilmaydi: qo\'shtirnoq va qiya chiziq buzilmaydi', () {
      final e = ApiException.serverFault('x"y\\z{');

      expect(e.detail, 'x"y\\z{');
    });
  });

  group('aksiya xatolari', () {
    ApiException make(int status, String body) =>
        ApiException.fromResponse(status, body);

    test('isEndpointMissing: faqat kodsiz 404', () {
      expect(make(404, '').isEndpointMissing, isTrue);
      expect(
          make(404, '{"errorCode":"ESHOP_PROMOTION_NOT_AVAILABLE"}')
              .isEndpointMissing,
          isFalse);
      expect(make(404, '{"businessRule":"X"}').isEndpointMissing, isFalse);
      expect(make(409, '').isEndpointMissing, isFalse);
    });

    test('isPromotionNotAvailable', () {
      expect(
          make(404, '{"errorCode":"ESHOP_PROMOTION_NOT_AVAILABLE"}')
              .isPromotionNotAvailable,
          isTrue);
      expect(make(404, '').isPromotionNotAvailable, isFalse);
    });

    test('isPromotionGone: ENDED va NOT_FOR_CUSTOMER', () {
      expect(
          make(409, '{"businessRule":"ESHOP_PROMOTION_ENDED"}').isPromotionGone,
          isTrue);
      expect(
          make(409, '{"businessRule":"ESHOP_PROMOTION_NOT_FOR_CUSTOMER"}')
              .isPromotionGone,
          isTrue);
      expect(make(409, '{"businessRule":"ESHOP_NO_PRICE"}').isPromotionGone,
          isFalse);
    });
  });
}
