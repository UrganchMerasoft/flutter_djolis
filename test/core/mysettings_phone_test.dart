import 'package:flutter_djolis/core/mysettings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('eshopPhone saqlanadi va qayta o\'qiladi', () async {
    final prefs = await SharedPreferences.getInstance();
    final settings = MySettings(prefs);

    expect(settings.eshopPhone, isEmpty);
    expect(settings.isVipAccount, isFalse);

    settings.eshopPhone = '+998977406675';
    await settings.save();

    // Diskda.
    expect(prefs.getString('eshopPhone'), '+998977406675');
    // Yangi nusxa ham o'qiy oladi — ilova qayta ochilgandagi holat.
    expect(MySettings(prefs).eshopPhone, '+998977406675');
    expect(MySettings(prefs).isVipAccount, isTrue);
  });

  test('chiqishda tozalanadi', () async {
    final prefs = await SharedPreferences.getInstance();
    final settings = MySettings(prefs)..eshopPhone = '+998977406675';
    await settings.save();

    settings.logout();
    await settings.save();

    expect(prefs.getString('eshopPhone'), '');
    expect(settings.isVipAccount, isFalse);
  });
}
