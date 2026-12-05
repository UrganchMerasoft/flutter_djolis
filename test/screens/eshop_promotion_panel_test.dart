import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/promotions_api.dart';
import 'package:flutter_djolis/core/api_exception.dart';
import 'package:flutter_djolis/core/cart_store.dart';
import 'package:flutter_djolis/core/promotion_cart_controller.dart';
import 'package:flutter_djolis/core/promotions_store.dart';
import 'package:flutter_djolis/models/promotion_evaluation.dart';
import 'package:flutter_djolis/screens/eshop/eshop_free_label.dart';
import 'package:flutter_djolis/screens/eshop/eshop_promotion_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

/// Holatni test o'zi beradi; haqiqiy so'rov ketmaydi.
class _FakeController extends PromotionCartController {
  _FakeController._(CartStore cart, PromotionsApi api)
      : super(cart: cart, api: api, promotions: PromotionsStore(api));

  static Future<_FakeController> make() async {
    SharedPreferences.setMockInitialValues({});
    final cart = CartStore(await SharedPreferences.getInstance());
    final api = PromotionsApi(makeClient(
      await loggedInSession(),
      (req) async => http.Response('{}', 200),
    ));
    return _FakeController._(cart, api);
  }

  PromotionCartStatus fakeStatus = PromotionCartStatus.ready;
  PromotionEvaluation? fakeResult;
  ApiException? fakeRejection;
  bool fakeFresh = true;

  @override
  PromotionCartStatus get status => fakeStatus;
  @override
  PromotionEvaluation? get result => fakeResult;
  @override
  ApiException? get rejection => fakeRejection;
  @override
  bool get isFresh => fakeFresh;
}

PromotionEvaluation _eval(Map<String, dynamic> json) =>
    PromotionEvaluation.fromJson(json);

Future<void> _pump(
  WidgetTester tester,
  _FakeController c, {
  void Function(GiftDue)? onPick,
}) async {
  await tester.pumpWidget(localizedApp(
    home: Scaffold(
      body: EshopPromotionPanel(controller: c, onPickGift: onPick ?? (_) {}),
    ),
  ));
}

void main() {
  testWidgets('applied matni kelganicha chiziladi', (tester) async {
    final c = await _FakeController.make();
    c.fakeResult = _eval({
      'applied': [
        {
          'applied': {'promotionId': 31},
          'text': '«10 ta olsangiz 1 ta bepul»: 2 dona bepul',
        },
      ],
      'hints': [
        {
          'hint': {'promotionId': 44, 'kind': 'QUALIFY'},
          'text': 'Yana 120 000 so\'mlik xarid qiling',
        },
      ],
      'adjustments': [
        {'key': 2, 'productId': 5, 'kind': 'GIFT_TRIMMED', 'text': 'Sovg\'a qisqartirildi'},
      ],
    });
    await _pump(tester, c);
    expect(find.text('«10 ta olsangiz 1 ta bepul»: 2 dona bepul'), findsOneWidget);
    expect(find.text('Yana 120 000 so\'mlik xarid qiling'), findsOneWidget);
    expect(find.text('Sovg\'a qisqartirildi'), findsOneWidget);
    expect(find.text('Aksiyalar'), findsOneWidget);
  });

  testWidgets('needsChoice — Выбрать подарок tugmasi', (tester) async {
    final c = await _FakeController.make();
    c.fakeResult = _eval({
      'gifts': [
        {
          'promotionId': 31,
          'qtyDue': 1,
          'allowedProductIds': [1, 2],
          'boughtProductIds': [],
        },
        // productId bor — ilova o'zi qo'shadi, tugma yo'q.
        {'promotionId': 32, 'qtyDue': 1, 'productId': 9},
      ],
    });
    GiftDue? picked;
    await _pump(tester, c, onPick: (g) => picked = g);
    expect(find.byKey(const Key('promo-pick-gift-31')), findsOneWidget);
    expect(find.byKey(const Key('promo-pick-gift-32')), findsNothing);
    expect(find.text('Sovg\'ani tanlash'), findsOneWidget);
    await tester.tap(find.byKey(const Key('promo-pick-gift-31')));
    expect(picked?.promotionId, 31);
  });

  testWidgets('NOT_COMBINABLE ko\'rinmaydi, CUSTOMER_LIMIT_REACHED sokin qator',
      (tester) async {
    final c = await _FakeController.make();
    c.fakeResult = _eval({
      'notApplied': [
        {'promotionId': 1, 'name': 'Birinchi', 'reason': 'NOT_COMBINABLE'},
        {'promotionId': 2, 'name': 'Ikkinchi', 'reason': 'CUSTOMER_LIMIT_REACHED'},
      ],
    });
    await _pump(tester, c);
    expect(find.textContaining('Birinchi'), findsNothing);
    expect(find.text('Ikkinchi qo\'llanmadi'), findsOneWidget);
  });

  testWidgets('failed — «Акции будут рассчитаны при оформлении»', (tester) async {
    final c = await _FakeController.make();
    c.fakeStatus = PromotionCartStatus.failed;
    c.fakeFresh = false;
    // Oxirgi yaxshi natija eskirgan: chizilmaydi.
    c.fakeResult = _eval({
      'applied': [
        {'applied': {'promotionId': 31}, 'text': 'ESKI MATN'},
      ],
    });
    await _pump(tester, c);
    expect(find.text('Aksiyalar buyurtma rasmiylashtirilganda hisoblanadi'),
        findsOneWidget);
    expect(find.text('ESKI MATN'), findsNothing);

    await tester.pumpWidget(localizedApp(
      locale: const Locale('ru'),
      home: Scaffold(
        body: EshopPromotionPanel(controller: c, onPickGift: (_) {}),
      ),
    ));
    expect(find.text('Акции будут рассчитаны при оформлении'), findsOneWidget);
  });

  testWidgets('rejected — serverning xabari, eski natija yo\'q', (tester) async {
    final c = await _FakeController.make();
    c.fakeStatus = PromotionCartStatus.rejected;
    c.fakeFresh = false;
    c.fakeRejection = ApiException(status: 409, message: 'Narx yo\'q');
    c.fakeResult = _eval({
      'applied': [
        {'applied': {'promotionId': 31}, 'text': 'ESKI MATN'},
      ],
    });
    await _pump(tester, c);
    expect(find.text('Narx yo\'q'), findsOneWidget);
    expect(find.text('ESKI MATN'), findsNothing);
  });

  testWidgets('unsupported va idle — panel yo\'q', (tester) async {
    final c = await _FakeController.make();
    for (final s in [PromotionCartStatus.unsupported, PromotionCartStatus.idle]) {
      c.fakeStatus = s;
      c.fakeResult = null;
      await _pump(tester, c);
      expect(find.byType(Text), findsNothing, reason: '$s');
    }
  });

  testWidgets('loading — oldingi natija ko\'rinib turadi, tugma o\'chiq',
      (tester) async {
    final c = await _FakeController.make();
    c.fakeStatus = PromotionCartStatus.loading;
    c.fakeFresh = false;
    c.fakeResult = _eval({
      'applied': [
        {'applied': {'promotionId': 31}, 'text': 'Joriy matn'},
      ],
      'gifts': [
        {'promotionId': 31, 'qtyDue': 1, 'allowedProductIds': [1, 2]},
      ],
    });
    GiftDue? picked;
    await _pump(tester, c, onPick: (g) => picked = g);
    expect(find.text('Joriy matn'), findsOneWidget);
    await tester.tap(find.byKey(const Key('promo-pick-gift-31')));
    expect(picked, isNull);
  });

  testWidgets('EshopFreeLabel: narx yo\'q, 🎁 bor', (tester) async {
    await tester.pumpWidget(localizedApp(
      home: const Scaffold(body: EshopFreeLabel()),
    ));
    expect(find.text('🎁 Bepul'), findsOneWidget);
    final t = tester.widget<Text>(find.text('🎁 Bepul'));
    expect(t.style?.color, const Color(0xFFC2185B));
    expect(t.style?.fontWeight, FontWeight.bold);

    await tester.pumpWidget(localizedApp(
      home: const Scaffold(body: EshopFreeLabel(qty: 1, uomName: 'dona')),
    ));
    expect(find.text('🎁 1 dona'), findsOneWidget);
    expect(find.textContaining('so\'m'), findsNothing);
  });
}
