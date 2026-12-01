import 'package:flutter/services.dart';
import 'package:flutter_djolis/core/money_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

const _g = ' '; // guruh ajratgichi (NBSP)

TextEditingValue _v(String text, [int? offset]) => TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset ?? text.length),
    );

/// Bitta tahrirni formatterdan o'tkazadi.
TextEditingValue _edit(
  String text, {
  String old = '',
  int? offset,
  int? oldOffset,
}) =>
    const MoneyInputFormatter().formatEditUpdate(
      _v(old, oldOffset),
      _v(text, offset),
    );

String _text(String text, {String old = '', int? offset}) =>
    _edit(text, old: old, offset: offset).text;

void main() {
  group('ajratgichlar', () {
    test('ekranda chizilayotgan summa bilan bir xil', () {
      // Maydondagi matn `_formatMoney` chizgan summadan farq qilmasin:
      // mijoz bitta ekranda ikki xil ko'rinish ko'rmaydi.
      expect(NumberFormat.decimalPattern('ru').format(1000000),
          '1${moneyGroupSeparator}000${moneyGroupSeparator}000');
      expect(NumberFormat('#,##0.00', 'ru').format(96.08),
          '96${moneyDecimalSeparator}08');
    });
  });

  group('MoneyInputFormatter', () {
    test('mingliklar ajratiladi', () {
      expect(_text('1000000'), '1${_g}000${_g}000');
      expect(_text('50000'), '50${_g}000');
    });

    test('uch xonali son o\'zgarmaydi', () {
      expect(_text('500'), '500');
      expect(_text('7'), '7');
    });

    test('kasr qismi vergul bilan', () {
      expect(_text('96.08'), '96,08');
      expect(_text('96,08'), '96,08');
      expect(_text('1234.5'), '1${_g}234,5');
    });

    test('terish davom etayotganda oxirgi vergul qoladi', () {
      // «96,» dan keyin mijoz tiyin teradi — ajratgich olib tashlansa
      // maydon o'zini qaytarib yozib tashlagan bo'lardi.
      expect(_text('96.'), '96,');
    });

    test('ikkinchi ajratgich tashlanadi', () {
      expect(_text('96.0.8'), '96,08');
    });

    test('kasr ikki xonadan oshmaydi', () {
      expect(_text('96.0899'), '96,08');
    });

    test('boshidagi nollar tashlanadi, bittasi qoladi', () {
      expect(_text('05'), '5');
      expect(_text('000'), '0');
      expect(_text('0.5'), '0,5');
    });

    test('raqam bo\'lmagan belgilar tashlanadi', () {
      expect(_text('1a b2'), '12');
      expect(_text(''), '');
      expect(_text('abc'), '');
    });

    test('nol xonali kasr bilan — faqat butun son', () {
      const whole = MoneyInputFormatter(decimalDigits: 0);

      expect(whole.formatEditUpdate(_v(''), _v('1000.50')).text,
          '1${_g}000');
    });
  });

  group('kursor', () {
    test('oxiriga raqam terilsa — kursor oxirida', () {
      final result = _edit('1${_g}0005', old: '1${_g}000', offset: 6);

      expect(result.text, '10${_g}005');
      expect(result.selection.baseOffset, result.text.length);
    });

    test('o\'rtaga raqam terilsa — kursor o\'sha raqamdan keyin', () {
      // «1 000» ning birinchi belgisidan keyin «5»: «15 000». Kursor
      // terilgan raqamdan keyin turadi — ajratgich ustida emas.
      final result = _edit('15${_g}000', old: '1${_g}000', offset: 2);

      expect(result.text, '15${_g}000');
      expect(result.selection.baseOffset, 3);
    });

    test('ajratgich o\'chirilsa — oldidagi raqam o\'chadi', () {
      // Aks holda formatter ajratgichni darhol qaytarib qo'yadi va
      // «Backspace» hech narsa qilmayotganga o'xshaydi.
      final result = _edit(
        '1${_g}000000',
        old: '1${_g}000${_g}000',
        offset: 5,
      );

      expect(result.text, '100${_g}000');
      expect(result.selection.baseOffset, 4);
    });

    test('kursor ajratgich ustida qolmaydi', () {
      final result = _edit('1000', old: '', offset: 4);

      expect(result.text, '1${_g}000');
      expect(result.selection.baseOffset, result.text.length);
    });
  });

  group('parseMoneyInput', () {
    test('ajratgichli matn o\'qiladi', () {
      expect(parseMoneyInput('1${_g}000${_g}000'), 1000000);
      expect(parseMoneyInput('96,08'), 96.08);
      expect(parseMoneyInput('96.08'), 96.08);
      expect(parseMoneyInput('50 000'), 50000);
    });

    test('bo\'sh yoki buzuq matn — `null`', () {
      expect(parseMoneyInput(''), isNull);
      expect(parseMoneyInput('   '), isNull);
      expect(parseMoneyInput(','), isNull);
      expect(parseMoneyInput('abc'), isNull);
    });

    test('tugallanmagan kasr ham son beradi', () {
      expect(parseMoneyInput('96,'), 96);
    });
  });
}
