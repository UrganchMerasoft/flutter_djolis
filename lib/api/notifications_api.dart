import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../models/app_notification.dart';
import '../models/story.dart';

/// Bildirishnomalar bloki: `/eshop/notifications**`, `/eshop/stories` va
/// `/eshop/fcm-token/**` (`docs/ESHOP_API_NOTIFICATIONS.md`).
///
/// Yupqa qobiq: headerlar, `401` da refresh va xatolarni [ApiException] ga
/// aylantirish [ApiClient] da. Bu yerda endpoint yo'llari, query/tana
/// qurilishi va javobni modelga aylantirish.
///
/// **Tasma push'ning o'rnini bosmaydi, aksincha — push tasmaning ustidagi
/// qulaylik** (§13): qatorlar push tokeni bo'lmagan mijozda ham saqlanadi.
/// Shuning uchun bu klassda "push kelmasa qayta so'rash" kabi mantiq yo'q:
/// ekran tasmani ochilganda yuklaydi.
///
/// **Buyurtma statusini bu yerdan kuzatib bo'lmaydi** (N14, Q77): odatdagi
/// yo'lda status hisob-fakturadan o'zgaradi va **hech qanday** qator
/// yaratmaydi, `ORDER_RETURNED` esa umuman yuborilmaydi. Buyurtmalar ro'yxati
/// ochilganda `OrdersApi.list` bilan qayta yuklanadi.
///
/// **Ombor biriktirilmagan mijoz (Q126):** bu chaqiruvlar omborsiz mijozda ham
/// normal ishlaydi — `409 ESHOP_NO_ROUTE_WAREHOUSE` faqat katalog va buyurtma
/// berishda chiqadi.
///
/// Xatolarni tarmoqlash: biznes qoidalari uchun **`businessRule`**, `errorCode`
/// emas — jonli serverda u hamma biznes xatosida umumiy
/// `DOC_BUSINESS_VIOLATION` bo'lib keladi (§0, Q92). Bu blokdagi
/// endpointlarning hujjatda sanab o'tilgan **o'ziga xos `409` xatosi yo'q**;
/// yagona maxsus holat — [markRead] ning `404` i.
class NotificationsApi {
  NotificationsApi(this._client);

  final ApiClient _client;

  /// [list] bir sahifada so'raydigan maksimal qator soni.
  ///
  /// Hujjatda maksimum **yozilmagan** (misolda `size=20`), shuning uchun
  /// o'ylab topilgan kattaroq chegara o'rniga `CatalogApi.maxPageSize` /
  /// `OrdersApi.maxPageSize` dagi ma'lum chegara qayta ishlatiladi: server
  /// kattasini jimgina kesib tashlasa, chaqiruvchi "sahifa to'liq keldi" deb
  /// o'ylab qatorlarni yo'qotardi.
  static const int maxPageSize = 100;

  /// FCM tokenining maksimal uzunligi (§13: `token` ≤ 512).
  static const int maxFcmTokenLength = 512;

  /// `deviceType` ning ruxsat etilgan qiymatlari.
  ///
  /// §13 ularni aynan **kichik harflarda** beradi; server katta harfni ham
  /// qabul qiladimi — yozilmagan, shuning uchun hujjatdagi yozilishdan
  /// chetga chiqilmaydi.
  static const Set<String> deviceTypes = {'android', 'ios'};

  /// Bildirishnomalar tasmasi: `GET /eshop/notifications?page=&size=` (§1).
  ///
  /// Server **eng yangisini birinchi** qaytaradi va boshqa `sort` parametri
  /// yo'q, demak javob qayta tartiblanmaydi: o'z tartibimizni qo'ysak,
  /// sahifalar ulanganda bitta qator ikki joyda paydo bo'lardi.
  ///
  /// Hujjatda `type` yoki `isRead` bo'yicha **server filtri yo'q**, shuning
  /// uchun bu metodda ham bunday argument yo'q — bo'lgan taqdirda u serverga
  /// yetib bormay, "Faqat o'qilmaganlar" to'liq ro'yxatdek ko'rinardi.
  ///
  /// Javob — `PageResponse`: qatorlar `content` ichida. Buzuq qator tashlab
  /// ketiladi, `content` ning **o'zi** massiv bo'lmasa [ApiException] — jim
  /// bo'sh tasma "bildirishnoma yo'q" bo'lib ko'rinib, shartnoma buzilishini
  /// yashirardi.
  ///
  /// Throws [ArgumentError] agar [page] manfiy yoki [size] musbat bo'lmasa:
  /// bunday so'rov serverda `400` bo'lib, ilovaning o'z xatosi mijozga
  /// serverning texnik matni bo'lib ko'rinardi.
  Future<List<AppNotification>> list({int page = 0, int size = 20}) async {
    if (page < 0) {
      throw ArgumentError.value(page, 'page', 'manfiy bo\'lmasligi kerak');
    }
    if (size <= 0) {
      throw ArgumentError.value(size, 'size', 'musbat bo\'lishi kerak');
    }

    final json = await _client.getObject('/eshop/notifications', query: {
      'page': page,
      'size': size > maxPageSize ? maxPageSize : size,
    });
    return _parseList(json['content'], AppNotification.tryParse, 'bildirishnoma');
  }

  /// Badge: `GET /eshop/notifications/unread-count` → `{ "count": 3 }` (§4).
  ///
  /// **Parametr yo'q.** Javob `PageResponse` emas, oddiy obyekt.
  ///
  /// `count` yo'q yoki butun son bo'lmasa — [ApiException], `0` emas: jim
  /// nol badge'ni o'chirib qo'yib, o'qilmagan xabarlarni mijozdan
  /// yashirardi. Manfiy qiymat ham shunday qaraladi — u serverning nosozligi,
  /// "o'qilmagan yo'q" emas.
  Future<int> unreadCount() async {
    final json = await _client.getObject('/eshop/notifications/unread-count');
    final count = json['count'];
    if (count is! num || !count.isFinite || count != count.truncate()) {
      throw ApiException.serverFault('unread-count javobida count yo\'q');
    }
    final value = count.toInt();
    if (value < 0) {
      throw ApiException.serverFault('unread-count manfiy: $value');
    }
    return value;
  }

  /// Bitta qatorni o'qilgan qilish: `POST /eshop/notifications/{id}/read`
  /// (§5). **Tana yo'q.**
  ///
  /// Amal **idempotent** (§13), shuning uchun ekran javobni kutmay qatorni
  /// darhol o'qilgan qilib ko'rsatishi mumkin va qayta bosish zarar
  /// qilmaydi.
  ///
  /// `404` — **boshqa mijozning id'si** yoki qator yo'q. Bu yerda
  /// tarjima qilinmaydi: [ApiException] o'z statusi bilan chaqiruvchiga
  /// o'tadi, chunki ekran uni "qayta urinib ko'ring" emas, ro'yxatni qayta
  /// yuklash signali sifatida o'qiydi.
  ///
  /// Javob tanasi hujjatda **ko'rsatilmagan**, shuning uchun o'qilmaydi.
  ///
  /// Throws [ArgumentError] agar [id] musbat bo'lmasa — so'rov yuborilmaydi:
  /// `0` yoki manfiy id serverda baribir `404` bo'lib, ilovaning o'z xatosi
  /// "bildirishnoma topilmadi" bo'lib ko'rinardi.
  Future<void> markRead(int id) async {
    if (id <= 0) {
      throw ArgumentError.value(id, 'id', 'musbat bo\'lishi kerak');
    }
    await _client.postJson('/eshop/notifications/$id/read');
  }

  /// Hammasini o'qilgan qilish: `POST /eshop/notifications/read-all` →
  /// `{ "updated": n }` (§6). **Parametr va tana yo'q.**
  ///
  /// `updated` **o'qilmaydi**: ekranda ko'rsatiladigan raqam emas va badge
  /// baribir [unreadCount] bilan qayta so'raladi — serverdan kelgan sonni
  /// ishlatib, mahalliy hisobni unga moslashtirsak, orada kelgan yangi
  /// bildirishnoma hisobdan tushib qolardi.
  ///
  /// Legacy `set-as-read` da bu amal har bir qator uchun alohida chaqiruv
  /// edi (§21.3).
  Future<void> markAllRead() async {
    await _client.postJson('/eshop/notifications/read-all');
  }

  /// Stories: `GET /eshop/stories` (§7).
  ///
  /// **Parametr yo'q va paging yo'q** — javob oddiy massiv. Server faqat
  /// aktiv va muddati o'tmagan stories qaytaradi, shuning uchun bu yerda
  /// `expiresAt` bo'yicha qayta filtr **qilinmaydi**: filtrni takrorlash
  /// soatlar farq qilganda to'g'ri story'ni yashirib qo'yardi.
  ///
  /// Tartiblash hujjatda **ko'rsatilmagan** → serverning tartibi saqlanadi.
  ///
  /// Bo'sh ro'yxat — normal holat (Q27): ekran stories blokini butunlay
  /// yashiradi. Massivning **o'zi** massiv bo'lmasa esa [ApiException].
  Future<List<Story>> stories() async {
    final raw = await _client.getList('/eshop/stories');
    return _parseList(raw, Story.tryParse, 'story');
  }

  /// Push tokenini ro'yxatdan o'tkazish:
  /// `POST /eshop/fcm-token/register` (§8).
  ///
  /// **Qachon chaqiriladi:** kirgandan keyin va FCM token aylanganda har safar
  /// (§13). Legacy ilova tokenni har so'rovning `fcm_token` headerida
  /// yuborardi — yangi API da u **faqat shu tanaga** tushadi (§21.2), shuning
  /// uchun [ApiClient] ga token haqida hech narsa berilmaydi.
  ///
  /// Token mijozga biriktiriladi, ya'ni chaqiruv **kirgan sessiyada**
  /// bo'lishi shart: tokensiz so'rov `401` beradi.
  ///
  /// Throws [ArgumentError] (so'rov yuborilmaydi):
  /// - [token] bo'sh — serverda `400 VALIDATION_FAILED` bo'lardi va mijozga
  ///   sababsiz texnik xato ko'rinardi;
  /// - [token] `maxFcmTokenLength` dan uzun — §13 ning aniq cheklovi;
  /// - [deviceId] bo'sh — serverda qurilmani ajratib bo'lmas edi;
  /// - [deviceType] [deviceTypes] da yo'q — noma'lum qiymat push'ni jimgina
  ///   yo'q qilardi.
  Future<void> registerFcmToken({
    required String token,
    required String deviceId,
    required String deviceType,
  }) async {
    final trimmedToken = token.trim();
    if (trimmedToken.isEmpty) {
      throw ArgumentError.value(token, 'token', 'bo\'sh bo\'lmasligi kerak');
    }
    if (trimmedToken.length > maxFcmTokenLength) {
      throw ArgumentError.value(
        trimmedToken.length,
        'token',
        'uzunligi $maxFcmTokenLength belgidan oshmasligi kerak',
      );
    }
    final trimmedDeviceId = deviceId.trim();
    if (trimmedDeviceId.isEmpty) {
      throw ArgumentError.value(deviceId, 'deviceId', 'bo\'sh bo\'lmasligi kerak');
    }
    if (!deviceTypes.contains(deviceType)) {
      throw ArgumentError.value(
        deviceType,
        'deviceType',
        'faqat ${deviceTypes.join(" / ")}',
      );
    }

    await _client.postJson('/eshop/fcm-token/register', body: {
      'token': trimmedToken,
      'deviceId': trimmedDeviceId,
      'deviceType': deviceType,
    });
  }

  /// Push tokenini olib tashlash: `POST /eshop/fcm-token/remove` (§9).
  ///
  /// **Qachon chaqiriladi:** chiqishda, `POST /eshop/auth/logout` dan
  /// **oldin** (§4.4): `logout` sessiyani tugatadi va undan keyin bu so'rov
  /// ketmaydi. Tokenni o'chirmasdan chiqish eng og'ir oqibatni beradi — o'sha
  /// qurilmaga boshqa mijoz kirgandan keyin ham eski mijozning push'lari
  /// tushib turardi.
  ///
  /// Chaqiruvchi xatoni **yutishi** kerak: §21.3 ning qoidasi bo'yicha
  /// mahalliy sessiya javob qanday bo'lishidan qat'i nazar tozalanadi, ya'ni
  /// bu so'rovning muvaffaqiyatsizligi chiqishni to'xtatmaydi.
  ///
  /// Throws [ArgumentError] agar [token] bo'sh bo'lsa. Uzunlik bu yerda
  /// **tekshirilmaydi**: §13 `≤ 512` cheklovini faqat `register` uchun
  /// beradi va o'chirishda uni o'ylab qo'shish allaqachon ro'yxatdan
  /// o'tgan tokenni o'chirishga to'sqinlik qilardi.
  Future<void> removeFcmToken(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(token, 'token', 'bo\'sh bo\'lmasligi kerak');
    }
    await _client.postJson('/eshop/fcm-token/remove', body: {'token': trimmed});
  }

  /// JSON massivni modellarga aylantiradi; [tryParse] `null` qaytargan
  /// element tashlab ketiladi.
  ///
  /// Bitta buzuq element butun ro'yxatni yo'qotmasligi kerak: serverdan
  /// kelgan bitta nuqson bilan mijoz bo'sh ekran emas, faqat o'sha qatorsiz
  /// ro'yxat ko'radi.
  ///
  /// Massivning **o'zi** yo'q yoki boshqa turda bo'lsa — bu shartnoma
  /// buzilishi, element nuqsoni emas (`DashboardApi` dagi qoida).
  List<T> _parseList<T>(
    Object? raw,
    T? Function(Object? entry) tryParse,
    String what,
  ) {
    if (raw is! List) {
      throw ApiException.serverFault('$what ro\'yxati massiv emas');
    }
    final items = <T>[];
    for (final entry in raw) {
      // Sabab logga yozilmaydi: javob 2xx, tanasida esa mijozga atalgan
      // xabar turibdi.
      final item = tryParse(entry);
      if (item != null) items.add(item);
    }
    return items;
  }
}
