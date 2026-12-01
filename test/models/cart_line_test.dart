import 'dart:convert';

import 'package:flutter_djolis/models/cart_line.dart';
import 'package:flutter_test/flutter_test.dart';

/// Savat qatorining namunasi (paket birligi); har bir test faqat kerakli
/// maydonini o'zgartiradi.
CartLine line({
  int productId = 9120,
  String name = 'Djolis shampun 500 ml',
  int uomId = 12,
  String uomName = 'кор',
  double factor = 12,
  bool base = false,
  double qty = 2,
  double unitPrice = 126000,
  String? currencyId = 'UZS',
  double? stock,
  String? imageUrl,
}) =>
    CartLine(
      productId: productId,
      name: name,
      uomId: uomId,
      uomName: uomName,
      factor: factor,
      base: base,
      qty: qty,
      unitPrice: unitPrice,
      currencyId: currencyId,
      stock: stock,
      imageUrl: imageUrl,
    );

void main() {
  group('CartLine hisobi', () {
    test('paket birligida baseQty va summa factor bilan ko\'paytiriladi', () {
      // 2 кор × 12 dona × 126 000 = 3 024 000 (§10).
      final l = line(factor: 12, qty: 2, unitPrice: 126000);
      expect(l.baseQty, 24);
      expect(l.amount, 3024000);
    });

    test('baza birligida (factor 1) kasr miqdor summaga aynan ko\'chadi', () {
      final l = line(
        uomId: 1,
        uomName: 'кг',
        factor: 1,
        base: true,
        qty: 2.5,
        unitPrice: 12000,
      );
      expect(l.baseQty, 2.5);
      expect(l.amount, 30000);
    });

    test('narxi 0 bo\'lgan qator summasi 0 (hisob jim yiqilmaydi)', () {
      expect(line(unitPrice: 0).amount, 0);
    });
  });

  group('CartLine.exceedsStock', () {
    test('baza birliklaridagi miqdor qoldiqdan oshsa true', () {
      // 3 кор × 12 = 36 dona, qoldiq 24 dona.
      expect(line(factor: 12, qty: 3, stock: 24).exceedsStock, isTrue);
    });

    test('qoldiqqa teng yoki kam bo\'lsa false', () {
      expect(line(factor: 12, qty: 2, stock: 24).exceedsStock, isFalse);
      expect(line(factor: 12, qty: 1, stock: 24).exceedsStock, isFalse);
    });

    test('qoldiq null bo\'lsa false — bilmagan narsa uchun ogohlantirmaymiz', () {
      expect(line(factor: 12, qty: 1000).exceedsStock, isFalse);
    });
  });

  group('CartLine.isWholeUnit', () {
    test('baza bo\'lmagan birlik butun miqdor talab qiladi', () {
      expect(line(factor: 12, base: false).isWholeUnit, isTrue);
      expect(line(factor: 0.5, base: false).isWholeUnit, isTrue);
    });

    test('baza birligi kasr miqdorga ruxsat beradi', () {
      expect(line(factor: 1, base: true).isWholeUnit, isFalse);
    });

    test('factor 1 ga teng paket birligi ham butun miqdor talab qiladi', () {
      // Qoida `base` ga tayanadi, `factor` ga emas: ERP da `factor` i 1 ga
      // teng paket birligi bor va u kasr miqdorni qabul qilmaydi (Q42).
      expect(line(factor: 1, base: false).isWholeUnit, isTrue);
    });
  });

  group('CartLine saqlash', () {
    test('toJson -> fromJson hamma maydonni qaytaradi', () {
      final l = line(qty: 2, stock: 24, currencyId: 'UZS');
      final back = CartLine.fromJson(
        jsonDecode(jsonEncode(l.toJson())) as Map<String, dynamic>,
      );

      expect(back, isNotNull);
      expect(back!.productId, l.productId);
      expect(back.name, l.name);
      expect(back.uomId, l.uomId);
      expect(back.uomName, l.uomName);
      expect(back.factor, l.factor);
      expect(back.base, isFalse);
      expect(back.qty, l.qty);
      expect(back.unitPrice, l.unitPrice);
      expect(back.currencyId, 'UZS');
      expect(back.stock, 24);
    });

    test('rasm havolasi saqlanadi va qaytadi', () {
      // Savat ekrani rasmni shu maydondan oladi: katalog yuklanmagan
      // bo'lsa ham qatorda surat ko'rinishi kerak.
      const url = '/files/products/9120.jpg';
      final back = CartLine.fromJson(
        jsonDecode(jsonEncode(line(imageUrl: url).toJson()))
            as Map<String, dynamic>,
      );

      expect(back?.imageUrl, url);
    });

    test('maydonsiz eski savat ham o\'qiladi (rasm null)', () {
      // Bu maydon keyin qo'shilgan — undan oldin saqlangan savatda
      // `imageUrl` kaliti umuman yo'q, va qator baribir ishlatib
      // bo'ladigan holda qolishi kerak.
      final stored = jsonDecode(jsonEncode(line().toJson()))
          as Map<String, dynamic>
        ..remove('imageUrl');

      final back = CartLine.fromJson(stored);

      expect(back, isNotNull);
      expect(back!.imageUrl, isNull);
      expect(back.productId, line().productId);
    });

    test('base bayrog\'i saqlanib qaytadi', () {
      final pack = CartLine.fromJson(line(base: false).toJson())!;
      final baseUnit = CartLine.fromJson(
        line(uomId: 1, uomName: 'дона', factor: 1, base: true).toJson(),
      )!;

      expect(pack.base, isFalse);
      expect(pack.isWholeUnit, isTrue);
      expect(baseUnit.base, isTrue);
      expect(baseUnit.isWholeUnit, isFalse);
    });

    test('base yo\'q yoki buzuq bo\'lsa baza birligi deb o\'qilmaydi', () {
      // Eski yozuv "baza" bo'lib qolsa, paketga kasr miqdor o'tib ketardi.
      final ok = line(base: true).toJson();
      for (final broken in [
        {...ok}..remove('base'),
        {...ok, 'base': null},
        {...ok, 'base': 'true'},
        {...ok, 'base': 1},
      ]) {
        final back = CartLine.fromJson(broken);
        expect(back, isNotNull);
        expect(back!.base, isFalse);
        expect(back.isWholeUnit, isTrue);
      }
    });

    test('valyuta va qoldiq null bo\'lsa ham o\'qiladi', () {
      final back = CartLine.fromJson(line(currencyId: null).toJson());
      expect(back, isNotNull);
      expect(back!.currencyId, isNull);
      expect(back.stock, isNull);
    });

    test('ishlatib bo\'lmaydigan qator null qaytaradi, exception emas', () {
      final ok = line().toJson();
      expect(CartLine.fromJson(null), isNull);
      expect(CartLine.fromJson('buzuq'), isNull);
      expect(CartLine.fromJson([1, 2, 3]), isNull);
      // `productId` yo'q yoki butun son emas: serverga ketadigan id yo'q.
      expect(CartLine.fromJson({...ok, 'productId': null}), isNull);
      expect(CartLine.fromJson({...ok, 'productId': 12.5}), isNull);
      expect(CartLine.fromJson({...ok, 'uomId': null}), isNull);
      // `factor` 0 yoki manfiy summani jimgina nolga tushirardi.
      expect(CartLine.fromJson({...ok, 'factor': 0}), isNull);
      expect(CartLine.fromJson({...ok, 'factor': -12}), isNull);
      expect(CartLine.fromJson({...ok, 'factor': null}), isNull);
      // `qty <= 0` savat qoidasini buzadi.
      expect(CartLine.fromJson({...ok, 'qty': 0}), isNull);
      expect(CartLine.fromJson({...ok, 'qty': -1}), isNull);
      expect(CartLine.fromJson({...ok, 'unitPrice': null}), isNull);
      expect(CartLine.fromJson({...ok, 'unitPrice': -5}), isNull);
    });

    test('nom buzuq bo\'lsa qator tashlanmaydi, bo\'sh satrga tushadi', () {
      final back = CartLine.fromJson({
        ...line().toJson(),
        'name': '   ',
        'uomName': 42,
      });
      expect(back, isNotNull);
      expect(back!.name, '');
      expect(back.uomName, '');
      expect(back.productId, 9120);
    });
  });

  group('CartLine.copyWith', () {
    test('faqat miqdorni almashtiradi', () {
      final l = line(qty: 2, stock: 24);
      final changed = l.copyWith(qty: 5);

      expect(changed.qty, 5);
      expect(changed.baseQty, 60);
      expect(changed.productId, l.productId);
      expect(changed.name, l.name);
      expect(changed.uomId, l.uomId);
      expect(changed.uomName, l.uomName);
      expect(changed.factor, l.factor);
      expect(changed.base, l.base);
      expect(changed.unitPrice, l.unitPrice);
      expect(changed.currencyId, l.currencyId);
      expect(changed.stock, l.stock);
    });

    test('miqdor berilmasa o\'zgarmaydi', () {
      expect(line(qty: 3).copyWith().qty, 3);
    });
  });
}
