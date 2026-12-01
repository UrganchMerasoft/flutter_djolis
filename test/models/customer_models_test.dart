import 'dart:convert';

import 'package:flutter_djolis/models/end_customer.dart';
import 'package:flutter_djolis/models/retail_price.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String body) => jsonDecode(body) as Map<String, dynamic>;

/// `EndCustomerOutDTO`: §20.3 dagi hamma maydon bilan.
const _fullCustomer = '''
{"id":31,"customerId":1205,"customerName":"Shifo Med clinic",
 "name":"Jasur Aliyev","phone":"998901234567","email":"jasur@example.com",
 "address":"Tashkent, Chilonzor 9, house 12","latitude":41.2856,"longitude":69.2034,
 "attributes":{"birthYear":1990},"notes":"Evening delivery",
 "status":"ACTIVE","consentAt":"2026-10-13T10:15:00","source":"ESHOP",
 "insertAt":"2026-10-13T10:15:00","updatedAt":"2026-10-13T11:20:00",
 "insertUserId":null,"lastUpdateUserId":null,"insertCustomerId":1205}
''';

/// Hamma ixtiyoriy maydoni `null` bo'lgan qator — anonimlashtirilgan yozuvning
/// haqiqiy shakli (§20.3: ism `Anonymized #<id>`, kontakt maydonlari `null`).
const _nullCustomer = '''
{"id":32,"customerId":null,"customerName":null,"name":"Anonymized #32",
 "phone":null,"email":null,"address":null,"latitude":null,"longitude":null,
 "attributes":null,"notes":null,"status":"ANONYMIZED","consentAt":null,
 "source":"STAFF","insertAt":null,"updatedAt":null,"insertUserId":null,
 "lastUpdateUserId":null,"insertCustomerId":null}
''';

/// Ixtiyoriy kalitlarning **o'zi yo'q** qator (uchinchi holat).
const _sparseCustomer = '{"id":33,"name":"Dilnoza","status":"INACTIVE"}';

/// `ResolvedRetailPriceDTO`: §20.4 dagi hamma maydon bilan.
const _fullPrice = '''
{"productId":501,"unitPrice":1000000,"currencyId":"UZS","source":"CUSTOMER",
 "converted":false,"originalUnitPrice":1000000,"originalCurrencyId":"UZS",
 "retailPriceId":9}
''';

/// `source = NONE` qatori: narx yo'q, uch maydon `null` (§20.4 misoli).
const _nonePrice = '''
{"productId":503,"unitPrice":null,"currencyId":"UZS","source":"NONE",
 "converted":false,"originalUnitPrice":null,"originalCurrencyId":null,
 "retailPriceId":null}
''';

const _sparsePrice = '{"productId":504}';

void main() {
  group('EndCustomer — to\'liq javob', () {
    test('hamma maydonni o\'qiydi', () {
      final c = EndCustomer.fromJson(_json(_fullCustomer));

      expect(c.id, 31);
      expect(c.customerId, 1205);
      expect(c.customerName, 'Shifo Med clinic');
      expect(c.name, 'Jasur Aliyev');
      expect(c.phone, '998901234567');
      expect(c.email, 'jasur@example.com');
      expect(c.address, 'Tashkent, Chilonzor 9, house 12');
      expect(c.latitude, 41.2856);
      expect(c.longitude, 69.2034);
      expect(c.attributes, {'birthYear': 1990});
      expect(c.notes, 'Evening delivery');
      expect(c.status, 'ACTIVE');
      expect(c.consentAt, DateTime.utc(2026, 10, 13, 10, 15));
      expect(c.source, 'ESHOP');
      expect(c.insertAt, DateTime.utc(2026, 10, 13, 10, 15));
      expect(c.updatedAt, DateTime.utc(2026, 10, 13, 11, 20));
      expect(c.insertUserId, isNull);
      expect(c.lastUpdateUserId, isNull);
      expect(c.insertCustomerId, 1205);
    });

    test('telefon serverda saqlangan shaklida qoladi (formatlash ekranning ishi)',
        () {
      // Server raqamlarni mamlakat kodi bilan saqlaydi; model uni
      // "+998 90 ..." ga o'girmaydi, aks holda tahrirda qaysi shakl
      // yuborilishi noaniq bo'lardi.
      expect(EndCustomer.fromJson(_json(_fullCustomer)).phone, '998901234567');
    });

    test('ACTIVE qator faol va tahrirlanadi', () {
      final c = EndCustomer.fromJson(_json(_fullCustomer));

      expect(c.isActive, isTrue);
      expect(c.isAnonymized, isFalse);
      expect(c.isEditable, isTrue);
    });
  });

  group('EndCustomer — hammasi null', () {
    test('ixtiyoriy maydonlar null bo\'lib qoladi', () {
      final c = EndCustomer.fromJson(_json(_nullCustomer));

      expect(c.id, 32);
      expect(c.name, 'Anonymized #32');
      expect(c.status, 'ANONYMIZED');
      expect(c.customerId, isNull);
      expect(c.customerName, isNull);
      expect(c.phone, isNull);
      expect(c.email, isNull);
      expect(c.address, isNull);
      expect(c.latitude, isNull);
      expect(c.longitude, isNull);
      expect(c.attributes, isNull);
      expect(c.notes, isNull);
      expect(c.consentAt, isNull);
      expect(c.insertAt, isNull);
      expect(c.updatedAt, isNull);
      expect(c.insertCustomerId, isNull);
    });

    test('ANONYMIZED qator na faol, na tahrirlanadigan', () {
      final c = EndCustomer.fromJson(_json(_nullCustomer));

      expect(c.isAnonymized, isTrue);
      expect(c.isActive, isFalse);
      // Tugma oldindan chizilmaydi: server `409 END_CUSTOMER_ANONYMIZED` berardi.
      expect(c.isEditable, isFalse);
    });

    test('STAFF manbasi ham o\'qiladi (ilova xodim qatorlarini ham ko\'rsatadi)',
        () {
      expect(EndCustomer.fromJson(_json(_nullCustomer)).source, 'STAFF');
    });
  });

  group('EndCustomer — ixtiyoriy kalitlar umuman yo\'q', () {
    test('yo\'q satr maydonlari bo\'sh satr emas, null', () {
      final c = EndCustomer.fromJson(_json(_sparseCustomer));

      expect(c.phone, isNull);
      expect(c.email, isNull);
      expect(c.address, isNull);
      expect(c.notes, isNull);
      expect(c.customerName, isNull);
      expect(c.source, isNull);
    });

    test('customerId yo\'q bo\'lsa 0 emas, null', () {
      final c = EndCustomer.fromJson(_json(_sparseCustomer));

      expect(c.customerId, isNull);
      expect(c.customerId, isNot(0));
    });

    test('koordinatalar yo\'q bo\'lsa 0.0 emas, null (0,0 — Atlantika okeani)',
        () {
      final c = EndCustomer.fromJson(_json(_sparseCustomer));

      expect(c.latitude, isNull);
      expect(c.longitude, isNull);
      expect(c.latitude, isNot(0.0));
    });

    test('attributes yo\'q bo\'lsa bo\'sh map emas, null', () {
      final c = EndCustomer.fromJson(_json(_sparseCustomer));

      expect(c.attributes, isNull);
      // Bo'sh map "sozlangan, lekin bo'sh" degan boshqa ma'noni berardi.
      expect(c.attributes, isNot(<String, Object?>{}));
    });

    test('sanalar yo\'q bo\'lsa fabrikatsiya qilinmaydi', () {
      final c = EndCustomer.fromJson(_json(_sparseCustomer));

      expect(c.consentAt, isNull);
      expect(c.insertAt, isNull);
      expect(c.updatedAt, isNull);
    });

    test('consentAt yo\'qligi "rozilik berilgan" bo\'lib ko\'rinmaydi', () {
      // Teskarisi (sanani `insertAt` dan olish) roziligi yo'q bemorni
      // rozilik bergan qilib ko'rsatardi.
      expect(EndCustomer.fromJson(_json(_sparseCustomer)).consentAt, isNull);
    });

    test('INACTIVE qator faol emas, lekin tahrirlanadi', () {
      final c = EndCustomer.fromJson(_json(_sparseCustomer));

      expect(c.isActive, isFalse);
      expect(c.isAnonymized, isFalse);
      // `isEditable` — `isActive` ning teskarisi emas.
      expect(c.isEditable, isTrue);
    });
  });

  group('EndCustomer — buzuq javob exception tashlamaydi', () {
    test('noto\'g\'ri turdagi maydonlar yiqitmaydi', () {
      final c = EndCustomer.fromJson(_json(
        '{"id":7,"name":5,"status":true,"phone":[],"customerId":"1205",'
        '"latitude":"41.28","attributes":"birthYear","insertAt":123}',
      ));

      expect(c.id, 7);
      expect(c.name, '');
      expect(c.status, '');
      expect(c.phone, isNull);
      // Satr bo'lib kelgan **butun son** raqamga aylantirilmaydi.
      expect(c.customerId, isNull);
      // Koordinata esa `parseMoney` qoidasi bo'yicha o'qiladi: satrdagi son
      // qabul qilinadi (pul maydonlari ham shunday keladi).
      expect(c.latitude, 41.28);
      expect(c.attributes, isNull);
      expect(c.insertAt, isNull);
    });

    test('son bo\'lmagan satrli koordinata null', () {
      final c = EndCustomer.fromJson(_json('{"id":12,"name":"X","latitude":"shimol"}'));

      expect(c.latitude, isNull);
    });

    test('noma\'lum status yiqitmaydi: hamma helper false bo\'ladi', () {
      final c = EndCustomer.fromJson(_json('{"id":8,"name":"X","status":"MERGED"}'));

      expect(c.status, 'MERGED');
      expect(c.isActive, isFalse);
      expect(c.isAnonymized, isFalse);
      // Noma'lum status tahrirni to'xtatmaydi — server qarori hal qiladi.
      expect(c.isEditable, isTrue);
    });

    test('bo\'sh satrli ism va status null emas, bo\'sh satr bo\'lib qoladi', () {
      final c = EndCustomer.fromJson(_json('{"id":9,"name":"   ","status":""}'));

      expect(c.name, '');
      expect(c.isActive, isFalse);
    });

    test('NaN koordinata o\'tmaydi', () {
      final c = EndCustomer.fromJson(
        <String, dynamic>{'id': 10, 'name': 'X', 'latitude': double.nan},
      );

      expect(c.latitude, isNull);
    });

    test('kasr customerId jimgina yaxlitlanmaydi', () {
      final c = EndCustomer.fromJson(_json('{"id":11,"name":"X","customerId":1205.5}'));

      expect(c.customerId, isNull);
    });
  });

  group('EndCustomer.tryParse', () {
    test('to\'g\'ri qator o\'qiladi', () {
      expect(EndCustomer.tryParse(_json(_fullCustomer)), isNotNull);
    });

    test('obyekt bo\'lmagan element null', () {
      expect(EndCustomer.tryParse('mijoz'), isNull);
      expect(EndCustomer.tryParse(42), isNull);
      expect(EndCustomer.tryParse(null), isNull);
      expect(EndCustomer.tryParse(<Object?>[]), isNull);
    });

    test('idsiz qator null: uni tahrirlab ham, aktivlashtirib ham bo\'lmaydi', () {
      expect(EndCustomer.tryParse(_json('{"name":"Jasur","status":"ACTIVE"}')), isNull);
    });

    test('id 0 yoki manfiy bo\'lsa null', () {
      expect(EndCustomer.tryParse(_json('{"id":0,"name":"X"}')), isNull);
      expect(EndCustomer.tryParse(_json('{"id":-3,"name":"X"}')), isNull);
    });

    test('faqat id bo\'lgan qator baribir qaytariladi', () {
      final c = EndCustomer.tryParse(_json('{"id":34}'));

      expect(c, isNotNull);
      expect(c!.id, 34);
      expect(c.name, '');
    });
  });

  group('EndCustomer — status konstantalari', () {
    test('§20.3 sanagan uchta qiymat', () {
      expect(EndCustomer.statuses, {'ACTIVE', 'INACTIVE', 'ANONYMIZED'});
    });
  });

  group('RetailPrice — to\'liq javob', () {
    test('hamma maydonni o\'qiydi', () {
      final p = RetailPrice.fromJson(_json(_fullPrice));

      expect(p.productId, 501);
      expect(p.unitPrice, 1000000);
      expect(p.currencyId, 'UZS');
      expect(p.source, 'CUSTOMER');
      expect(p.converted, isFalse);
      expect(p.originalUnitPrice, 1000000);
      expect(p.originalCurrencyId, 'UZS');
      expect(p.retailPriceId, 9);
    });

    test('CUSTOMER manbasi: o\'z narxi, tavsiya emas', () {
      final p = RetailPrice.fromJson(_json(_fullPrice));

      expect(p.hasPrice, isTrue);
      expect(p.isCustomerPrice, isTrue);
      expect(p.isRecommended, isFalse);
    });

    test('RRP manbasi "tavsiya etilgan" deb belgilanadi', () {
      final p = RetailPrice.fromJson(_json(
        '{"productId":502,"unitPrice":300000,"currencyId":"UZS","source":"RRP",'
        '"converted":false,"retailPriceId":7}',
      ));

      expect(p.isRecommended, isTrue);
      expect(p.isCustomerPrice, isFalse);
      expect(p.hasPrice, isTrue);
    });

    test('converted: true da asl narx va valyuta o\'qiladi', () {
      final p = RetailPrice.fromJson(_json(
        '{"productId":505,"unitPrice":1250000,"currencyId":"UZS","source":"CUSTOMER",'
        '"converted":true,"originalUnitPrice":100,"originalCurrencyId":"USD",'
        '"retailPriceId":11}',
      ));

      expect(p.converted, isTrue);
      expect(p.originalUnitPrice, 100);
      expect(p.originalCurrencyId, 'USD');
    });

    test('1E+6 shaklidagi narx o\'qiladi', () {
      final p = RetailPrice.fromJson(_json('{"productId":506,"unitPrice":1E+6}'));

      expect(p.unitPrice, 1000000);
    });
  });

  group('RetailPrice — hammasi null (source = NONE)', () {
    test('narxsiz qator o\'qiladi va narx fabrikatsiya qilinmaydi', () {
      final p = RetailPrice.fromJson(_json(_nonePrice));

      expect(p.productId, 503);
      expect(p.source, 'NONE');
      expect(p.unitPrice, isNull);
      // `0` bo'lsa mahsulot "bepul" bo'lib ko'rinardi.
      expect(p.unitPrice, isNot(0));
      expect(p.originalUnitPrice, isNull);
      expect(p.originalCurrencyId, isNull);
      expect(p.retailPriceId, isNull);
      expect(p.hasPrice, isFalse);
    });

    test('currencyId NONE da ham keladi (kompaniyaning chakana valyutasi)', () {
      expect(RetailPrice.fromJson(_json(_nonePrice)).currencyId, 'UZS');
    });

    test('NONE na o\'z narxi, na tavsiya', () {
      final p = RetailPrice.fromJson(_json(_nonePrice));

      expect(p.isCustomerPrice, isFalse);
      expect(p.isRecommended, isFalse);
    });
  });

  group('RetailPrice — ixtiyoriy kalitlar umuman yo\'q', () {
    test('yo\'q maydonlar null, converted esa false', () {
      final p = RetailPrice.fromJson(_json(_sparsePrice));

      expect(p.productId, 504);
      expect(p.unitPrice, isNull);
      expect(p.currencyId, isNull);
      expect(p.originalUnitPrice, isNull);
      expect(p.originalCurrencyId, isNull);
      expect(p.retailPriceId, isNull);
      expect(p.converted, isFalse);
    });

    test('source yo\'q bo\'lsa CUSTOMER deb taxmin qilinmaydi', () {
      final p = RetailPrice.fromJson(_json(_sparsePrice));

      expect(p.source, '');
      expect(p.isCustomerPrice, isFalse);
      expect(p.isRecommended, isFalse);
    });

    test('currencyId yo\'q bo\'lsa UZS deb to\'ldirilmaydi', () {
      // Valyutani o'ylab topish narxni butunlay boshqa summa qilib ko'rsatardi.
      expect(RetailPrice.fromJson(_json(_sparsePrice)).currencyId, isNull);
    });
  });

  group('RetailPrice — buzuq javob exception tashlamaydi', () {
    test('noto\'g\'ri turdagi maydonlar yiqitmaydi', () {
      final p = RetailPrice.fromJson(_json(
        '{"productId":507,"unitPrice":"1000000","currencyId":5,"source":[],'
        '"converted":"true","retailPriceId":9.5}',
      ));

      expect(p.productId, 507);
      // `parseMoney` qoidasi: satrdagi son qabul qilinadi (server pulni
      // ba'zan `1E+6` ko'rinishida beradi, shuning uchun o'quvchi yumshoq).
      expect(p.unitPrice, 1000000);
      expect(p.currencyId, isNull);
      expect(p.source, '');
      // `"true"` qabul qilinmaydi: soxta "o'girilgan" izohi chiqmaydi.
      expect(p.converted, isFalse);
      expect(p.retailPriceId, isNull);
    });

    test('son bo\'lmagan satrli narx null (bepul bo\'lib ko\'rinmaydi)', () {
      final p = RetailPrice.fromJson(_json('{"productId":511,"unitPrice":"kelishuv"}'));

      expect(p.unitPrice, isNull);
      expect(p.hasPrice, isFalse);
    });

    test('noma\'lum manba yiqitmaydi, faqat helperlar false bo\'ladi', () {
      final p = RetailPrice.fromJson(_json(
        '{"productId":508,"unitPrice":5000,"source":"CAMPAIGN"}',
      ));

      expect(p.source, 'CAMPAIGN');
      expect(p.isCustomerPrice, isFalse);
      expect(p.isRecommended, isFalse);
      // Narx bor — ko'rsatish baribir mumkin.
      expect(p.hasPrice, isTrue);
    });

    test('hasPrice manbaga emas, narxning o\'ziga qaraydi', () {
      final noneWithPrice = RetailPrice.fromJson(
        _json('{"productId":509,"unitPrice":7000,"source":"NONE"}'),
      );
      final customerWithoutPrice = RetailPrice.fromJson(
        _json('{"productId":510,"unitPrice":null,"source":"CUSTOMER"}'),
      );

      expect(noneWithPrice.hasPrice, isTrue);
      expect(customerWithoutPrice.hasPrice, isFalse);
    });
  });

  group('RetailPrice.tryParse', () {
    test('to\'g\'ri element o\'qiladi', () {
      expect(RetailPrice.tryParse(_json(_fullPrice)), isNotNull);
    });

    test('obyekt bo\'lmagan element null', () {
      expect(RetailPrice.tryParse('narx'), isNull);
      expect(RetailPrice.tryParse(null), isNull);
      expect(RetailPrice.tryParse(1000000), isNull);
    });

    test('productId siz yoki musbat bo\'lmagan element null', () {
      expect(RetailPrice.tryParse(_json('{"unitPrice":1000}')), isNull);
      expect(RetailPrice.tryParse(_json('{"productId":0,"unitPrice":1000}')), isNull);
      expect(RetailPrice.tryParse(_json('{"productId":-5}')), isNull);
    });

    test('narxsiz (NONE) element tashlanmaydi', () {
      // Uni yashirish mahsulot kartasida eski narxni qoldirib ketardi.
      expect(RetailPrice.tryParse(_json(_nonePrice)), isNotNull);
    });
  });
}
