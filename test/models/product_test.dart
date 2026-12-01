import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_djolis/models/product.dart';

void main() {
  group('SalesUnit', () {
    test('to\'liq paket birligini o\'qiydi', () {
      const body = '''
      {"uomId":12,"name":"кор","factor":12,"base":false,"barcode":"2000000000012"}
      ''';
      final u = SalesUnit.fromJson(jsonDecode(body) as Map<String, dynamic>);

      expect(u.uomId, 12);
      expect(u.name, 'кор');
      expect(u.factor, 12);
      expect(u.base, isFalse);
      expect(u.barcode, '2000000000012');
    });

    test('barcode yo\'q bo\'lsa null bo\'ladi', () {
      final u = SalesUnit.fromJson({
        'uomId': 1,
        'name': 'шт',
        'factor': 1,
        'base': true,
      });

      expect(u.barcode, isNull);
      expect(u.base, isTrue);
    });

    test('bo\'sh barcode ham null bo\'ladi', () {
      final u = SalesUnit.fromJson({'uomId': 1, 'name': 'шт', 'factor': 1, 'barcode': '  '});
      expect(u.barcode, isNull);
    });

    test('noto\'g\'ri turdagi maydonlar exception tashlamaydi', () {
      final u = SalesUnit.fromJson({
        'uomId': '12',
        'name': 7,
        'factor': 'o\'n ikki',
        'base': 'false',
        'barcode': 2000000000012,
      });

      expect(u.uomId, 0);
      expect(u.name, '');
      // factor 0 bo'lsa qator summasi jimgina 0 bo'lib qoladi — 1 ga tushadi.
      expect(u.factor, 1);
      expect(u.base, isFalse);
      expect(u.barcode, isNull);
    });

    test('bo\'sh JSON ham exception tashlamaydi', () {
      final u = SalesUnit.fromJson(<String, dynamic>{});
      expect(u.uomId, 0);
      expect(u.name, '');
      expect(u.factor, 1);
      expect(u.base, isFalse);
    });

    test('factor 0 yoki manfiy bo\'lsa 1 ga tushadi', () {
      expect(SalesUnit.fromJson({'factor': 0}).factor, 1);
      expect(SalesUnit.fromJson({'factor': -12}).factor, 1);
    });
  });

  group('Product', () {
    /// `/eshop/products/all` dan kelgan to'liq element (§3 jadvali bo'yicha).
    const fullBody = '''
    {
      "id":9120,
      "code":"T-0012",
      "barcode":"2000000000005",
      "name":"Djolis shampun 500 ml",
      "format":"500 ml",
      "categoryId":1,
      "categoryName":"Основ.категория 1",
      "subcategoryId":42,
      "subcategoryName":"Shampunlar",
      "brandId":7,
      "brandName":"Djolis",
      "baseUomName":"шт",
      "imageUrl":"/files/products/9120.jpg",
      "thumbnailUrl":"/files/products/9120_thumb.jpg",
      "currencyId":"UZS",
      "unitPrice":126000,
      "stock":63,
      "salesUnit":{"uomId":12,"name":"кор","factor":12,"base":false,"barcode":"2000000000012"},
      "stockInSalesUnits":5.25,
      "stockText":"5 кор 3 шт",
      "featured":true,
      "bestseller":true,
      "orderedByCustomers30d":4,
      "cashbackPercent":2.5,
      "cashbackExtraPercent":1,
      "retailPrice":150000,
      "retailCurrencyId":"UZS",
      "retailPriceSource":"PRICE_LIST"
    }
    ''';

    Product parse(String body) =>
        Product.fromJson(jsonDecode(body) as Map<String, dynamic>);

    test('to\'liq haqiqiy payloadni o\'qiydi', () {
      final p = parse(fullBody);

      expect(p.id, 9120);
      expect(p.code, 'T-0012');
      expect(p.barcode, '2000000000005');
      expect(p.name, 'Djolis shampun 500 ml');
      expect(p.format, '500 ml');
      expect(p.categoryId, 1);
      expect(p.categoryName, 'Основ.категория 1');
      expect(p.subcategoryId, 42);
      expect(p.subcategoryName, 'Shampunlar');
      expect(p.brandId, 7);
      expect(p.brandName, 'Djolis');
      expect(p.baseUomName, 'шт');
      expect(p.imageUrl, '/files/products/9120.jpg');
      expect(p.thumbnailUrl, '/files/products/9120_thumb.jpg');
      expect(p.currencyId, 'UZS');
      expect(p.unitPrice, 126000);
      expect(p.stock, 63);
      expect(p.salesUnit, isNotNull);
      expect(p.salesUnit!.uomId, 12);
      expect(p.salesUnit!.name, 'кор');
      expect(p.salesUnit!.factor, 12);
      expect(p.salesUnit!.base, isFalse);
      expect(p.salesUnit!.barcode, '2000000000012');
      expect(p.stockInSalesUnits, 5.25);
      expect(p.stockText, '5 кор 3 шт');
      expect(p.featured, isTrue);
      expect(p.bestseller, isTrue);
      expect(p.orderedByCustomers30d, 4);
      expect(p.cashbackPercent, 2.5);
      expect(p.cashbackExtraPercent, 1);
      expect(p.retailPrice, 150000);
      expect(p.retailCurrencyId, 'UZS');
      expect(p.retailPriceSource, 'PRICE_LIST');
    });

    test('to\'liq payloadda hosilaviy getterlar', () {
      final p = parse(fullBody);

      expect(p.isBuyable, isTrue);
      expect(p.hasCashback, isTrue);
      expect(p.hasRetailPrice, isTrue);
      // salesUnit bor → qoldiq sotiladigan birlikda.
      expect(p.stockInSellingUnit, 5.25);
      expect(p.listImageUrl, '/files/products/9120_thumb.jpg');
    });

    test('hamma nullable maydon yo\'q bo\'lsa ham o\'qiladi', () {
      final p = Product.fromJson({'id': 9120, 'name': 'Shampun'});

      expect(p.id, 9120);
      expect(p.name, 'Shampun');
      expect(p.code, isNull);
      expect(p.barcode, isNull);
      expect(p.format, isNull);
      expect(p.categoryId, isNull);
      expect(p.categoryName, isNull);
      expect(p.subcategoryId, isNull);
      expect(p.subcategoryName, isNull);
      expect(p.brandId, isNull);
      expect(p.brandName, isNull);
      expect(p.baseUomName, isNull);
      expect(p.imageUrl, isNull);
      expect(p.thumbnailUrl, isNull);
      expect(p.currencyId, isNull);
      expect(p.unitPrice, isNull);
      expect(p.stock, isNull);
      expect(p.salesUnit, isNull);
      expect(p.stockInSalesUnits, isNull);
      expect(p.stockText, isNull);
      expect(p.orderedByCustomers30d, isNull);
      expect(p.cashbackPercent, isNull);
      expect(p.cashbackExtraPercent, isNull);
      expect(p.retailPrice, isNull);
      expect(p.retailCurrencyId, isNull);
      expect(p.retailPriceSource, isNull);
      // Bayroqlar hech qachon null emas.
      expect(p.featured, isFalse);
      expect(p.bestseller, isFalse);
      // Getterlar ham xavfsiz.
      expect(p.isBuyable, isFalse);
      expect(p.hasCashback, isFalse);
      expect(p.hasRetailPrice, isFalse);
      expect(p.stockInSellingUnit, isNull);
      expect(p.listImageUrl, isNull);
    });

    test('maydonlar aniq null kelganda ham exception tashlamaydi', () {
      final p = Product.fromJson({
        'id': 9120,
        'name': 'Shampun',
        'code': null,
        'barcode': null,
        'format': null,
        'categoryId': null,
        'categoryName': null,
        'subcategoryId': null,
        'subcategoryName': null,
        'brandId': null,
        'brandName': null,
        'baseUomName': null,
        'imageUrl': null,
        'thumbnailUrl': null,
        'currencyId': null,
        'unitPrice': null,
        'stock': null,
        'salesUnit': null,
        'stockInSalesUnits': null,
        'stockText': null,
        'featured': null,
        'bestseller': null,
        'orderedByCustomers30d': null,
        'cashbackPercent': null,
        'cashbackExtraPercent': null,
        'retailPrice': null,
        'retailCurrencyId': null,
        'retailPriceSource': null,
      });

      expect(p.id, 9120);
      expect(p.unitPrice, isNull);
      expect(p.salesUnit, isNull);
      expect(p.featured, isFalse);
      expect(p.bestseller, isFalse);
      expect(p.isBuyable, isFalse);
    });

    test('noto\'g\'ri turdagi maydonlar exception tashlamaydi, null bo\'ladi', () {
      final p = Product.fromJson({
        'id': '9120',
        'code': 12,
        'barcode': 2000000000005,
        'name': 7,
        'format': ['500 ml'],
        'categoryId': '1',
        'categoryName': 1,
        'subcategoryId': {'id': 42},
        'subcategoryName': false,
        'brandId': '7',
        'brandName': 7,
        'baseUomName': true,
        'imageUrl': 9120,
        'thumbnailUrl': [],
        'currencyId': 860,
        'unitPrice': 'narx yo\'q',
        'stock': {'qty': 63},
        'salesUnit': 'кор',
        'stockInSalesUnits': 'besh',
        'stockText': 5,
        'featured': 'true',
        'bestseller': 1,
        'orderedByCustomers30d': '4',
        'cashbackPercent': 'ikki',
        'cashbackExtraPercent': [],
        'retailPrice': {'amount': 150000},
        'retailCurrencyId': 860,
        'retailPriceSource': 1,
      });

      // Satr sifatida kelgan id butun son emas → 0 ("buzuq qator").
      expect(p.id, 0);
      expect(p.name, '');
      expect(p.code, isNull);
      expect(p.barcode, isNull);
      expect(p.format, isNull);
      expect(p.categoryId, isNull);
      expect(p.categoryName, isNull);
      expect(p.subcategoryId, isNull);
      expect(p.subcategoryName, isNull);
      expect(p.brandId, isNull);
      expect(p.brandName, isNull);
      expect(p.baseUomName, isNull);
      expect(p.imageUrl, isNull);
      expect(p.thumbnailUrl, isNull);
      expect(p.currencyId, isNull);
      expect(p.unitPrice, isNull);
      expect(p.stock, isNull);
      expect(p.salesUnit, isNull);
      expect(p.stockInSalesUnits, isNull);
      expect(p.stockText, isNull);
      expect(p.featured, isFalse);
      expect(p.bestseller, isFalse);
      expect(p.orderedByCustomers30d, isNull);
      expect(p.cashbackPercent, isNull);
      expect(p.cashbackExtraPercent, isNull);
      expect(p.retailPrice, isNull);
      expect(p.retailCurrencyId, isNull);
      expect(p.retailPriceSource, isNull);
      expect(p.isBuyable, isFalse);
      expect(p.hasCashback, isFalse);
      expect(p.hasRetailPrice, isFalse);
    });

    test('bo\'sh JSON ham exception tashlamaydi', () {
      final p = Product.fromJson(<String, dynamic>{});
      expect(p.id, 0);
      expect(p.name, '');
      expect(p.isBuyable, isFalse);
    });

    test('butun bo\'lmagan yoki haddan katta id 0 bo\'ladi', () {
      Product withId(String id) =>
          parse('{"id":$id,"name":"X"}');

      expect(withId('9120.0').id, 9120); // "butun" kasr o'qiladi
      expect(withId('9120.5').id, 0);
      expect(withId('1e999').id, 0); // jsonDecode Infinity beradi
      expect(withId('1e300').id, 0); // 2^53 dan katta
      expect(withId('null').id, 0);
    });

    group('isBuyable (§6.3, 409 ESHOP_NO_PRICE)', () {
      test('unitPrice bor → savatga qo\'shiladi', () {
        expect(parse('{"id":1,"name":"X","unitPrice":126000}').isBuyable, isTrue);
      });

      test('unitPrice 0 ham narx — buyurtma qilinadi', () {
        expect(parse('{"id":1,"name":"X","unitPrice":0}').isBuyable, isTrue);
      });

      test('unitPrice null → "mavjud emas", savatga tushmaydi', () {
        expect(parse('{"id":1,"name":"X","unitPrice":null}').isBuyable, isFalse);
      });

      test('unitPrice maydoni umuman yo\'q → savatga tushmaydi', () {
        expect(Product.fromJson({'id': 1, 'name': 'X'}).isBuyable, isFalse);
      });
    });

    group('cashback (Q21)', () {
      test('cashback maydonlari umuman yo\'q — kompaniyada o\'chiq', () {
        final p = Product.fromJson({'id': 1, 'name': 'X'});
        expect(p.cashbackPercent, isNull);
        expect(p.cashbackExtraPercent, isNull);
        expect(p.hasCashback, isFalse);
      });

      test('cashbackPercent 0 ham cashback yo\'q degani', () {
        final p = parse('{"id":1,"name":"X","cashbackPercent":0}');
        expect(p.cashbackPercent, 0);
        expect(p.hasCashback, isFalse);
      });

      test('cashbackPercent musbat bo\'lsa cashback bor', () {
        final p = parse('{"id":1,"name":"X","cashbackPercent":0.5}');
        expect(p.hasCashback, isTrue);
      });

      test('cashbackExtraPercent 0 — bugun kampaniya yo\'q', () {
        final p = parse('{"id":1,"name":"X","cashbackPercent":2,"cashbackExtraPercent":0}');
        expect(p.cashbackExtraPercent, 0);
        expect(p.hasCashback, isTrue);
      });

      test('faqat cashbackExtraPercent bo\'lsa — asosiy foiz yo\'q, cashback yo\'q', () {
        final p = parse('{"id":1,"name":"X","cashbackExtraPercent":1}');
        expect(p.cashbackPercent, isNull);
        expect(p.cashbackExtraPercent, 1);
        expect(p.hasCashback, isFalse);
      });
    });

    group('retail narx (§20.5, Q22)', () {
      test('retail maydonlari umuman yo\'q — feature o\'chiq', () {
        final p = Product.fromJson({'id': 1, 'name': 'X'});
        expect(p.retailPrice, isNull);
        expect(p.retailCurrencyId, isNull);
        expect(p.retailPriceSource, isNull);
        expect(p.hasRetailPrice, isFalse);
      });

      test('retailPrice null, qolgan maydonlar bor', () {
        final p = parse('{"id":1,"name":"X","retailPrice":null,'
            '"retailCurrencyId":"UZS","retailPriceSource":"PRICE_LIST"}');
        expect(p.hasRetailPrice, isFalse);
        expect(p.retailCurrencyId, 'UZS');
      });

      test('retailPrice bor', () {
        final p = parse('{"id":1,"name":"X","retailPrice":150000}');
        expect(p.hasRetailPrice, isTrue);
        expect(p.retailPrice, 150000);
      });
    });

    group('qoldiq va sotiladigan birlik', () {
      test('salesUnit null → qoldiq baza birligida', () {
        final p = parse('{"id":1,"name":"X","stock":63,"salesUnit":null,'
            '"stockInSalesUnits":null,"baseUomName":"шт"}');
        expect(p.salesUnit, isNull);
        expect(p.stockInSalesUnits, isNull);
        expect(p.stockInSellingUnit, 63);
      });

      test('salesUnit bor → qoldiq paketlarda', () {
        final p = parse('{"id":1,"name":"X","stock":63,'
            '"salesUnit":{"uomId":12,"name":"кор","factor":12,"base":false},'
            '"stockInSalesUnits":5.25}');
        expect(p.stockInSellingUnit, 5.25);
      });

      test('salesUnit bor, lekin stockInSalesUnits null → null (stock ga tushmaydi)', () {
        final p = parse('{"id":1,"name":"X","stock":63,'
            '"salesUnit":{"uomId":12,"name":"кор","factor":12},'
            '"stockInSalesUnits":null}');
        expect(p.stockInSellingUnit, isNull);
      });

      test('qoldiq umuman yo\'q bo\'lsa null', () {
        final p = Product.fromJson({'id': 1, 'name': 'X'});
        expect(p.stockInSellingUnit, isNull);
      });

      test('salesUnit obyekt emas bo\'lsa null deb o\'qiladi', () {
        final p = parse('{"id":1,"name":"X","stock":63,"salesUnit":[],'
            '"stockInSalesUnits":5.25}');
        expect(p.salesUnit, isNull);
        expect(p.stockInSellingUnit, 63);
      });

      test('stockText qoldiq yorlig\'i sifatida o\'qiladi', () {
        final p = parse('{"id":1,"name":"X","stockText":"5 кор 3 шт"}');
        expect(p.stockText, '5 кор 3 шт');
      });

      test('bo\'sh stockText null bo\'ladi — yorliq chizilmaydi', () {
        expect(parse('{"id":1,"name":"X","stockText":"  "}').stockText, isNull);
      });
    });

    group('listImageUrl (thumbnail → imageUrl fallback, Q19)', () {
      test('thumbnailUrl bor → o\'zi ishlatiladi', () {
        final p = parse('{"id":1,"name":"X","imageUrl":"/a.jpg","thumbnailUrl":"/a_t.jpg"}');
        expect(p.listImageUrl, '/a_t.jpg');
      });

      test('thumbnailUrl null → imageUrl ga tushadi', () {
        final p = parse('{"id":1,"name":"X","imageUrl":"/a.jpg","thumbnailUrl":null}');
        expect(p.listImageUrl, '/a.jpg');
      });

      test('thumbnailUrl bo\'sh satr → imageUrl ga tushadi', () {
        final p = parse('{"id":1,"name":"X","imageUrl":"/a.jpg","thumbnailUrl":"   "}');
        expect(p.thumbnailUrl, isNull);
        expect(p.listImageUrl, '/a.jpg');
      });

      test('ikkisi ham bo\'sh → rasm yo\'q', () {
        final p = parse('{"id":1,"name":"X","imageUrl":"","thumbnailUrl":""}');
        expect(p.imageUrl, isNull);
        expect(p.listImageUrl, isNull);
      });

      test('absolute S3 havolasi o\'zgarmaydi', () {
        final p = parse('{"id":1,"name":"X",'
            '"imageUrl":"https://s3.example.com/p/1.jpg","thumbnailUrl":null}');
        expect(p.listImageUrl, 'https://s3.example.com/p/1.jpg');
      });
    });

    group('displayImageUrl (to\'liq rasm afzal)', () {
      test('ikkisi ham bor → to\'liq rasm, qirqilgan kichik nusxa emas', () {
        final p = parse(
            '{"id":1,"name":"X","imageUrl":"/a.jpg","thumbnailUrl":"/a_t.jpg"}');
        // Serverning kichik nusxasi kvadrat qilib qirqilgan: mahsulotning
        // usti bilan osti kesilib qoladi. Shuning uchun tartib `listImageUrl`
        // ga teskari.
        expect(p.displayImageUrl, '/a.jpg');
        expect(p.listImageUrl, '/a_t.jpg');
      });

      test('imageUrl yo\'q → kichik nusxaga tushadi', () {
        final p =
            parse('{"id":1,"name":"X","imageUrl":null,"thumbnailUrl":"/a_t.jpg"}');
        expect(p.displayImageUrl, '/a_t.jpg');
      });

      test('ikkisi ham bo\'sh → rasm yo\'q', () {
        final p = parse('{"id":1,"name":"X","imageUrl":"","thumbnailUrl":""}');
        expect(p.displayImageUrl, isNull);
      });
    });

    group('ikpu (N21)', () {
      test('qiymat o\'qiladi', () {
        expect(parse('{"id":1,"name":"X","ikpu":"10101001001000000"}').ikpu,
            '10101001001000000');
      });

      test('yo\'q yoki bo\'sh → null', () {
        expect(parse('{"id":1,"name":"X"}').ikpu, isNull);
        expect(parse('{"id":1,"name":"X","ikpu":" "}').ikpu, isNull);
      });
    });

    group('tileImageUrl (600 px mediumUrl, N24)', () {
      test('mediumUrl bor → o\'zi, to\'liq rasm emas', () {
        final p = parse('{"id":1,"name":"X","imageUrl":"/a.jpg",'
            '"mediumUrl":"/a_m.jpg","thumbnailUrl":"/a_t.jpg"}');
        expect(p.mediumUrl, '/a_m.jpg');
        expect(p.tileImageUrl, '/a_m.jpg');
      });

      test('mediumUrl yo\'q (deploydan oldin) → to\'liq rasm, avvalgidek', () {
        final p = parse(
            '{"id":1,"name":"X","imageUrl":"/a.jpg","thumbnailUrl":"/a_t.jpg"}');
        expect(p.mediumUrl, isNull);
        expect(p.tileImageUrl, '/a.jpg');
      });

      test('mediumUrl bo\'sh satr → yo\'q deb olinadi', () {
        final p = parse('{"id":1,"name":"X","imageUrl":"/a.jpg","mediumUrl":"  "}');
        expect(p.tileImageUrl, '/a.jpg');
      });

      test('faqat thumbnailUrl → o\'sha', () {
        final p = parse('{"id":1,"name":"X","thumbnailUrl":"/a_t.jpg"}');
        expect(p.tileImageUrl, '/a_t.jpg');
      });
    });

    group('pul formati (Q95)', () {
      test('1E+3 ko\'rinishidagi son o\'qiladi', () {
        final p = parse('{"id":1,"name":"X","unitPrice":1E+3,"retailPrice":1.26e5}');
        expect(p.unitPrice, 1000);
        expect(p.retailPrice, 126000);
      });

      test('cheksiz son savat hisobiga kirmaydi', () {
        final p = parse('{"id":1,"name":"X","unitPrice":1e999,"stock":1e999}');
        expect(p.unitPrice, isNull);
        expect(p.stock, isNull);
        expect(p.isBuyable, isFalse);
      });

      test('3 kasrli qoldiq aniq o\'qiladi', () {
        final p = parse('{"id":1,"name":"X","stockInSalesUnits":5.251,'
            '"salesUnit":{"uomId":12,"name":"кор","factor":12}}');
        expect(p.stockInSalesUnits, 5.251);
      });
    });

    test('bayroqlar faqat haqiqiy bool qiymatdan o\'qiladi', () {
      expect(parse('{"id":1,"name":"X","featured":true,"bestseller":false}').featured, isTrue);
      expect(parse('{"id":1,"name":"X","featured":false}').featured, isFalse);
      // Tungi job ishlamagan paytda bestseller false keladi (Q25).
      expect(parse('{"id":1,"name":"X","bestseller":false}').bestseller, isFalse);
      expect(Product.fromJson({'id': 1, 'name': 'X', 'featured': 1}).featured, isFalse);
    });

    test('orderedByCustomers30d null = hech kim sotib olmagan (Q25)', () {
      expect(parse('{"id":1,"name":"X","orderedByCustomers30d":null}')
          .orderedByCustomers30d, isNull);
      expect(parse('{"id":1,"name":"X","orderedByCustomers30d":2}')
          .orderedByCustomers30d, 2);
      // Kasr son butun mijoz soni bo\'la olmaydi.
      expect(parse('{"id":1,"name":"X","orderedByCustomers30d":2.5}')
          .orderedByCustomers30d, isNull);
    });

    test('satrlarning atrofidagi bo\'shliqlar olib tashlanadi', () {
      final p = parse('{"id":1,"name":" Shampun ","code":" T-0012 ",'
          '"brandName":"\\tDjolis\\n","baseUomName":" шт "}');
      expect(p.name, 'Shampun');
      expect(p.code, 'T-0012');
      expect(p.brandName, 'Djolis');
      expect(p.baseUomName, 'шт');
    });
  });
}
