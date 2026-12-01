import 'package:flutter_djolis/core/prefs_migration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// `MySettings.save()` yozadigan 36 kalitning hammasi (`lib/core/mysettings.dart`),
/// haqiqiy turlari bilan. `themeName` ham shu yerda: u hech qayerda o'qilmaydi.
const _legacy = <String, Object>{
  'login': '+998901234567',
  'deviceType': 'android',
  'theme': 2,
  'language': 1,
  'token': 'eski-token',
  'clientPhone': '+998901234567',
  'curRate': 12700.0,
  'clientId': 5,
  'mijoz_id': 5,
  'mijoz_name': 'Klinika',
  'mijoz_phone': '+998901234567',
  'mijoz_address': 'Toshkent',
  'mijoz_gps_lat': 41.3,
  'mijoz_gps_lng': 69.2,
  'minVersion': 3,
  'clientName': 'Klinika',
  'clientFio': 'Ali',
  'djolisPayType': 'cash',
  'clientAddress': 'Toshkent',
  'baseName': 'djolis',
  'payInfo': 'x',
  'botToken': 'secret',
  'botChatId': 77,
  'doNotShowAgain': 1,
  'allowedMijozCount': 4,
  'ordUuid': 'u-1',
  'basePhone': '+998711234567',
  'serverUrl': 'http://212.109.199.213:3148',
  'mijozMode': true,
  'cartList': '[{"prodId":17,"qty":3}]',
  'vitrinaList': '[{"id":1}]',
  'timeOut': 20,
  'mainDbId': 9,
  'themeName': 'LightTheme',
  'locale_en': 'ru',
  'locale_US': 'RU',
};

/// Migratsiyadan keyin qolishi kerak bo'lgan legacy kalitlar.
const _kept = {'theme', 'language', 'locale_en', 'locale_US'};

/// Haqiqiy `SharedPreferences` ostidagi saqlagich: [stuckKeys] dagi kalitlar uchun
/// `remove` platforma xatosidagidek `false` qaytaradi va diskdan **o'chirmaydi**.
///
/// Plagin `remove` da keshni (`getKeys`) saqlagichdan **oldin** tozalaydi, shuning
/// uchun xato bo'lsa ham `getKeys()` kalitni ko'rsatmaydi. Qo'lda yozilgan `Fake`
/// buni modellashtirmaydi (u kalitni ko'rinadigan qoldirardi va test kodning
/// o'ziga mos kelib, hech narsani isbotlamasdi) — shuning uchun haqiqiy plagin
/// va faqat saqlagich soxtalashtiriladi.
class _StuckStore extends InMemorySharedPreferencesStore {
  _StuckStore(Map<String, Object> data)
      : super.withData({for (final e in data.entries) '$_prefix${e.key}': e.value});

  static const _prefix = 'flutter.';

  final Set<String> stuckKeys = {};

  /// Versiya yozuvi platforma xatosida `false` qaytaradi.
  bool failVersionWrite = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (failVersionWrite && key == '${_prefix}prefsSchemaVersion') return false;
    return super.setValue(valueType, key, value);
  }

  @override
  Future<bool> remove(String key) async {
    if (stuckKeys.contains(key.substring(_prefix.length))) return false;
    return super.remove(key);
  }

  /// Diskdagi (saqlagichdagi) kalitlar, prefikssiz.
  Future<Map<String, Object>> disk() async => {
        for (final e in (await getAll()).entries) e.key.substring(_prefix.length): e.value,
      };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('legacy kalitlarni o\'chiradi, tema va tilni qoldiradi', () async {
    SharedPreferences.setMockInitialValues({
      'theme': 2,
      'language': 1,
      'cartList': '[{"prodId":17,"qty":3}]',
      'token': 'eski-token',
      'serverUrl': 'http://212.109.199.213:3148',
      'curRate': 12700.0,
      'botToken': 'secret',
      'mijoz_id': 5,
    });
    final prefs = await SharedPreferences.getInstance();

    await migrateLegacyPrefs(prefs);

    expect(prefs.getInt('theme'), 2);
    expect(prefs.getInt('language'), 1);
    expect(prefs.getString('cartList'), isNull);
    expect(prefs.getString('token'), isNull);
    expect(prefs.getString('serverUrl'), isNull);
    expect(prefs.getDouble('curRate'), isNull);
    expect(prefs.getString('botToken'), isNull);
    expect(prefs.getInt('mijoz_id'), isNull);
  });

  test('MySettings yozadigan 36 kalitning faqat til va tema qoladi', () async {
    expect(_legacy, hasLength(36));
    SharedPreferences.setMockInitialValues({..._legacy});
    final prefs = await SharedPreferences.getInstance();

    await migrateLegacyPrefs(prefs);

    expect(prefs.getKeys(), {..._kept, 'prefsSchemaVersion'});
  });

  test('foydalanuvchi tanlagan til (locale) saqlanadi', () async {
    // `MySettings.locale` shu ikki kalitdan tiklanadi; o'chsa mijoz tanlagan
    // rus tili `en` ga qaytadi, `language` esa hali "rus" ni ko'rsatib turadi.
    SharedPreferences.setMockInitialValues({'language': 1, 'locale_en': 'ru', 'locale_US': 'RU'});
    final prefs = await SharedPreferences.getInstance();

    await migrateLegacyPrefs(prefs);

    expect(prefs.getString('locale_en'), 'ru');
    expect(prefs.getString('locale_US'), 'RU');
  });

  test('legacy ro\'yxatida yo\'q kalitlarga tegmaydi (versiya yozuvi yo\'qolsa ham)', () async {
    // O'chiriladigan kalitlar aniq sanalgan, "qolganini o'chir" emas: versiya
    // yozuvi yiqilib migratsiya qayta ishlasa ham keyingi bosqich kalitlari
    // (eslab qolingan telefon, savat, ...) yo'qolmasin.
    SharedPreferences.setMockInitialValues({
      ..._legacy,
      'eshop_telefon': '+998901234567',
      'eshop_savat': '[]',
    });
    final prefs = await SharedPreferences.getInstance();

    await migrateLegacyPrefs(prefs);
    await prefs.remove('prefsSchemaVersion'); // versiya yozuvi yo'qolgan deb faraz
    await prefs.setString('eshop_yangi', 'y');
    await migrateLegacyPrefs(prefs);

    expect(prefs.getString('eshop_telefon'), '+998901234567');
    expect(prefs.getString('eshop_savat'), '[]');
    expect(prefs.getString('eshop_yangi'), 'y');
  });

  test('ikkinchi marta ishga tushsa hech narsa o\'chirmaydi', () async {
    SharedPreferences.setMockInitialValues({'theme': 2});
    final prefs = await SharedPreferences.getInstance();

    await migrateLegacyPrefs(prefs);
    await prefs.setString('cartList', 'yangi-savat'); // legacy nomli, lekin migratsiyadan keyin
    await migrateLegacyPrefs(prefs);

    expect(prefs.getString('cartList'), 'yangi-savat');
  });

  test('yangiroq sxema versiyasi (ilova eski nusxaga qaytarilganda) hech narsa o\'chirmaydi',
      () async {
    SharedPreferences.setMockInitialValues({'prefsSchemaVersion': 3, 'cartList': 'x'});
    final prefs = await SharedPreferences.getInstance();

    await migrateLegacyPrefs(prefs);

    expect(prefs.getString('cartList'), 'x');
    expect(prefs.getInt('prefsSchemaVersion'), 3);
  });

  test('o\'chmay qolgan kalit bo\'lsa versiya yozilmaydi, keyingi startda qayta uriniladi',
      () async {
    final store = _StuckStore({'theme': 2, 'cartList': '[{"prodId":17,"qty":3}]'})
      ..stuckKeys.add('cartList');
    SharedPreferencesStorePlatform.instance = store;
    SharedPreferences.resetStatic();
    final prefs = await SharedPreferences.getInstance();

    await migrateLegacyPrefs(prefs);

    // Plagin keshni oldin tozalaydi: `getKeys()` bu yerda yolg'on gapiradi.
    expect(prefs.getKeys(), isNot(contains('cartList')), reason: 'kesh allaqachon toza');
    final disk = await store.disk();
    expect(disk, contains('cartList'), reason: 'diskda hali bor');
    expect(disk, isNot(contains('prefsSchemaVersion')));

    // Keyingi start: yangi nusxa, platforma tuzalgan.
    store.stuckKeys.clear();
    SharedPreferences.resetStatic();
    final relaunched = await SharedPreferences.getInstance();
    await migrateLegacyPrefs(relaunched);

    expect(await store.disk(), {'theme': 2, 'prefsSchemaVersion': prefsSchemaVersion});
  });

  group('log', () {
    // Migratsiya o'rnatishga bir marta ishlaydi: nosozlikda aynan shu bitta satr
    // tashxis uchun qoladi.
    test('muvaffaqiyatli: nechta kalit o\'chirilgani va versiya belgilangani', () async {
      SharedPreferences.setMockInitialValues({'theme': 2, 'cartList': 'x', 'token': 't'});
      final prefs = await SharedPreferences.getInstance();
      final logs = <String>[];

      await migrateLegacyPrefs(prefs, log: logs.add);

      expect(logs, hasLength(1));
      expect(logs.single, contains('2 kalit o\'chirildi'));
      expect(logs.single, contains('versiya $prefsSchemaVersion belgilandi'));
    });

    test('o\'chmagan kalit: nomi va versiya belgilanmagani sabab bilan', () async {
      final store = _StuckStore({'cartList': 'x', 'token': 't'})..stuckKeys.add('cartList');
      SharedPreferencesStorePlatform.instance = store;
      SharedPreferences.resetStatic();
      final prefs = await SharedPreferences.getInstance();
      final logs = <String>[];

      await migrateLegacyPrefs(prefs, log: logs.add);

      expect(logs, hasLength(1));
      expect(logs.single, contains('cartList'));
      expect(logs.single, contains('belgilanmadi'));
      expect(logs.single, contains('qayta uriniladi'));
    });

    test('versiya yozuvi yiqilsa: xato tashlamaydi, sabab logda', () async {
      final store = _StuckStore({'cartList': 'x'})..failVersionWrite = true;
      SharedPreferencesStorePlatform.instance = store;
      SharedPreferences.resetStatic();
      final prefs = await SharedPreferences.getInstance();
      final logs = <String>[];

      await migrateLegacyPrefs(prefs, log: logs.add);

      expect(logs, hasLength(1));
      expect(logs.single, contains('1 kalit o\'chirildi'));
      expect(logs.single, contains('yozilmadi'));
      expect(await store.disk(), isNot(contains('cartList')));
    });

    test('allaqachon migratsiya qilingan: log yo\'q (har startda shovqin bo\'lmasin)', () async {
      SharedPreferences.setMockInitialValues({'prefsSchemaVersion': prefsSchemaVersion});
      final prefs = await SharedPreferences.getInstance();
      final logs = <String>[];

      await migrateLegacyPrefs(prefs, log: logs.add);

      expect(logs, isEmpty);
    });
  });

  test('legacy kalitlar o\'chirilgach versiya yoziladi', () async {
    SharedPreferences.setMockInitialValues({..._legacy});
    final prefs = await SharedPreferences.getInstance();

    await migrateLegacyPrefs(prefs);

    expect(prefs.getInt('prefsSchemaVersion'), prefsSchemaVersion);
    expect(prefs.getString('cartList'), isNull);
  });

  test('migratsiyadan keyin schema versiyasi yoziladi', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await migrateLegacyPrefs(prefs);

    expect(prefs.getInt('prefsSchemaVersion'), prefsSchemaVersion);
  });

  test('djolis legacy mijoz rejimidagi qurilma tozalanadi', () async {
    SharedPreferences.setMockInitialValues({
      'mijozMode': true,
      'mijoz_id': '17',
      'token': 't',
      'serverUrl': 'http://212.109.199.213:3143',
      'cartList': '[{"id":1}]',
      'djolisPayType': 'IYB',
      'theme': 'dark',
      'language': 'uz',
    });
    final prefs = await SharedPreferences.getInstance();
    await migrateLegacyPrefs(prefs);
    expect(
      prefs.getKeys(),
      containsAll(<String>['theme', 'language', 'prefsSchemaVersion']),
    );
    for (final k in ['mijozMode', 'mijoz_id', 'token', 'serverUrl', 'cartList', 'djolisPayType']) {
      expect(prefs.containsKey(k), isFalse, reason: k);
    }
  });
}
