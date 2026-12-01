import 'package:flutter/material.dart';
import 'package:flutter_djolis/core/mysettings.dart';
import 'package:flutter_djolis/core/secure_store.dart';
import 'package:flutter_djolis/core/session.dart';
import 'package:flutter_djolis/core/update_gate.dart';
import 'package:flutter_djolis/screens/eshop/eshop_update_page.dart';
import 'package:flutter_djolis/wrapper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/l10n_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MySettings settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    settings = MySettings(await SharedPreferences.getInstance());
  });

  tearDown(updateGate.reset);

  Future<void> pumpWrapper(WidgetTester tester, Session session) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<Session>.value(value: session),
          ChangeNotifierProvider<UpdateGate>.value(value: updateGate),
          // Login ekrani sozlamalarni o'qiydi — `Wrapper` to'siqsiz
          // holatda o'shani chizadi.
          ChangeNotifierProvider<MySettings>.value(value: settings),
        ],
        child: localizedApp(home: const Wrapper()),
      ),
    );
    await tester.pump();
  }

  testWidgets('426 kirgan mijozni ham to\'sadi', (tester) async {
    // Avval bu faqat login ekranida ushlanardi: kirib bo'lgan mijoz uchun
    // oddiy xato bo'lib ko'rinardi va ilova ishlayverardi.
    final session = Session(store: InMemorySecureStore());
    await pumpWrapper(tester, session);

    expect(find.byType(EshopUpdatePage), findsNothing);

    updateGate.require(message: 'Ilovani yangilang: 1.1.0 kerak');
    await tester.pump();

    expect(find.byType(EshopUpdatePage), findsOneWidget);
    expect(find.byKey(const Key('update-title')), findsOneWidget);
    // Serverning o'z matni ko'rsatiladi.
    expect(find.text('Ilovani yangilang: 1.1.0 kerak'), findsOneWidget);
  });

  testWidgets('do\'kon havolasi platforma bo\'yicha ochiladi', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(localizedApp(
      home: EshopUpdatePage(
        platform: TargetPlatform.android,
        launcher: (u) async {
          opened.add(u);
          return true;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('update-open-store')));
    await tester.pumpAndSettle();

    expect(opened.single.toString(), contains('play.google.com'));
  });

  testWidgets('server matni bo\'lmasa ilovaning o\'z matni', (tester) async {
    updateGate.require();
    await tester.pumpWidget(localizedApp(
      home: EshopUpdatePage(launcher: (_) async => true),
    ));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('ilovani yangilashingiz zarur'),
      findsOneWidget,
    );
  });
}
