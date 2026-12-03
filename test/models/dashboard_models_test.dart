import 'dart:convert';

import 'package:flutter_djolis/models/cashback.dart';
import 'package:flutter_djolis/models/customer_profile.dart';
import 'package:flutter_djolis/models/debt_amount.dart';
import 'package:flutter_djolis/models/timeline_entry.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String body) => jsonDecode(body) as Map<String, dynamic>;

/// `GET /eshop/cashback` ning bitta hamyoni: §3 dagi hamma maydon bilan.
const _fullWallet = '''
{"currencyId":"UZS","currencyName":"So'm","balance":125000,
 "updatedAt":"2026-10-22T10:15:00","held":20000,"available":105000,
 "pending":30000}
''';

/// `GET /eshop/profile` ning to'liq javobi (§7).
const _fullProfile = '''
{"id":4410,"name":"Clinic A","phone":"+998901234567",
 "address":"Tashkent, Yunusobod 12","tin":"301234567","priceTypeId":3,
 "priceTypeName":"Dealer","creditLimit":1000.00,
 "debts":[{"currencyId":"USD","amount":190.00}],
 "contractNumber":"D-2026/015","contractDate":"2026-01-10",
 "contractValidDate":"2026-12-31"}
''';

/// Timeline'ning buyurtma qatori: `invoiceIds` **bor**, kassa maydonlari yo'q.
const _orderRow = '''
{"type":"SALES_ORDER","id":9012,"number":"SO-009012","date":"2026-10-22",
 "time":"2026-10-22T10:15:00","status":"ACCEPTED","source":"ESHOP",
 "totals":[{"currencyId":"UZS","amount":252000}],"invoiceIds":[771,772]}
''';

/// Faktura qatori: `orderId` bor, `invoiceIds` **yo'q**.
const _invoiceRow = '''
{"type":"MIXED_INVOICE","id":771,"number":"MI-000771","date":"2026-10-22",
 "time":"2026-10-22T14:00:00","status":"POSTED","source":"CONSIGNMENT",
 "totals":[{"currencyId":"UZS","amount":252000},{"currencyId":"USD","amount":20}],
 "orderId":9012}
''';

/// Kassa qatori: `direction` / `cashPlaceName` / `accountType` bor,
/// `notes` esa `null` bo'lib keladi (misoldagi yagona joy).
const _cashRow = '''
{"type":"CASH","id":5501,"number":"PAY-5501","date":"2026-10-21",
 "time":"2026-10-21T16:40:00","status":"POSTED","notes":null,
 "totals":[{"currencyId":"UZS","amount":100000}],"direction":"INFLOW",
 "cashPlaceName":"Payme","accountType":"TERMINAL"}
''';

void main() {
  group('DebtAmount', () {
    test('to\'liq qatorni o\'qiydi', () {
      final d = DebtAmount.fromJson(_json('{"currencyId":"USD","amount":190.00}'));

      expect(d.currencyId, 'USD');
      expect(d.amount, 190.0);
    });

    test('manfiy summa saqlanadi: oldindan to\'lov', () {
      final d = DebtAmount.fromJson(_json('{"currencyId":"USD","amount":-45.5}'));

      expect(d.amount, -45.5);
    });

    test('eksponentali son o\'qiladi (1E+3 ko\'rinishi)', () {
      final d = DebtAmount.fromJson(_json('{"currencyId":"UZS","amount":1E+3}'));

      expect(d.amount, 1000.0);
    });

    test('noto\'g\'ri turdagi summa exception tashlamaydi', () {
      final d = DebtAmount.fromJson(_json('{"currencyId":"USD","amount":true}'));

      expect(d.amount, 0);
    });

    test('tryParse: summasiz qator null (0 bo\'lib fabrikatsiya qilinmaydi)', () {
      expect(DebtAmount.tryParse(_json('{"currencyId":"USD"}')), isNull);
      expect(DebtAmount.tryParse(_json('{"currencyId":"USD","amount":true}')), isNull);
    });

    test('tryParse: valyutasiz qator null', () {
      expect(DebtAmount.tryParse(_json('{"amount":190}')), isNull);
      expect(DebtAmount.tryParse(_json('{"currencyId":"  ","amount":190}')), isNull);
    });

    test('tryParse: obyekt bo\'lmagan element null', () {
      expect(DebtAmount.tryParse('buzuq'), isNull);
      expect(DebtAmount.tryParse(null), isNull);
    });

    test('listFrom: buzuq element tashlanadi, qolgani qaytadi', () {
      final list = DebtAmount.listFrom(jsonDecode(
        '[{"currencyId":"USD","amount":190},"buzuq",{"currencyId":"UZS","amount":5}]',
      ));

      expect(list.map((d) => d.currencyId), ['USD', 'UZS']);
    });

    test('listFrom: massiv bo\'lmasa bo\'sh ro\'yxat (model tashlamaydi)', () {
      expect(DebtAmount.listFrom(_json('{}')), isEmpty);
      expect(DebtAmount.listFrom(null), isEmpty);
    });
  });

  group('CashbackWallet', () {
    test('to\'liq hamyonni o\'qiydi', () {
      final w = CashbackWallet.fromJson(_json(_fullWallet));

      expect(w.currencyId, 'UZS');
      expect(w.currencyName, 'So\'m');
      expect(w.balance, 125000);
      expect(w.updatedAt, '2026-10-22T10:15:00');
      expect(w.held, 20000);
      expect(w.available, 105000);
      expect(w.pending, 30000);
    });

    test('manfiy balance to\'g\'ri holat: saqlanadi', () {
      final w = CashbackWallet.fromJson(
        _json('{"currencyId":"UZS","balance":-1500,"held":0,"available":0,"pending":0}'),
      );

      expect(w.balance, -1500);
    });

    test('hamma maydon null bo\'lsa null bo\'lib qoladi', () {
      final w = CashbackWallet.fromJson(_json(
        '{"currencyId":null,"currencyName":null,"balance":null,"updatedAt":null,'
        '"held":null,"available":null,"pending":null}',
      ));

      expect(w.currencyId, isNull);
      expect(w.currencyName, isNull);
      expect(w.balance, isNull);
      expect(w.updatedAt, isNull);
      expect(w.held, isNull);
      expect(w.available, isNull);
      expect(w.pending, isNull);
    });

    test('maydonlar umuman bo\'lmasa 0 yoki bo\'sh satr paydo bo\'lmaydi', () {
      final w = CashbackWallet.fromJson(_json('{}'));

      expect(w.balance, isNull);
      expect(w.held, isNull);
      expect(w.available, isNull);
      expect(w.pending, isNull);
      expect(w.currencyId, isNull);
      expect(w.currencyName, isNull);
      expect(w.balance, isNot(0));
      expect(w.currencyId, isNot(''));
    });

    test('noto\'g\'ri turdagi maydon null bo\'ladi, exception emas', () {
      final w = CashbackWallet.fromJson(
        _json('{"currencyId":7,"balance":{},"available":[],"updatedAt":5}'),
      );

      expect(w.currencyId, isNull);
      expect(w.balance, isNull);
      expect(w.available, isNull);
      expect(w.updatedAt, isNull);
    });

    test('hasAvailable: summa noldan katta bo\'lsa true', () {
      expect(CashbackWallet.fromJson(_json('{"available":105000}')).hasAvailable, isTrue);
    });

    test('hasAvailable: nol summada false', () {
      expect(CashbackWallet.fromJson(_json('{"available":0}')).hasAvailable, isFalse);
    });

    test('hasAvailable: maydon yo\'q bo\'lsa ham false', () {
      expect(CashbackWallet.fromJson(_json('{"balance":125000}')).hasAvailable, isFalse);
    });

    test('none: hamma maydoni null, hasAvailable false', () {
      expect(CashbackWallet.none.available, isNull);
      expect(CashbackWallet.none.balance, isNull);
      expect(CashbackWallet.none.currencyId, isNull);
      expect(CashbackWallet.none.hasAvailable, isFalse);
    });
  });

  group('CashbackCampaign', () {
    test('to\'liq kampaniyani o\'qiydi', () {
      final c = CashbackCampaign.fromJson(_json(
        '{"id":3,"name":"Juma bonusi","extraPercent":2,"ruleType":"WEEKLY",'
        '"daysOfWeek":[5]}',
      ));

      expect(c.id, 3);
      expect(c.name, 'Juma bonusi');
      expect(c.extraPercent, 2);
      expect(c.ruleType, 'WEEKLY');
      expect(c.daysOfWeek, [5]);
    });

    test('daysOfWeek maydoni yo\'q bo\'lsa null, bo\'sh massiv emas', () {
      final c = CashbackCampaign.fromJson(
        _json('{"id":4,"name":"8-mart","extraPercent":3,"ruleType":"DATE_RANGE"}'),
      );

      expect(c.daysOfWeek, isNull);
      // "Kun bo'yicha ishlamaydi" bo'sh ro'yxat bilan bir xil emas.
      expect(c.daysOfWeek, isNot(<int>[]));
    });

    test('daysOfWeek bo\'sh massiv bo\'lsa bo\'sh ro\'yxat (null emas)', () {
      final c = CashbackCampaign.fromJson(
        _json('{"id":4,"name":"X","extraPercent":1,"ruleType":"WEEKLY","daysOfWeek":[]}'),
      );

      expect(c.daysOfWeek, isEmpty);
      expect(c.daysOfWeek, isNotNull);
    });

    test('noma\'lum ruleType xom satr bo\'lib omon qoladi', () {
      final c = CashbackCampaign.fromJson(
        _json('{"id":9,"name":"Yangi","extraPercent":5,"ruleType":"MONTHLY_XYZ"}'),
      );

      expect(c.ruleType, 'MONTHLY_XYZ');
    });

    test('nullable maydonlar yo\'q bo\'lsa 0 yoki bo\'sh satr paydo bo\'lmaydi', () {
      final c = CashbackCampaign.fromJson(_json('{"id":3}'));

      expect(c.name, isNull);
      expect(c.extraPercent, isNull);
      expect(c.extraPercent, isNot(0));
      expect(c.ruleType, '');
    });

    test('noto\'g\'ri turdagi maydon null bo\'ladi, exception emas', () {
      final c = CashbackCampaign.fromJson(
        _json('{"id":3,"name":12,"extraPercent":"ko\'p","daysOfWeek":"juma"}'),
      );

      expect(c.name, isNull);
      expect(c.extraPercent, isNull);
      expect(c.daysOfWeek, isNull);
    });

    test('tryParse: id siz yoki obyekt bo\'lmagan element null', () {
      expect(CashbackCampaign.tryParse(_json('{"name":"Juma"}')), isNull);
      expect(CashbackCampaign.tryParse(_json('{"id":0,"name":"Juma"}')), isNull);
      expect(CashbackCampaign.tryParse('buzuq'), isNull);
    });

    test('daysOfWeek ichidagi buzuq element tashlanadi', () {
      final c = CashbackCampaign.fromJson(
        _json('{"id":3,"ruleType":"WEEKLY","daysOfWeek":[5,"juma",6.5,7]}'),
      );

      expect(c.daysOfWeek, [5, 7]);
    });
  });

  group('CashbackHistoryEntry', () {
    test('to\'liq qatorni o\'qiydi', () {
      final e = CashbackHistoryEntry.fromJson(_json(
        '{"id":88,"createdAt":"2026-10-22T10:15:00","type":"EARNED","amount":3780,'
        '"currencyId":"UZS","sourceType":"MIXED_INVOICE","sourceId":771,'
        '"sourceNumber":"MI-000771","percentUsed":1.5}',
      ));

      expect(e.id, 88);
      expect(e.createdAt, DateTime.utc(2026, 10, 22, 10, 15));
      expect(e.type, 'EARNED');
      expect(e.amount, 3780);
      expect(e.currencyId, 'UZS');
      expect(e.sourceType, 'MIXED_INVOICE');
      expect(e.sourceId, 771);
      expect(e.sourceNumber, 'MI-000771');
      expect(e.percentUsed, 1.5);
    });

    test('yangi qatorlarda percentUsed null bo\'lib keladi', () {
      final e = CashbackHistoryEntry.fromJson(
        _json('{"id":88,"type":"EARNED","amount":3780,"percentUsed":null}'),
      );

      expect(e.percentUsed, isNull);
    });

    test('isHold: faqat HOLD qatori, balance o\'zgarmaydigan tur', () {
      final hold = CashbackHistoryEntry.fromJson(_json('{"id":1,"type":"HOLD"}'));

      expect(hold.isHold, isTrue);
      expect(hold.isRelease, isFalse);
    });

    test('isRelease: faqat RELEASE qatori', () {
      final release = CashbackHistoryEntry.fromJson(_json('{"id":2,"type":"RELEASE"}'));

      expect(release.isRelease, isTrue);
      expect(release.isHold, isFalse);
    });

    test('hujjatdagi qolgan turlar na hold, na release', () {
      const types = [
        'EARNED',
        'REVERSED',
        'REDEEMED',
        'REDEEM_CANCELLED',
        'RETURN_CLAWBACK',
        'RETURN_CLAWBACK_REVERSED',
      ];
      for (final type in types) {
        final e = CashbackHistoryEntry.fromJson(_json('{"id":1,"type":"$type"}'));
        expect(e.type, type);
        expect(e.isHold, isFalse, reason: type);
        expect(e.isRelease, isFalse, reason: type);
      }
    });

    test('noma\'lum type ilovani yiqitmaydi: xom satr bo\'lib qoladi', () {
      final e = CashbackHistoryEntry.fromJson(
        _json('{"id":3,"type":"EXPIRED_IN_2027","amount":10}'),
      );

      expect(e.type, 'EXPIRED_IN_2027');
      expect(e.isHold, isFalse);
      expect(e.isRelease, isFalse);
    });

    test('eski qatorning sourceType qiymati ham o\'tadi', () {
      final e = CashbackHistoryEntry.fromJson(
        _json('{"id":3,"type":"EARNED","sourceType":"REDEMPTION"}'),
      );

      expect(e.sourceType, 'REDEMPTION');
    });

    test('manba maydonlari yo\'q bo\'lsa 0 yoki bo\'sh satr emas, null', () {
      final e = CashbackHistoryEntry.fromJson(_json('{"id":3,"type":"HOLD"}'));

      expect(e.sourceId, isNull);
      expect(e.sourceNumber, isNull);
      expect(e.sourceId, isNot(0));
      expect(e.sourceNumber, isNot(''));
      expect(e.amount, isNull);
      expect(e.createdAt, isNull);
      expect(e.currencyId, isNull);
    });

    test('noto\'g\'ri turdagi maydon null bo\'ladi, exception emas', () {
      final e = CashbackHistoryEntry.fromJson(_json(
        '{"id":3,"type":"EARNED","amount":true,"sourceId":"771","createdAt":9,'
        '"currencyId":[]}',
      ));

      expect(e.amount, isNull);
      expect(e.sourceId, isNull);
      expect(e.createdAt, isNull);
      expect(e.currencyId, isNull);
    });

    test('tryParse: id siz yoki obyekt bo\'lmagan element null', () {
      expect(CashbackHistoryEntry.tryParse(_json('{"type":"EARNED"}')), isNull);
      expect(CashbackHistoryEntry.tryParse(42), isNull);
    });
  });

  group('CustomerProfile', () {
    test('to\'liq profilni o\'qiydi', () {
      final p = CustomerProfile.fromJson(_json(_fullProfile));

      expect(p.id, 4410);
      expect(p.name, 'Clinic A');
      expect(p.phone, '+998901234567');
      expect(p.address, 'Tashkent, Yunusobod 12');
      expect(p.tin, '301234567');
      expect(p.priceTypeId, 3);
      expect(p.priceTypeName, 'Dealer');
      expect(p.creditLimit, 1000.0);
      expect(p.debts.single.currencyId, 'USD');
      expect(p.debts.single.amount, 190.0);
      expect(p.contractNumber, 'D-2026/015');
      expect(p.contractDate, DateTime.utc(2026, 1, 10));
      expect(p.contractValidDate, DateTime.utc(2026, 12, 31));
      expect(p.hasContract, isTrue);
    });

    test('salesHold: true o\'qiladi, yo\'q yoki null bo\'lsa false (2026-12-03)',
        () {
      expect(
        CustomerProfile.fromJson(_json('{"id":4410,"debts":[],"salesHold":true}'))
            .salesHold,
        isTrue,
      );
      expect(
        CustomerProfile.fromJson(
                _json('{"id":4410,"debts":[],"salesHold":false}'))
            .salesHold,
        isFalse,
      );
      // Deploydan oldingi server maydonni bermaydi.
      expect(
        CustomerProfile.fromJson(_json('{"id":4410,"debts":[]}')).salesHold,
        isFalse,
      );
      expect(
        CustomerProfile.fromJson(_json('{"id":4410,"debts":[],"salesHold":null}'))
            .salesHold,
        isFalse,
      );
    });

    test('shartnoma uchligi birga null: hasContract false', () {
      final p = CustomerProfile.fromJson(_json(
        '{"id":4410,"name":"Clinic A","debts":[],"contractNumber":null,'
        '"contractDate":null,"contractValidDate":null}',
      ));

      expect(p.contractNumber, isNull);
      expect(p.contractDate, isNull);
      expect(p.contractValidDate, isNull);
      expect(p.hasContract, isFalse);
    });

    test('uchligining bittasi yetmasa ham qator chizilmaydi', () {
      final p = CustomerProfile.fromJson(_json(
        '{"id":4410,"debts":[],"contractNumber":"D-2026/015",'
        '"contractDate":"2026-01-10","contractValidDate":null}',
      ));

      expect(p.hasContract, isFalse);
    });

    test('nullable maydonlar yo\'q bo\'lsa 0 yoki bo\'sh satr paydo bo\'lmaydi', () {
      final p = CustomerProfile.fromJson(_json('{"id":4410,"debts":[]}'));

      expect(p.name, isNull);
      expect(p.phone, isNull);
      expect(p.address, isNull);
      expect(p.tin, isNull);
      expect(p.priceTypeId, isNull);
      expect(p.priceTypeName, isNull);
      expect(p.creditLimit, isNull);
      expect(p.priceTypeId, isNot(0));
      expect(p.creditLimit, isNot(0));
      expect(p.phone, isNot(''));
      expect(p.hasContract, isFalse);
    });

    test('bo\'sh satrli telefon ham "yo\'q" deb o\'qiladi', () {
      final p = CustomerProfile.fromJson(
        _json('{"id":4410,"debts":[],"phone":"   ","address":""}'),
      );

      expect(p.phone, isNull);
      expect(p.address, isNull);
    });

    test('noto\'g\'ri turdagi maydon null bo\'ladi, exception emas', () {
      final p = CustomerProfile.fromJson(_json(
        '{"id":4410,"debts":[],"creditLimit":true,"priceTypeId":"3",'
        '"contractDate":17,"name":[]}',
      ));

      expect(p.creditLimit, isNull);
      expect(p.priceTypeId, isNull);
      expect(p.contractDate, isNull);
      expect(p.name, isNull);
    });

    test('debts: buzuq qator tashlanadi, qolgani qoladi', () {
      final p = CustomerProfile.fromJson(_json(
        '{"id":4410,"debts":[{"currencyId":"USD","amount":190},"buzuq",'
        '{"currencyId":"UZS","amount":5000}]}',
      ));

      expect(p.debts.map((d) => d.currencyId), ['USD', 'UZS']);
    });

    test('debts massiv bo\'lmasa bo\'sh ro\'yxat, exception emas', () {
      final p = CustomerProfile.fromJson(_json('{"id":4410,"debts":{}}'));

      expect(p.debts, isEmpty);
    });
  });

  group('TimelineEntry', () {
    test('buyurtma qatori: invoiceIds bor, kassa maydonlari yo\'q', () {
      final e = TimelineEntry.fromJson(_json(_orderRow));

      expect(e.docType, 'SALES_ORDER');
      expect(e.id, 9012);
      expect(e.number, 'SO-009012');
      expect(e.date, DateTime.utc(2026, 10, 22));
      expect(e.time, DateTime.utc(2026, 10, 22, 10, 15));
      expect(e.status, 'ACCEPTED');
      expect(e.source, 'ESHOP');
      expect(e.totals.single.amount, 252000);
      expect(e.invoiceIds, [771, 772]);
      expect(e.orderId, isNull);
      expect(e.direction, isNull);
      expect(e.cashPlaceName, isNull);
      expect(e.accountType, isNull);
      expect(e.isOrder, isTrue);
      expect(e.isInvoice, isFalse);
      expect(e.isPayment, isFalse);
    });

    test('faktura qatori: orderId bor, invoiceIds maydoni umuman yo\'q', () {
      final e = TimelineEntry.fromJson(_json(_invoiceRow));

      expect(e.docType, 'MIXED_INVOICE');
      expect(e.orderId, 9012);
      expect(e.source, 'CONSIGNMENT');
      expect(e.invoiceIds, isNull);
      expect(e.totals.map((t) => t.currencyId), ['UZS', 'USD']);
      expect(e.isInvoice, isTrue);
      expect(e.isOrder, isFalse);
    });

    test('kassa qatori: direction, cashPlaceName, accountType', () {
      final e = TimelineEntry.fromJson(_json(_cashRow));

      expect(e.docType, 'CASH');
      expect(e.direction, 'INFLOW');
      expect(e.cashPlaceName, 'Payme');
      expect(e.accountType, 'TERMINAL');
      expect(e.notes, isNull);
      expect(e.invoiceIds, isNull);
      expect(e.orderId, isNull);
      expect(e.isPayment, isTrue);
    });

    test('inkassatsiya so\'rovi CASH emas: isPayment false', () {
      final e = TimelineEntry.fromJson(_json(
        '{"type":"CASH_COLLECTION_REQUEST","id":31,"number":"CR-31",'
        '"date":"2026-10-23","time":"2026-10-22T18:00:00","status":"NEW",'
        '"totals":[]}',
      ));

      expect(e.isPayment, isFalse);
      expect(e.isOrder, isFalse);
      expect(e.isInvoice, isFalse);
      expect(e.docType, 'CASH_COLLECTION_REQUEST');
    });

    test('turga tegishsiz maydonlar yo\'q: 0 yoki bo\'sh satr bo\'lib kelmaydi', () {
      final e = TimelineEntry.fromJson(_json(_cashRow));

      expect(e.orderId, isNull);
      expect(e.orderId, isNot(0));
      expect(e.cashPlaceName, isNotNull);
      expect(e.invoiceIds, isNull);
      // "Bu buyurtma emas" ≠ "buyurtma, lekin fakturasiz".
      expect(e.invoiceIds, isNot(<int>[]));
      expect(e.source, isNull);
      expect(e.source, isNot(''));
    });

    test('invoiceIds: bo\'sh massiv "hali faktura qilinmagan" — null emas', () {
      final e = TimelineEntry.fromJson(_json(
        '{"type":"SALES_ORDER","id":9013,"number":"SO-009013",'
        '"date":"2026-10-22","time":"2026-10-22T10:15:00","status":"DRAFT",'
        '"totals":[],"invoiceIds":[]}',
      ));

      expect(e.invoiceIds, isNotNull);
      expect(e.invoiceIds, isEmpty);
    });

    test('invoiceIds ichidagi musbat bo\'lmagan id tashlanadi', () {
      final e = TimelineEntry.fromJson(_json(
        '{"type":"SALES_ORDER","id":9013,"totals":[],"invoiceIds":[771,0,-5,"x",772]}',
      ));

      expect(e.invoiceIds, [771, 772]);
    });

    test('notes: kalit umuman bo\'lmasa ham, null bo\'lsa ham "izoh yo\'q"', () {
      final absent = TimelineEntry.fromJson(_json(
        '{"type":"SALES_ORDER","id":9012,"totals":[]}',
      ));
      final explicitNull = TimelineEntry.fromJson(_json(_cashRow));

      expect(absent.notes, isNull);
      expect(explicitNull.notes, isNull);
    });

    test('bo\'sh totals qatorni buzmaydi', () {
      final e = TimelineEntry.fromJson(
        _json('{"type":"CASH","id":5501,"totals":[]}'),
      );

      expect(e.totals, isEmpty);
    });

    test('totals ichidagi buzuq element tashlanadi', () {
      final e = TimelineEntry.fromJson(_json(
        '{"type":"CASH","id":5501,"totals":[{"currencyId":"UZS","amount":100000},'
        '{"currencyId":"USD"},"buzuq"]}',
      ));

      expect(e.totals.map((t) => t.currencyId), ['UZS']);
    });

    test('noma\'lum type xom satr bo\'lib qoladi, uch bayroq ham false', () {
      final e = TimelineEntry.fromJson(
        _json('{"type":"RETURN_INVOICE","id":77,"totals":[]}'),
      );

      expect(e.docType, 'RETURN_INVOICE');
      expect(e.isOrder, isFalse);
      expect(e.isInvoice, isFalse);
      expect(e.isPayment, isFalse);
    });

    test('noma\'lum status xom matn bo\'lib ko\'rsatiladi', () {
      final e = TimelineEntry.fromJson(
        _json('{"type":"MIXED_INVOICE","id":771,"status":"REVOKED","totals":[]}'),
      );

      expect(e.status, 'REVOKED');
    });

    test('noto\'g\'ri turdagi maydon null bo\'ladi, exception emas', () {
      final e = TimelineEntry.fromJson(_json(
        '{"type":"CASH","id":5501,"totals":[],"number":5501,"date":true,'
        '"time":{},"orderId":"9012","cashPlaceName":7,"invoiceIds":"771"}',
      ));

      expect(e.number, isNull);
      expect(e.date, isNull);
      expect(e.time, isNull);
      expect(e.orderId, isNull);
      expect(e.cashPlaceName, isNull);
      expect(e.invoiceIds, isNull);
    });

    test('tryParse: type siz, id siz yoki obyekt bo\'lmagan qator null', () {
      expect(TimelineEntry.tryParse(_json('{"id":9012,"totals":[]}')), isNull);
      expect(TimelineEntry.tryParse(_json('{"type":"CASH","totals":[]}')), isNull);
      expect(TimelineEntry.tryParse(_json('{"type":"CASH","id":0}')), isNull);
      expect(TimelineEntry.tryParse('buzuq'), isNull);
    });
  });

  group('TimelineFeed', () {
    test('qobiqni va qatorlarni o\'qiydi', () {
      final feed = TimelineFeed.fromJson(_json(
        '{"fromDate":"2026-10-21","days":2,"limitPerType":2,'
        '"items":[$_orderRow,$_cashRow]}',
      ));

      expect(feed.fromDate, DateTime.utc(2026, 10, 21));
      expect(feed.days, 2);
      expect(feed.limitPerType, 2);
      expect(feed.items.map((i) => i.id), [9012, 5501]);
    });

    test('server tartibi saqlanadi (eng yangisi birinchi)', () {
      final feed = TimelineFeed.fromJson(_json(
        '{"fromDate":"2026-10-21","days":2,"limitPerType":2,'
        '"items":[$_invoiceRow,$_orderRow,$_cashRow]}',
      ));

      expect(feed.items.map((i) => i.id), [771, 9012, 5501]);
    });

    test('buzuq qator tashlanadi, qolgani qaytadi', () {
      final feed = TimelineFeed.fromJson(_json(
        '{"fromDate":"2026-10-21","days":2,"limitPerType":2,'
        '"items":[$_orderRow,"buzuq",{"id":5},$_cashRow]}',
      ));

      expect(feed.items.map((i) => i.id), [9012, 5501]);
    });

    test('qobiq maydonlari yo\'q bo\'lsa 0 emas, null', () {
      final feed = TimelineFeed.fromJson(_json('{"items":[]}'));

      expect(feed.fromDate, isNull);
      expect(feed.days, isNull);
      expect(feed.limitPerType, isNull);
      expect(feed.days, isNot(0));
      expect(feed.items, isEmpty);
    });

    test('items massiv bo\'lmasa model tashlamaydi: bo\'sh tasma', () {
      final feed = TimelineFeed.fromJson(_json('{"days":2,"items":{}}'));

      expect(feed.items, isEmpty);
      expect(feed.days, 2);
    });
  });
}
