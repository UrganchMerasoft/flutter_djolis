import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Joriy SharedPreferences sxemasi.
///
/// - `0` — legacy build: `prefsSchemaVersion` kaliti hech qachon yozilmagan, shuning
///   uchun yo'q kalit `0` deb o'qiladi. `1` raqamli build ham shu repoda topilmadi
///   (versiya yozuvi birinchi marta shu migratsiya bilan keldi).
/// - `2` — e-shop sxemasi: legacy kalitlar tozalangan, faqat tanlangan tema va til
///   (qarang [_legacyKeys] va [migrateLegacyPrefs]) qolgan.
const int prefsSchemaVersion = 2;

const String _kSchemaVersion = 'prefsSchemaVersion';

/// `MySettings.save()` yozadigan 36 kalitdan **o'chiriladiganlari** (32 ta).
///
/// Ro'yxat ochiq emas, aniq sanalgan: "ro'yxatda yo'qning hammasini o'chir"
/// qoidasi migratsiyadan uzoq yashaydi va keyingi bosqichlar qo'shadigan kalitlarni
/// (eslab qolingan telefon, savat, ...) birinchi muvaffaqiyatsiz versiya yozuvida
/// o'chirib yuborardi.
///
/// Qolgan to'rt kalit — mijoz o'zi tanlagan sozlama:
/// - `theme`, `language` — tema va til belgisi (indeks);
/// - `locale_en`, `locale_US` — ilovaning haqiqiy tili (`MySettings.locale`
///   shulardan tiklanadi, `main.dart` `locale:` ga shuni beradi). `language`
///   o'zi tilni o'zgartirmaydi, faqat profil ekranidagi belgini ko'rsatadi:
///   `locale_*` o'chsa mijoz tanlagan til `en` ga qaytib, belgi esa eski tilda
///   qolardi.
///
/// `themeName` hech qayerda o'qilmaydi, `doNotShowAgain` legacy buyurtma
/// dialogiga tegishli — ikkalasi o'chadi.
const List<String> _legacyKeys = [
  'login',
  'deviceType',
  'token',
  'clientPhone',
  'curRate',
  'clientId',
  'mijoz_id',
  'mijoz_name',
  'mijoz_phone',
  'mijoz_address',
  'mijoz_gps_lat',
  'mijoz_gps_lng',
  'minVersion',
  'clientName',
  'clientFio',
  'djolisPayType',
  'clientAddress',
  'baseName',
  'payInfo',
  'botToken',
  'botChatId',
  'doNotShowAgain',
  'allowedMijozCount',
  'ordUuid',
  'basePhone',
  'serverUrl',
  'mijozMode',
  'cartList',
  'vitrinaList',
  'timeOut',
  'mainDbId',
  'themeName',
];

/// Legacy build'dan qolgan kalitlarni bir marta o'chiradi.
///
/// Eng muhimi `cartList`: undagi mahsulot ID lari yangi ERP da boshqa narsani
/// bildiradi, shuning uchun savat tashlab yuboriladi. Shu bilan birga eski
/// token, `serverUrl`, `curRate`, Telegram bot tokeni va mijoz holati ham
/// o'chadi.
///
/// Versiya joriydan **yuqori** bo'lsa ham hech narsa o'chirilmaydi: ilova eski
/// nusxaga qaytarilsa, yangi sxemaning kalitlari yo'qolmasin.
///
/// Versiya **faqat barcha o'chirishlar muvaffaqiyatli bo'lganda** yoziladi.
/// `remove` platforma xatosida `false` qaytaradi — keyingi ishga tushishda
/// migratsiya qayta uriniladi. Bu `remove` ning qaytargan qiymati bilan
/// aniqlanadi, `getKeys()` bilan qayta tekshirish bilan emas: plagin `remove` da
/// keshni saqlagichdan **oldin** tozalaydi, shuning uchun yiqilgan o'chirishdan
/// keyin ham `getKeys()` kalitni ko'rsatmaydi, diskda esa u (masalan eski
/// `cartList`) qolaveradi.
///
/// Versiya yozuvining o'zi yiqilsa ([SharedPreferences.setInt] `false`), keyingi
/// startda migratsiya yana ishlaydi — [_legacyKeys] aniq sanalgani uchun bu
/// begona kalitlarga tegmaydi.
///
/// Migratsiya o'rnatishga bir marta ishlaydi, shuning uchun natijasi bitta satr
/// bilan [log] ga (standart `debugPrint`) yoziladi: nechta kalit o'chdi, o'chmaganlari
/// va versiya belgilandimi (belgilanmasa, sababi). Allaqachon migratsiya
/// qilingan bo'lsa hech narsa yozilmaydi.
Future<void> migrateLegacyPrefs(
  SharedPreferences prefs, {
  void Function(String message)? log,
}) async {
  if ((prefs.getInt(_kSchemaVersion) ?? 0) >= prefsSchemaVersion) return;
  final out = log ?? debugPrint;

  var removed = 0;
  final stuck = <String>[];
  for (final key in _legacyKeys) {
    if (!prefs.containsKey(key)) continue;
    if (await prefs.remove(key)) {
      removed++;
    } else {
      stuck.add(key);
    }
  }

  if (stuck.isNotEmpty) {
    out('Prefs migratsiyasi: $removed kalit o\'chirildi, ${stuck.length} tasi o\'chmadi '
        '(${stuck.join(', ')}); versiya belgilanmadi, keyingi startda qayta uriniladi');
    return;
  }

  if (!await prefs.setInt(_kSchemaVersion, prefsSchemaVersion)) {
    out('Prefs migratsiyasi: $removed kalit o\'chirildi, lekin versiya yozilmadi; '
        'keyingi startda qayta uriniladi');
    return;
  }
  out('Prefs migratsiyasi: $removed kalit o\'chirildi, versiya $prefsSchemaVersion belgilandi');
}
