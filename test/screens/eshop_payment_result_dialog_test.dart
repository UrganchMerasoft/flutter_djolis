import 'package:flutter/material.dart';
import 'package:flutter_djolis/screens/eshop/eshop_payment_result_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/l10n_helpers.dart';

/// Dialogni ochib, uni ko'targan tugmaning kontekstini qaytaradi.
Future<void> openDialog(
  WidgetTester tester, {
  required PaymentResultKind kind,
  String title = 'Sarlavha',
  String body = 'Matn',
  String? actionLabel,
  Future<void> Function()? onAction,
}) async {
  var closed = false;
  await tester.pumpWidget(localizedApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async {
              await showPaymentResultDialog(
                context,
                kind: kind,
                title: title,
                body: body,
                actionLabel: actionLabel,
                onAction: onAction,
              );
              closed = true;
            },
            child: const Text('ochish'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('ochish'));
  await tester.pumpAndSettle();
  expect(closed, isFalse);
}

void main() {
  testWidgets('to\'landi — yashil belgi va «✓»', (tester) async {
    await openDialog(tester, kind: PaymentResultKind.paid, title: 'O\'tdi');

    expect(find.text('O\'tdi'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    final title = tester.widget<Text>(find.text('O\'tdi'));
    expect(title.style?.color, Colors.green.shade900);
  });

  testWidgets('o\'tmadi — qizil belgi va «✕»', (tester) async {
    await openDialog(tester, kind: PaymentResultKind.failed, title: 'Xato');

    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    final title = tester.widget<Text>(find.text('Xato'));
    expect(title.style?.color, Colors.red.shade900);
  });

  testWidgets('noma\'lum — ko\'k, hech qachon yashil emas', (tester) async {
    await openDialog(tester, kind: PaymentResultKind.pending, title: 'Kutilmoqda');

    expect(find.byIcon(Icons.hourglass_bottom_rounded), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    final title = tester.widget<Text>(find.text('Kutilmoqda'));
    expect(title.style?.color, Colors.blue.shade900);
  });

  testWidgets('«Yopish» dialogni yopadi', (tester) async {
    await openDialog(tester, kind: PaymentResultKind.paid);

    expect(find.text('Yopish'), findsOneWidget);
    await tester.tap(find.byKey(const Key('payment-result-close')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('payment-result-close')), findsNothing);
  });

  testWidgets('qo\'shimcha tugma faqat onAction berilsa chiqadi',
      (tester) async {
    await openDialog(tester, kind: PaymentResultKind.paid);
    expect(find.byKey(const Key('payment-result-action')), findsNothing);
  });

  testWidgets('qo\'shimcha tugma chaqiradi va dialogni yopmaydi',
      (tester) async {
    var taps = 0;
    await openDialog(
      tester,
      kind: PaymentResultKind.paid,
      actionLabel: 'Chek',
      onAction: () async => taps++,
    );

    await tester.tap(find.byKey(const Key('payment-result-action')));
    await tester.pumpAndSettle();

    expect(taps, 1);
    // Chek ochilgani dialogni yopmaydi: mijoz natijani ko'rib turadi.
    expect(find.byKey(const Key('payment-result-close')), findsOneWidget);
  });

  testWidgets('fonga bosilsa yopiladi', (tester) async {
    await openDialog(tester, kind: PaymentResultKind.failed);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('payment-result-close')), findsNothing);
  });
}
