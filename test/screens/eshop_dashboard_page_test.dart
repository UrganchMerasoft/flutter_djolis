import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_djolis/api/cards_api.dart';
import 'package:flutter_djolis/api/cash_payment_qr_api.dart';
import 'package:flutter_djolis/api/consignment_api.dart';
import 'package:flutter_djolis/api/dashboard_api.dart';
import 'package:flutter_djolis/api/online_payments_api.dart';
import 'package:flutter_djolis/api/orders_api.dart';
import 'package:flutter_djolis/api/payments_api.dart';
import 'package:flutter_djolis/api/promotions_api.dart';
import 'package:flutter_djolis/core/api_client.dart';
import 'package:flutter_djolis/core/cashback_rate_store.dart';
import 'package:flutter_djolis/core/decimal.dart';
import 'package:flutter_djolis/core/mysettings.dart';
import 'package:flutter_djolis/core/promotions_store.dart';
import 'package:flutter_djolis/models/cashback.dart';
import 'package:flutter_djolis/screens/eshop/eshop_card_payment_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_cash_qr_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_consignment_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_dashboard_page.dart';
import 'package:flutter_djolis/screens/eshop/eshop_payment_page.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

/// Matn faqat ASCII: `http.Response(String, …)` tanani latin1 bilan kodlaydi,
/// `ApiClient` esa utf8 bilan o'qiydi.
http.Response _json(Object body) => http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json'},
    );

http.Response _problem(int status, {String message = 'Server xatosi'}) =>
    http.Response(
      jsonEncode({'status': status, 'message': message}),
      status,
      headers: {'content-type': 'application/problem+json'},
    );

/// Summalar **guruhlanmaydigan** (1000 dan kichik) qilib tanlangan: `ru`
/// lokalining guruh ajratgichi uzilmas bo'shliq va u testda ko'rinmaydigan
/// farq bo'lib qolardi.
Map<String, Object?> _debtRow(String currencyId, double amount) =>
    {'currencyId': currencyId, 'amount': amount};

Map<String, Object?> _wallet({
  String currencyId = 'UZS',
  String? currencyName = 'So\'m',
  double balance = 125,
  double held = 20,
  double available = 105,
  double pending = 30,
}) =>
    {
      'currencyId': currencyId,
      'currencyName': currencyName,
      'balance': balance,
      'held': held,
      'available': available,
      'pending': pending,
    };

Map<String, Object?> _limit({
  bool hasLimit = true,
  double? creditLimit = 800,
  double? availableLimit = 250,
  bool exceeded = false,
  bool enforced = true,
}) =>
    {
      'hasLimit': hasLimit,
      'creditLimit': creditLimit,
      'availableLimit': availableLimit,
      'currentDebt': 550,
      'openOrders': 0,
      'exceeded': exceeded,
      'enforced': enforced,
      'currencyId': 'USD',
    };

Map<String, Object?> _campaign() => {
      'id': 3,
      'name': 'Juma bonusi',
      'extraPercent': 2,
      'ruleType': 'WEEKLY',
      'daysOfWeek': [5],
    };

/// Buyurtma qatori: `direction`, `cashPlaceName`, `accountType`, `orderId`
/// kalitlari **yo'q** (§10.4).
Map<String, Object?> _orderEntry() => {
      'type': 'SALES_ORDER',
      'id': 11,
      'number': 'SO-009012',
      'date': '2026-10-20',
      'time': '2026-10-20T10:15:00',
      'status': 'ACCEPTED',
      'source': 'ESHOP',
      'totals': [
        {'currencyId': 'UZS', 'amount': 240}
      ],
      'invoiceIds': <int>[],
    };

/// Kassa qatori: `invoiceIds` va `orderId` kalitlari **yo'q**.
Map<String, Object?> _cashEntry() => {
      'type': 'CASH',
      'id': 22,
      'number': 'PAY-7',
      'date': '2026-10-19',
      'time': '2026-10-19T09:00:00',
      'status': 'POSTED',
      'notes': null,
      'direction': 'INFLOW',
      'cashPlaceName': 'Payme',
      'accountType': 'CARD',
      'totals': [
        {'currencyId': 'USD', 'amount': 50}
      ],
    };

/// Eng kambag'al qator: turga xos **hech bir maydon yo'q** va `totals` ham
/// bo'sh. Bu normal holat, xato emas — qator baribir chizilishi kerak.
Map<String, Object?> _bareEntry() => {
      'type': 'CASH_COLLECTION_REQUEST',
      'id': 33,
      'number': 'CC-1',
      'date': '2026-10-18',
      'time': '2026-10-18T08:00:00',
      'status': 'NEW',
      'totals': <Object>[],
    };

/// Ko'p valyutali «Приём оплаты» — bitta qator, belgili summalar
/// (§10.4, 2026-11-09): to'langani musbat, qaytimi **manfiy**.
Map<String, Object?> _mergedCashEntry() => {
      'type': 'CASH',
      'id': 9311,
      'number': 'CT-000310',
      'cashTenderId': 310,
      'date': '2026-10-19',
      'time': '2026-10-19T10:00:00',
      'status': 'POSTED',
      'direction': 'INFLOW',
      'cashPlaceName': 'Kassa',
      'accountType': 'CASH',
      'totals': [
        {'currencyId': 'USD', 'amount': 100},
        {'currencyId': 'UZS', 'amount': 200000},
        {'currencyId': 'UZS', 'amount': -50000},
      ],
    };

Map<String, Object?> _feed(List<Object> items) => {
      'fromDate': '2026-10-18',
      'days': 2,
      'limitPerType': 2,
      'items': items,
    };

/// Har bir endpoint uchun javob beruvchi mock; yo'llar [calls] ga yoziladi.
///
/// `onX` berilmasa standart "to'liq" javob qaytadi, shuning uchun har test
/// faqat o'ziga keraklisini aytadi.
MockClientHandler _handler(
  List<String> calls, {
  FutureOr<http.Response> Function(int index)? onDebt,
  FutureOr<http.Response> Function(int index)? onLimit,
  FutureOr<http.Response> Function(int index)? onCashback,
  FutureOr<http.Response> Function(int index)? onCampaigns,
  FutureOr<http.Response> Function(int index)? onTimeline,
  Future<void>? gate,
}) {
  final counts = <String, int>{};
  return (request) async {
    final path = request.url.path;
    calls.add(path);
    final index = (counts[path] = (counts[path] ?? 0) + 1);
    // Hamma chaqiruvni bir joyda ushlab turish uchun: birinchi yuklanish
    // holatini ko'rish uchun **hammasi** kutib turishi kerak, bittasi emas.
    if (gate != null) await gate;

    switch (path) {
      case '/eshop/debt':
        return onDebt?.call(index) ?? _json([_debtRow('USD', 190)]);
      case '/eshop/credit-limit':
        return onLimit?.call(index) ?? _json(_limit());
      case '/eshop/cashback':
        return onCashback?.call(index) ?? _json([_wallet()]);
      case '/eshop/cashback/campaigns':
        return onCampaigns?.call(index) ?? _json(<Object>[]);
      case '/eshop/timeline':
        return onTimeline?.call(index) ?? _json(_feed([_orderEntry()]));
    }
    return http.Response('yo\'q', 404);
  };
}

/// Ikkala API ham **bitta** klient ustida quriladi: ekranda ham shunday.
Future<({DashboardApi api, OrdersApi orders})> _makeApis(
  MockClientHandler handler,
) async {
  final ApiClient client = makeClient(await loggedInSession(), handler);
  return (api: DashboardApi(client), orders: OrdersApi(client));
}

Future<void> _show(
  WidgetTester tester,
  ({DashboardApi api, OrdersApi orders}) apis, {
  CashbackRateStore? cashbackRate,
}) {
  // `MySettings` kerak emas: ikkala API ham berilgan, demak ekran
  // `Eshop.instance` ga chiqmaydi.
  return tester.pumpWidget(
    _wrapped(EshopDashboardPage(
      api: apis.api,
      ordersApi: apis.orders,
      cashbackRate: cashbackRate,
    )),
  );
}

/// Karta ichidagi bitta blok: raqam va birligi **bitta** blokda turadi
/// (ilgari bitta `Text`: "190 USD"). Shu bilan "190" va "USD" alohida,
/// bir-biriga bog'lanmagan joylarda uchrab qolishi o'tib ketmaydi.
/// Raqam va uning ostidagi birlik yozuvi bitta blokda.
///
/// [unit] bo'sh bo'lsa, blokda birlik matni **umuman** bo'lmasligi
/// tekshiriladi: yashiriladigan valyuta (`USD`) uchun ekran bo'sh `Text`
/// ham chizmaydi.
Finder _amount(String value, String unit) => find.byWidgetPredicate((w) {
      if (w is! Column) return false;
      final hasValue = w.children.whereType<FittedBox>().any((f) {
        final child = f.child;
        return child is Text && child.data == value;
      });
      if (!hasValue) return false;
      final units = w.children.whereType<Text>().map((t) => t.data).toList();
      return unit.isEmpty ? units.isEmpty : units.contains(unit);
    });

/// Matn faqat berilgan karta ichida.
Finder _inCard(String key, String text) => find.descendant(
      of: find.byKey(Key(key)),
      matching: find.text(text),
    );

int _countOf(List<String> calls, String path) =>
    calls.where((c) => c == path).length;


/// Ekranlar `MySettings` ni o'qiydi (demo akkaunt qoidasi, Q127), shuning
/// uchun testlar ham uni beradi — ilovadagi kabi.
late MySettings _settings;

Widget _wrapped(Widget home) => ChangeNotifierProvider<MySettings>.value(
      value: _settings,
      child: localizedApp(home: home),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    _settings = MySettings(await SharedPreferences.getInstance());
  });

  testWidgets('spinner ko\'rinadi, keyin plitkalar chiqadi', (tester) async {
    final gate = Completer<void>();
    final calls = <String>[];
    final apis = await _makeApis(_handler(calls, gate: gate.future));

    await _show(tester, apis);
    await tester.pump();

    expect(find.byType(SpinKitCircle), findsOneWidget);
    expect(find.byKey(const Key('dashboard-debt')), findsNothing);

    gate.complete();
    // `pumpAndSettle` ishlatilmaydi: spinner animatsiyasi kadr so'rab turadi.
    await tester.pump();
    await tester.pump();

    expect(find.byType(SpinKitCircle), findsNothing);
    expect(find.byKey(const Key('dashboard-debt')), findsOneWidget);
    expect(find.byKey(const Key('dashboard-cashback')), findsOneWidget);
    expect(find.byKey(const Key('dashboard-timeline')), findsOneWidget);
    // `USD` ekranda **ko'rsatilmaydi**: birlik yozuvi bo'sh qoladi.
    expect(_amount('190', ''), findsOneWidget);
    expect(find.text('USD'), findsNothing);
  });

  testWidgets('bir nechta valyutadagi qarz har biri alohida qator bo\'ladi',
      (tester) async {
    // Mijozda bir nechta valyutada qarz bo'lishi mumkin (Q66) va valyutalar
    // **qo'shilmaydi** — kurs yo'q (Q90.11).
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(calls, onDebt: (_) => _json([
            _debtRow('USD', 190),
            _debtRow('UZS', 320),
            // Manfiy = oldindan to'lov: asosiy ekranda ko'rsatilmaydi.
            _debtRow('EUR', -45),
            // Nol summali qator yashiriladi ("Ochiq bo'shliqlar").
            _debtRow('AED', 0),
          ])),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    // `USD` yashiriladi, qolgan valyutalar o'z holicha chiziladi.
    expect(_amount('190', ''), findsOneWidget);
    expect(find.text('USD'), findsNothing);
    expect(_amount('320', 'UZS'), findsOneWidget);
    expect(_amount('45', 'EUR'), findsNothing);
    expect(find.text('EUR'), findsNothing);
    // Nol summali qator: na raqam, na valyuta birligi chiziladi.
    expect(find.text('AED'), findsNothing);
    expect(_amount('0', 'AED'), findsNothing);
    // Hammasi bitta (qarz) kartasida. `USD` qatori kodsiz chizilgani uchun
    // uni summasi bo'yicha qidiramiz.
    expect(_inCard('dashboard-debt', '190'), findsOneWidget);
    expect(_inCard('dashboard-debt', 'UZS'), findsOneWidget);

    expect(find.text('Qarzdorlik'), findsNWidgets(2));
    expect(find.text('Oldindan to\'lov'), findsNothing);
  });

  testWidgets('hasLimit false bo\'lsa kredit limiti bloki umuman yo\'q',
      (tester) async {
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(calls, onLimit: (_) => _json(_limit(
            hasLimit: false,
            creditLimit: null,
            availableLimit: null,
          ))),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-credit-limit')), findsNothing);
    expect(find.text('Limit'), findsNothing);
    // Qolgan plitkalar joyida.
    expect(find.byKey(const Key('dashboard-debt')), findsOneWidget);
    expect(find.byKey(const Key('dashboard-cashback')), findsOneWidget);
  });

  testWidgets('hasLimit true bo\'lsa kartada limit summasi ko\'rsatiladi',
      (tester) async {
    final calls = <String>[];
    final apis = await _makeApis(_handler(calls));

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-credit-limit')), findsOneWidget);
    expect(_inCard('dashboard-credit-limit', 'Limit'), findsOneWidget);
    // Limit **har doim USD** (Q68), lekin kod ekranda ko'rsatilmaydi.
    expect(_amount('800', ''), findsOneWidget);
    expect(find.text('USD'), findsNothing);
    // `exceeded: false` va `availableLimit > 0` — ogohlantirish yo'q.
    expect(find.text('Limit tugagan — yangi buyurtma qabul qilinmaydi'),
        findsNothing);
  });

  testWidgets('keshbek kartasi "sarflash mumkin" (available) summasini beradi',
      (tester) async {
    final calls = <String>[];
    final apis = await _makeApis(_handler(calls));

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-cashback')), findsOneWidget);
    expect(_inCard('dashboard-cashback', 'Keshbek'), findsOneWidget);
    // Kartadagi raqam aynan `available` (105), `balance` (125) emas (§3).
    expect(_amount('105', 'UZS'), findsOneWidget);
    expect(find.text('125'), findsNothing);
  });

  testWidgets('kampaniya bo\'lsa banner chiqadi', (tester) async {
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(calls, onCampaigns: (_) => _json([_campaign()])),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-campaign-banner')), findsOneWidget);
    expect(find.text('Juma bonusi'), findsOneWidget);
    expect(find.text('Bugun +2% keshbek'), findsOneWidget);
  });

  testWidgets('kampaniyalar bo\'sh bo\'lsa banner umuman chizilmaydi',
      (tester) async {
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(calls, onCampaigns: (_) => _json(<Object>[])),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-campaign-banner')), findsNothing);
    // Bo'sh banner o'rniga "bugun aksiya yo'q" matni ham qo'yilmaydi.
    expect(find.textContaining('keshbek'), findsNothing);
  });

  testWidgets('tasma qatorlari sana, tur, raqam va summa bilan chiziladi',
      (tester) async {
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(calls, onTimeline: (_) => _json(_feed([
            _orderEntry(),
            _cashEntry(),
            _bareEntry(),
          ]))),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    // Buyurtma qatori.
    expect(find.text('Buyurtma'), findsOneWidget);
    expect(find.text('SO-009012'), findsOneWidget);
    expect(find.text('20.10.2026'), findsOneWidget);
    expect(find.text('240 UZS'), findsOneWidget);
    expect(find.text('ESHOP'), findsOneWidget);

    // Kassa qatori: turga xos maydonlar bor.
    // "To'lov" bo'lim sarlavhasi sifatida ham bor, shuning uchun tasma
    // ichida qidiriladi.
    expect(
      find.descendant(
        of: find.byKey(const Key('dashboard-timeline')),
        matching: find.text('To\'lov'),
      ),
      findsOneWidget,
    );
    expect(find.text('PAY-7'), findsOneWidget);
    expect(find.text('Payme'), findsOneWidget);
    expect(find.text('Mijoz to\'ladi'), findsOneWidget);
    expect(find.text('50'), findsOneWidget);
  });

  testWidgets('turga xos maydonlari yo\'q qator ham normal chiziladi',
      (tester) async {
    // Qator turiga tegishli bo'lmagan maydonlar JSON'dan **umuman tushirib
    // qoldiriladi** (§10.4) — bu xato emas va qator ularsiz chizilishi kerak.
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(calls, onTimeline: (_) => _json(_feed([_bareEntry()]))),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.text('Inkassa so\'rovi'), findsOneWidget);
    expect(find.text('CC-1'), findsOneWidget);
    expect(find.text('18.10.2026'), findsOneWidget);
    expect(find.text('Yangi'), findsOneWidget);

    // Yo'q maydonlar "ma'lumot yo'q" bo'lib ham chiqmaydi.
    expect(find.text('Payme'), findsNothing);
    expect(find.text('Mijoz to\'ladi'), findsNothing);
    expect(find.text('—'), findsNothing);
    // Xato holati ham ko'rsatilmaydi.
    expect(find.text('So\'nggi harakatlar yuklanmadi'), findsNothing);
  });

  testWidgets('bitta endpoint yiqilsa qolgan plitkalar ko\'rinaveradi, '
      'qayta urinish faqat o\'shani so\'raydi', (tester) async {
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(calls, onDebt: (index) {
        if (index == 1) return _problem(500, message: 'Qarz servisi yiqildi');
        return _json([_debtRow('USD', 190)]);
      }),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    // Qarz plitkasi o'z kichik xatosida; dashboard bo'shab qolmagan.
    expect(find.byKey(const Key('dashboard-debt-error')), findsOneWidget);
    expect(find.text('Qarz yuklanmadi'), findsOneWidget);
    expect(find.text('Qarz servisi yiqildi'), findsOneWidget);
    expect(find.byKey(const Key('dashboard-debt')), findsNothing);

    expect(find.byKey(const Key('dashboard-cashback')), findsOneWidget);
    expect(find.byKey(const Key('dashboard-credit-limit')), findsOneWidget);
    expect(find.byKey(const Key('dashboard-timeline')), findsOneWidget);

    final before = calls.length;
    await tester.tap(find.byKey(const Key('dashboard-debt-retry')));
    await tester.pumpAndSettle();

    // Faqat bitta yangi so'rov va u aynan `/eshop/debt`.
    expect(calls.length, before + 1);
    expect(calls.last, '/eshop/debt');
    expect(_countOf(calls, '/eshop/cashback'), 1);
    expect(_countOf(calls, '/eshop/timeline'), 1);

    expect(find.byKey(const Key('dashboard-debt-error')), findsNothing);
    expect(_amount('190', ''), findsOneWidget);
  });

  testWidgets('tuzilma: logotip, bitta qatorda teng uchta karta, bo\'limlar',
      (tester) async {
    final calls = <String>[];
    final apis = await _makeApis(_handler(calls));

    await _show(tester, apis);
    await tester.pumpAndSettle();

    // Sarlavhasiz: AppBar yo'q, tepada logotip.
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(Image), findsOneWidget);

    // Uchta karta: keshbek, qarz, limit — chapdan o'ngga, bitta qatorda,
    // bir xil kenglik va balandlikda.
    final a = tester.getRect(find.byKey(const Key('dashboard-cashback')));
    final b = tester.getRect(find.byKey(const Key('dashboard-debt')));
    final c = tester.getRect(find.byKey(const Key('dashboard-credit-limit')));
    expect(a.top, b.top);
    expect(b.top, c.top);
    expect(a.width, b.width);
    expect(b.width, c.width);
    expect(a.height, b.height);
    expect(b.height, c.height);
    expect(a.right, lessThan(b.left));
    expect(b.right, lessThan(c.left));

    // Yorliq tepada, raqam o'rtada, birlik pastda.
    expect(_inCard('dashboard-cashback', 'Keshbek'), findsOneWidget);
    expect(_inCard('dashboard-debt', 'Qarzdorlik'), findsOneWidget);
    expect(_inCard('dashboard-credit-limit', 'Limit'), findsOneWidget);
    final label = tester.getTopLeft(_inCard('dashboard-cashback', 'Keshbek'));
    final value = tester.getTopLeft(_inCard('dashboard-cashback', '105'));
    final unit = tester.getTopLeft(_inCard('dashboard-cashback', 'UZS'));
    expect(label.dy, lessThan(value.dy));
    expect(value.dy, lessThan(unit.dy));

    // Bo'limlar tartibi: kartalar -> To'lov -> Ma'lumotlar.
    final pay = find.text('To\'lov');
    final info = find.text('Ma\'lumotlar');
    expect(pay, findsOneWidget);
    expect(info, findsOneWidget);
    expect(tester.getTopLeft(pay).dy, greaterThan(c.bottom));
    expect(tester.getTopLeft(info).dy, greaterThan(tester.getTopLeft(pay).dy));

    // Karta bilan to'lov qatori: sarlavha, kichik yozuv, belgi, chevron.
    final payRow = find.byKey(const Key('dashboard-pay-USD'));
    expect(payRow, findsOneWidget);
    expect(find.text('Karta bilan to‘lov'), findsOneWidget);
    expect(find.text('Uzcard, Humo'), findsOneWidget);
    expect(find.byIcon(Icons.credit_card_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward_ios_rounded), findsOneWidget);
    expect(
      find.descendant(of: payRow, matching: find.byType(InkWell)),
      findsOneWidget,
    );

    // Tasma bo'sh emas — bo'sh holat matni yo'q.
    expect(find.text('Ro\'yxat bo\'sh'), findsNothing);
  });

  testWidgets('tasma bo\'sh bo\'lsa "Ro\'yxat bo\'sh" kartasi chiqadi',
      (tester) async {
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(calls, onTimeline: (_) => _json(_feed(<Object>[]))),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-timeline')), findsOneWidget);
    expect(_inCard('dashboard-timeline', 'Ro\'yxat bo\'sh'), findsOneWidget);
    expect(find.text('Ma\'lumotlar'), findsOneWidget);
  });

  testWidgets('cho\'chqa (savings) belgisi hech qayerda yo\'q',
      (tester) async {
    // Egasining loyihalar bo'yicha kelishuvi: cho'chqa / kumush ko'zacha
    // belgisi ishlatilmaydi.
    final calls = <String>[];
    final apis = await _makeApis(_handler(calls));

    await _show(tester, apis);
    await tester.pumpAndSettle();

    for (final icon in [
      Icons.savings,
      Icons.savings_outlined,
      Icons.savings_rounded,
      Icons.savings_sharp,
    ]) {
      expect(find.byIcon(icon), findsNothing);
    }
  });

  testWidgets('oldindan to\'lov (manfiy qarz) bo\'lsa ham to\'lov qatori bor',
      (tester) async {
    // §9.4.1: qisman to'lov **va oldindan to'lov** ruxsat etilgan. Musbat
    // qarz yo'q bo'lsa bitta qator qoladi va summa bo'sh boshlanadi —
    // mijoz hisobini oldindan to'ldira olsin.
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(calls, onDebt: (_) => _json([_debtRow('USD', -98)])),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    // Oldindan to'lov kartada ko'rsatilmaydi (2026-12-12) — «qarz yo'q».
    expect(_amount('98', ''), findsNothing);
    expect(_inCard('dashboard-debt', 'Oldindan to\'lov'), findsNothing);
    expect(_inCard('dashboard-debt', 'Qarzingiz yo\'q'), findsOneWidget);
    expect(find.byKey(const Key('dashboard-pay-USD')), findsOneWidget);
    // Valyuta qatori bitta bo'lgani uchun kichik yozuvda kod ko'rsatilmaydi.
    expect(find.text('Uzcard, Humo'), findsOneWidget);
  });

  testWidgets('telefon keyinroq kelsa ham bo\'lim yo\'qoladi',
      (tester) async {
    // Allaqachon kirgan mijozda telefon bo'sh: uni `EshopShell` ilova
    // ochilgandan keyin profildan oladi. Dashboard o'sha paytda
    // chizilgan bo'ladi, ya'ni u sozlamani **kuzatishi** shart —
    // `read` bo'lsa qator ekranda qolib ketardi.
    final apis = await _makeApis(
      _handler(<String>[], onDebt: (_) => _json([_debtRow('USD', -98)])),
    );
    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-pay-USD')), findsOneWidget);

    _settings.eshopPhone = '+998977406675';
    _settings.notifyListeners();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-pay-USD')), findsNothing);
  });

  testWidgets('VIP akkauntda to\'lov bo\'limi umuman chizilmaydi',
      (tester) async {
    // `+998977406675` — Q127 bo'yicha haqiqiy mijoz, demo uchun
    // ishlatiladi: u bilan tasodifan ham pul yechilmasligi kerak.
    _settings.eshopPhone = '+998977406675';
    final apis = await _makeApis(
      _handler(<String>[], onDebt: (_) => _json([_debtRow('USD', -98)])),
    );
    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-pay-USD')), findsNothing);
    expect(find.text('Uzcard, Humo'), findsNothing);
    // Sarlavha ham ketadi — bo'sh bo'lim qolmaydi.
    expect(find.text('To\'lov'), findsNothing);
    // Qolgan dashboard o'z joyida (oldindan to'lov o'zi ko'rsatilmaydi).
    expect(find.byKey(const Key('dashboard-debt')), findsOneWidget);
  });

  testWidgets('qarz umuman yo\'q bo\'lsa ham to\'lov qatori chiqadi',
      (tester) async {
    // Foydalanuvchi aniqlagan holat: qarzi yo'q akkauntda to'lov yo'li
    // butunlay yo'qolardi, holbuki oldindan to'lov ruxsat etilgan.
    // Valyuta kredit limitidan olinadi (`_limit()` da `USD`).
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(calls, onDebt: (_) => _json(<Map<String, Object?>>[])),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-pay-USD')), findsOneWidget);
  });

  testWidgets('valyutani aniqlab bo\'lmasa qator chizilmaydi', (tester) async {
    // Valyutasiz `payDebt` serverga umuman ketolmaydi (`ArgumentError`),
    // ya'ni bunday qator ishlamaydigan tugma bo'lib turardi.
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(
        calls,
        onDebt: (_) => _json(<Map<String, Object?>>[]),
        onLimit: (_) => _json({'hasLimit': false, 'currencyId': ''}),
      ),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-pay-USD')), findsNothing);
    expect(find.text('To\'lov'), findsNothing);
  });

  testWidgets('bir nechta valyutada qarz bo\'lsa har biriga to\'lov qatori',
      (tester) async {
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(calls, onDebt: (_) => _json([
            _debtRow('USD', 190),
            _debtRow('UZS', 320),
            _debtRow('EUR', -45),
          ])),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-pay-USD')), findsOneWidget);
    expect(find.byKey(const Key('dashboard-pay-UZS')), findsOneWidget);
    // Oldindan to'lov valyutasiga to'lov qatori yo'q.
    expect(find.byKey(const Key('dashboard-pay-EUR')), findsNothing);
    // `USD` yorlig'i yo'q, shuning uchun o'sha qator kodsiz chiziladi.
    expect(find.text('Uzcard, Humo'), findsOneWidget);
    expect(find.text('Uzcard, Humo · UZS'), findsOneWidget);
  });

  testWidgets('limit tugagan bo\'lsa karta ostida ogohlantirish chiqadi',
      (tester) async {
    final calls = <String>[];
    final apis = await _makeApis(
      _handler(calls, onLimit: (_) => _json(_limit(
            creditLimit: 800,
            availableLimit: -20,
            exceeded: true,
          ))),
    );

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dashboard-credit-limit-warning')),
        findsOneWidget);
    expect(find.text('Limit tugagan — yangi buyurtma qabul qilinmaydi'),
        findsOneWidget);
    expect(_amount('800', ''), findsOneWidget);
  });

  testWidgets('pastga tortish hamma endpointni qayta so\'raydi',
      (tester) async {
    final calls = <String>[];
    final apis = await _makeApis(_handler(calls));

    await _show(tester, apis);
    await tester.pumpAndSettle();

    expect(_countOf(calls, '/eshop/debt'), 1);

    await tester.fling(
      find.byKey(const Key('dashboard-cashback')),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();

    expect(_countOf(calls, '/eshop/debt'), 2);
    expect(_countOf(calls, '/eshop/credit-limit'), 2);
    expect(_countOf(calls, '/eshop/cashback'), 2);
    expect(_countOf(calls, '/eshop/cashback/campaigns'), 2);
    expect(_countOf(calls, '/eshop/timeline'), 2);
  });

  testWidgets('vaqt o\'tishi bilan hech qanday takroriy so\'rov ketmaydi',
      (tester) async {
    // Legacy dashboard `get-dash` ni 5 soniyada polling qilardi; §21.9 buni
    // taqiqlaydi. Ekran faqat ochilishda va pull-to-refresh'da so'raydi.
    final calls = <String>[];
    final apis = await _makeApis(_handler(calls));

    await _show(tester, apis);
    await tester.pumpAndSettle();

    final afterOpen = calls.length;
    expect(afterOpen, 5, reason: 'ochilishda har endpointga bittadan so\'rov');

    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 5));
    }
    await tester.pump(const Duration(minutes: 5));

    expect(calls.length, afterOpen,
        reason: 'taymer bo\'yicha so\'rov yuborilmasligi kerak');
  });
  group('to\'lov qatori qaysi ekranni ochadi (§8.5.2)', () {
    /// Dashboard, provayderlar va karta ekranining endpointlari bitta
    /// ishlov beruvchida.
    MockClientHandler routed(String providers) {
      // Dashboard'ning o'z endpointlari uchun standart javoblar.
      final base = _handler(<String>[]);
      return (req) async {
        switch (req.url.path) {
          case '/eshop/payment-providers':
            return http.Response(providers, 200);
          case '/eshop/cards':
            return _json(<Map<String, Object?>>[]);
          default:
            return base(req);
        }
      };
    }

    testWidgets('cardApi: true — karta tanlanadigan ekran ochiladi',
        (tester) async {
      final handler = routed(
        '[{"provider":"IPAK_YULI","gatewayId":1,"orderPayment":true,'
        '"accountPayment":true,"currencyId":"USD","cardApi":true}]',
      );
      final session = await loggedInSession();
      final apis = await _makeApis(handler);
      await tester.pumpWidget(_wrapped(
        EshopDashboardPage(
          api: apis.api,
          ordersApi: apis.orders,
          paymentsApi: PaymentsApi(makeClient(session, handler)),
          cardsApi: CardsApi(makeClient(session, handler)),
          onlinePaymentsApi: OnlinePaymentsApi(makeClient(session, handler)),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('dashboard-pay-USD')));
      await tester.pumpAndSettle();

      expect(find.byType(EshopCardPaymentPage), findsOneWidget);
      // Eski tartib: karta, summa, keyin SMS kod.
      expect(find.text('Karta bilan to‘lov'), findsWidgets);
    });

    testWidgets('summa gateway valyutasida so\'raladi, qarzniki emas',
        (tester) async {
      // Gateway so'mda yechadi, qarz esa USD da. Maydon USD ko'rsatsa,
      // mijoz so'm deb yozgan raqam bank tomonda yuz barobar katta
      // summaga aylanardi.
      final handler = routed(
        '[{"provider":"IPAK_YULI","gatewayId":1,"orderPayment":true,'
        '"accountPayment":true,"currencyId":"UZS","cardApi":true}]',
      );
      final session = await loggedInSession();
      final apis = await _makeApis(handler);
      await tester.pumpWidget(_wrapped(
        EshopDashboardPage(
          api: apis.api,
          ordersApi: apis.orders,
          paymentsApi: PaymentsApi(makeClient(session, handler)),
          cardsApi: CardsApi(makeClient(session, handler)),
          onlinePaymentsApi: OnlinePaymentsApi(makeClient(session, handler)),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('dashboard-pay-USD')));
      await tester.pumpAndSettle();

      final page = tester.widget<EshopCardPaymentPage>(
        find.byType(EshopCardPaymentPage),
      );
      expect(page.currencyId, 'UZS');
      // Qarzning USD raqami so'm maydoniga oldindan qo'yilmaydi:
      // ilovada kurs hisobi yo'q.
      expect(page.amount, 0);
    });

    testWidgets('cardApi: false — bank sahifasi oqimi qoladi', (tester) async {
      // Bank sahifasi ekrani `Eshop.instance` ni quradi: unga `MySettings`,
      // `PackageInfo` va xavfsiz saqlagich kerak. Mocksiz
      // `PackageInfo.fromPlatform()` testda hech qachon tugamaydi.
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settings = MySettings(await SharedPreferences.getInstance());
      PackageInfo.setMockInitialValues(
        appName: 'djolis',
        packageName: 'uz.djolis.men',
        version: '1.0.5',
        buildNumber: '5',
        buildSignature: '',
      );
      TestWidgetsFlutterBinding.ensureInitialized()
          .defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel(
                'plugins.it_nomads.com/flutter_secure_storage'),
            (call) async => call.method == 'readAll' ? <String, String>{} : null,
          );
      final handler = routed(
        '[{"provider":"IPAK_YULI","gatewayId":1,"orderPayment":true,'
        '"accountPayment":true,"currencyId":"USD","cardApi":false}]',
      );
      final session = await loggedInSession();
      final apis = await _makeApis(handler);
      await tester.pumpWidget(ChangeNotifierProvider<MySettings>.value(
        value: settings,
        child: localizedApp(
          home: EshopDashboardPage(
            api: apis.api,
            ordersApi: apis.orders,
            paymentsApi: PaymentsApi(makeClient(session, handler)),
            cardsApi: CardsApi(makeClient(session, handler)),
            onlinePaymentsApi: OnlinePaymentsApi(makeClient(session, handler)),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('dashboard-pay-USD')));
      await tester.pumpAndSettle();

      // Visa / Mastercard faqat shu yo'l bilan to'lanadi, shuning uchun u
      // yo'qolmaydi.
      expect(find.byType(EshopCardPaymentPage), findsNothing);
      expect(find.byType(EshopPaymentPage), findsOneWidget);
    });
  });

  group('«QR orqali naqd to\'lash» (§9.6)', () {
    /// Dashboard endpointlari + `cash-payment-qr/config`.
    MockClientHandler withConfig(String? config) {
      final base = _handler(<String>[]);
      return (req) async {
        if (req.url.path == '/eshop/cash-payment-qr/config') {
          return config == null
              ? http.Response('{"status":404}', 404)
              : http.Response(config, 200);
        }
        return base(req);
      };
    }

    Future<void> show(WidgetTester tester, MockClientHandler handler) async {
      final apis = await _makeApis(handler);
      final session = await loggedInSession();
      await tester.pumpWidget(_wrapped(
        EshopDashboardPage(
          api: apis.api,
          ordersApi: apis.orders,
          cashQrApi: CashPaymentQrApi(makeClient(session, handler)),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('yoqilgan bo\'lsa qator chiziladi', (tester) async {
      await show(tester, withConfig('{"enabled":true,"debtCurrencyId":"USD"}'));

      expect(find.byKey(const Key('dashboard-cash-qr')), findsOneWidget);
      expect(find.text('QR orqali naqd to\'lash'), findsOneWidget);
    });

    testWidgets('deploygacha `404` keladi — qator yo\'q', (tester) async {
      // Backend V938 deploy qilinmagan. Bu holat dashboardda hech qanday
      // xato ko'rsatmasligi kerak: qolgan plitkalar o'z joyida.
      await show(tester, withConfig(null));

      expect(find.byKey(const Key('dashboard-cash-qr')), findsNothing);
      expect(find.text('QR orqali naqd to\'lash'), findsNothing);
      expect(find.byKey(const Key('dashboard-debt')), findsOneWidget);
    });

    testWidgets('`enabled: false` — qator yo\'q', (tester) async {
      await show(tester, withConfig('{"enabled":false,"debtCurrencyId":"USD"}'));

      expect(find.byKey(const Key('dashboard-cash-qr')), findsNothing);
    });

    testWidgets('VIP akkauntda chizilmaydi', (tester) async {
      // Egasining qarori (2026-11-09): VIP mijozda **hamma** to'lov qismi
      // yashirin — «QR orqali naqd to'lash» ham, garchi u karta emas, naqd bo'lsa ham.
      _settings.eshopPhone = '+998977406675';

      await show(tester, withConfig('{"enabled":true,"debtCurrencyId":"USD"}'));

      expect(find.byKey(const Key('dashboard-cash-qr')), findsNothing);
      expect(find.text('To\'lov'), findsNothing);
    });

    testWidgets('bosilsa «QR orqali naqd to\'lash» ekrani ochiladi', (tester) async {
      final handler =
          withConfig('{"enabled":true,"debtCurrencyId":"USD","rate":12750}');
      await show(tester, handler);

      await tester.tap(find.byKey(const Key('dashboard-cash-qr')));
      await tester.pumpAndSettle();

      expect(find.byType(EshopCashQrPage), findsOneWidget);
      final page = tester.widget<EshopCashQrPage>(find.byType(EshopCashQrPage));
      expect(page.config.rate, 12750);
    });
  });

  group('so\'mdagi to\'lov dollarda (2026-12-12)', () {
    CashbackRate rateOf(String? value) => CashbackRate(
          enabled: true,
          orderCurrencyId: 'USD',
          cashbackCurrencyId: 'UZS',
          rate: value == null ? null : Decimal.tryParse(value),
        );

    Map<String, Object?> ipakYuli(List<Map<String, Object>> totals) =>
        Map<String, Object?>.from(_cashEntry())
          ..['cashPlaceName'] = "IPAKYO'LI"
          ..['totals'] = totals;

    Future<void> showFeed(
      WidgetTester tester,
      Map<String, Object?> entry,
      CashbackRate rate,
    ) async {
      final store = CashbackRateStore(() async => rate);
      addTearDown(store.dispose);
      final apis = await _makeApis(
        _handler(<String>[], onTimeline: (_) => _json(_feed([entry]))),
      );
      await _show(tester, apis, cashbackRate: store);
      await tester.pumpAndSettle();
    }

    testWidgets('kurs bor: dollar birinchi, ostida kulrang so\'m',
        (tester) async {
      await showFeed(
        tester,
        ipakYuli([
          {'currencyId': 'UZS', 'amount': 121000}
        ]),
        rateOf('12100'),
      );

      final usd = find.byKey(const Key('timeline-converted'));
      expect(tester.widget<Text>(usd).data, '10');
      final uzs = find.text('121\u00a0000 UZS');
      expect(uzs, findsOneWidget);
      expect(tester.getTopLeft(uzs).dy, greaterThan(tester.getTopLeft(usd).dy));
      expect(tester.widget<Text>(uzs).style?.color, Colors.grey.shade700);
    });

    testWidgets('2 xonagacha yaxlitlanadi', (tester) async {
      await showFeed(
        tester,
        ipakYuli([
          {'currencyId': 'UZS', 'amount': 1000}
        ]),
        rateOf('12100'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('timeline-converted'))).data,
        '0,08',
      );
    });

    testWidgets('kurs yo\'q: faqat so\'m', (tester) async {
      await showFeed(
        tester,
        ipakYuli([
          {'currencyId': 'UZS', 'amount': 121000}
        ]),
        rateOf(null),
      );
      expect(find.byKey(const Key('timeline-converted')), findsNothing);
      expect(find.text('121\u00a0000 UZS'), findsOneWidget);
    });

    testWidgets('dollar ham bor (QR naqd): o\'girilmaydi', (tester) async {
      await showFeed(tester, _mergedCashEntry(), rateOf('12100'));
      expect(find.byKey(const Key('timeline-converted')), findsNothing);
    });
  });

  group('tasmadagi belgili summalar (§10.4, 2026-11-09)', () {
    Future<void> showFeed(WidgetTester tester, Map<String, Object?> entry) async {
      final apis = await _makeApis(
        _handler(<String>[], onTimeline: (_) => _json(_feed([entry]))),
      );
      await _show(tester, apis);
      await tester.pumpAndSettle();
    }

    Color? colorOf(WidgetTester tester, String text) =>
        tester.widget<Text>(find.text(text)).style?.color;

    testWidgets('uchala summa ham chiziladi va qo\'shilmaydi', (tester) async {
      // Server bitta kvitansiyani bitta qatorga birlashtiradi; ilova
      // ularni qo\'shmaydi (konvertatsiya taqiqlangan, Q90.11).
      await showFeed(tester, _mergedCashEntry());

      expect(find.text('100'), findsOneWidget);
      expect(find.text('200 000 UZS'), findsOneWidget);
      expect(find.text('-50 000 UZS'), findsOneWidget);
    });

    testWidgets('qaytim qizil, to\'langani esa emas', (tester) async {
      await showFeed(tester, _mergedCashEntry());

      expect(colorOf(tester, '-50 000 UZS'), Colors.red.shade700);
      // To'langan qatorlar mavzuning o'z rangida qoladi — `copyWith(color:
      // null)` uni o'zgartirmaydi, shuning uchun `null` emas, «qizil emas»
      // deb tekshiriladi.
      expect(colorOf(tester, '200 000 UZS'), isNot(Colors.red.shade700));
      expect(colorOf(tester, '100'), isNot(Colors.red.shade700));
    });

    testWidgets('eski server: manfiy summa yo\'q, hech narsa qizarmaydi',
        (tester) async {
      // Deploygacha server belgisiz summalar yuboradi — o\'zgarish ikkala
      // holatda ham xavfsiz bo\'lishi kerak.
      await showFeed(tester, _cashEntry());

      expect(find.byKey(const Key('timeline-negative')), findsNothing);
    });

    testWidgets('qaytarma: `OUTFLOW` ham, manfiy summa ham bir vaqtda',
        (tester) async {
      // Belgi faqat summadan olinadi. `direction` dan ham olinsa, qaytarma
      // «--» bo\'lib chizilardi.
      final refund = Map<String, Object?>.from(_cashEntry())
        ..['direction'] = 'OUTFLOW'
        ..['totals'] = [
          {'currencyId': 'UZS', 'amount': -150000},
        ];
      await showFeed(tester, refund);

      expect(find.text('-150 000 UZS'), findsOneWidget);
      expect(colorOf(tester, '-150 000 UZS'), Colors.red.shade700);
    });
  });

  group('konsignatsiya (§23)', () {
    /// Dashboard endpointlari + `consignment/config`.
    MockClientHandler withConfig(String? config) {
      final base = _handler(<String>[]);
      return (req) async {
        if (req.url.path == '/eshop/consignment/config') {
          return config == null
              ? http.Response('{"status":404}', 404)
              : http.Response(config, 200);
        }
        if (req.url.path == '/eshop/consignment/transfers') {
          return _json({'page': 0, 'size': 20, 'content': <Object>[]});
        }
        return base(req);
      };
    }

    Future<void> show(WidgetTester tester, MockClientHandler handler) async {
      final apis = await _makeApis(handler);
      final session = await loggedInSession();
      await tester.pumpWidget(_wrapped(
        EshopDashboardPage(
          api: apis.api,
          ordersApi: apis.orders,
          consignmentApi: ConsignmentApi(makeClient(session, handler)),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('yoqilgan bo\'lsa bo\'lim chiziladi', (tester) async {
      await show(tester, withConfig('{"enabled":true,"openCount":0}'));

      expect(find.byKey(const Key('dashboard-consignment')), findsOneWidget);
      expect(find.text('Konsignatsiya'), findsWidgets);
    });

    testWidgets('deploygacha `404` — bo\'lim yo\'q', (tester) async {
      await show(tester, withConfig(null));

      expect(find.byKey(const Key('dashboard-consignment')), findsNothing);
      expect(find.byKey(const Key('dashboard-debt')), findsOneWidget);
    });

    testWidgets('`enabled: false` — bo\'lim yo\'q', (tester) async {
      await show(tester, withConfig('{"enabled":false,"openCount":3}'));

      expect(find.byKey(const Key('dashboard-consignment')), findsNothing);
    });

    testWidgets('kutayotganlar soni belgida ko\'rinadi', (tester) async {
      await show(tester, withConfig('{"enabled":true,"openCount":3}'));

      expect(find.byKey(const Key('dashboard-consignment-badge')),
          findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('soni nol bo\'lsa belgi chizilmaydi', (tester) async {
      // Qatorning o'zi qoladi: mijoz tarixni ko'ra olishi kerak.
      await show(tester, withConfig('{"enabled":true,"openCount":0}'));

      expect(find.byKey(const Key('dashboard-consignment-badge')), findsNothing);
      expect(find.byKey(const Key('dashboard-consignment')), findsOneWidget);
    });

    testWidgets('VIP akkauntda ham ko\'rinadi — bu to\'lov emas',
        (tester) async {
      // Konsignatsiyada pul ham, qarz ham yo'q, shuning uchun demo
      // akkauntning to'lov yashirish qoidasi bunga tegishli emas.
      _settings.eshopPhone = '+998977406675';

      await show(tester, withConfig('{"enabled":true,"openCount":1}'));

      expect(find.byKey(const Key('dashboard-consignment')), findsOneWidget);
      expect(find.text('To\'lov'), findsNothing);
    });

    testWidgets('bosilsa konsignatsiya ekrani ochiladi', (tester) async {
      await show(tester, withConfig('{"enabled":true,"openCount":1}'));

      await tester.tap(find.byKey(const Key('dashboard-consignment')));
      await tester.pumpAndSettle();

      expect(find.byType(EshopConsignmentPage), findsOneWidget);
    });
  });

  group('«Mening aksiyalarim» bo\'limi', () {
    Future<PromotionsStore> store(http.Response Function() respond) async {
      final api = PromotionsApi(
        makeClient(await loggedInSession(), (req) async => respond()),
      );
      return PromotionsStore(api);
    }

    String item(int id, String name) =>
        '{"id":$id,"code":"AK$id","name":"$name","summary":"s",'
        '"rewardKind":"GIFT","dateFrom":"2026-12-01",'
        '"dateTo":"2026-12-31","standalone":false}';

    Future<void> show(
      WidgetTester tester,
      PromotionsStore s, {
      void Function(BuildContext)? onOpen,
    }) async {
      final apis = await _makeApis(_handler([]));
      await tester.pumpWidget(_wrapped(EshopDashboardPage(
        api: apis.api,
        ordersApi: apis.orders,
        promotions: s,
        onOpenPromotions: onOpen,
      )));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }

    testWidgets('available — bo\'lim, soni va nomlari; bosilsa ro\'yxat',
        (tester) async {
      final s = await store(
        () => http.Response('[${item(1, '10%')},${item(2, '5+1')}]', 200),
      );
      var opened = 0;
      await show(tester, s, onOpen: (_) => opened++);

      final row = find.byKey(const Key('dashboard-promotions'));
      expect(row, findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('dashboard-promotions-count')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      expect(find.text('10% · 5+1'), findsOneWidget);
      await tester.ensureVisible(row);
      await tester.tap(row);
      expect(opened, 1);
    });

    testWidgets('unsupported (404) — bo\'lim yo\'q', (tester) async {
      final s = await store(() => http.Response('', 404));
      await show(tester, s, onOpen: (_) {});
      expect(find.byKey(const Key('dashboard-promotions')), findsNothing);
    });

    testWidgets('ro\'yxat bo\'sh — bo\'lim yo\'q', (tester) async {
      final s = await store(() => http.Response('[]', 200));
      await show(tester, s, onOpen: (_) {});
      expect(find.byKey(const Key('dashboard-promotions')), findsNothing);
    });

    testWidgets('chaqiruvchi funksiya bermasa bo\'lim yo\'q', (tester) async {
      final s = await store(() => http.Response('[${item(1, '10%')}]', 200));
      await show(tester, s);
      expect(find.byKey(const Key('dashboard-promotions')), findsNothing);
    });
  });
}
