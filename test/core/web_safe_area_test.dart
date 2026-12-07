import 'package:flutter/widgets.dart';
import 'package:flutter_djolis/core/web_safe_area.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // iPhone PWA: Flutter web nol beradi, brauzer esa pastda 34 px aytadi.
  const css = EdgeInsets.fromLTRB(0, 47, 0, 34);

  test('pastki zona padding va viewPadding ga qo\'shiladi', () {
    final out = withCssSafeArea(const MediaQueryData(), css);
    expect(out.padding.bottom, 34);
    expect(out.viewPadding.bottom, 34);
  });

  test('tepa olinmaydi: status bar shaffof emas, sahifa uning ostidan boshlanadi', () {
    final out = withCssSafeArea(const MediaQueryData(), css);
    expect(out.padding.top, 0);
    expect(out.viewPadding.top, 0);
  });

  test('klaviatura ochiq bo\'lsa pastki padding nolga tushadi', () {
    final out = withCssSafeArea(
      const MediaQueryData(viewInsets: EdgeInsets.only(bottom: 300)),
      css,
    );
    expect(out.padding.bottom, 0);
    expect(out.viewPadding.bottom, 34);
  });

  test('Flutter o\'zi kattaroq qiymat bilsa, u saqlanadi', () {
    final out = withCssSafeArea(
      const MediaQueryData(
        padding: EdgeInsets.only(bottom: 40),
        viewPadding: EdgeInsets.only(bottom: 40),
      ),
      css,
    );
    expect(out.padding.bottom, 40);
  });

  testWidgets('SafeArea ichidagi panel pastki zona qadar ko\'tariladi',
      (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: withCssSafeArea(const MediaQueryData(size: Size(390, 844)), css),
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: SizedBox(key: Key('bar'), height: 60, width: 390),
            ),
          ),
        ),
      ),
    );
    final bottom = tester.getBottomLeft(find.byKey(const Key('bar'))).dy;
    final screen = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(bottom, screen - 34);
  });
}
