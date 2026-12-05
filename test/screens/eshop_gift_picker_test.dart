import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/promotions_api.dart';
import 'package:flutter_djolis/core/cart_store.dart';
import 'package:flutter_djolis/core/promotions_store.dart';
import 'package:flutter_djolis/models/cart_line.dart';
import 'package:flutter_djolis/models/product.dart';
import 'package:flutter_djolis/models/promotion_evaluation.dart';
import 'package:flutter_djolis/screens/eshop/eshop_gift_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

const _item = '{"id":31,"code":"AK","name":"10+1","summary":"s","rewardKind":"GIFT",'
    '"dateFrom":"2026-12-01","dateTo":"2026-12-31","standalone":false}';

String _p(int id, String name, {bool gift = true}) =>
    '{"conditionIndexes":[],"giftAllowed":$gift,"product":{"id":$id,"name":"$name"}}';

Product _prod(int id, String name) => Product.fromJson({'id': id, 'name': name});

class _H {
  _H(this.cart, this.store);
  final CartStore cart;
  final PromotionsStore store;
  int notified = 0;
}

Future<_H> _make(String products) async {
  SharedPreferences.setMockInitialValues({});
  final cart = CartStore(await SharedPreferences.getInstance());
  final api = PromotionsApi(makeClient(await loggedInSession(), (req) async {
    return http.Response(
        '{"promotion":$_item,"products":[$products],"files":[]}', 200);
  }));
  final h = _H(cart, PromotionsStore(api));
  cart.addListener(() => h.notified++);
  return h;
}

Future<void> _open(
  WidgetTester tester, {
  required GiftDue due,
  required _H h,
}) async {
  await tester.pumpWidget(localizedApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => showGiftPicker(
            context,
            due: due,
            promotions: h.store,
            cart: h.cart,
          ),
          child: const Text('ochish'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('ochish'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'picker: tanlov eski sovg\'alarni bitta qatorga almashtiradi, replaceLines bir marta',
      (tester) async {
    final h = await _make('${_p(1001, 'Krem A')},${_p(1002, 'Krem B')},'
        '${_p(1003, 'Krem C')},${_p(1004, 'Krem D')}');
    // Savatda shu aksiyaning 2 ta sovg'a qatori: jami 3 dona.
    await h.cart.addOrUpdate(
        CartLine.gift(product: _prod(1001, 'Krem A'), promotionId: 31, qty: 2));
    await h.cart.addOrUpdate(
        CartLine.gift(product: _prod(1002, 'Krem B'), promotionId: 31, qty: 1));
    final before = h.notified;

    await _open(
      tester,
      due: const GiftDue(
        promotionId: 31,
        qtyDue: 2,
        allowedProductIds: [1001, 1002, 1003],
        boughtProductIds: [1003],
      ),
      h: h,
    );
    // Faqat ruxsat etilganlar; sotib olingan (1003) birinchi.
    expect(find.text('Krem D'), findsNothing);
    final ys = [
      for (final n in ['Krem C', 'Krem A', 'Krem B'])
        tester.getTopLeft(find.text(n)).dy,
    ];
    expect(ys, [...ys]..sort());

    await tester.tap(find.text('Krem C'));
    await tester.pumpAndSettle();

    final gifts = h.cart.lines.where((l) => l.isGift).toList();
    expect(gifts, hasLength(1));
    expect(gifts.single.productId, 1003);
    // Qty = savatdagi sovg'alar (3) + qtyDue (2).
    expect(gifts.single.qty, 5);
    expect(h.notified - before, 1);
    expect(find.text('Krem C'), findsNothing, reason: 'varaq yopildi');
  });

  testWidgets('picker: allowedProductIds yo\'q — kartochkaning giftAllowed tovarlari',
      (tester) async {
    final h =
        await _make('${_p(1, 'Sovga bor')},${_p(2, 'Sovga yo\'q', gift: false)}');
    await _open(
      tester,
      due: const GiftDue(promotionId: 31, qtyDue: 1, boughtProductIds: []),
      h: h,
    );
    expect(find.text('Sovga bor'), findsOneWidget);
    expect(find.text('Sovga yo\'q'), findsNothing);
    expect(find.text('Sovg\'ani tanlang'), findsOneWidget);
  });
}
