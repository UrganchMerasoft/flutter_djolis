import 'package:flutter_djolis/core/bank_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BankResult.fromResponse - success', () {
    test('parses a successful /new-ipak response', () {
      final r = BankResult.fromResponse(200, {
        'ok': 1,
        'd': {
          'success': 1,
          'request_id': 1786165908131,
          'transfer_id': '927d3e5d-d103-46e2-bdb0-dddf9c430730',
          'code': 0,
          'message': '',
          'reason': null,
        }
      });

      expect(r.success, isTrue);
      expect(r.transferId, '927d3e5d-d103-46e2-bdb0-dddf9c430730');
      expect(r.requestId, 1786165908131);
      expect(r.code, 0);
      expect(r.reason, isNull);
      expect(r.message, '');
    });

    test('treats success:true from /new-ipak-get as success', () {
      final r = BankResult.fromResponse(200, {
        'ok': 1,
        'd': {'success': true, 'code': 0, 'message': '', 'reason': null}
      });

      expect(r.success, isTrue);
    });
  });

  group('BankResult.fromResponse - bank refused on HTTP 200', () {
    test('reads message, code and reason out of d', () {
      final r = BankResult.fromResponse(200, {
        'ok': 1,
        'd': {
          'success': 0,
          'request_id': 1786165908131,
          'code': 205,
          'message': 'Недостаточно средств',
          'reason': 'bank_declined',
        }
      });

      expect(r.success, isFalse);
      expect(r.message, 'Недостаточно средств');
      expect(r.code, 205);
      expect(r.reason, 'bank_declined');
      expect(r.transferId, isNull);
      expect(r.canRetry, isTrue);
    });

    test('treats success:false from /new-ipak-get as a failure', () {
      final r = BankResult.fromResponse(200, {
        'ok': 1,
        'd': {
          'success': false,
          'code': null,
          'message': 'Платёж не выполнен. Попробуйте позже',
          'reason': 'bank_unavailable',
        }
      });

      expect(r.success, isFalse);
      expect(r.message, 'Платёж не выполнен. Попробуйте позже');
      expect(r.code, isNull);
      expect(r.reason, 'bank_unavailable');
    });
  });

  group('BankResult.fromResponse - HTTP 500', () {
    test('reads the top level message, code and reason', () {
      final r = BankResult.fromResponse(500, {
        'ok': 0,
        'e': {'stack': 'Error: connect ECONNREFUSED'},
        'code': 205,
        'message': 'Недостаточно средств',
        'reason': 'bank_declined',
      });

      expect(r.success, isFalse);
      expect(r.message, 'Недостаточно средств');
      expect(r.code, 205);
      expect(r.reason, 'bank_declined');
    });

    test('handles a null code', () {
      final r = BankResult.fromResponse(500, {
        'ok': 0,
        'e': {},
        'code': null,
        'message': 'Нет связи с банком. Попробуйте позже',
        'reason': 'bank_unavailable',
      });

      expect(r.success, isFalse);
      expect(r.code, isNull);
      expect(r.message, 'Нет связи с банком. Попробуйте позже');
    });

    test('never exposes the debug payload e', () {
      final r = BankResult.fromResponse(500, {
        'ok': 0,
        'e': {'config': {'data': '{"pan":"8600123456789012"}'}},
        'code': null,
        'message': 'Нет связи с банком. Попробуйте позже',
        'reason': 'bank_unavailable',
      });

      expect(r.toString().contains('8600'), isFalse);
      expect(r.message.contains('8600'), isFalse);
    });
  });

  group('BankResult.fromResponse - defensive cases', () {
    test('falls back when the body is not a map at all', () {
      final r = BankResult.fromResponse(200, 'not json');

      expect(r.success, isFalse);
      expect(r.message, isEmpty);
      expect(r.reason, isNull);
      expect(r.canRetry, isTrue);
    });

    test('falls back when HTTP 200 carries ok:0', () {
      final r = BankResult.fromResponse(200, {
        'ok': 0,
        'message': 'Клиент не найден',
        'reason': 'client_not_found',
      });

      expect(r.success, isFalse);
      expect(r.reason, 'client_not_found');
      expect(r.message, 'Клиент не найден');
    });

    test('falls back when d is missing on an ok:1 body', () {
      final r = BankResult.fromResponse(200, {'ok': 1});

      expect(r.success, isFalse);
      expect(r.message, isEmpty);
    });

    test('accepts a string code without throwing', () {
      final r = BankResult.fromResponse(500, {
        'ok': 0,
        'code': 'E404',
        'message': 'Карта не найдена',
        'reason': 'server_error',
      });

      expect(r.code, 'E404');
      expect(r.codeAsInt, isNull);
      expect(r.success, isFalse);
    });

    test('exposes an int code through codeAsInt', () {
      final r = BankResult.fromResponse(500, {
        'ok': 0,
        'code': 205,
        'message': 'Недостаточно средств',
        'reason': 'bank_declined',
      });

      expect(r.codeAsInt, 205);
    });

    test('masks a card number that arrives inside the bank message', () {
      final r = BankResult.fromResponse(500, {
        'ok': 0,
        'code': null,
        'message': 'Карта 8600123456789012 заблокирована',
        'reason': 'bank_declined',
      });

      expect(r.message, 'Карта **** **** **** 9012 заблокирована');
    });
  });

  group('BankResult.canRetry', () {
    test('forbids retry when the money was taken but not saved', () {
      final r = BankResult.fromResponse(500, {
        'ok': 0,
        'code': null,
        'message': 'Платёж прошёл, но не сохранён в базе. Обратитесь в поддержку',
        'reason': 'paid_not_saved',
      });

      expect(r.canRetry, isFalse);
      expect(r.isPaidNotSaved, isTrue);
    });

    test('forbids retry when the client is unknown', () {
      final r = BankResult.fromResponse(500, {
        'ok': 0,
        'code': null,
        'message': 'Клиент не найден',
        'reason': 'client_not_found',
      });

      expect(r.canRetry, isFalse);
      expect(r.isPaidNotSaved, isFalse);
    });

    test('allows retry when the bank is unavailable', () {
      final r = BankResult.fromResponse(500, {
        'ok': 0,
        'code': null,
        'message': 'Нет связи с банком. Попробуйте позже',
        'reason': 'bank_unavailable',
      });

      expect(r.canRetry, isTrue);
    });

    test('allows retry when reason is missing, e.g. an older server build', () {
      final r = BankResult.fromResponse(500, {
        'ok': 0,
        'code': null,
        'message': 'Не удалось выполнить платёж',
      });

      expect(r.reason, isNull);
      expect(r.canRetry, isTrue);
      expect(r.isPaidNotSaved, isFalse);
    });

    test('allows retry on an unknown future reason', () {
      final r = BankResult.fromResponse(500, {
        'ok': 0,
        'code': null,
        'message': 'Что-то новое',
        'reason': 'some_future_reason',
      });

      expect(r.canRetry, isTrue);
    });
  });

  group('BankResult.fromHttp', () {
    test('decodes a valid json body', () {
      final r = BankResult.fromHttp(200,
          '{"ok":1,"d":{"success":0,"code":205,"message":"Недостаточно средств","reason":"bank_declined"}}');

      expect(r.success, isFalse);
      expect(r.message, 'Недостаточно средств');
      expect(r.reason, 'bank_declined');
    });

    test('falls back when the body is not valid json', () {
      final r = BankResult.fromHttp(502, '<html>502 Bad Gateway</html>');

      expect(r.success, isFalse);
      expect(r.message, isEmpty);
      expect(r.reason, isNull);
      expect(r.canRetry, isTrue);
    });

    test('falls back on an empty body', () {
      final r = BankResult.fromHttp(500, '');

      expect(r.success, isFalse);
      expect(r.message, isEmpty);
    });

    test('never leaks the raw body into the message', () {
      final r = BankResult.fromHttp(500, '{"pan":"8600123456789012" broken');

      expect(r.message.contains('8600'), isFalse);
    });
  });

  group('BankResult.toString', () {
    test('contains only whitelisted diagnostic fields', () {
      final r = BankResult.fromResponse(200, {
        'ok': 1,
        'd': {
          'success': 0,
          'request_id': 1786165908131,
          'transfer_id': '927d3e5d',
          'code': 205,
          'message': 'Недостаточно средств',
          'reason': 'bank_declined',
        }
      });

      final s = r.toString();
      expect(s.contains('bank_declined'), isTrue);
      expect(s.contains('205'), isTrue);
      expect(s.contains('Недостаточно'), isFalse,
          reason: 'the bank message is user text, not a diagnostic field');
    });
  });
}
