import 'package:flutter/material.dart';
import 'package:flutter_djolis/api/promotions_api.dart';
import 'package:flutter_djolis/core/promotions_store.dart';
import 'package:flutter_djolis/screens/eshop/eshop_promotions_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/api_client_helpers.dart';
import '../support/l10n_helpers.dart';

String _item({
  int id = 31,
  String extra = '',
  String standalone = 'false',
}) =>
    '{"id":$id,"code":"AK$id","name":"10+1 Krem",'
    '"summary":"10 ta olsangiz 1 ta bepul",'
    '"rewardKind":"GIFT","dateFrom":"2026-12-01","dateTo":"2026-12-31",'
    '"standalone":$standalone$extra}';

Future<PromotionsStore> _store(
  http.Response Function(int n) respond,
) async {
  var n = 0;
  final api = PromotionsApi(
    makeClient(await loggedInSession(), (req) async => respond(++n)),
  );
  return PromotionsStore(api);
}

Future<void> _show(
  WidgetTester tester,
  PromotionsStore store, {
  void Function(BuildContext, int)? onOpen,
}) async {
  await tester.pumpWidget(localizedApp(
    home: EshopPromotionsPage(store: store, onOpen: onOpen ?? (_, __) {}),
  ));
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
}

void main() {
  testWidgets('karta: name, summary, до 31.12.2026', (tester) async {
    final store = await _store((n) => http.Response('[${_item()}]', 200));
    await _show(tester, store);

    expect(find.text('10+1 Krem'), findsOneWidget);
    expect(find.text('10 ta olsangiz 1 ta bepul'), findsOneWidget);
    expect(find.text('31.12.2026 gacha'), findsOneWidget);
    expect(find.byKey(const Key('promotion-standalone-31')), findsNothing);
    expect(find.byKey(const Key('promotion-used-up-31')), findsNothing);
  });

  testWidgets('standalone: faqat aksiyadagi buyurtmada belgisi',
      (tester) async {
    final store = await _store(
        (n) => http.Response('[${_item(standalone: 'true')}]', 200));
    await _show(tester, store);

    expect(find.byKey(const Key('promotion-standalone-31')), findsOneWidget);
    expect(find.text('Faqat aksiyadagi buyurtmada'), findsOneWidget);
  });

  testWidgets('timesLeft 0 — Вы уже воспользовались', (tester) async {
    final store = await _store(
        (n) => http.Response('[${_item(extra: ',"timesLeft":0')}]', 200));
    await _show(tester, store);

    expect(find.byKey(const Key('promotion-used-up-31')), findsOneWidget);
    expect(find.text('Siz allaqachon foydalangansiz'), findsOneWidget);
  });

  testWidgets('«Batafsil» bosilsa onOpen(id) chaqiriladi', (tester) async {
    final store = await _store((n) => http.Response('[${_item(id: 44)}]', 200));
    int? opened;
    await _show(tester, store, onOpen: (_, id) => opened = id);

    await tester.tap(find.text('Batafsil'));
    expect(opened, 44);
  });

  testWidgets('kartochkaning istalgan joyi bosilsa ham ochiladi',
      (tester) async {
    final store = await _store((n) => http.Response('[${_item(id: 45)}]', 200));
    int? opened;
    await _show(tester, store, onOpen: (_, id) => opened = id);

    await tester.tap(find.text('10 ta olsangiz 1 ta bepul'));
    expect(opened, 45);
  });

  testWidgets('bo\'sh — Сейчас акций нет', (tester) async {
    final store = await _store((n) => http.Response('[]', 200));
    await _show(tester, store);

    expect(find.text('Hozircha aksiyalar yo\'q'), findsOneWidget);
  });

  testWidgets('xato — qayta urinish tugmasi qayta yuklaydi', (tester) async {
    final store = await _store((n) => n == 1
        ? http.Response('{"status":500,"message":"Server xatosi"}', 500)
        : http.Response('[${_item()}]', 200));
    await _show(tester, store);

    expect(find.text('Qayta urinish'), findsOneWidget);
    await tester.tap(find.text('Qayta urinish'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(find.text('10+1 Krem'), findsOneWidget);
  });
}
