import 'package:flutter_djolis/core/cashback_calc.dart';
import 'package:flutter_djolis/core/decimal.dart';
import 'package:flutter_djolis/models/cart_line.dart';
import 'package:flutter_djolis/models/cashback.dart';
import 'package:flutter_djolis/models/product.dart';
import 'package:flutter_test/flutter_test.dart';

CartLine _line(int id, double qty, double price, {double factor = 1, bool base = true}) =>
    CartLine(
      productId: id,
      name: 'P$id',
      uomId: base ? 0 : 9,
      uomName: base ? 'sht' : 'кор',
      factor: factor,
      base: base,
      qty: qty,
      unitPrice: price,
      currencyId: 'USD',
    );

void main() {
  cashbackPreviewTests();
  group('Decimal', () {
    test('o\'qiydi: butun, kasr, manfiy, darajali', () {
      expect(Decimal.tryParse('12087.53').toString(), '12087.53');
      expect(Decimal.tryParse('12100').toString(), '12100');
      expect(Decimal.tryParse('-1.50').toString(), '-1.50');
      expect(Decimal.tryParse('8.2644628e-5').toString(), '0.000082644628');
      expect(Decimal.tryParse('1e3').toString(), '1000');
      expect(Decimal.tryParse('.5').toString(), '0.5');
      expect(Decimal.tryParse(''), isNull);
      expect(Decimal.tryParse('abc'), isNull);
      expect(Decimal.tryParse('1.2.3'), isNull);
      expect(Decimal.tryParse('NaN'), isNull);
    });

    test('double dan qisqa yozuv orqali: 0.1 + 0.2 xatosi kirmaydi', () {
      expect(Decimal.fromDouble(15.5).toString(), '15.5');
      expect(Decimal.fromDouble(0.3).toString(), '0.3');
      expect(Decimal.fromDouble(12087.53).toString(), '12087.53');
      expect(Decimal.fromDouble(double.nan), isNull);
    });

    test('yaxlitlash HALF_UP, noldan uzoqqa', () {
      expect(Decimal.tryParse('18735.6715')!.round(2).toString(), '18735.67');
      expect(Decimal.tryParse('0.125')!.round(2).toString(), '0.13');
      expect(Decimal.tryParse('-0.125')!.round(2).toString(), '-0.13');
      expect(Decimal.tryParse('2.5')!.round(0).toString(), '3');
      expect(Decimal.tryParse('1.2')!.round(4).toString(), '1.2');
    });

    test('ko\'paytirish, qo\'shish, foiz', () {
      final a = Decimal.tryParse('20')!;
      final rate = Decimal.tryParse('12087.53')!;
      expect((a * rate).toString(), '241750.60');
      expect((a + Decimal.tryParse('0.05')!).toString(), '20.05');
      expect((Decimal.tryParse('10')! * a).movePointLeft(2).toString(), '2.00');
      expect(Decimal.zero.isZero, isTrue);
      expect(Decimal.tryParse('0.00')!.isZero, isTrue);
      expect(Decimal.tryParse('3.40')!.toDouble(), 3.4);
    });
  });

  group('cashbackForLine — serverning formulasi (2026-11-17, 1-qism)', () {
    final rate = Decimal.tryParse('12087.53')!;

    test('backend misoli: 2 × 10.00 va 1 × 15.50, 10 %', () {
      final a = cashbackForLine(_line(1, 2, 10), rate: rate, percent: 10);
      final b = cashbackForLine(_line(2, 1, 15.5), rate: rate, percent: 10);
      expect(a!.amount.toString(), '24175.06');
      expect(b!.amount.toString(), '18735.67');
      expect((a.amount + b.amount).toString(), '42910.73');
      expect(a.bonus.isZero, isTrue);
    });

    test('juma misoli: 12 % ichida 2 % bonus, alohida yaxlitlanadi', () {
      final a = cashbackForLine(_line(1, 2, 10), rate: rate, percent: 12, extraPercent: 2);
      final b = cashbackForLine(_line(2, 1, 15.5), rate: rate, percent: 12, extraPercent: 2);
      expect(a!.amount.toString(), '29010.07');
      expect(b!.amount.toString(), '22482.81');
      expect((a.amount + b.amount).toString(), '51492.88');
      expect(a.bonus.toString(), '4835.01');
      expect(b.bonus.toString(), '3747.13');
      expect((a.bonus + b.bonus).toString(), '8582.14');
    });

    test('paket birligi: narx × factor 8 xonaga, summa 4 xonaga yaxlitlanadi', () {
      // 0.333333333 × 3 = 0.999999999 → 1.00000000; 7 × 1 = 7.0000.
      final line = _line(3, 7, 0.333333333, factor: 3, base: false);
      final q = cashbackForLine(line, rate: Decimal.tryParse('1')!, percent: 10);
      expect(q!.lineAmount.toString(), '7.0000');
      expect(q.amount.toString(), '0.70');
    });

    test('foiz yo\'q yoki 0 — qator keshbeksiz', () {
      expect(cashbackForLine(_line(1, 2, 10), rate: rate, percent: null), isNull);
      expect(cashbackForLine(_line(1, 2, 10), rate: rate, percent: 0), isNull);
    });
  });
}

Product _product(int id, double? percent, {double? extra}) => Product.fromJson({
      'id': id,
      'name': 'P$id',
      'currencyId': 'USD',
      'unitPrice': 10.0,
      if (percent != null) 'cashbackPercent': percent,
      if (extra != null) 'cashbackExtraPercent': extra,
    });

const _rate = CashbackRate(
  enabled: true,
  orderCurrencyId: 'USD',
  cashbackCurrencyId: 'UZS',
);

void cashbackPreviewTests() {
  final rate = CashbackRate(
    enabled: _rate.enabled,
    orderCurrencyId: _rate.orderCurrencyId,
    cashbackCurrencyId: _rate.cashbackCurrencyId,
    rate: Decimal.tryParse('12100'),
  );
  final products = {1: _product(1, 7), 2: _product(2, 9, extra: 2)};

  group('CashbackPreview — djolis farqlari', () {
    test('sovg\'a qatori keshbek bermaydi, pullik qator kaliti buzilmaydi', () {
      final paid = _line(1, 2, 10);
      final gift = CartLine(
        productId: 1,
        name: 'P1',
        uomId: 0,
        uomName: 'sht',
        factor: 1,
        base: true,
        qty: 1,
        unitPrice: 10,
        currencyId: 'USD',
        promoRole: 'GIFT',
        promoId: 31,
      );

      final preview = CashbackPreview.build(
        lines: [paid, gift],
        productOf: (id) => products[id],
        rate: rate,
      );

      // 2 × 10 × 12100 × 7 % = 16 940; sovg'a qatori qo'shilmaydi.
      expect(preview.total.toString(), '16940.00');
      expect(preview.lines[CashbackPreview.keyOf(paid)]!.cashback!.amount.toString(),
          '16940.00');
    });

    test('faqat sovg\'a — keshbek yo\'q', () {
      final gift = CartLine(
        productId: 1,
        name: 'P1',
        uomId: 0,
        uomName: 'sht',
        factor: 1,
        base: true,
        qty: 1,
        unitPrice: 10,
        currencyId: 'USD',
        promoRole: 'GIFT',
        promoId: 31,
      );
      final preview = CashbackPreview.build(
        lines: [gift],
        productOf: (id) => products[id],
        rate: rate,
      );
      expect(preview.isEmpty, isTrue);
    });

    test('aksiya chegirmasi bor (allowAmounts: false) — faqat foiz', () {
      final preview = CashbackPreview.build(
        lines: [_line(1, 2, 10), _line(2, 1, 10)],
        productOf: (id) => products[id],
        rate: rate,
        allowAmounts: false,
      );
      expect(preview.isEmpty, isFalse);
      expect(preview.hasAmounts, isFalse);
      expect(preview.bonus, isNull);
      expect(preview.lines.values.every((l) => l.cashback == null), isTrue);
      expect(preview.lines.values.map((l) => l.percent), [7, 9]);
    });

    test('juma ulushi jamining ichida', () {
      final preview = CashbackPreview.build(
        lines: [_line(1, 2, 10), _line(2, 1, 10)],
        productOf: (id) => products[id],
        rate: rate,
      );
      // 16 940 + 10 × 12100 × 9 % = 16 940 + 10 890; shundan 2 % = 2 420.
      expect(preview.total.toString(), '27830.00');
      expect(preview.bonus.toString(), '2420.00');
    });
  });
}
