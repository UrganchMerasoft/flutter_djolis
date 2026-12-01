import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_djolis/models/catalog_snapshot.dart';

void main() {
  group('CatalogSnapshot', () {
    CatalogSnapshot parse(String body) =>
        CatalogSnapshot.fromJson(jsonDecode(body) as Map<String, dynamic>);

    test('GET /eshop/products/all javobini to\'liq o\'qiydi', () {
      const body = '''
      {
        "generatedAt":"2026-10-22T09:30:15",
        "currencyId":"UZS",
        "total":2,
        "truncated":false,
        "items":[
          {"id":9120,"name":"Djolis shampun 500 ml","code":"T-0012","currencyId":"UZS",
           "unitPrice":126000,"stock":63,"stockText":"5 кор 3 шт","featured":true,
           "bestseller":false,
           "salesUnit":{"uomId":12,"name":"кор","factor":12,"base":false},
           "stockInSalesUnits":5.25},
          {"id":9121,"name":"Djolis sovun","unitPrice":null,"stock":0,
           "featured":false,"bestseller":false}
        ]
      }
      ''';
      final s = parse(body);

      expect(s.currencyId, 'UZS');
      expect(s.total, 2);
      expect(s.truncated, isFalse);
      expect(s.items, hasLength(2));
      expect(s.items.first.id, 9120);
      expect(s.items.first.unitPrice, 126000);
      expect(s.items.first.isBuyable, isTrue);
      expect(s.items.last.id, 9121);
      // Narxi yo'q mahsulot ro'yxatda qoladi, faqat savatga tushmaydi.
      expect(s.items.last.isBuyable, isFalse);
    });

    test('generatedAt devor-soat qoidasiga amal qiladi (zona konvertatsiyasi yo\'q)', () {
      final s = parse('{"generatedAt":"2026-10-22T09:30:15","currencyId":"UZS",'
          '"total":0,"truncated":false,"items":[]}');
      expect(s.generatedAt, DateTime.utc(2026, 10, 22, 9, 30, 15));
    });

    test('generatedAt yo\'q yoki buzuq bo\'lsa null', () {
      expect(parse('{"currencyId":"UZS","total":0,"items":[]}').generatedAt, isNull);
      expect(parse('{"generatedAt":null,"items":[]}').generatedAt, isNull);
      expect(parse('{"generatedAt":"","items":[]}').generatedAt, isNull);
      expect(parse('{"generatedAt":"kecha","items":[]}').generatedAt, isNull);
      expect(parse('{"generatedAt":20261022,"items":[]}').generatedAt, isNull);
    });

    test('buzuq element tashlab ketiladi, katalog bo\'shab qolmaydi', () {
      const body = '''
      {
        "generatedAt":"2026-10-22T09:30:15",
        "currencyId":"UZS",
        "total":3,
        "truncated":false,
        "items":[
          {"id":9120,"name":"Yaxshi mahsulot","unitPrice":126000},
          {"id":null,"name":null,"unitPrice":"buzuq"},
          {"id":9122,"name":"Yana bir yaxshi","unitPrice":5000}
        ]
      }
      ''';
      final s = parse(body);

      expect(s.items, hasLength(2));
      expect(s.items.map((p) => p.id), [9120, 9122]);
      // `total` serverning soni — tashlab ketilgan element uni o'zgartirmaydi.
      expect(s.total, 3);
    });

    test('id yoki name yo\'q element buzuq hisoblanadi', () {
      final s = parse('{"items":['
          '{"id":9120,"name":"Bor"},'
          '{"name":"Idsiz"},'
          '{"id":9122},'
          '{"id":9123,"name":"   "},'
          '{"id":0,"name":"Nol id"},'
          '{"id":-5,"name":"Manfiy id"},'
          '{"id":9124,"name":"Yana bor"}'
          ']}');

      expect(s.items.map((p) => p.id), [9120, 9124]);
    });

    test('Map bo\'lmagan elementlar tashlab ketiladi', () {
      final s = parse('{"items":['
          '{"id":1,"name":"A"},'
          '"shampun",'
          'null,'
          '42,'
          '[{"id":2,"name":"B"}],'
          '{"id":3,"name":"C"}'
          ']}');

      expect(s.items.map((p) => p.id), [1, 3]);
    });

    test('bo\'sh items ro\'yxati — bo\'sh katalog, exception yo\'q', () {
      final s = parse('{"generatedAt":"2026-10-22T09:30:15","currencyId":"UZS",'
          '"total":0,"truncated":false,"items":[]}');

      expect(s.items, isEmpty);
      expect(s.total, 0);
      expect(s.currencyId, 'UZS');
    });

    test('items yo\'q yoki ro\'yxat emas bo\'lsa bo\'sh ro\'yxat', () {
      expect(parse('{"currencyId":"UZS","total":0}').items, isEmpty);
      expect(parse('{"items":null}').items, isEmpty);
      expect(parse('{"items":"[]"}').items, isEmpty);
      expect(parse('{"items":{"id":1}}').items, isEmpty);
    });

    test('truncated true — paged endpointga o\'tish signali (Q48)', () {
      final s = parse('{"currencyId":"UZS","total":3200,"truncated":true,"items":[]}');
      expect(s.truncated, isTrue);
      expect(s.total, 3200);
    });

    test('truncated yo\'q yoki bool emas bo\'lsa false', () {
      expect(parse('{"items":[]}').truncated, isFalse);
      expect(parse('{"truncated":null,"items":[]}').truncated, isFalse);
      expect(parse('{"truncated":"true","items":[]}').truncated, isFalse);
      expect(parse('{"truncated":1,"items":[]}').truncated, isFalse);
    });

    test('currencyId yo\'q bo\'lsa bo\'sh satr — valyuta o\'ylab topilmaydi (Q18)', () {
      expect(parse('{"items":[]}').currencyId, '');
      expect(parse('{"currencyId":null,"items":[]}').currencyId, '');
      expect(parse('{"currencyId":860,"items":[]}').currencyId, '');
      expect(parse('{"currencyId":"  ","items":[]}').currencyId, '');
    });

    test('total yo\'q yoki buzuq bo\'lsa o\'qilgan elementlar soniga tushadi', () {
      final s = parse('{"items":[{"id":1,"name":"A"},{"id":2,"name":"B"}]}');
      expect(s.total, 2);

      final broken = parse('{"total":"ko\'p","items":[{"id":1,"name":"A"}]}');
      expect(broken.total, 1);

      expect(parse('{"total":2.5,"items":[]}').total, 0);
      expect(parse('{"total":1e999,"items":[]}').total, 0);
    });

    test('bo\'sh JSON ham exception tashlamaydi', () {
      final s = CatalogSnapshot.fromJson(<String, dynamic>{});

      expect(s.generatedAt, isNull);
      expect(s.currencyId, '');
      expect(s.total, 0);
      expect(s.truncated, isFalse);
      expect(s.items, isEmpty);
    });

    test('hamma element buzuq bo\'lsa bo\'sh katalog qaytadi, exception yo\'q', () {
      final s = parse('{"currencyId":"UZS","total":2,"items":[{"id":"x"},null]}');
      expect(s.items, isEmpty);
      expect(s.total, 2);
    });
  });
}
