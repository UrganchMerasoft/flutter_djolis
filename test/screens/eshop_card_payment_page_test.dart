import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/cards_api.dart';
import 'package:flutter_djolis/api/online_payments_api.dart';
import 'package:flutter_djolis/models/online_payment.dart';
import 'package:flutter_djolis/screens/eshop/eshop_card_payment_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

http.Response _problem(
  int status,
  String? rule,
  String message, {
  Map<String, Object?> extra = const {},
}) =>
    _json({
      'status': status,
      'errorCode': 'DOC_BUSINESS_VIOLATION',
      if (rule != null) 'businessRule': rule,
      'message': message,
      ...extra,
    }, status);

Map<String, Object?> cardRow({
  int id = 12,
  String maskedPan = '860012******1234',
  String expiry = '09/33',
  String? label = 'Ish kartasi',
  bool expired = false,
}) =>
    {
      'id': id,
      'maskedPan': maskedPan,
      'expiry': expiry,
      if (label != null) 'label': label,
      'isDefault': true,
      'expired': expired,
    };

/// Kod yuborildi (§8.5.6.1).
Map<String, Object?> pendingPayment({int id = 77, int? attempts = 3}) => {
      'id': id,
      'status': 'PENDING',
      'appStatus': 'PENDING',
      'amount': 150000,
      'currencyId': 'UZS',
      'maskedPan': '860012******1234',
      if (attempts != null) 'otpAttemptsLeft': attempts,
    };

class Backend {
  Backend({this.cards = const []});

  List<Map<String, Object?>> cards;

  http.Response Function(Map<String, dynamic> body)? onPay;
  http.Response Function(Map<String, dynamic> body)? onConfirm;

  final List<Map<String, dynamic>> payBodies = [];
  final List<Map<String, dynamic>> confirmBodies = [];

  MockClientHandler get handler => (request) async {
        final path = request.url.path;
        if (path == '/eshop/cards' && request.method == 'GET') {
          return _json(cards);
        }
        if (path == '/eshop/online-payments/card') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          payBodies.add(body);
          return onPay?.call(body) ?? _json(pendingPayment());
        }
        if (path.endsWith('/confirm')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          confirmBodies.add(body);
          return onConfirm?.call(body) ??
              _json({
                'result': 'APPROVED',
                'attemptsLeft': 0,
                'payment': {
                  'id': 77,
                  'status': 'PAID',
                  'amount': 150000,
                  'currencyId': 'UZS',
                },
              });
        }
        return http.Response('yo\'q', 404);
      };
}

class Harness {
  Harness({required this.paid, required this.addCardTaps});

  final List<OnlinePayment> paid;
  final List<int> addCardTaps;
}

Future<Harness> pumpCardPay(
  WidgetTester tester,
  Backend backend, {
  int? orderId,
  double amount = 150000,
  String currencyId = 'UZS',
  Future<bool> Function(Uri uri)? launcher,
}) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final session = await loggedInSession();
  final cards = CardsApi(makeClient(session, backend.handler));
  final payments = OnlinePaymentsApi(makeClient(session, backend.handler));
  final paid = <OnlinePayment>[];
  final addTaps = <int>[];

  await tester.pumpWidget(localizedApp(
    home: orderId == null
        ? EshopCardPaymentPage.forDebt(
            amount: amount,
            currencyId: currencyId,
            cardsApi: cards,
            paymentsApi: payments,
            onPaid: (_, p) => paid.add(p),
            onAddCard: (_) async => addTaps.add(1),
            launcher: launcher,
          )
        : EshopCardPaymentPage.forOrder(
            orderId: orderId,
            amount: amount,
            currencyId: currencyId,
            cardsApi: cards,
            paymentsApi: payments,
            onPaid: (_, p) => paid.add(p),
            onAddCard: (_) async => addTaps.add(1),
            launcher: launcher,
          ),
  ));
  await tester.pumpAndSettle();

  return Harness(paid: paid, addCardTaps: addTaps);
}

Future<void> tapAct(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('card-pay-button')));
  await tester.pumpAndSettle();
}

/// «To'lash» → tasdiq dialogi → tasdiqlash.
Future<void> payAndConfirmDialog(WidgetTester tester) async {
  await tapAct(tester);
  await tester.tap(find.widgetWithText(TextButton, 'To\'lash'));
  await tester.pumpAndSettle();
}

/// Natija dialogini yopadi.
Future<void> closeResultDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('payment-result-close')));
  await tester.pumpAndSettle();
}

/// Natija dialogi ochiqmi.
Finder get resultDialog => find.byKey(const Key('payment-result-close'));

void main() {
  group('kartalar qatori', () {
    testWidgets('default karta tanlanadi, maska ko\'rinadi', (tester) async {
      await pumpCardPay(tester, Backend(cards: [cardRow()]));

      expect(find.text('Ish kartasi'), findsOneWidget);
      // Karta raqami ilovada yo'q — faqat maska.
      expect(find.text('860012******1234'), findsOneWidget);
      expect(find.text('09/33'), findsOneWidget);
    });

    testWidgets('kartasi yo\'q bo\'lsa qo\'shish taklifi chiqadi',
        (tester) async {
      final harness = await pumpCardPay(tester, Backend());

      expect(find.byKey(const Key('card-pay-add')), findsOneWidget);
      await tester.tap(find.byKey(const Key('card-pay-add')));
      await tester.pumpAndSettle();

      expect(harness.addCardTaps, hasLength(1));
    });

    testWidgets('muddati o\'tgan karta tanlanmaydi', (tester) async {
      final backend = Backend(cards: [cardRow(expired: true)]);
      await pumpCardPay(tester, backend);

      expect(find.text('Muddati o\'tgan'), findsOneWidget);
      // Tanlanmagani uchun to'lov tugmasi ham ishlamaydi.
      await tapAct(tester);
      expect(backend.payBodies, isEmpty);
    });
  });

  group('to\'lov va SMS kod', () {
    testWidgets('cardId yuboriladi, keyin kod maydoni chiqadi',
        (tester) async {
      final backend = Backend(cards: [cardRow()]);
      await pumpCardPay(tester, backend, orderId: null, amount: 150000);

      await tapAct(tester);
      // Tap'siz karta yechilmaydi: avval tasdiq (§8.5.7).
      expect(find.text('To\'lovni tasdiqlang'), findsOneWidget);
      expect(
        find.textContaining('860012******1234 kartasidan'),
        findsOneWidget,
      );
      expect(backend.payBodies, isEmpty);

      await tester.tap(find.widgetWithText(TextButton, 'To\'lash'));
      await tester.pumpAndSettle();

      final body = backend.payBodies.single;
      expect(body['cardId'], 12);
      expect(body['amount'], 150000);
      // Gateway valyutasi ketadi, qarzniki emas: summa shu valyutada
      // o'qiladi (§3.1). Q60 bo'yicha u har doim yuboriladi.
      expect(body['currencyId'], 'UZS');
      // Karta raqami hech qachon bu so'rovda emas.
      expect(body.containsKey('pan'), isFalse);
      expect((body['clientRequestId'] as String).isNotEmpty, isTrue);

      // Kod maydoni va qolgan urinishlar.
      expect(find.byKey(const ValueKey('card-pay-code')), findsOneWidget);
      expect(find.text('Kod yuborildi'), findsOneWidget);
      expect(find.text('3 ta urinish qoldi.'), findsOneWidget);
    });

    testWidgets('buyurtmada summa yuborilmaydi', (tester) async {
      final backend = Backend(cards: [cardRow()]);
      await pumpCardPay(tester, backend, orderId: 345);

      await payAndConfirmDialog(tester);

      final body = backend.payBodies.single;
      expect(body['salesOrderId'], 345);
      expect(body.containsKey('amount'), isFalse);
    });

    testWidgets('to\'g\'ri kod — to\'lov qabul qilindi', (tester) async {
      final backend = Backend(cards: [cardRow()]);
      final harness = await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '287684',
      );
      await tapAct(tester);

      expect(backend.confirmBodies.single, {'code': '287684'});
      // Natija **dialogda** chiqadi, `onPaid` esa faqat dialog yopilgandan
      // keyin: chaqiruvchi ekranni yopadi, shuning uchun teskari tartibda
      // mijoz to'lov o'tganini umuman ko'rmay qolardi.
      expect(resultDialog, findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.text('To\'lov qabul qilindi'), findsWidgets);
      expect(harness.paid, isEmpty);

      await closeResultDialog(tester);
      expect(harness.paid.single.isPaid, isTrue);
    });

    testWidgets('fiscalUrl kelsa dialogda «Chek» chiqadi', (tester) async {
      final backend = Backend(cards: [cardRow()])
        ..onConfirm = (_) => _json({
              'result': 'APPROVED',
              'payment': {
                'id': 77,
                'status': 'PAID',
                'amount': 150000,
                'currencyId': 'UZS',
                'fiscalUrl': 'https://ofd.uz/receipt/77',
              },
            });
      final opened = <Uri>[];
      await pumpCardPay(tester, backend, launcher: (uri) async {
        opened.add(uri);
        return true;
      });

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '287684',
      );
      await tapAct(tester);

      await tester.tap(find.byKey(const Key('payment-result-action')));
      await tester.pumpAndSettle();

      expect(opened.single.toString(), 'https://ofd.uz/receipt/77');
    });

    testWidgets('fiscalUrl bo\'lmasa dialogda chek tugmasi yo\'q',
        (tester) async {
      final backend = Backend(cards: [cardRow()]);
      await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '287684',
      );
      await tapAct(tester);

      expect(resultDialog, findsOneWidget);
      expect(find.byKey(const Key('payment-result-action')), findsNothing);
    });

    testWidgets('xato kodda dialog chiqmaydi — urinish tirik', (tester) async {
      final backend = Backend(cards: [cardRow()])
        ..onConfirm = (_) => _json({
              'result': 'WRONG_CODE',
              'attemptsLeft': 2,
              'payment': pendingPayment(),
            });
      await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '000000',
      );
      await tapAct(tester);

      // Noto'g'ri kod yakuniy holat emas: mijoz o'sha ekranda qayta
      // kiritadi, modal esa uni bekorga to'xtatardi.
      expect(resultDialog, findsNothing);
      expect(find.byKey(const ValueKey('card-pay-code')), findsOneWidget);
    });

    testWidgets('xato kod — qolgan urinishlar ko\'rsatiladi', (tester) async {
      final backend = Backend(cards: [cardRow()])
        ..onConfirm = (_) => _json({
              'result': 'WRONG_CODE',
              'attemptsLeft': 2,
              'payment': {'id': 77, 'status': 'PENDING'},
            });
      final harness = await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '111111',
      );
      await tapAct(tester);

      expect(find.textContaining('Kod noto\'g\'ri.'), findsOneWidget);
      expect(find.textContaining('2 ta urinish qoldi.'), findsWidgets);
      expect(harness.paid, isEmpty);
      // Maydon tozalanadi, kod ekrani qoladi.
      expect(find.byKey(const ValueKey('card-pay-code')), findsOneWidget);
    });

    testWidgets('kod 4-6 raqam bo\'lmasa so\'rov ketmaydi', (tester) async {
      final backend = Backend(cards: [cardRow()]);
      await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '12',
      );
      await tapAct(tester);

      expect(backend.confirmBodies, isEmpty);
    });

    testWidgets('yaratilishda rad etilsa sabab ko\'rsatiladi', (tester) async {
      final backend = Backend(cards: [cardRow()])
        ..onPay = (_) => _json({
              'id': 78,
              'status': 'FAILED',
              'amount': 150000,
              'currencyId': 'UZS',
              'failureMessage': 'Mablag\' yetarli emas',
            });
      await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);

      // Qizil dialog chiqadi; yopilgandan keyin sabab bloki joyida qoladi.
      expect(resultDialog, findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      expect(find.text('Mablag\' yetarli emas'), findsWidgets);
      await closeResultDialog(tester);
      expect(find.text('Mablag\' yetarli emas'), findsOneWidget);
      // Kod so'ralmaydi — yuborilmagan.
      expect(find.byKey(const ValueKey('card-pay-code')), findsNothing);
    });

    testWidgets('bankCode 103 — SMS-xabarnoma maslahati qo\'shiladi',
        (tester) async {
      final backend = Backend(cards: [cardRow()])
        ..onPay = (_) => _problem(
              409,
              'ONLINE_PAYMENT_CARD_REJECTED',
              'Karta rad etildi',
              extra: {'bankCode': '103'},
            );
      await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);

      expect(
        find.textContaining('Kartangizga SMS-xabarnoma ulanmagan'),
        findsOneWidget,
      );
    });

    testWidgets('allaqachon to\'langan buyurtma — yashil, tugma yo\'q',
        (tester) async {
      // §8.5.6 xatolar jadvali va §21.16: buyurtma uchun pul allaqachon
      // o'tgan — bank sahifasida, Payme/Click da yoki shu ekranda.
      final backend = Backend(cards: [cardRow()])
        ..onPay = (_) => _problem(
              409,
              'ONLINE_PAYMENT_ORDER_ALREADY_PAID',
              'Buyurtma allaqachon to\'langan',
            );
      final harness = await pumpCardPay(tester, backend, orderId: 55);

      await payAndConfirmDialog(tester);

      expect(find.text('To\'lash kerak emas'), findsOneWidget);
      expect(find.text('Buyurtma allaqachon to\'langan'), findsOneWidget);
      // Qizil «amalga oshmadi» emas: pul o'tgan.
      expect(find.text('To\'lov amalga oshmadi'), findsNothing);
      expect(find.byKey(const Key('card-pay-button')), findsNothing);
      expect(find.byKey(const ValueKey('card-pay-code')), findsNothing);
      expect(harness.paid, isEmpty);
    });

    testWidgets('DECLINED — bankning sababi, «kod xato» emas',
        (tester) async {
      // §8.5.6.2 (2026-10-31): shu kungacha `205` ham `WRONG_CODE` bo'lib
      // kelardi va kartasida puli yo'q mijozga kodi xato deb aytilardi.
      final backend = Backend(cards: [cardRow()])
        ..onConfirm = (_) => _json({
              'result': 'DECLINED',
              'attemptsLeft': 3,
              'bankCode': '205',
              'bankMessage': 'Kartada mablag\' yetarli emas',
              'payment': pendingPayment(),
            });
      final harness = await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '287684',
      );
      await tapAct(tester);

      expect(find.text('Bank to\'lovni rad etdi'), findsOneWidget);
      expect(
        find.textContaining('Kartada mablag\' yetarli emas'),
        findsOneWidget,
      );
      // Kod to'g'ri edi — bu xabarlarning hech biri chiqmaydi.
      expect(find.textContaining('Kod noto\'g\'ri.'), findsNothing);
      expect(find.text('To\'lov amalga oshmadi'), findsNothing);
      expect(harness.paid, isEmpty);
    });

    testWidgets('DECLINED — modal chiqmaydi, to\'lov tirik qoladi',
        (tester) async {
      final backend = Backend(cards: [cardRow()])
        ..onConfirm = (_) => _json({
              'result': 'DECLINED',
              'attemptsLeft': 3,
              'bankCode': '205',
              'bankMessage': 'Kartada mablag\' yetarli emas',
              'payment': pendingPayment(),
            });
      await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '287684',
      );
      await tapAct(tester);

      // To'lov `PENDING`: qizil modal mijozni bekorga to'xtatardi.
      expect(resultDialog, findsNothing);
      // Kod maydoni ham, tugma ham joyida — kartaga pul tashlab davom
      // etish mumkin.
      expect(find.byKey(const ValueKey('card-pay-code')), findsOneWidget);
      expect(find.byKey(const Key('card-pay-button')), findsOneWidget);
      expect(find.textContaining('qayta bosing'), findsOneWidget);
    });

    testWidgets('DECLINED — terilgan kod tozalanmaydi', (tester) async {
      final backend = Backend(cards: [cardRow()])
        ..onConfirm = (_) => _json({
              'result': 'DECLINED',
              'attemptsLeft': 3,
              'bankMessage': 'Kartada mablag\' yetarli emas',
              'payment': pendingPayment(),
            });
      await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '287684',
      );
      await tapAct(tester);

      // O'sha kod bilan qayta tasdiqlash mumkin: uni o'chirish mijozni
      // bekorga SMS qidirishga majburlardi.
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('card-pay-code')),
      );
      expect(field.controller?.text, '287684');

      // Qayta bosilganda o'sha to'lov tasdiqlanadi — yangisi boshlanmaydi.
      await tapAct(tester);
      expect(backend.confirmBodies, hasLength(2));
      expect(backend.payBodies, hasLength(1));
    });

    testWidgets('DECLINED — urinish sarflanmaydi', (tester) async {
      final backend = Backend(cards: [cardRow()])
        ..onConfirm = (_) => _json({
              'result': 'DECLINED',
              'attemptsLeft': 3,
              'bankMessage': 'Kartada mablag\' yetarli emas',
              'payment': pendingPayment(),
            });
      await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '287684',
      );
      await tapAct(tester);

      expect(find.textContaining('3 ta urinish qoldi.'), findsOneWidget);
    });

    testWidgets('notanish natija xato kod deb ko\'rsatilmaydi',
        (tester) async {
      final backend = Backend(cards: [cardRow()])
        ..onConfirm = (_) => _json({
              'result': 'SOMETHING_NEW',
              'bankMessage': 'Bank javob bermadi',
              'payment': pendingPayment(),
            });
      await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '287684',
      );
      await tapAct(tester);

      expect(find.text('Bank to\'lovni rad etdi'), findsOneWidget);
      expect(find.textContaining('Bank javob bermadi'), findsOneWidget);
      expect(find.textContaining('Kod noto\'g\'ri.'), findsNothing);
      expect(resultDialog, findsNothing);
    });

    testWidgets('DECLINED dan keyin to\'lov o\'tsa yashil dialog chiqadi',
        (tester) async {
      var calls = 0;
      final backend = Backend(cards: [cardRow()])
        ..onConfirm = (_) {
          calls++;
          return calls == 1
              ? _json({
                  'result': 'DECLINED',
                  'attemptsLeft': 3,
                  'bankMessage': 'Kartada mablag\' yetarli emas',
                  'payment': pendingPayment(),
                })
              : _json({
                  'result': 'APPROVED',
                  'attemptsLeft': 0,
                  'payment': {
                    'id': 77,
                    'status': 'PAID',
                    'amount': 150000,
                    'currencyId': 'UZS',
                  },
                });
        };
      final harness = await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '287684',
      );
      await tapAct(tester);
      // Mijoz kartaga pul tashladi va o'sha kod bilan qayta bosdi.
      await tapAct(tester);

      expect(resultDialog, findsOneWidget);
      await closeResultDialog(tester);
      expect(harness.paid, hasLength(1));
      // Rad etish bloki o'rnini to'lov o'tgani egallaydi.
      expect(find.text('Bank to\'lovni rad etdi'), findsNothing);
    });

    testWidgets('FAILED da bankMessage failureMessage\'dan ustun turadi',
        (tester) async {
      final backend = Backend(cards: [cardRow()])
        ..onConfirm = (_) => _json({
              'result': 'FAILED',
              'attemptsLeft': 0,
              'bankCode': '205',
              'bankMessage': 'Bank: mablag\' yetarli emas',
              'payment': {
                'id': 77,
                'status': 'FAILED',
                'failureMessage': 'Eski matn',
              },
            });
      await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '000000',
      );
      await tapAct(tester);

      expect(find.textContaining('Bank: mablag\' yetarli emas'), findsWidgets);
      await closeResultDialog(tester);
      expect(find.textContaining('Eski matn'), findsNothing);
      // Yakuniy yiqilish — qizil, oqim tugadi.
      expect(find.text('To\'lov amalga oshmadi'), findsOneWidget);
    });

    testWidgets('429 — serverning matni ko\'rsatiladi', (tester) async {
      final backend = Backend(cards: [cardRow()])
        ..onPay = (_) => _json({
              'status': 429,
              'message': 'Juda ko\'p urinish, bir soatdan keyin urinib ko\'ring',
            }, 429);
      await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);

      expect(
        find.textContaining('Juda ko\'p urinish'),
        findsOneWidget,
      );
    });

    testWidgets('uchinchi xato kodda oqim tugaydi', (tester) async {
      final backend = Backend(cards: [cardRow()])
        ..onConfirm = (_) => _json({
              'result': 'FAILED',
              'attemptsLeft': 0,
              'payment': {
                'id': 77,
                'status': 'FAILED',
                'failureMessage': 'Kod uch marta xato kiritildi',
              },
            });
      final harness = await pumpCardPay(tester, backend);

      await payAndConfirmDialog(tester);
      await tester.enterText(
        find.byKey(const ValueKey('card-pay-code')),
        '000000',
      );
      await tapAct(tester);

      expect(resultDialog, findsOneWidget);
      expect(find.text('Kod uch marta xato kiritildi'), findsWidgets);
      await closeResultDialog(tester);
      expect(find.text('Kod uch marta xato kiritildi'), findsOneWidget);
      expect(harness.paid, isEmpty);
    });
  });

  group('qarz summasi', () {
    testWidgets('tahrirlanadi va so\'rovga yangi qiymat ketadi',
        (tester) async {
      final backend = Backend(cards: [cardRow()]);
      await pumpCardPay(tester, backend, orderId: null, amount: 150000);

      await tester.enterText(
        find.byKey(const ValueKey('card-pay-amount')),
        '50000',
      );
      await tester.pumpAndSettle();
      await payAndConfirmDialog(tester);

      expect(backend.payBodies.single['amount'], 50000);
    });

    testWidgets('bo\'sh summada to\'lov boshlanmaydi', (tester) async {
      final backend = Backend(cards: [cardRow()]);
      await pumpCardPay(tester, backend, orderId: null, amount: 0);

      await tapAct(tester);

      expect(backend.payBodies, isEmpty);
      expect(find.text('To\'lovni tasdiqlang'), findsNothing);
    });

    testWidgets('valyuta kodi maydon markazida turadi', (tester) async {
      // Material `suffixIcon` ga eng kam 48 dp balandlik beradi: `Text`
      // o'sha qutiga cho'zilsa, kod summadan yuqorida osilib qoladi.
      //
      // `USD` ko'rsatilmaydi (`currencyLabel`), shuning uchun joylashuv
      // qoidasi ko'rinadigan valyuta bilan tekshiriladi.
      await pumpCardPay(
        tester,
        Backend(cards: [cardRow()]),
        orderId: null,
        amount: 0,
        currencyId: 'UZS',
      );

      final field = tester.getRect(find.byKey(const ValueKey(
        'card-pay-amount',
      )));
      final code = tester.getRect(find.text('UZS'));

      expect(code.center.dy, closeTo(field.center.dy, 0.5));
      // Cho'zilmagan: o'z matnining balandligida qolgan.
      expect(code.height, lessThan(field.height));
    });

    testWidgets('USD bo\'lsa maydonda valyuta kodi umuman chizilmaydi',
        (tester) async {
      await pumpCardPay(
        tester,
        Backend(cards: [cardRow()]),
        orderId: null,
        amount: 0,
        currencyId: 'USD',
      );

      expect(find.text('USD'), findsNothing);
    });

    testWidgets('summa qarz valyutasida emas, gateway valyutasida ketadi',
        (tester) async {
      // Ekran qaysi valyutani ko'rsatayotgan bo'lsa ham, so'rovda
      // `currencyId` bo'lmaydi: server summani gateway valyutasida
      // (IYB da so'm) o'qiydi. Aks holda so'm deb yozilgan 1000 bank
      // tomonda 1000 USD bo'lib, to'lov yiqilardi.
      final backend = Backend(cards: [cardRow()]);
      await pumpCardPay(
        tester,
        backend,
        orderId: null,
        amount: 0,
        currencyId: 'UZS',
      );

      await tester.enterText(
        find.byKey(const ValueKey('card-pay-amount')),
        '1000',
      );
      await tester.pumpAndSettle();
      await payAndConfirmDialog(tester);

      final body = backend.payBodies.single;
      expect(body['amount'], 1000);
      expect(body['currencyId'], 'UZS');
    });
  });
}
