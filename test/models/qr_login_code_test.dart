import 'package:flutter_djolis/core/api_config.dart';
import 'package:flutter_djolis/models/qr_login_code.dart';
import 'package:flutter_test/flutter_test.dart';

const _token = 'Zk3vR8pQx1LmT7cY2uN9aw';

(QrLoginCode?, QrLoginProblem?) parse(String raw, {String tenant = 'djolis'}) =>
    QrLoginCode.parse(raw, expectedTenant: tenant);

void main() {
  group('to\'g\'ri kod', () {
    test('§4.1.2 dagi misol o\'qiladi', () {
      final (code, problem) = parse('INWENSLOGIN:djolis:$_token');

      expect(problem, isNull);
      expect(code!.tenant, 'djolis');
      expect(code.token, _token);
      // Serverga **skanerlangan matn o'zgarishsiz** ketadi.
      expect(code.raw, 'INWENSLOGIN:djolis:$_token');
    });

    test('atrofidagi bo\'shliqlar tozalanadi', () {
      final (code, _) = parse('  INWENSLOGIN:djolis:$_token \n');

      expect(code, isNotNull);
      expect(code!.raw, 'INWENSLOGIN:djolis:$_token');
    });

    test('tokenda `_` va `-` bo\'lishi mumkin', () {
      final (code, problem) = parse('INWENSLOGIN:djolis:Ab-1_cD2eF3gH4iJ5kL6mN');

      expect(problem, isNull);
      expect(code!.token.length, 22);
    });
  });

  group('rad etiladi', () {
    test('to\'lov kodi alohida ajratiladi (§9.6)', () {
      // Ikkala QR ham shu ilovada uchraydi: umumiy «kirish kodi emas»
      // matni mijozni chalg'itardi.
      final (code, problem) = parse('INWENSPAY:djolis:Vb3xg0yS1QXJ2e1cH8m9zA');

      expect(code, isNull);
      expect(problem, QrLoginProblem.paymentCode);
    });

    test('boshqa kompaniya — so\'rov qilinmaydi', () {
      final (code, problem) = parse('INWENSLOGIN:mois:$_token');

      expect(code, isNull);
      expect(problem, QrLoginProblem.otherTenant);
    });

    test('birodar brend kodi (men) — ApiConfig.tenantUz kutilganda rad etiladi',
        () {
      final (code, problem) = QrLoginCode.parse('INWENSLOGIN:men:$_token',
          expectedTenant: ApiConfig.tenantUz);

      expect(code, isNull);
      expect(problem, QrLoginProblem.otherTenant);
    });

    test('begona matn', () {
      for (final raw in ['', 'salom', 'https://djolis.com', 'INWENSLOGIN']) {
        final (code, problem) = parse(raw);
        expect(code, isNull, reason: raw);
        expect(problem, QrLoginProblem.notALoginCode, reason: raw);
      }
    });

    test('tenantsiz yoki tokensiz', () {
      expect(parse('INWENSLOGIN::$_token').$2, QrLoginProblem.notALoginCode);
      expect(parse('INWENSLOGIN:djolis:').$2, QrLoginProblem.notALoginCode);
      expect(parse('INWENSLOGIN:djolis').$2, QrLoginProblem.notALoginCode);
    });

    test('token uzunligi 22 emas', () {
      expect(parse('INWENSLOGIN:djolis:qisqa').$2, QrLoginProblem.notALoginCode);
      expect(parse('INWENSLOGIN:djolis:${'a' * 23}').$2,
          QrLoginProblem.notALoginCode);
    });

    test('tokenda yaroqsiz belgi', () {
      // `+` va `/` ro'yxatda yo'q (§4.1.2): `A–Z a–z 0–9 _ -`.
      expect(parse('INWENSLOGIN:djolis:Zk3vR8pQx1LmT7cY2uN9a+').$2,
          QrLoginProblem.notALoginCode);
    });

    test('300 belgidan uzun matn serverga bormaydi', () {
      // Server uni `400` bilan rad etardi.
      final long = 'INWENSLOGIN:djolis:${'a' * 400}';

      expect(parse(long).$2, QrLoginProblem.notALoginCode);
    });
  });
}
