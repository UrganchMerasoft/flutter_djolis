import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_djolis/models/product_detail.dart';

/// `GET /eshop/products/{id}` javobi: §3 dagi mahsulot elementi ustiga
/// detal sahifasida **faqat shu yerda** keladigan 6 maydon qo'shiladi.
void main() {
  group('ProductDetail', () {
    test('men serverining to\'liq javobini o\'qiydi', () {
      const body = '''
      {
        "id": 4417, "code": "00-0004417", "barcode": "4780019510018",
        "name": "Djolisman shampun", "format": "250 ml",
        "categoryId": 12, "categoryName": "Gigiyena",
        "subcategoryId": 34, "subcategoryName": "Shampunlar",
        "brandId": 7, "brandName": "Djolisman",
        "baseUomName": "шт",
        "imageUrl": "/files/products/4417.jpg",
        "thumbnailUrl": "/files/products/4417_thumb.jpg",
        "currencyId": "UZS", "unitPrice": 24500.0,
        "stock": 180.0,
        "salesUnit": {"uomId": 2, "name": "кор", "factor": 12.0, "base": false,
                      "barcode": "4780019510025"},
        "stockInSalesUnits": 15.0, "stockText": "15 кор",
        "featured": true, "bestseller": false,
        "orderedByCustomers30d": 9,
        "units": [
          {"uomId": 1, "name": "шт", "factor": 1.0, "base": true,
           "barcode": "4780019510018"},
          {"uomId": 2, "name": "кор", "factor": 12.0, "base": false,
           "barcode": "4780019510025"}
        ],
        "images": [
          {"imageUrl": "/files/p/4417_1.jpg", "mediumUrl": "/files/p/4417_1_m.jpg",
           "thumbnailUrl": "/files/p/4417_1_t.jpg", "main": true},
          {"imageUrl": "/files/p/4417_2.jpg", "mediumUrl": null,
           "thumbnailUrl": null, "main": false}
        ],
        "similarProductIds": [4418, 4419, 4420],
        "specs": [
          {"code": "VOLUME", "group": "Asosiy", "name": "Hajmi", "type": "SELECT",
           "value": "250 ml", "colorCode": null},
          {"code": "ORGANIC", "group": "Asosiy", "name": "Organik", "type": "BOOLEAN",
           "value": "true", "colorCode": null},
          {"code": "COLOR", "group": "Ko'rinishi", "name": "Rangi", "type": "COLOR",
           "value": "Oq", "colorCode": "#FFFFFF"}
        ],
        "description": {
          "uz": "Har kunlik shampun.", "ru": "Шампунь на каждый день.",
          "en": "Everyday shampoo."
        },
        "files": [
          {"id": 51, "type": "PDF", "name": "Sertifikat", "description": "Sifat sertifikati",
           "mimeType": "application/pdf", "size": 148213,
           "url": "/files/docs/51.pdf"},
          {"id": 52, "type": "VIDEO", "name": "Tanishtiruv", "description": null,
           "mimeType": "video/mp4", "size": 8421330,
           "url": "https://s3.example.com/v/52.mp4?X-Amz-Signature=abc"}
        ]
      }
      ''';
      final d = ProductDetail.fromJson(jsonDecode(body) as Map<String, dynamic>);

      // Umumiy maydonlar aynan shu map'dan `item` ga o'qiladi.
      expect(d.item.id, 4417);
      expect(d.item.name, 'Djolisman shampun');

      expect(d.units, hasLength(2));
      expect(d.units.first.uomId, 1);
      expect(d.units.first.name, 'шт');
      expect(d.units.first.factor, 1.0);
      expect(d.units.first.base, isTrue);
      expect(d.units.first.barcode, '4780019510018');
      expect(d.units.last.factor, 12.0);
      expect(d.units.last.base, isFalse);
      expect(d.hasUnitSelector, isTrue);

      expect(d.images, hasLength(2));
      expect(d.images.first.imageUrl, '/files/p/4417_1.jpg');
      expect(d.images.first.mediumUrl, '/files/p/4417_1_m.jpg');
      expect(d.images.first.thumbnailUrl, '/files/p/4417_1_t.jpg');
      expect(d.images.first.main, isTrue);
      expect(d.images.last.mediumUrl, isNull);
      expect(d.mainImage, same(d.images.first));

      expect(d.similarProductIds, [4418, 4419, 4420]);

      expect(d.specs, hasLength(3));
      expect(d.specs.first.code, 'VOLUME');
      expect(d.specs.first.group, 'Asosiy');
      expect(d.specs.first.name, 'Hajmi');
      expect(d.specs.first.type, 'SELECT');
      expect(d.specs.first.value, '250 ml');
      expect(d.specs.first.colorCode, isNull);
      expect(d.specs.last.type, 'COLOR');
      expect(d.specs.last.colorCode, '#FFFFFF');

      expect(d.description, isNotNull);
      expect(d.description!.uz, 'Har kunlik shampun.');
      expect(d.description!.ru, 'Шампунь на каждый день.');
      expect(d.description!.en, 'Everyday shampoo.');

      expect(d.files, hasLength(2));
      expect(d.files.first.id, 51);
      expect(d.files.first.type, 'PDF');
      expect(d.files.first.name, 'Sertifikat');
      expect(d.files.first.description, 'Sifat sertifikati');
      expect(d.files.first.mimeType, 'application/pdf');
      expect(d.files.first.size, 148213);
      expect(d.files.first.url, '/files/docs/51.pdf');
      // Videolar birinchi ko'rsatiladi.
      expect(d.videosFirst.map((f) => f.id), [52, 51]);
    });

    test('detalga xos maydonlar yo\'q bo\'lsa bo\'sh ro\'yxat va null tavsif beradi', () {
      // Faqat §3 dagi element: ERP da to'ldirilmagan blok — bug emas.
      final d = ProductDetail.fromJson({
        'id': 100,
        'name': 'Yalang\'och mahsulot',
        'currencyId': 'UZS',
      });

      expect(d.item.id, 100);
      expect(d.units, isEmpty);
      expect(d.images, isEmpty);
      expect(d.similarProductIds, isEmpty);
      expect(d.specs, isEmpty);
      expect(d.files, isEmpty);
      expect(d.description, isNull);
      expect(d.hasUnitSelector, isFalse);
      expect(d.mainImage, isNull);
      expect(d.videosFirst, isEmpty);
    });

    test('tavsifning uchta tili ham null bo\'lsa obyekt qoladi, matn null', () {
      final d = ProductDetail.fromJson({
        'id': 1,
        'name': 'X',
        'description': {'uz': null, 'ru': null, 'en': null},
      });

      expect(d.description, isNotNull);
      expect(d.description!.uz, isNull);
      expect(d.description!.ru, isNull);
      expect(d.description!.en, isNull);
      expect(d.description!.forLanguage('uz'), isNull);
      expect(d.description!.forLanguage('ru'), isNull);
      expect(d.description!.forLanguage('en'), isNull);
    });

    test('forLanguage app tili → ru → uz → en tartibida tushadi', () {
      // 1) App tili bor — aynan shu olinadi.
      const all = ProductDescription(uz: 'UZ', ru: 'RU', en: 'EN');
      expect(all.forLanguage('uz'), 'UZ');
      expect(all.forLanguage('ru'), 'RU');
      expect(all.forLanguage('en'), 'EN');

      // 2) App tili yo'q — `ru` ga tushadi.
      const noUz = ProductDescription(ru: 'RU', en: 'EN');
      expect(noUz.forLanguage('uz'), 'RU');

      // 3) `ru` ham yo'q — `uz` ga tushadi.
      const noRu = ProductDescription(uz: 'UZ', en: 'EN');
      expect(noRu.forLanguage('en'), 'EN');
      expect(noRu.forLanguage('ru'), 'UZ');

      // 4) Oxirgi chora — `en`.
      const onlyEn = ProductDescription(en: 'EN');
      expect(onlyEn.forLanguage('uz'), 'EN');
      expect(onlyEn.forLanguage('ru'), 'EN');

      // 5) Tanilmagan til kodi ham shu tartibga tushadi.
      expect(all.forLanguage('tr'), 'RU');
      expect(noRu.forLanguage('tr'), 'UZ');
    });

    test('images bo\'sh bo\'lsa mainImage null', () {
      final d = ProductDetail.fromJson({
        'id': 1,
        'name': 'X',
        'images': <dynamic>[],
      });

      expect(d.images, isEmpty);
      expect(d.mainImage, isNull);
    });

    test('main: true yo\'q bo\'lsa birinchi rasm asosiy bo\'ladi', () {
      final d = ProductDetail.fromJson({
        'id': 1,
        'name': 'X',
        'images': [
          {'imageUrl': '/a.jpg', 'main': false},
          {'imageUrl': '/b.jpg', 'main': false},
        ],
      });

      expect(d.mainImage, isNotNull);
      expect(d.mainImage!.imageUrl, '/a.jpg');
    });

    test('videosFirst VIDEO ni oldinga chiqaradi, qolganlarning tartibi saqlanadi', () {
      final d = ProductDetail.fromJson({
        'id': 1,
        'name': 'X',
        'files': [
          {'id': 1, 'type': 'PDF'},
          {'id': 2, 'type': 'VIDEO'},
          {'id': 3, 'type': 'IMAGE'},
          {'id': 4, 'type': 'VIDEO'},
          {'id': 5, 'type': 'OTHER'},
        ],
      });

      expect(d.files.map((f) => f.id), [1, 2, 3, 4, 5]);
      expect(d.videosFirst.map((f) => f.id), [2, 4, 1, 3, 5]);
    });

    test('similarProductIds ichidagi butun son bo\'lmagan element tashlab yuboriladi', () {
      final d = ProductDetail.fromJson({
        'id': 1,
        'name': 'X',
        'similarProductIds': [4418, '4419', null, 4420, {'id': 1}, true],
      });

      expect(d.similarProductIds, [4418, 4420]);
    });

    test('specs elementida group null bo\'lishi mumkin', () {
      final d = ProductDetail.fromJson({
        'id': 1,
        'name': 'X',
        'specs': [
          {
            'code': 'SITE',
            'group': null,
            'name': 'Sayt',
            'type': 'URL',
            'value': 'https://djolisman.uz',
            'colorCode': null,
          },
        ],
      });

      expect(d.specs, hasLength(1));
      expect(d.specs.first.group, isNull);
      expect(d.specs.first.code, 'SITE');
      expect(d.specs.first.type, 'URL');
      expect(d.specs.first.value, 'https://djolisman.uz');
    });

    test('ro\'yxatdagi buzuq element tashlab yuboriladi, qolgani o\'qiladi', () {
      // Identifikatori yo'q birlik/fayl chaqiruvchiga foydasiz: birlik bilan
      // miqdor hisoblanmaydi, fayl havolasi yangilanmaydi.
      final d = ProductDetail.fromJson({
        'id': 1,
        'name': 'X',
        'units': [
          'шт',
          {'uomId': null, 'name': 'кор', 'factor': 12.0},
          {'uomId': 1, 'name': 'шт', 'factor': 1.0, 'base': true},
          {'uomId': 2, 'name': 'кор', 'factor': null},
        ],
        'images': [null, 7, {'imageUrl': '/a.jpg', 'main': true}],
        'specs': ['x', {'code': 'A', 'name': 'A'}],
        'files': [
          {'type': 'PDF', 'name': 'id yo\'q'},
          {'id': 9, 'type': 'VIDEO'},
        ],
      });

      expect(d.units.map((u) => u.uomId), [1]);
      expect(d.images, hasLength(1));
      expect(d.images.first.imageUrl, '/a.jpg');
      expect(d.specs.map((s) => s.code), ['A']);
      expect(d.files.map((f) => f.id), [9]);
    });

    test('ro\'yxat maydonlari ro\'yxat bo\'lmasa ham exception tashlamaydi', () {
      final d = ProductDetail.fromJson({
        'id': 1,
        'name': 'X',
        'units': 'шт',
        'images': {'imageUrl': '/a.jpg'},
        'similarProductIds': 4418,
        'specs': 5,
        'description': 'Matn',
        'files': true,
      });

      expect(d.units, isEmpty);
      expect(d.images, isEmpty);
      expect(d.similarProductIds, isEmpty);
      expect(d.specs, isEmpty);
      expect(d.files, isEmpty);
      // `description` obyekt bo'lmasa tavsif yo'q deb olinadi.
      expect(d.description, isNull);
    });

    test('bo\'sh va bo\'shliqdan iborat satrlar null bo\'ladi', () {
      final d = ProductDetail.fromJson({
        'id': 1,
        'name': 'X',
        'images': [
          {'imageUrl': '  ', 'mediumUrl': '', 'thumbnailUrl': '\t', 'main': true},
        ],
        'specs': [
          {'code': '', 'group': ' ', 'name': '', 'type': '', 'value': '',
           'colorCode': ''},
        ],
        'files': [
          {'id': 1, 'type': '', 'name': ' ', 'description': '', 'mimeType': '',
           'size': null, 'url': ''},
        ],
        'description': {'uz': '   ', 'ru': '', 'en': 'EN'},
      });

      expect(d.images.first.imageUrl, isNull);
      expect(d.images.first.mediumUrl, isNull);
      expect(d.images.first.thumbnailUrl, isNull);
      expect(d.specs.first.code, isNull);
      expect(d.specs.first.group, isNull);
      expect(d.specs.first.type, isNull);
      expect(d.files.first.name, isNull);
      expect(d.files.first.size, isNull);
      expect(d.files.first.url, isNull);
      // Bo'sh satr tavsif emas: til tanlovi keyingisiga tushadi.
      expect(d.description!.forLanguage('uz'), 'EN');
    });

    test('faqat bitta birlik bo\'lsa selector ko\'rsatilmaydi', () {
      final d = ProductDetail.fromJson({
        'id': 1,
        'name': 'X',
        'units': [
          {'uomId': 1, 'name': 'шт', 'factor': 1.0, 'base': true},
        ],
      });

      expect(d.units, hasLength(1));
      expect(d.hasUnitSelector, isFalse);
    });
  });
}
