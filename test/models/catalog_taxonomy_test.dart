import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_djolis/models/catalog_taxonomy.dart';

void main() {
  group('CatalogCategory', () {
    CatalogCategory parse(String body) =>
        CatalogCategory.fromJson(jsonDecode(body) as Map<String, dynamic>);

    test('sortOrder o\'qiladi, yo\'q bo\'lsa null (N21)', () {
      expect(parse('{"id":1,"name":"A","productCount":1,"sortOrder":10}').sortOrder,
          10);
      expect(parse('{"id":1,"name":"A","productCount":1}').sortOrder, isNull);
    });

    test('GET /eshop/categories elementini o\'qiydi', () {
      final c = parse('{"id":42,"name":"Shampunlar","parentId":null,"productCount":18}');

      expect(c.id, 42);
      expect(c.name, 'Shampunlar');
      expect(c.parentId, isNull);
      expect(c.productCount, 18);
    });

    test('parentId har doim null keladi — ro\'yxat tekis (Q43)', () {
      final body = '''
      [
        {"id":42,"name":"Shampunlar","parentId":null,"productCount":18},
        {"id":43,"name":"Sovunlar","parentId":null,"productCount":7}
      ]
      ''';
      final list = (jsonDecode(body) as List)
          .map((e) => CatalogCategory.fromJson(e as Map<String, dynamic>))
          .toList();

      expect(list.every((c) => c.parentId == null), isTrue);
      // Server alifbo tartibida beradi; tartib raqami yo'q → qaytgan tartib saqlanadi.
      expect(list.map((c) => c.name), ['Shampunlar', 'Sovunlar']);
    });

    test('parentId kelib qolsa ham o\'qiladi (shartnoma o\'zgarsa)', () {
      expect(parse('{"id":42,"name":"X","parentId":1,"productCount":0}').parentId, 1);
    });

    test('nullable maydonlar yo\'q bo\'lsa ham o\'qiladi', () {
      final c = CatalogCategory.fromJson({'id': 42, 'name': 'Shampunlar'});

      expect(c.id, 42);
      expect(c.name, 'Shampunlar');
      expect(c.parentId, isNull);
      // productCount yo'q → 0; «0 bo'lgan kategoriya yashiriladi» qoidasi ishlaydi.
      expect(c.productCount, 0);
    });

    test('noto\'g\'ri turdagi maydonlar exception tashlamaydi', () {
      final c = CatalogCategory.fromJson({
        'id': '42',
        'name': 42,
        'parentId': '1',
        'productCount': '18',
      });

      expect(c.id, 0);
      expect(c.name, '');
      expect(c.parentId, isNull);
      expect(c.productCount, 0);
    });

    test('bo\'sh JSON ham exception tashlamaydi', () {
      final c = CatalogCategory.fromJson(<String, dynamic>{});
      expect(c.id, 0);
      expect(c.name, '');
      expect(c.parentId, isNull);
      expect(c.productCount, 0);
    });

    test('butun bo\'lmagan yoki cheksiz son 0 bo\'ladi', () {
      expect(parse('{"id":42.0,"name":"X","productCount":18.0}').id, 42);
      expect(parse('{"id":42.0,"name":"X","productCount":18.0}').productCount, 18);
      expect(parse('{"id":42.5,"name":"X"}').id, 0);
      expect(parse('{"id":1e999,"name":"X"}').id, 0);
      expect(parse('{"id":1e300,"name":"X"}').id, 0);
      expect(parse('{"id":42,"name":"X","productCount":2.5}').productCount, 0);
    });

    test('nomning atrofidagi bo\'shliqlar olib tashlanadi', () {
      expect(parse('{"id":42,"name":" Shampunlar \\n","productCount":1}').name, 'Shampunlar');
      expect(parse('{"id":42,"name":"   ","productCount":1}').name, '');
    });
  });

  group('CatalogBrand', () {
    CatalogBrand parse(String body) =>
        CatalogBrand.fromJson(jsonDecode(body) as Map<String, dynamic>);

    test('GET /eshop/brands elementini o\'qiydi', () {
      final b = parse('{"id":7,"name":"Djolis","productCount":64}');

      expect(b.id, 7);
      expect(b.name, 'Djolis');
      expect(b.productCount, 64);
    });

    test('productCount yo\'q bo\'lsa 0', () {
      final b = CatalogBrand.fromJson({'id': 7, 'name': 'Djolis'});
      expect(b.productCount, 0);
    });

    test('noto\'g\'ri turdagi maydonlar exception tashlamaydi', () {
      final b = CatalogBrand.fromJson({
        'id': '7',
        'name': ['Djolis'],
        'productCount': {'count': 64},
      });

      expect(b.id, 0);
      expect(b.name, '');
      expect(b.productCount, 0);
    });

    test('bo\'sh JSON ham exception tashlamaydi', () {
      final b = CatalogBrand.fromJson(<String, dynamic>{});
      expect(b.id, 0);
      expect(b.name, '');
      expect(b.productCount, 0);
    });

    test('nomning atrofidagi bo\'shliqlar olib tashlanadi', () {
      expect(parse('{"id":7,"name":" Djolis ","productCount":64}').name, 'Djolis');
    });
  });
}
