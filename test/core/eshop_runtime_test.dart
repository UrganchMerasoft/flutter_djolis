import 'package:flutter/services.dart';
import 'package:flutter_djolis/core/eshop_runtime.dart';
import 'package:flutter_test/flutter_test.dart';

/// `Eshop.instance` ning qurish siyosati.
///
/// Tekshirilayotgani — **yiqilgan qurish keyingi chaqiruvlarni zaharlab
/// qo'ymasligi**. Oldin `_pending` faqat muvaffaqiyatda tozalanardi: ishga
/// tushganda bir marta yiqilsa, o'sha yiqilgan future `_pending` da qolib,
/// keyingi har bir chaqiruv eski xatoni qaytaraverardi va `/eshop` qatlami
/// ilova qayta ochilgunicha o'lik bo'lardi.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const packageInfo = MethodChannel('dev.fluttercommunity.plus/package_info');

  test('qurish yiqilsa keyingi chaqiruv yangi urinish boshlaydi', () async {

    // `_create` ning birinchi `await` i — `PackageInfo.fromPlatform()`.
    // Shu kanalni yiqitamiz: "ishga tushganda platforma javob bermadi".
    var calls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(packageInfo, (call) async {
      calls += 1;
      throw PlatformException(code: 'pkg', message: 'javob yo\'q');
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(packageInfo, null);
    });

    Object? first;
    try {
      await Eshop.instance(languageCode: () => 'uz');
    } catch (e) {
      first = e;
    }
    final callsAfterFirst = calls;

    Object? second;
    try {
      await Eshop.instance(languageCode: () => 'uz');
    } catch (e) {
      second = e;
    }

    expect(first, isNotNull, reason: 'birinchi qurish yiqilishi kutilgan edi');
    expect(second, isNotNull);
    expect(
      calls,
      greaterThan(callsAfterFirst),
      reason: 'ikkinchi chaqiruv haqiqatan qaytadan urinishi kerak, '
          'eski yiqilgan future ni qaytarmasligi emas',
    );
  });
}
