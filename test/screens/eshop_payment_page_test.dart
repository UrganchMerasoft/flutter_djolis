import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/payments_api.dart';
import 'package:flutter_djolis/models/payment_intent.dart';
import 'package:flutter_djolis/core/parsing.dart';
import 'package:flutter_djolis/screens/eshop/eshop_payment_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

// --- Mock backend ----------------------------------------------------------

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Jonli serverdagi shakl: aniq sabab `businessRule` da, `errorCode` esa
/// umumiy `DOC_BUSINESS_VIOLATION` (§0).
http.Response _problem(int status, String? rule, String message) => _json({
      'status': status,
      'errorCode': 'DOC_BUSINESS_VIOLATION',
      if (rule != null) 'businessRule': rule,
      'message': message,
    }, status);

/// `GET /eshop/payment-providers` ning bitta qatori (§1).
Map<String, Object?> providerRow({
  String provider = 'IPAK_YULI',
  int gatewayId = 4,
  String name = 'Ipak Yo\'li',
  bool orderPayment = true,
  bool accountPayment = true,
  bool savedCards = false,
  String? currencyId = 'UZS',
  num? minAmount = 1,
  num? maxAmount,
}) =>
    {
      'provider': provider,
      'gatewayId': gatewayId,
      'name': name,
      'orderPayment': orderPayment,
      'accountPayment': accountPayment,
      'savedCards': savedCards,
      if (currencyId != null) 'currencyId': currencyId,
      if (minAmount != null) 'minAmount': minAmount,
      if (maxAmount != null) 'maxAmount': maxAmount,
    };

/// `SavedCardOut` qatori (§6). `expiry` — **`YYMM`**.
Map<String, Object?> cardRow({
  int id = 15,
  String maskedPan = '9860********1234',
  String expiry = '2912',
  String status = 'ACTIVE',
  String network = 'HUMO',
}) =>
    {
      'id': id,
      'customerId': 2028,
      'provider': 'IPAK_YULI',
      'status': status,
      'maskedPan': maskedPan,
      'expiry': expiry,
      'cardNetwork': network,
      'insertAt': '2026-10-20T10:00:00',
    };

/// Bank sahifasi oqimining javobi (§2.3): `checkoutUrl` bor, status `PENDING`.
///
/// [settlesAmount] / [settlesCurrencyId] berilsa — gateway boshqa valyutada
/// yechadi va server ikkala summani ham qaytaradi (§9.4.1).
Map<String, Object?> bankPageIntent({
  String checkoutUrl = 'https://bank.example.uz/pay/abc',
  int paymentId = 501,
  num amount = 150000,
  String currencyId = 'UZS',
  num? settlesAmount,
  String? settlesCurrencyId,
  num? fxRate,
}) =>
    {
      'orderId': 77,
      'provider': 'iyb',
      'amount': amount,
      'currencyId': currencyId,
      'checkoutUrl': checkoutUrl,
      'providerServiceId': 9,
      'paymentId': paymentId,
      'status': 'PENDING',
      if (settlesAmount != null) 'settlesAmount': settlesAmount,
      if (settlesCurrencyId != null) 'settlesCurrencyId': settlesCurrencyId,
      if (fxRate != null) 'fxRate': fxRate,
    };

/// `POST /eshop/saved-cards` javobi (§6): karta biriktirish boshlandi.
Map<String, Object?> addCardIntent({
  String? addCardUrl = 'https://bank.example.uz/card/add?token=abc',
  int savedCardId = 21,
}) =>
    {
      'savedCardId': savedCardId,
      if (addCardUrl != null) 'addCardUrl': addCardUrl,
      'expiresAt': '2026-10-21T12:00:00',
      'status': 'PENDING',
    };

/// Status javobi (§5.1 / §5.2).
Map<String, Object?> statusBody(
  String status, {
  int? paymentId = 501,
  String? failureMessage,
  num amount = 150000,
  String? fiscalUrl,
}) =>
    {
      'orderId': 77,
      'provider': 'iyb',
      'status': status,
      'amount': amount,
      'currencyId': 'UZS',
      if (paymentId != null) 'paymentId': paymentId,
      if (failureMessage != null) 'failureMessage': failureMessage,
      // Chek linkini **faqat IYB** to'ldiradi (Q63).
      if (fiscalUrl != null) 'fiscalUrl': fiscalUrl,
    };

/// To'lov ekranining hamma endpointini qoplaydigan mock.
class Backend {
  Backend({
    this.providers = const [],
    this.cards = const [],
  });

  List<Map<String, Object?>> providers;
  List<Map<String, Object?>> cards;

  /// `GET /eshop/payment-providers` ni butunlay almashtiradi (`503` uchun).
  http.Response Function()? onProviders;

  /// To'lov so'rovining javobi; `null` bo'lsa bank sahifasi oqimi.
  http.Response Function(Map<String, dynamic> body)? onPay;

  /// Status so'rovining javobi (chaqiruv raqami 1 dan boshlanadi).
  http.Response Function(int call)? onStatus;

  /// `POST /eshop/saved-cards` javobi; `null` bo'lsa oddiy `addCardUrl`.
  http.Response Function()? onAddCard;

  final List<Map<String, dynamic>> payBodies = [];
  final List<String> payPaths = [];
  final List<int> deletedCards = [];
  final List<Map<String, dynamic>> addCardBodies = [];
  int statusCalls = 0;
  int cardCalls = 0;

  MockClientHandler get handler => (request) async {
        final path = request.url.path;
        final method = request.method;

        if (path == '/eshop/payment-providers') {
          return onProviders?.call() ?? _json(providers);
        }
        if (path == '/eshop/saved-cards' && method == 'GET') {
          cardCalls += 1;
          return _json(cards);
        }
        if (path == '/eshop/saved-cards' && method == 'POST') {
          addCardBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return onAddCard?.call() ?? _json(addCardIntent());
        }
        if (path.startsWith('/eshop/saved-cards/') && method == 'DELETE') {
          deletedCards.add(int.parse(path.split('/').last));
          return http.Response('', 204);
        }
        if (path.endsWith('/payment/status') && method == 'GET') {
          statusCalls += 1;
          return onStatus?.call(statusCalls) ?? _json(statusBody('PENDING'));
        }
        if (path.endsWith('/payment') && method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          payBodies.add(body);
          payPaths.add(path);
          return onPay?.call(body) ?? _json(bankPageIntent());
        }
        return http.Response('yo\'q', 404);
      };
}

// --- Pump ------------------------------------------------------------------

class Harness {
  Harness({required this.launched, required this.paid});

  /// Tizim brauzerida ochilgan manzillar.
  final List<Uri> launched;

  /// `onPaid` chaqiruvlari.
  final List<PaymentIntent> paid;
}

/// Ekranni quradi.
///
/// Brauzer ochish `launcher` orqali ushlanadi: `url_launcher` platforma
/// kanaliga boradi va widget testida uni faqat kanal mock'i bilan to'xtatib
/// bo'lardi — bu esa "qaysi manzil ochildi" degan savolga javob bermaydi.
Future<Harness> pumpPayment(
  WidgetTester tester,
  Backend backend, {
  int? orderId = 77,
  double amount = 150000,
  String currencyId = 'UZS',
  bool launchSucceeds = true,
}) async {
  tester.view.physicalSize = const Size(1000, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final api = PaymentsApi(makeClient(await loggedInSession(), backend.handler));
  final launched = <Uri>[];
  final paid = <PaymentIntent>[];
  Future<bool> launcher(Uri uri) async {
    launched.add(uri);
    return launchSucceeds;
  }

  await tester.pumpWidget(localizedApp(
    home: orderId == null
        ? EshopPaymentPage.forDebt(
            amount: amount,
            currencyId: currencyId,
            api: api,
            launcher: launcher,
            onPaid: (_, intent) => paid.add(intent),
          )
        : EshopPaymentPage.forOrder(
            orderId: orderId,
            amount: amount,
            currencyId: currencyId,
            api: api,
            launcher: launcher,
            onPaid: (_, intent) => paid.add(intent),
          ),
  ));
  await tester.pumpAndSettle();

  return Harness(launched: launched, paid: paid);
}

Future<void> tapPay(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(ElevatedButton, 'To\'lash').last);
  await tester.pumpAndSettle();
}

/// Qarz rejimidagi summa maydoniga yangi qiymat yozadi.
Future<void> enterAmount(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const ValueKey('payment-amount')), text);
  await tester.pumpAndSettle();
}

/// «Karta qo'shish» qatorini bosadi.
Future<void> tapAddCard(WidgetTester tester) async {
  await tester.tap(find.text('Karta qo\'shish'));
  await tester.pumpAndSettle();
}

/// Ilova fonga o'tadi.
///
/// Platformaning haqiqiy ketma-ketligi: `inactive` → **`hidden`** → `paused`.
/// `hidden` ni tashlab ketish mumkin emas — qarz rejimidagi summa maydoni
/// (`EditableText`) `AppLifecycleListener` ro'yxatdan o'tkazadi va u
/// noto'g'ri o'tishda assert bilan yiqiladi.
Future<void> goBackground(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  await tester.pump();
}

/// Natija dialogi ochiqmi.
Finder get resultDialog => find.byKey(const Key('payment-result-close'));

/// Natija dialogini yopadi.
Future<void> closeResultDialog(WidgetTester tester) async {
  await tester.tap(resultDialog);
  await tester.pumpAndSettle();
}

/// Bank sahifasidan qaytish: ilova resume bo'ladi.
Future<void> goForeground(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump();
  // Resume'dagi birinchi so'rovning javobi.
  await tester.pump();
}

void main() {
  group('provayderlar ro\'yxati (§1)', () {
    testWidgets('qatorlar chiziladi, chegaradan o\'tmagani sababi bilan qoladi',
        (tester) async {
      final backend = Backend(providers: [
        providerRow(name: 'Ipak Yo\'li — main'),
        providerRow(
          provider: 'NGENIUS',
          gatewayId: 8,
          name: 'N-Genius',
          minAmount: 500000,
        ),
      ]);
      await pumpPayment(tester, backend, amount: 150000);

      // Chegaraga tushmagan gateway **yashirilmaydi** — sababi ko'rsatiladi.
      expect(find.text('Ipak Yo\'li — main'), findsOneWidget);
      expect(find.text('N-Genius'), findsOneWidget);
      // Guruh ajratgichi — `ru` formatidagi uzilmaydigan probel (U+00A0).
      expect(find.text('Minimal summa: 500 000 UZS'), findsOneWidget);

      // Uni tanlab bo'lmaydi: bitta to'lanadigan qator avtomatik tanlangan va
      // bloklangan qatorga bosish tanlovni o'zgartirmaydi.
      await tester.tap(find.text('N-Genius'));
      await tester.pumpAndSettle();
      await tapPay(tester);
      expect(backend.payBodies.single['provider'], 'IPAK_YULI');
    });

    testWidgets('boshqa valyutadagi gateway ham ko\'rsatiladi (§8.5.2)',
        (tester) async {
      final backend = Backend(providers: [
        providerRow(name: 'Ipak Yo\'li'),
        providerRow(
          provider: 'NGENIUS',
          gatewayId: 8,
          name: 'N-Genius',
          currencyId: 'AED',
        ),
      ]);
      await pumpPayment(tester, backend);

      // Gateway o'z valyutasida yechadi, serverning o'zi esa kun kursi
      // bo'yicha o'giradi va javobda ikkala summani qaytaradi (§8.5.2,
      // §9.4.1). Qatorni yashirish mijozni yagona mavjud to'lov usulidan
      // ayirardi.
      expect(find.text('Ipak Yo\'li'), findsOneWidget);
      expect(find.text('N-Genius'), findsOneWidget);
    });

    testWidgets('boshqa valyutadagi gateway chegarasi qo\'llanmaydi',
        (tester) async {
      // Jonli `men` dagi holat: qarz USD da, yagona gateway UZS da yechadi
      // va uning minimumi ham UZS da (`minAmount: 1000`).
      final backend = Backend(providers: [
        providerRow(name: 'Ipak Yo\'li', currencyId: 'UZS', minAmount: 1000),
      ]);
      await pumpPayment(
        tester,
        backend,
        orderId: null,
        amount: 0.06,
        currencyId: 'USD',
      );

      expect(find.text('Ipak Yo\'li'), findsOneWidget);
      // 0,06 USD ni 1000 UZS bilan solishtirib bo'lmaydi va ilovada kurs
      // hisobi taqiqlangan (§19) — chegara tekshiruvi o'tkazib yuboriladi va
      // qaror serverga qoladi.
      expect(find.textContaining('Minimal summa'), findsNothing);

      await tapPay(tester);

      expect(backend.payBodies.single['amount'], 0.06);
      // Qaysi **qarz** to'lanayotgani har doim yuboriladi (Q60).
      expect(backend.payBodies.single['currencyId'], 'USD');
    });

    testWidgets('bir xil valyutadagi chegara avvalgidek ishlaydi',
        (tester) async {
      final backend = Backend(providers: [
        providerRow(name: 'Ipak Yo\'li', currencyId: 'UZS', minAmount: 1000),
      ]);
      await pumpPayment(
        tester,
        backend,
        orderId: null,
        amount: 500,
        currencyId: 'UZS',
      );

      expect(find.text('Minimal summa: 1\u00a0000 UZS'), findsOneWidget);
      await tapPay(tester);
      expect(backend.payBodies, isEmpty);
    });

    testWidgets('qarz rejimida faqat accountPayment qatorlari', (tester) async {
      final backend = Backend(providers: [
        providerRow(name: 'Faqat buyurtma', accountPayment: false),
        providerRow(
          provider: 'NGENIUS',
          gatewayId: 8,
          name: 'Hisobga ham',
          orderPayment: false,
        ),
      ]);
      await pumpPayment(tester, backend, orderId: null);

      expect(find.text('Faqat buyurtma'), findsNothing);
      expect(find.text('Hisobga ham'), findsOneWidget);
    });

    testWidgets('503 — gateway sozlanmagan holati', (tester) async {
      final backend = Backend()
        ..onProviders = () => _json({
              'status': 503,
              'errorCode': 'ONLINE_PAYMENT_NOT_CONFIGURED',
              'message': 'Online to\'lov sozlanmagan',
            }, 503);
      await pumpPayment(tester, backend);

      expect(find.text('Online to\'lov sozlanmagan'), findsOneWidget);
      // Bu xato emas, holat: "Qayta urinish" tugmasi ko'rsatilmaydi.
      expect(find.widgetWithText(ElevatedButton, 'Qayta urinish'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'To\'lash'), findsNothing);
    });

    testWidgets('bo\'sh ro\'yxat — online to\'lov yo\'q', (tester) async {
      await pumpPayment(tester, Backend());
      expect(find.text('Online to\'lov mavjud emas'), findsOneWidget);
    });
  });

  group('to\'lov so\'rovi (§2.2, §3.1)', () {
    testWidgets('tanlangan provayder, gatewayId va clientRequestId yuboriladi',
        (tester) async {
      final backend = Backend(providers: [
        providerRow(name: 'Ipak Yo\'li'),
        providerRow(provider: 'NGENIUS', gatewayId: 8, name: 'N-Genius'),
      ]);
      await pumpPayment(tester, backend);

      // Ikkita to'lanadigan qator — avtomatik tanlov yo'q.
      await tester.tap(find.text('N-Genius'));
      await tester.pumpAndSettle();
      await tapPay(tester);

      expect(backend.payPaths.single, '/eshop/orders/77/payment');
      final body = backend.payBodies.single;
      expect(body['provider'], 'NGENIUS');
      expect(body['gatewayId'], 8);
      expect((body['clientRequestId'] as String).isNotEmpty, isTrue);
      // Buyurtmada summa **yuborilmaydi** — uni server hisoblaydi (§2.2).
      expect(body.containsKey('amount'), isFalse);
      expect(body.containsKey('savedCardId'), isFalse);
    });

    testWidgets('qarzda summa va currencyId yuboriladi (Q60)', (tester) async {
      final backend = Backend(providers: [providerRow()]);
      await pumpPayment(
        tester,
        backend,
        orderId: null,
        amount: 250000,
        currencyId: 'UZS',
      );
      await tapPay(tester);

      expect(backend.payPaths.single, '/eshop/debt/payment');
      final body = backend.payBodies.single;
      expect(body['amount'], 250000);
      expect(body['currencyId'], 'UZS');
    });

    testWidgets('checkoutUrl tizim brauzerida ochiladi', (tester) async {
      final backend = Backend(providers: [providerRow()]);
      final harness = await pumpPayment(tester, backend);
      await tapPay(tester);

      expect(harness.launched.single,
          Uri.parse('https://bank.example.uz/pay/abc'));
      expect(find.text('Bank sahifasi ochildi'), findsOneWidget);
    });

    testWidgets('brauzer ochilmasa xato ko\'rsatiladi', (tester) async {
      final backend = Backend(providers: [providerRow()]);
      await pumpPayment(tester, backend, launchSucceeds: false);
      await tapPay(tester);

      expect(find.textContaining('Bank sahifasi ochilmadi'), findsOneWidget);
    });

    testWidgets('409 — serverning matni ko\'rsatiladi', (tester) async {
      final backend = Backend(providers: [providerRow()])
        ..onPay = (_) => _problem(
              409,
              'ONLINE_PAYMENT_AMOUNT_OUT_OF_RANGE',
              'Summa 1 000 dan 5 000 000 gacha bo\'lishi kerak',
            );
      await pumpPayment(tester, backend);
      await tapPay(tester);

      expect(
        find.text('Summa 1 000 dan 5 000 000 gacha bo\'lishi kerak'),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, 'Qayta urinish'), findsOneWidget);
    });

    testWidgets('qayta urinishda o\'sha clientRequestId ketadi', (tester) async {
      final backend = Backend(providers: [providerRow()])
        ..onPay = (_) => _problem(502, null, 'Bank javob bermayapti');
      await pumpPayment(tester, backend);
      await tapPay(tester);

      await tester.tap(find.widgetWithText(TextButton, 'Qayta urinish'));
      await tester.pumpAndSettle();

      expect(backend.payBodies.length, 2);
      expect(
        backend.payBodies[0]['clientRequestId'],
        backend.payBodies[1]['clientRequestId'],
      );
    });
  });

  group('bank sahifasidan qaytish va polling (§5.4)', () {
    testWidgets('resume statusni so\'raydi', (tester) async {
      final backend = Backend(providers: [providerRow()]);
      await pumpPayment(tester, backend);
      await tapPay(tester);

      // Fonda hech narsa so'ralmaydi.
      expect(backend.statusCalls, 0);

      await goForeground(tester);
      expect(backend.statusCalls, 1);

      await goBackground(tester);
    });

    testWidgets('fon rejimida poll qilinmaydi', (tester) async {
      final backend = Backend(providers: [providerRow()]);
      await pumpPayment(tester, backend);
      await tapPay(tester);
      await goForeground(tester);
      expect(backend.statusCalls, 1);

      await goBackground(tester);
      // Bir daqiqa fonda — birorta so'rov yo'q (§5.4 "Never in the
      // background").
      await tester.pump(const Duration(seconds: 60));
      expect(backend.statusCalls, 1);
    });

    testWidgets('yakuniy status kelganda poll to\'xtaydi va natija chiqadi',
        (tester) async {
      final backend = Backend(providers: [providerRow()])
        ..onStatus = (call) => _json(
              statusBody(call >= 3 ? 'COMPLETED' : 'PENDING'),
            );
      final harness = await pumpPayment(tester, backend);
      await tapPay(tester);
      await goForeground(tester);

      // 0 s va 3 s da `PENDING`, 6 s da `COMPLETED`.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      expect(backend.statusCalls, 3);
      // Natija dialogda chiqadi; `onPaid` faqat u yopilgandan keyin.
      expect(resultDialog, findsOneWidget);
      expect(find.text('To\'lov qabul qilindi'), findsWidgets);
      expect(find.textContaining('150 000 UZS'), findsWidgets);
      expect(harness.paid, isEmpty);

      await closeResultDialog(tester);
      expect(harness.paid.length, 1);
      expect(harness.paid.single.isPaid, isTrue);

      // Taymer o'chdi: keyingi daqiqada birorta so'rov yo'q.
      await tester.pump(const Duration(seconds: 60));
      expect(backend.statusCalls, 3);
    });

    testWidgets('60 soniyalik shift tugaydi va qo\'lda tekshirish qoladi',
        (tester) async {
      final backend = Backend(providers: [providerRow()]);
      await pumpPayment(tester, backend);
      await tapPay(tester);
      await goForeground(tester);

      // 0, 3, 6 … 60 — 21 ta so'rov, keyin to'xtaydi.
      await tester.pump(const Duration(seconds: 60));
      expect(backend.statusCalls, 21);
      expect(find.text('Tekshirilmoqda'), findsOneWidget);
      expect(find.text('To\'lov qabul qilindi'), findsNothing);

      await tester.pump(const Duration(seconds: 60));
      expect(backend.statusCalls, 21);

      // Qo'lda "Tekshirish" — bitta so'rov, avtomatik takrorlash qaytmaydi.
      await tester.tap(find.widgetWithText(TextButton, 'Tekshirish'));
      await tester.pumpAndSettle();
      expect(backend.statusCalls, 22);

      await tester.pump(const Duration(seconds: 30));
      expect(backend.statusCalls, 22);
    });

    testWidgets('CANCELLED — serverning sababi ko\'rsatiladi', (tester) async {
      final backend = Backend(providers: [providerRow()])
        ..onStatus = (_) => _json(statusBody(
              'CANCELLED',
              failureMessage: 'Kartada mablag\' yetarli emas',
            ));
      final harness = await pumpPayment(tester, backend);
      await tapPay(tester);
      await goForeground(tester);

      expect(resultDialog, findsOneWidget);
      expect(find.text('To\'lov amalga oshmadi'), findsWidgets);
      expect(find.text('Kartada mablag\' yetarli emas'), findsWidgets);
      await closeResultDialog(tester);
      expect(find.text('Kartada mablag\' yetarli emas'), findsOneWidget);
      expect(harness.paid, isEmpty);

      await tester.pump(const Duration(seconds: 30));
      expect(backend.statusCalls, 1);
    });

    testWidgets('qarzda boshqa to\'lovning statusi qabul qilinmaydi (§5.2)',
        (tester) async {
      final backend = Backend(providers: [providerRow()])
        ..onPay = ((_) => _json({
              'provider': 'iyb',
              'amount': 150000,
              'currencyId': 'UZS',
              'checkoutUrl': 'https://bank.example.uz/pay/abc',
              'paymentId': 501,
              'status': 'PENDING',
            }))
        // Endpoint hisobning eng yangi to'lovini qaytaradi — bu boshqa to'lov.
        ..onStatus = ((_) => _json(statusBody('COMPLETED', paymentId: 777)));
      final harness = await pumpPayment(tester, backend, orderId: null);
      await tapPay(tester);
      await goForeground(tester);

      expect(find.text('To\'lov qabul qilindi'), findsNothing);
      expect(harness.paid, isEmpty);

      await goBackground(tester);
    });
  });

  group('saqlangan kartalar (§6)', () {
    testWidgets('karta MM/YY bilan chiziladi va tasdiqdan keyin o\'chadi',
        (tester) async {
      final backend = Backend(
        providers: [providerRow(savedCards: true)],
        cards: [cardRow()],
      );
      await pumpPayment(tester, backend);

      expect(find.text('HUMO •••• 1234'), findsOneWidget);
      // Server `YYMM` beradi (`2912`), ekranda kartadagidek `MM/YY`.
      expect(find.text('12/29'), findsOneWidget);

      await tester.tap(find.byTooltip('Kartani o\'chirish'));
      await tester.pumpAndSettle();
      // Tasdiqsiz hech narsa o'chmaydi.
      expect(backend.deletedCards, isEmpty);

      await tester.tap(find.widgetWithText(TextButton, 'O\'chirish'));
      await tester.pumpAndSettle();

      expect(backend.deletedCards, [15]);
      expect(find.text('HUMO •••• 1234'), findsNothing);
    });

    testWidgets('bekor qilingan tasdiq kartani o\'chirmaydi', (tester) async {
      final backend = Backend(
        providers: [providerRow(savedCards: true)],
        cards: [cardRow()],
      );
      await pumpPayment(tester, backend);

      await tester.tap(find.byTooltip('Kartani o\'chirish'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Bekor qilish'));
      await tester.pumpAndSettle();

      expect(backend.deletedCards, isEmpty);
      expect(find.text('HUMO •••• 1234'), findsOneWidget);
    });

    testWidgets('saqlangan karta bank sahifasini chetlab o\'tadi',
        (tester) async {
      final backend = Backend(
        providers: [providerRow(savedCards: true)],
        cards: [cardRow()],
      )..onPay = (body) => _json({
            'orderId': 77,
            'provider': 'iyb',
            'amount': 150000,
            'currencyId': 'UZS',
            // `savedCardId` bilan `checkoutUrl` **`null`** va status darhol
            // yakuniy (§2.5).
            'checkoutUrl': null,
            'paymentId': 502,
            'status': 'COMPLETED',
          });
      final harness = await pumpPayment(tester, backend);

      await tester.tap(find.text('HUMO •••• 1234'));
      await tester.pumpAndSettle();
      await tapPay(tester);

      // Tap'siz karta yechilmaydi: avval tasdiq (§2.5, §19).
      expect(find.text('To\'lovni tasdiqlang'), findsOneWidget);
      expect(backend.payBodies, isEmpty);
      await tester.tap(find.widgetWithText(TextButton, 'To\'lash'));
      await tester.pumpAndSettle();

      expect(backend.payBodies.single['savedCardId'], 15);
      expect(harness.launched, isEmpty);
      expect(resultDialog, findsOneWidget);
      expect(find.text('To\'lov qabul qilindi'), findsWidgets);
      await closeResultDialog(tester);
      expect(harness.paid.single.isPaid, isTrue);
      expect(backend.statusCalls, 0);
    });

    testWidgets('saqlangan karta rad etilsa sabab ko\'rsatiladi',
        (tester) async {
      final backend = Backend(
        providers: [providerRow(savedCards: true)],
        cards: [cardRow()],
      )..onPay = (_) => _json({
            'orderId': 77,
            'provider': 'iyb',
            'amount': 150000,
            'currencyId': 'UZS',
            'checkoutUrl': null,
            'paymentId': 503,
            'status': 'CANCELLED',
            'failureMessage': 'Insufficient funds',
          });
      final harness = await pumpPayment(tester, backend);

      await tester.tap(find.text('HUMO •••• 1234'));
      await tester.pumpAndSettle();
      await tapPay(tester);
      await tester.tap(find.widgetWithText(TextButton, 'To\'lash'));
      await tester.pumpAndSettle();

      expect(resultDialog, findsOneWidget);
      expect(find.text('To\'lov amalga oshmadi'), findsWidgets);
      expect(find.text('Insufficient funds'), findsWidgets);
      await closeResultDialog(tester);
      expect(find.text('Insufficient funds'), findsOneWidget);
      expect(harness.paid, isEmpty);
    });

    testWidgets('savedCards: false — ro\'yxat so\'ralmaydi ham', (tester) async {
      final backend = Backend(
        providers: [providerRow()],
        cards: [cardRow()],
      );
      await pumpPayment(tester, backend);

      expect(backend.cardCalls, 0);
      expect(find.text('Saqlangan kartalar'), findsNothing);
    });
  });
  group('karta qo\'shish (§6)', () {
    testWidgets('savedCards: true — ro\'yxat bo\'sh bo\'lsa ham tugma turadi',
        (tester) async {
      final backend = Backend(providers: [providerRow(savedCards: true)]);
      final harness = await pumpPayment(tester, backend);

      // Kartasi yo'q mijoz ham qo'sha olishi kerak: bo'sh ro'yxat tugmani
      // yashirsa, birinchi kartani biriktirish yo'li umuman yopilardi.
      expect(find.text('Karta qo\'shish'), findsOneWidget);

      await tapAddCard(tester);

      expect(backend.addCardBodies, hasLength(1));
      // `label` so'ralmaydi, shuning uchun tana bo'sh (§6).
      expect(backend.addCardBodies.single, isEmpty);
      // Link **tizim brauzerida** ochiladi, WebView'da emas (§0, §8.5.1).
      expect(harness.launched.single.toString(),
          'https://bank.example.uz/card/add?token=abc');
    });

    testWidgets('savedCards: false — tugma ham yo\'q', (tester) async {
      final backend = Backend(providers: [providerRow()]);
      await pumpPayment(tester, backend);

      expect(find.text('Karta qo\'shish'), findsNothing);
      expect(backend.addCardBodies, isEmpty);
    });

    testWidgets('qaytganda ro\'yxat qayta o\'qiladi: karta paydo bo\'ladi',
        (tester) async {
      final backend = Backend(providers: [providerRow(savedCards: true)]);
      await pumpPayment(tester, backend);
      final before = backend.cardCalls;

      await tapAddCard(tester);
      expect(find.text('Karta biriktirish sahifasi ochildi'), findsOneWidget);

      // Mijoz kartani bank sahifasida biriktirdi: bank serverni o'zi
      // xabardor qiladi, shuning uchun brauzer yopilsa ham karta paydo
      // bo'lishi mumkin (§6 p.5).
      backend.cards = [cardRow()];
      await goBackground(tester);
      await goForeground(tester);
      await tester.pumpAndSettle();

      expect(backend.cardCalls, greaterThan(before));
      expect(find.text('HUMO •••• 1234'), findsOneWidget);
      expect(find.text('Karta biriktirish sahifasi ochildi'), findsNothing);
    });

    testWidgets('409 SAVED_CARD_LIMIT — serverning matni, brauzer ochilmaydi',
        (tester) async {
      final backend = Backend(
        providers: [providerRow(savedCards: true)],
        cards: [cardRow()],
      )..onAddCard = () => _problem(
            409,
            'SAVED_CARD_LIMIT',
            'Eng ko\'pi 5 ta karta saqlanadi',
          );
      final harness = await pumpPayment(tester, backend);

      await tapAddCard(tester);

      expect(find.text('Karta qo\'shilmadi'), findsOneWidget);
      // Server matni allaqachon tarjima qilingan — qayta yozilmaydi (§0).
      expect(find.text('Eng ko\'pi 5 ta karta saqlanadi'), findsOneWidget);
      expect(harness.launched, isEmpty);
      // Mavjud karta joyida qoladi: to'lov yo'li yopilmaydi.
      expect(find.text('HUMO •••• 1234'), findsOneWidget);
    });

    testWidgets('503 — ekran to\'lov uchun ochiq qoladi', (tester) async {
      final backend = Backend(providers: [providerRow(savedCards: true)])
        ..onAddCard = () => _problem(503, null, 'Karta saqlash yoqilmagan');
      await pumpPayment(tester, backend);

      await tapAddCard(tester);

      expect(find.text('Karta saqlash yoqilmagan'), findsOneWidget);
      // `503` faqat shu tugmaga tegishli: butun ekran «sozlanmagan» holatiga
      // o'tmaydi, chunki bank sahifasi orqali to'lash baribir ishlaydi.
      expect(find.text('Online to\'lov sozlanmagan'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'To\'lash'), findsOneWidget);
    });

    testWidgets('addCardUrl siz javob — ochadigan narsa yo\'q deyiladi',
        (tester) async {
      final backend = Backend(providers: [providerRow(savedCards: true)])
        ..onAddCard = () => _json(addCardIntent(addCardUrl: null));
      final harness = await pumpPayment(tester, backend);

      await tapAddCard(tester);

      expect(harness.launched, isEmpty);
      expect(find.text('Karta qo\'shilmadi'), findsOneWidget);
    });
  });

  group('chek havolasi (Q63)', () {
    testWidgets('fiscalUrl kelsa «Chek» chiqadi va tashqarida ochiladi',
        (tester) async {
      final backend = Backend(providers: [providerRow()])
        ..onStatus = (_) => _json(statusBody(
              'COMPLETED',
              fiscalUrl: 'https://ofd.uz/check/551',
            ));
      final harness = await pumpPayment(tester, backend);
      await tapPay(tester);
      await goForeground(tester);
      await tester.pumpAndSettle();

      expect(find.text('To\'lov qabul qilindi'), findsWidgets);

      // Chek **dialogdan** ochiladi: natija ko'rsatilgan joyda.
      await tester.tap(find.byKey(const Key('payment-result-action')));
      await tester.pumpAndSettle();
      // Birinchisi — bank sahifasi, ikkinchisi — chek.
      expect(harness.launched.last.toString(), 'https://ofd.uz/check/551');

      // Dialog yopilgach blokdagi tugma ham o'z joyida qoladi.
      await closeResultDialog(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Chek'));
      await tester.pumpAndSettle();
      expect(harness.launched.last.toString(), 'https://ofd.uz/check/551');
    });

    testWidgets('fiscalUrl bo\'lmasa tugma ham yo\'q', (tester) async {
      final backend = Backend(providers: [providerRow()])
        ..onStatus = (_) => _json(statusBody('COMPLETED'));
      await pumpPayment(tester, backend);
      await tapPay(tester);
      await goForeground(tester);
      await tester.pumpAndSettle();

      expect(find.text('To\'lov qabul qilindi'), findsWidgets);
      expect(find.byKey(const Key('payment-result-action')), findsNothing);
      await closeResultDialog(tester);
      expect(find.widgetWithText(TextButton, 'Chek'), findsNothing);
    });
  });

  group('valyuta konvertatsiyasi (§9.4.1)', () {
    testWidgets('ikkala summa brauzer ochilishidan OLDIN ko\'rsatiladi',
        (tester) async {
      final backend = Backend(providers: [providerRow(currencyId: null)])
        ..onPay = (_) => _json(bankPageIntent(
              amount: 367.25,
              currencyId: 'AED',
              settlesAmount: 100,
              settlesCurrencyId: 'USD',
              fxRate: 3.6725,
            ));
      final harness = await pumpPayment(tester, backend);

      await tapPay(tester);

      // Hali hech narsa ochilmagan: mijoz avval nima yechilishini ko'radi.
      expect(harness.launched, isEmpty);
      expect(find.text('To\'lovni tasdiqlang'), findsOneWidget);
      expect(
        find.text('Kartadan 367,25 AED yechiladi — bu 100 ni yopadi.'),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(TextButton, 'Davom etish'));
      await tester.pumpAndSettle();

      expect(harness.launched.single.toString(),
          'https://bank.example.uz/pay/abc');
    });

    testWidgets('bekor qilinsa brauzer ochilmaydi va yangi to\'lov yaratilmaydi',
        (tester) async {
      final backend = Backend(providers: [providerRow(currencyId: null)])
        ..onPay = (_) => _json(bankPageIntent(
              amount: 367.25,
              currencyId: 'AED',
              settlesAmount: 100,
              settlesCurrencyId: 'USD',
            ));
      final harness = await pumpPayment(tester, backend);

      await tapPay(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Bekor qilish'));
      await tester.pumpAndSettle();

      expect(harness.launched, isEmpty);

      // Qayta bosilsa **o'sha** `clientRequestId` ketadi: server o'sha
      // to'lovni qaytaradi, ikkinchisini yaratmaydi (§0).
      await tapPay(tester);
      expect(backend.payBodies, hasLength(2));
      expect(
        backend.payBodies[0]['clientRequestId'],
        backend.payBodies[1]['clientRequestId'],
      );
    });

    testWidgets('settles maydonlari bo\'lmasa dialog ham yo\'q', (tester) async {
      final backend = Backend(providers: [providerRow()]);
      final harness = await pumpPayment(tester, backend);

      await tapPay(tester);

      expect(find.text('To\'lovni tasdiqlang'), findsNothing);
      expect(harness.launched, hasLength(1));
    });
  });

  group('qarz summasini tahrirlash (§9.4.1)', () {
    testWidgets('summa tahrirlanadi va so\'rovga yangi qiymat ketadi',
        (tester) async {
      final backend = Backend(providers: [providerRow()]);
      await pumpPayment(tester, backend, orderId: null, amount: 1250000);

      // `GET /eshop/debt` dagi qarz default bo'lib turadi (§9.4.1).
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('payment-amount')))
            .controller
            ?.text,
        '1250000',
      );

      // Qisman to'lov: mijoz kichikroq summa yozadi.
      await enterAmount(tester, '500000');
      await tapPay(tester);

      expect(backend.payBodies.single['amount'], 500000);
      expect(backend.payBodies.single['currencyId'], 'UZS');
    });

    testWidgets('vergul ham qabul qilinadi', (tester) async {
      final backend = Backend(providers: [providerRow()]);
      await pumpPayment(tester, backend, orderId: null, amount: 1250000);

      await enterAmount(tester, '1500,50');
      await tapPay(tester);

      expect(backend.payBodies.single['amount'], 1500.5);
    });

    testWidgets('chegaradan chiqqan summa: sabab chiqadi, so\'rov ketmaydi',
        (tester) async {
      final backend = Backend(
        providers: [providerRow(minAmount: 10000, maxAmount: 2000000)],
      );
      await pumpPayment(tester, backend, orderId: null, amount: 1250000);

      await enterAmount(tester, '500');

      expect(find.text('Minimal summa: 10 000 UZS'), findsOneWidget);
      await tapPay(tester);
      expect(backend.payBodies, isEmpty);

      await enterAmount(tester, '9000000');
      expect(find.text('Maksimal summa: 2 000 000 UZS'), findsOneWidget);
      await tapPay(tester);
      expect(backend.payBodies, isEmpty);

      // Chegaraga qaytgach to'lov yana ishlaydi.
      await enterAmount(tester, '50000');
      await tapPay(tester);
      expect(backend.payBodies.single['amount'], 50000);
    });

    testWidgets('boshlang\'ich summa chegaradan tashqarida: tuzatilgach ishlaydi',
        (tester) async {
      final backend = Backend(providers: [providerRow(minAmount: 10000)]);
      // Qarz 500 — yagona gateway chegarasidan kichik, ya'ni yuklanishda
      // hech narsa tanlanmaydi.
      await pumpPayment(tester, backend, orderId: null, amount: 500);

      expect(find.text('Minimal summa: 10 000 UZS'), findsOneWidget);
      await tapPay(tester);
      expect(backend.payBodies, isEmpty);

      // Summa tuzatilgach yagona gateway o'zi tanlanadi.
      await enterAmount(tester, '25000');
      await tapPay(tester);

      expect(backend.payBodies.single['amount'], 25000);
    });

    testWidgets('bo\'sh yoki nol summa bilan to\'lab bo\'lmaydi', (tester) async {
      final backend = Backend(providers: [providerRow()]);
      await pumpPayment(tester, backend, orderId: null, amount: 1250000);

      for (final text in ['', '0', 'abc']) {
        await enterAmount(tester, text);
        await tapPay(tester);
        expect(backend.payBodies, isEmpty, reason: 'summa: "$text"');
      }
    });

    testWidgets('summa o\'zgarsa clientRequestId ham yangilanadi',
        (tester) async {
      final backend = Backend(providers: [providerRow()])
        ..onPay = (_) => _problem(502, null, 'Bank javob bermayapti');
      await pumpPayment(tester, backend, orderId: null, amount: 1250000);

      await tapPay(tester);
      await enterAmount(tester, '700000');
      await tapPay(tester);

      expect(backend.payBodies, hasLength(2));
      // Boshqa summa — **boshqa** to'lov: o'sha UUID bilan ketsa server
      // birinchi summani qaytarib, mijoz boshqa summa to'lagan bo'lardi.
      expect(
        backend.payBodies[0]['clientRequestId'],
        isNot(backend.payBodies[1]['clientRequestId']),
      );
      expect(backend.payBodies[0]['amount'], 1250000);
      expect(backend.payBodies[1]['amount'], 700000);
    });

    testWidgets('oldindan to\'lov: maydon bo\'sh ochiladi, tugma o\'chiq',
        (tester) async {
      // Qarzi yo'q mijoz (dashboard `amount: 0` beradi): summa taklif
      // qilinmaydi, lekin §9.4.1 bo'yicha oldindan to'lov mumkin.
      final backend = Backend(
        providers: [providerRow(currencyId: 'UZS', minAmount: 1000)],
      );
      await pumpPayment(tester, backend, orderId: null, amount: 0);

      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('payment-amount')))
            .controller
            ?.text,
        '',
      );
      // Hali hech narsa yozilmagan — chegara haqida xabar ham bermaymiz.
      expect(find.textContaining('Minimal summa'), findsNothing);

      await tapPay(tester);
      expect(backend.payBodies, isEmpty);

      await enterAmount(tester, '250000');
      await tapPay(tester);

      expect(backend.payBodies.single['amount'], 250000);
      expect(backend.payBodies.single['currencyId'], 'UZS');
    });

    testWidgets('buyurtma rejimida summa tahrirlanmaydi', (tester) async {
      final backend = Backend(providers: [providerRow()]);
      await pumpPayment(tester, backend, amount: 150000);

      // Buyurtma jamini **server** hisoblaydi (§2.2) — maydon ham bo'lmaydi.
      expect(find.byKey(const ValueKey('payment-amount')), findsNothing);
      expect(find.text('150 000 UZS'), findsOneWidget);

      await tapPay(tester);
      expect(backend.payBodies.single.containsKey('amount'), isFalse);
    });

    testWidgets('tasdiq dialogida tahrirlangan summa ko\'rinadi',
        (tester) async {
      final backend = Backend(
        providers: [providerRow(savedCards: true)],
        cards: [cardRow()],
      );
      await pumpPayment(tester, backend, orderId: null, amount: 1250000);

      await tester.tap(find.text('HUMO •••• 1234'));
      await tester.pumpAndSettle();
      await enterAmount(tester, '300000');
      await tapPay(tester);

      // Tap'siz karta yechilmaydi va tasdiqda **aynan yechiladigan** summa
      // turishi kerak (§2.5, §19).
      expect(
        find.text('HUMO •••• 1234 kartasidan 300 000 UZS yechilsinmi?'),
        findsOneWidget,
      );
    });
  });
  group('takroriy clientRequestId (§21.13, Q172)', () {
    testWidgets('allaqachon to\'langan to\'lovda bank sahifasi ochilmaydi',
        (tester) async {
      // Server o'sha `clientRequestId` ni qayta ko'rsa o'sha to'lovni
      // qaytaradi, va u allaqachon yakuniy bo'lishi mumkin (Q172 p.2).
      // `checkoutUrl` esa javobda baribir turadi.
      final backend = Backend(providers: [providerRow()])
        ..onPay = (_) => _json({
              ...bankPageIntent(),
              'status': 'COMPLETED',
              'existingTransactionId': 'IYB-55120',
            });
      final harness = await pumpPayment(tester, backend);

      await tapPay(tester);

      // To'langan to'lov uchun mijozni bank sahifasiga yuborish eng yomon
      // yo'l: u yerda uni yo xato, yo ikkinchi to'lov kutib turardi.
      expect(harness.launched, isEmpty);
      expect(resultDialog, findsOneWidget);
      expect(find.text('To\'lov qabul qilindi'), findsWidgets);
      await closeResultDialog(tester);
      expect(harness.paid.single.isPaid, isTrue);
      // Holat yakuniy — polling ham boshlanmaydi.
      expect(backend.statusCalls, 0);
    });

    testWidgets('bekor qilingan to\'lovda ham ochilmaydi, sabab ko\'rsatiladi',
        (tester) async {
      final backend = Backend(providers: [providerRow()])
        ..onPay = (_) => _json({
              ...bankPageIntent(),
              'status': 'CANCELLED',
              'failureMessage': 'Insufficient funds',
              'existingTransactionId': 'IYB-55121',
            });
      final harness = await pumpPayment(tester, backend);

      await tapPay(tester);

      expect(harness.launched, isEmpty);
      expect(resultDialog, findsOneWidget);
      expect(find.text('To\'lov amalga oshmadi'), findsWidgets);
      expect(find.text('Insufficient funds'), findsWidgets);
      await closeResultDialog(tester);
      expect(find.text('Insufficient funds'), findsOneWidget);
      expect(harness.paid, isEmpty);
    });

    testWidgets('allaqachon to\'langan buyurtma — yashil, qayta urinish yo\'q',
        (tester) async {
      // §21.16: buyurtma to'rt provayderning birortasi orqali to'langan.
      final backend = Backend(providers: [providerRow()])
        ..onPay = (_) => _problem(
              409,
              'ONLINE_PAYMENT_ORDER_ALREADY_PAID',
              'Buyurtma allaqachon to\'langan',
            );
      final harness = await pumpPayment(tester, backend);

      await tapPay(tester);

      expect(find.text('To\'lash kerak emas'), findsOneWidget);
      expect(find.text('Buyurtma allaqachon to\'langan'), findsOneWidget);
      // Qayta urinish har safar aynan shu javobni qaytarardi.
      expect(find.widgetWithText(TextButton, 'Qayta urinish'), findsNothing);
      // To'lov tugmasi butunlay yo'q: qiladigan ish qolmagan.
      expect(find.widgetWithText(ElevatedButton, 'To\'lash'), findsNothing);
      expect(harness.launched, isEmpty);
      expect(harness.paid, isEmpty);
    });

    testWidgets('boshqa 409 — qayta urinish avvalgidek qoladi', (tester) async {
      final backend = Backend(providers: [providerRow()])
        ..onPay = (_) => _problem(
              409,
              'ONLINE_PAYMENT_GATEWAY_REFUSED',
              'Bank to\'lovni yaratmadi',
            );
      await pumpPayment(tester, backend);

      await tapPay(tester);

      expect(find.text('To\'lov boshlanmadi'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Qayta urinish'), findsOneWidget);
    });

    testWidgets('na link, na yakuniy status — ko\'k dialog chiqadi',
        (tester) async {
      // Eng chalkash javob: `checkoutUrl` yo'q, status esa hali `PENDING`.
      // Ochadigan narsa yo'q, lekin «to'landi» deb ham bo'lmaydi (§19).
      final backend = Backend(providers: [providerRow()])
        ..onPay = (_) => _json({
              ...bankPageIntent(),
              'checkoutUrl': null,
            });
      final harness = await pumpPayment(tester, backend);

      await tapPay(tester);

      expect(resultDialog, findsOneWidget);
      // Yashil emas: natija noma'lum.
      expect(find.byIcon(Icons.hourglass_bottom_rounded), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      expect(harness.launched, isEmpty);
      expect(harness.paid, isEmpty);

      // Dialog tushuntiradi, orqasidagi blok harakat qiladi.
      await closeResultDialog(tester);
      expect(find.widgetWithText(TextButton, 'Tekshirish'), findsOneWidget);

      await goBackground(tester);
    });

    testWidgets('yakuniy bo\'lmagan takror — link avvalgidek ochiladi',
        (tester) async {
      // `existingTransactionId` bor, lekin to'lov hali `PENDING`:
      // `checkoutUrl` — **o'sha tirik link** (Q172 p.2), ya'ni oddiy yo'l.
      final backend = Backend(providers: [providerRow()])
        ..onPay = (_) => _json({
              ...bankPageIntent(),
              'existingTransactionId': 'IYB-55122',
            });
      final harness = await pumpPayment(tester, backend);

      await tapPay(tester);

      expect(harness.launched.single.toString(),
          'https://bank.example.uz/pay/abc');
    });
  });
  group('ochiq to\'lov va havola muddati (§21.13, Q172; §2.4)', () {
    testWidgets('qayta ishlatilgan to\'lovda blok matni boshqacha',
        (tester) async {
      final backend = Backend(providers: [providerRow()])
        ..onPay = (_) => _json({
              ...bankPageIntent(),
              // Server **o'sha** to'lovni qaytardi: link ham o'sha tirik
              // link, yangi to'lov yaratilmagan (Q172 p.2).
              'existingTransactionId': 'IYB-55120',
            });
      final harness = await pumpPayment(tester, backend);

      await tapPay(tester);

      expect(harness.launched.single.toString(),
          'https://bank.example.uz/pay/abc');
      expect(
        find.textContaining('Sizda boshlangan to\'lov bor'),
        findsOneWidget,
      );
    });

    testWidgets('oddiy to\'lovda eski matn qoladi', (tester) async {
      final backend = Backend(providers: [providerRow()]);
      await pumpPayment(tester, backend);

      await tapPay(tester);

      expect(find.textContaining('Sizda boshlangan to\'lov bor'), findsNothing);
      expect(
        find.textContaining('To\'lovni brauzerda yakunlang'),
        findsOneWidget,
      );
    });

    testWidgets('bugungi muddat faqat soat bilan ko\'rsatiladi',
        (tester) async {
      // Bugungi kunning peshini olamiz: sana chegarasidan hech qachon
      // o'tmaydi, ya'ni test yarim tunda ham bir xil ishlaydi.
      final today = nowTashkent();
      final at = DateTime(today.year, today.month, today.day, 12, 34);
      final backend = Backend(providers: [providerRow()])
        ..onPay = (_) => _json({
              ...bankPageIntent(),
              'expiresAt': '${at.year.toString().padLeft(4, '0')}-'
                  '${at.month.toString().padLeft(2, '0')}-'
                  '${at.day.toString().padLeft(2, '0')}T12:34:00',
            });
      await pumpPayment(tester, backend);

      await tapPay(tester);

      expect(
        find.textContaining('Havola 12:34 gacha amal qiladi.'),
        findsOneWidget,
      );
    });

    testWidgets('boshqa kundagi muddat sana bilan ko\'rsatiladi',
        (tester) async {
      final backend = Backend(providers: [providerRow()])
        ..onPay = (_) => _json({
              ...bankPageIntent(),
              'expiresAt': '2026-10-21T15:10:00',
            });
      await pumpPayment(tester, backend);

      await tapPay(tester);

      // Karta biriktirish havolasi 24 soat yashaydi, ya'ni ertaga o'tib
      // ketishi mumkin — o'shanda sana ham kerak.
      expect(
        find.textContaining('Havola 21.10.2026 15:10 gacha amal qiladi.'),
        findsOneWidget,
      );
    });

    testWidgets('muddat kelmasa qator ham yo\'q', (tester) async {
      final backend = Backend(providers: [providerRow()]);
      await pumpPayment(tester, backend);

      await tapPay(tester);

      expect(find.textContaining('Havola'), findsNothing);
    });

    testWidgets('karta biriktirish blokida ham muddat ko\'rsatiladi',
        (tester) async {
      final backend = Backend(providers: [providerRow(savedCards: true)])
        ..onAddCard = () => _json({
              ...addCardIntent(),
              'expiresAt': '2026-10-21T15:10:00',
            });
      await pumpPayment(tester, backend);

      await tapAddCard(tester);

      expect(find.text('Karta biriktirish sahifasi ochildi'), findsOneWidget);
      expect(
        find.textContaining('Havola 21.10.2026 15:10 gacha amal qiladi.'),
        findsOneWidget,
      );
    });
  });
}
