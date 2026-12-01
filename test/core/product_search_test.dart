import 'package:flutter_djolis/core/product_search.dart';
import 'package:flutter_djolis/models/product.dart';
import 'package:flutter_test/flutter_test.dart';

Product p({
  int id = 1,
  String name = 'Shampun',
  String? brandName,
  String? code,
  String? barcode,
  String? ikpu,
  int? subcategoryId,
  int? brandId,
}) =>
    Product.fromJson({
      'id': id,
      'name': name,
      'brandName': brandName,
      'code': code,
      'barcode': barcode,
      'ikpu': ikpu,
      'subcategoryId': subcategoryId,
      'brandId': brandId,
    });

void main() {
  group('filtrlar', () {
    test('subcategoryId bo\'yicha filtrlaydi', () {
      final all = [p(id: 1, subcategoryId: 10), p(id: 2, subcategoryId: 20)];
      expect(filterProducts(all, subcategoryId: 10).map((e) => e.id), [1]);
    });

    test('brandId bo\'yicha filtrlaydi', () {
      final all = [p(id: 1, brandId: 5), p(id: 2, brandId: 6)];
      expect(filterProducts(all, brandId: 6).map((e) => e.id), [2]);
    });

    test('subkategoriya va brend AND bilan birikadi (Q111)', () {
      final all = [
        p(id: 1, subcategoryId: 10, brandId: 5),
        p(id: 2, subcategoryId: 10, brandId: 6),
        p(id: 3, subcategoryId: 20, brandId: 5),
      ];
      final got = filterProducts(all, subcategoryId: 10, brandId: 5);
      expect(got.map((e) => e.id), [1]);
    });

    test('filtrsiz hamma narsa qaytadi', () {
      final all = [p(id: 1), p(id: 2)];
      expect(filterProducts(all).length, 2);
    });

    test('subcategoryId si yo\'q mahsulot filtrda chiqmaydi', () {
      final all = [p(id: 1, subcategoryId: null), p(id: 2, subcategoryId: 10)];
      expect(filterProducts(all, subcategoryId: 10).map((e) => e.id), [2]);
    });
  });

  group('qidiruv', () {
    test('nom bo\'yicha, registrga sezgir emas', () {
      final all = [p(id: 1, name: 'Shampun Nivea'), p(id: 2, name: 'Sovun')];
      expect(filterProducts(all, query: 'NIVEA').map((e) => e.id), [1]);
    });

    test('brend nomi bo\'yicha', () {
      final all = [p(id: 1, brandName: 'Nivea'), p(id: 2, brandName: 'Dove')];
      expect(filterProducts(all, query: 'dove').map((e) => e.id), [2]);
    });

    test('har bir so\'z mos kelishi shart — biri mos kelmasa chiqmaydi', () {
      final all = [p(id: 1, name: 'Shampun', brandName: 'Nivea')];
      expect(filterProducts(all, query: 'shampun nivea').map((e) => e.id), [1]);
      expect(filterProducts(all, query: 'shampun dove'), isEmpty);
    });

    test('so\'zlar har xil maydonga mos kelishi mumkin', () {
      final all = [p(id: 1, name: 'Shampun', brandName: 'Nivea', code: '12345')];
      expect(filterProducts(all, query: 'shampun 12345').map((e) => e.id), [1]);
    });

    test('kod bo\'yicha: 5 belgidan boshlab substring', () {
      final all = [p(id: 1, code: 'AB123456')];
      expect(filterProducts(all, query: '12345').map((e) => e.id), [1]);
    });

    test('kod bo\'yicha: 5 belgidan qisqa so\'z aniq moslik talab qiladi', () {
      final all = [p(id: 1, code: 'AB123456'), p(id: 2, code: '1234')];
      // "1234" substring sifatida 1-mahsulotga ham tushardi; qisqa so'z uchun
      // faqat aniq moslik (Q44).
      expect(filterProducts(all, query: '1234').map((e) => e.id), [2]);
    });

    test('IKPU bo\'yicha: to\'liq kod va 5+ belgili qism (N21)', () {
      final all = [p(id: 1, ikpu: '10101001001000000'), p(id: 2)];
      expect(filterProducts(all, query: '10101001001000000').map((e) => e.id), [1]);
      expect(filterProducts(all, query: '0100100').map((e) => e.id), [1]);
    });

    test('IKPU bo\'yicha: 5 belgidan qisqa so\'z mos kelmaydi', () {
      final all = [p(id: 1, ikpu: '10101001001000000')];
      expect(filterProducts(all, query: '1010'), isEmpty);
    });

    test('shtrix-kod bo\'yicha ham ishlaydi', () {
      final all = [p(id: 1, barcode: '4780001234567')];
      expect(filterProducts(all, query: '478000').map((e) => e.id), [1]);
    });

    test('bo\'sh yoki faqat bo\'shliqdan iborat so\'rov hech narsani kesmaydi', () {
      final all = [p(id: 1), p(id: 2)];
      expect(filterProducts(all, query: '').length, 2);
      expect(filterProducts(all, query: '   ').length, 2);
      expect(filterProducts(all, query: null).length, 2);
    });

    test('ketma-ket bo\'shliqlar bitta ajratgich deb olinadi', () {
      final all = [p(id: 1, name: 'Shampun Nivea')];
      expect(filterProducts(all, query: 'shampun    nivea').map((e) => e.id), [1]);
    });

    test('qidiruv filtr bilan birga AND bo\'ladi', () {
      final all = [
        p(id: 1, name: 'Shampun', subcategoryId: 10),
        p(id: 2, name: 'Shampun', subcategoryId: 20),
      ];
      final got = filterProducts(all, subcategoryId: 20, query: 'shampun');
      expect(got.map((e) => e.id), [2]);
    });

    test('brendi yo\'q mahsulot brend bo\'yicha qidiruvda yiqilmaydi', () {
      final all = [p(id: 1, brandName: null, name: 'Sovun')];
      expect(filterProducts(all, query: 'nivea'), isEmpty);
    });
  });

  group('serverga uzatish kerak bo\'lgan so\'rovlar', () {
    test('*xxx — brend kodi, lokal katalogda bunday maydon yo\'q', () {
      expect(requiresServerSearch('shampun *niv'), isTrue);
    });

    test('oddiy so\'rov uchun server kerak emas', () {
      expect(requiresServerSearch('shampun nivea'), isFalse);
      expect(requiresServerSearch(''), isFalse);
      expect(requiresServerSearch(null), isFalse);
    });

    test('*xxx lokal ravishda hech narsaga mos kelmaydi', () {
      // Yulduzchani tashlab nom bo'yicha qidirsak, "nivea" nomli mahsulotlar
      // chiqib ketardi — server esa brend kodi bo'yicha boshqa ro'yxat
      // qaytaradi. Ikki joyda ikki xil natija bo'lmasligi uchun bo'sh.
      final all = [p(id: 1, brandName: 'Nivea', name: 'Nivea krem')];
      expect(filterProducts(all, query: '*nivea'), isEmpty);
      expect(requiresServerSearch('*nivea'), isTrue);
    });

    test('*xxx boshqa so\'z bilan birga bo\'lsa ham natija bo\'sh', () {
      final all = [p(id: 1, name: 'Shampun', brandName: 'Nivea')];
      expect(filterProducts(all, query: 'shampun *niv'), isEmpty);
    });
  });
}
