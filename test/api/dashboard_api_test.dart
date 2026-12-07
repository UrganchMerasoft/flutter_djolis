import 'package:flutter_djolis/api/dashboard_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';

const _debt = '[{"currencyId":"USD","amount":190.00},{"currencyId":"UZS","amount":1250000}]';

const _wallets = '[{"currencyId":"UZS","currencyName":"So\'m","balance":125000,'
    '"updatedAt":"2026-10-22T10:15:00","held":20000,"available":105000,"pending":30000},'
    '{"currencyId":"USD","currencyName":"Dollar","balance":12,"updatedAt":null,'
    '"held":0,"available":12,"pending":0}]';

const _campaigns = '[{"id":3,"name":"Juma bonusi","extraPercent":2,"ruleType":"WEEKLY",'
    '"daysOfWeek":[5]},{"id":4,"name":"Kichik bonus","extraPercent":1,"ruleType":"WEEKLY",'
    '"daysOfWeek":[6]}]';

String _historyPage(String content) =>
    '{"page":0,"size":20,"totalElements":1,"totalPages":1,"first":true,"last":true,'
    '"sort":"createdAt,desc","content":[$content]}';

const _historyRow = '{"id":88,"createdAt":"2026-10-22T10:15:00","type":"EARNED",'
    '"amount":3780,"currencyId":"UZS","sourceType":"MIXED_INVOICE","sourceId":771,'
    '"sourceNumber":"MI-000771","percentUsed":null}';

const _profile = '{"id":4410,"name":"Clinic A","phone":"+998901234567",'
    '"address":"Tashkent, Yunusobod 12","tin":"301234567","priceTypeId":3,'
    '"priceTypeName":"Dealer","creditLimit":1000.00,'
    '"debts":[{"currencyId":"USD","amount":190.00}],"contractNumber":"D-2026/015",'
    '"contractDate":"2026-01-10","contractValidDate":"2026-12-31"}';

const _timelineRow = '{"type":"SALES_ORDER","id":9012,"number":"SO-009012",'
    '"date":"2026-10-22","time":"2026-10-22T10:15:00","status":"ACCEPTED",'
    '"source":"ESHOP","totals":[{"currencyId":"UZS","amount":252000}],'
    '"invoiceIds":[771]}';

String _timeline(String items) =>
    '{"fromDate":"2026-10-21","days":2,"limitPerType":2,"items":[$items]}';

/// Omborsiz mijoz (Q126): dashboard chaqiruvlari shu javobni **olmasligi**
/// kerak — jonli server uni faqat katalog va buyurtma berishda qaytaradi.
const _noWarehouse = '{"status":409,"errorCode":"DOC_BUSINESS_VIOLATION",'
    '"businessRule":"ESHOP_NO_ROUTE_WAREHOUSE","message":"Sizga ombor biriktirilmagan"}';

Future<DashboardApi> _api(MockClientHandler handler, {List<String>? logs}) async =>
    DashboardApi(makeClient(await loggedInSession(), handler, logs: logs));

void main() {
  group('debt', () {
    test('GET /eshop/debt, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_debt, 200);
      });

      final debts = await api.debt();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/debt');
      expect(seen.url.hasQuery, isFalse);
      expect(debts.map((d) => d.currencyId), ['USD', 'UZS']);
      expect(debts.first.amount, 190.0);
    });

    test('server tartibi saqlanadi va nol summali qator filtrlanmaydi', () async {
      final api = await _api((req) async => http.Response(
            '[{"currencyId":"UZS","amount":0},{"currencyId":"USD","amount":-45}]',
            200,
          ));

      final debts = await api.debt();

      expect(debts.map((d) => d.currencyId), ['UZS', 'USD']);
      expect(debts.first.amount, 0);
      expect(debts.last.amount, -45);
    });

    test('buzuq qator tashlab ketiladi, qolgani qaytadi', () async {
      final api = await _api((req) async => http.Response(
            '[{"currencyId":"USD","amount":190},"buzuq",{"currencyId":"UZS"},'
            '{"currencyId":"EUR","amount":5}]',
            200,
          ));

      final debts = await api.debt();

      expect(debts.map((d) => d.currencyId), ['USD', 'EUR']);
    });

    test('ildizi massiv bo\'lmagan 200 ApiException.serverFault beradi', () async {
      final api = await _api((req) async => http.Response('{"amount":190}', 200));

      await expectLater(
        api.debt(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('cashbackRate (2026-11-17)', () {
    test('GET /eshop/cashback/rate: kurs o\'nlik son bo\'lib, yaxlitlanmay o\'qiladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(
            '{"enabled":true,"orderCurrencyId":"USD","cashbackCurrencyId":"UZS",'
            '"rate":12087.53,"date":"2026-11-17"}',
            200);
      });

      final rate = await api.cashbackRate();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/cashback/rate');
      expect(seen.url.query, isEmpty);
      expect(rate.enabled, isTrue);
      expect(rate.orderCurrencyId, 'USD');
      expect(rate.cashbackCurrencyId, 'UZS');
      expect(rate.rate.toString(), '12087.53');
      expect(rate.date, '2026-11-17');
    });

    test('keshbek o\'chiq: enabled false, kurs null', () async {
      final api = await _api((req) async => http.Response(
          '{"enabled":false,"orderCurrencyId":null,"cashbackCurrencyId":null,'
          '"rate":null,"date":"2026-11-17"}',
          200));

      final rate = await api.cashbackRate();

      expect(rate.enabled, isFalse);
      expect(rate.rate, isNull);
    });

    test('deploydan oldingi 404 — rate: null bilan bir xil, xato emas', () async {
      final api = await _api((req) async => http.Response('{"status":404}', 404));

      final rate = await api.cashbackRate();

      expect(rate.enabled, isNull);
      expect(rate.rate, isNull);
    });

    test('boshqa xato chaqiruvchiga o\'tadi', () async {
      final api = await _api((req) async => http.Response('{"status":500}', 500));

      await expectLater(api.cashbackRate(), throwsA(isA<ApiException>()));
    });

    test('nol, manfiy yoki buzuq kurs — null (faqat foiz)', () async {
      for (final raw in ['0', '-5', '"abc"', '"12100.5"']) {
        final api = await _api((req) async => http.Response(
            '{"enabled":true,"orderCurrencyId":"USD","cashbackCurrencyId":"UZS",'
            '"rate":$raw,"date":"2026-11-17"}',
            200));
        final rate = await api.cashbackRate();
        expect(rate.rate?.toString(), raw == '"12100.5"' ? '12100.5' : isNull, reason: raw);
      }
    });
  });

  group('cashback', () {
    test('GET /eshop/cashback, parametrsiz; birinchi hamyon qaytadi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_wallets, 200);
      });

      final wallet = await api.cashback();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/cashback');
      expect(seen.url.hasQuery, isFalse);
      expect(wallet.currencyId, 'UZS');
      expect(wallet.available, 105000);
      expect(wallet.hasAvailable, isTrue);
    });

    test('hamma hamyon o\'qiladi: valyuta almashtirilgan mijozda eskisi ham', () async {
      final api = await _api((req) async => http.Response(_wallets, 200));

      final wallets = await api.cashbackWallets();

      expect(wallets.map((w) => w.currencyId), ['UZS', 'USD']);
      expect(wallets.last.updatedAt, isNull);
    });

    test('bo\'sh massiv xato emas: hamma maydoni null hamyon qaytadi', () async {
      final api = await _api((req) async => http.Response('[]', 200));

      final wallet = await api.cashback();

      expect(wallet.available, isNull);
      expect(wallet.balance, isNull);
      expect(wallet.hasAvailable, isFalse);
    });

    test('buzuq hamyon tashlanadi, qolgani qaytadi', () async {
      final api = await _api(
        (req) async => http.Response('["buzuq",{"currencyId":"UZS","available":7}]', 200),
      );

      final wallets = await api.cashbackWallets();

      expect(wallets, hasLength(1));
      expect(wallets.single.currencyId, 'UZS');
    });

    test('ildizi obyekt bo\'lgan 200 ApiException.serverFault beradi', () async {
      final api = await _api((req) async => http.Response('{"available":1}', 200));

      await expectLater(
        api.cashback(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('cashbackCampaigns', () {
    test('GET /eshop/cashback/campaigns, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_campaigns, 200);
      });

      final campaigns = await api.cashbackCampaigns();

      expect(seen.url.path, '/eshop/cashback/campaigns');
      expect(seen.url.hasQuery, isFalse);
      expect(campaigns, hasLength(2));
    });

    test('server tartibi saqlanadi: eng katta foiz birinchi qoladi', () async {
      final api = await _api((req) async => http.Response(_campaigns, 200));

      final campaigns = await api.cashbackCampaigns();

      expect(campaigns.map((c) => c.id), [3, 4]);
      expect(campaigns.first.extraPercent, 2);
    });

    test('bo\'sh ro\'yxat: banner ko\'rsatilmaydi', () async {
      final api = await _api((req) async => http.Response('[]', 200));

      expect(await api.cashbackCampaigns(), isEmpty);
    });

    test('buzuq kampaniya tashlanadi', () async {
      final api = await _api((req) async => http.Response(
            '[{"id":3,"name":"Juma","extraPercent":2,"ruleType":"WEEKLY"},42,'
            '{"name":"id siz"},{"id":4,"name":"Shanba","extraPercent":1,"ruleType":"WEEKLY"}]',
            200,
          ));

      final campaigns = await api.cashbackCampaigns();

      expect(campaigns.map((c) => c.id), [3, 4]);
    });

    test('ildizi massiv bo\'lmagan 200 ApiException.serverFault beradi', () async {
      final api = await _api((req) async => http.Response('{}', 200));

      await expectLater(
        api.cashbackCampaigns(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('cashbackHistory', () {
    test('default: faqat page va size ketadi (sana oynasi o\'ylab topilmaydi)', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_historyPage(_historyRow), 200);
      });

      await api.cashbackHistory();

      expect(seen.url.path, '/eshop/cashback/history');
      expect(seen.url.queryParameters, {'page': '0', 'size': '20'});
    });

    test('fromDate va toDate berilsa query\'ga qo\'shiladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_historyPage(_historyRow), 200);
      });

      await api.cashbackHistory(
        fromDate: '2026-10-01',
        toDate: '2026-10-22',
        page: 2,
        size: 50,
      );

      expect(seen.url.queryParameters, {
        'fromDate': '2026-10-01',
        'toDate': '2026-10-22',
        'page': '2',
        'size': '50',
      });
    });

    test('bo\'sh sana satri yuborilmaydi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_historyPage(_historyRow), 200);
      });

      await api.cashbackHistory(fromDate: '', toDate: '');

      expect(seen.url.queryParameters.containsKey('fromDate'), isFalse);
      expect(seen.url.queryParameters.containsKey('toDate'), isFalse);
    });

    test('size 100 dan oshsa 100 ga kesiladi', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_historyPage(_historyRow), 200);
      });

      await api.cashbackHistory(size: 500);

      expect(seen.url.queryParameters['size'], '100');
    });

    test('PageResponse ichidagi content o\'qiladi', () async {
      final api = await _api(
        (req) async => http.Response(_historyPage(_historyRow), 200),
      );

      final entries = await api.cashbackHistory();

      expect(entries, hasLength(1));
      expect(entries.single.id, 88);
      expect(entries.single.type, 'EARNED');
      expect(entries.single.percentUsed, isNull);
    });

    test('buzuq qator tashlab ketiladi', () async {
      final api = await _api((req) async => http.Response(
            _historyPage('$_historyRow,"buzuq",{"type":"HOLD"},{"id":90,"type":"HOLD"}'),
            200,
          ));

      final entries = await api.cashbackHistory();

      expect(entries.map((e) => e.id), [88, 90]);
      expect(entries.last.isHold, isTrue);
    });

    test('content massiv bo\'lmasa ApiException.serverFault', () async {
      final api = await _api(
        (req) async => http.Response('{"page":0,"size":20,"content":{}}', 200),
      );

      await expectLater(
        api.cashbackHistory(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    test('ildizi massiv bo\'lgan 200 ham ApiException.serverFault', () async {
      final api = await _api((req) async => http.Response('[]', 200));

      await expectLater(
        api.cashbackHistory(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('profile', () {
    test('GET /eshop/profile, parametrsiz', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_profile, 200);
      });

      final profile = await api.profile();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/profile');
      expect(seen.url.hasQuery, isFalse);
      expect(profile.id, 4410);
      expect(profile.debts.single.currencyId, 'USD');
      expect(profile.hasContract, isTrue);
    });

    test('debts ichidagi buzuq qator tashlanadi', () async {
      final api = await _api((req) async => http.Response(
            '{"id":4410,"name":"Clinic A","debts":[{"currencyId":"USD","amount":190},'
            '"buzuq"],"contractNumber":null,"contractDate":null,"contractValidDate":null}',
            200,
          ));

      final profile = await api.profile();

      expect(profile.debts, hasLength(1));
      expect(profile.hasContract, isFalse);
    });

    test('ildizi massiv bo\'lgan 200 ApiException.serverFault beradi', () async {
      final api = await _api((req) async => http.Response('[]', 200));

      await expectLater(
        api.profile(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('timeline', () {
    test('GET /eshop/timeline, parametrsiz (paging yo\'q)', () async {
      late http.BaseRequest seen;
      final api = await _api((req) async {
        seen = req;
        return http.Response(_timeline(_timelineRow), 200);
      });

      final feed = await api.timeline();

      expect(seen.method, 'GET');
      expect(seen.url.path, '/eshop/timeline');
      expect(seen.url.hasQuery, isFalse);
      expect(feed.days, 2);
      expect(feed.limitPerType, 2);
      expect(feed.items.single.id, 9012);
      expect(feed.items.single.invoiceIds, [771]);
    });

    test('buzuq qator tashlanadi, qolgani qaytadi', () async {
      final api = await _api((req) async => http.Response(
            _timeline('$_timelineRow,"buzuq",{"type":"CASH"},'
                '{"type":"CASH","id":5501,"totals":[]}'),
            200,
          ));

      final feed = await api.timeline();

      expect(feed.items.map((i) => i.id), [9012, 5501]);
    });

    test('items massiv bo\'lmasa ApiException.serverFault (jim bo\'sh tasma emas)',
        () async {
      final api = await _api(
        (req) async => http.Response('{"fromDate":"2026-10-21","items":{}}', 200),
      );

      await expectLater(
        api.timeline(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });

    test('ildizi massiv bo\'lgan 200 ApiException.serverFault beradi', () async {
      final api = await _api((req) async => http.Response('[]', 200));

      await expectLater(
        api.timeline(),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)),
      );
    });
  });

  group('Q126: omborsiz mijoz', () {
    test('dashboard chaqiruvlari ombor talab qilmaydi — javob normal o\'qiladi',
        () async {
      // Server omborsiz mijozga ham oddiy 200 beradi: bu yerda hech bir
      // chaqiruv "ombor yo'q" holatini tekshirmaydi va bloklamaydi.
      final api = await _api((req) async {
        switch (req.url.path) {
          case '/eshop/debt':
            return http.Response(_debt, 200);
          case '/eshop/cashback':
            return http.Response(_wallets, 200);
          case '/eshop/cashback/campaigns':
            return http.Response(_campaigns, 200);
          case '/eshop/cashback/history':
            return http.Response(_historyPage(_historyRow), 200);
          case '/eshop/profile':
            return http.Response(_profile, 200);
          case '/eshop/timeline':
            return http.Response(_timeline(_timelineRow), 200);
          default:
            return http.Response('{}', 404);
        }
      });

      expect(await api.debt(), hasLength(2));
      expect((await api.cashback()).currencyId, 'UZS');
      expect(await api.cashbackCampaigns(), hasLength(2));
      expect(await api.cashbackHistory(), hasLength(1));
      expect((await api.profile()).id, 4410);
      expect((await api.timeline()).items, hasLength(1));
    });

    test('409 ESHOP_NO_ROUTE_WAREHOUSE kelib qolsa tarjima qilinmaydi', () async {
      // Hujjat bo'yicha bu yerda chiqmaydi, lekin chiqib qolsa `businessRule`
      // o'zgarishsiz chaqiruvchiga o'tadi (`errorCode` emas — Q92).
      final api = await _api((req) async => http.Response(_noWarehouse, 409));

      await expectLater(
        api.timeline(),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.businessRule, 'businessRule', 'ESHOP_NO_ROUTE_WAREHOUSE')
            .having((e) => e.isNoRouteWarehouse, 'isNoRouteWarehouse', isTrue)),
      );
    });
  });

  group('Log', () {
    test('hech bir chaqiruv tokenni yoki header qiymatini logga yozmaydi', () async {
      final logs = <String>[];
      final session = await loggedInSession(access: 'maxfiy-token-xyz');
      final api = DashboardApi(makeClient(
        session,
        (req) async => http.Response('{"status":500,"message":"Server xatosi"}', 500),
        logs: logs,
      ));

      final calls = <Future<Object?> Function()>[
        api.debt,
        api.cashback,
        api.cashbackWallets,
        api.cashbackCampaigns,
        () => api.cashbackHistory(fromDate: '2026-10-01', toDate: '2026-10-22'),
        api.profile,
        api.timeline,
      ];
      for (final call in calls) {
        await expectLater(call(), throwsA(isA<ApiException>()));
      }

      expect(logs, hasLength(calls.length));
      final joined = logs.join('\n');
      expect(joined, isNot(contains('maxfiy-token-xyz')));
      expect(joined, isNot(contains('Bearer')));
      expect(joined, isNot(contains('Authorization')));
      // Query ham log qilinmaydi: mijozning sana oynasi ham uning ma'lumoti.
      expect(joined, isNot(contains('2026-10-01')));
      // Boshqa headerlar ham: tenant, versiya, til.
      expect(joined, isNot(contains('1.0.5+5')));
      expect(joined, isNot(contains('X-Tenant-ID')));
    });

    test('muvaffaqiyatli chaqiruvlar umuman log yozmaydi', () async {
      final logs = <String>[];
      final api = DashboardApi(makeClient(
        await loggedInSession(access: 'maxfiy-token-xyz'),
        (req) async => http.Response(_debt, 200),
        logs: logs,
      ));

      await api.debt();

      expect(logs, isEmpty);
    });
  });
}
