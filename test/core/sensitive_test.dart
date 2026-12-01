import 'package:flutter_djolis/core/safe_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('maskSensitive', () {
    test('masks a bare 16 digit card number', () {
      expect(maskSensitive('pan 8600123456789012 rad etildi'),
          'pan **** **** **** 9012 rad etildi');
    });

    test('masks a card number written with spaces', () {
      expect(maskSensitive('8600 1234 5678 9012'), '**** **** **** 9012');
    });

    test('masks a card number written with dashes', () {
      expect(maskSensitive('8600-1234-5678-9012'), '**** **** **** 9012');
    });

    test('masks a 19 digit pan', () {
      expect(maskSensitive('9860123456789012345'), '**** **** **** 2345');
    });

    test('leaves a 13 digit request_id untouched', () {
      expect(maskSensitive('request_id 1786165908131'),
          'request_id 1786165908131');
    });

    test('leaves an ordinary payment amount untouched', () {
      expect(maskSensitive('summa 1500000'), 'summa 1500000');
    });

    test('strips an http url with ip and port', () {
      expect(
        maskSensitive('xato: http://176.96.241.199:3199/api-djolis/new-ipak'),
        'xato: [url]',
      );
    });

    test('strips a bare host:port without scheme', () {
      expect(maskSensitive('SocketException to 212.109.199.213:3143'),
          'SocketException to [url]');
    });

    test('masks a bearer token', () {
      expect(maskSensitive('Authorization: Bearer abc.def.ghi'),
          'Authorization: Bearer [redacted]');
    });

    test('leaves an ordinary russian bank message intact', () {
      expect(maskSensitive('Недостаточно средств'), 'Недостаточно средств');
    });

    test('returns empty string unchanged', () {
      expect(maskSensitive(''), '');
    });
  });

  group('maskPan', () {
    test('keeps only the last four digits', () {
      expect(maskPan('8600123456789012'), '**** **** **** 9012');
    });

    test('does not crash on a short or empty value', () {
      expect(maskPan('123'), '****');
      expect(maskPan(''), '****');
    });
  });
}
