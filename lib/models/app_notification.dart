import '../core/parsing.dart';

/// `GET /eshop/notifications` tasmasining bitta qatori
/// (`ESHOP_API_NOTIFICATIONS.md` §1).
///
/// Qator **push'dan mustaqil** saqlanadi: push tokeni bo'lmagan mijozda ham
/// yoziladi, faqat push yuborilmaydi (§13). Shuning uchun ekran tasmani har
/// doim ko'rsatadi va push kelishini kutmaydi.
///
/// **Hujjat bu qatorning maydonlari uchun null bo'lishini yozmagan** —
/// kalitlar shunchaki sanab o'tilgan. Shu sababli [id], [type], [isRead] va
/// [insertAt] dan boshqa hamma maydon nullable o'qiladi: yo'q maydonni bo'sh
/// satr yoki `0` qilib fabrikatsiya qilish ekranda haqiqiy qiymatdan farq
/// qilmay qolardi.
///
/// Parse hech qachon exception tashlamaydi: bitta buzuq qator butun tasmani
/// yo'qotmasligi kerak.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.isRead,
    this.title,
    this.body,
    this.imageUrl,
    this.mediaUrl,
    this.mediaType,
    this.referenceType,
    this.referenceId,
    this.insertAt,
    this.readAt,
  });

  /// Qator id'si — `POST /eshop/notifications/{id}/read` ning kaliti.
  final int id;

  /// **Xom satr** sifatida saqlanadi (§13: "Map an unknown future `type` to a
  /// generic message, never crash").
  ///
  /// Enum qilinmaydi: server yangi tur qo'shsa, enum parse'i qatorni butunlay
  /// yo'qotardi yoki ilovani yiqitardi. Ma'lum qiymatlar [knownTypes] da,
  /// tekshirish esa [isKnownType] orqali ketadi.
  final String type;

  /// Serverning o'qilgan bayrog'i.
  ///
  /// Maydon yo'q yoki bool bo'lmasa `false` — ya'ni **o'qilmagan**. Teskarisi
  /// (`true` default) qatorni jimgina o'qilgan qilib ko'rsatib, mijozdan
  /// yashirib qo'yardi; "o'qilmagan" eng yomoni — ortiqcha badge, u darrov
  /// sezildi va ma'lumot yo'qotmaydi.
  final bool isRead;

  /// `BROADCAST` da sarlavhasiz xabar yuborilmaydi (Q81); boshqa turlar uchun
  /// kafolat yo'q.
  final String? title;

  /// `BROADCAST` da **ataylab** `null` bo'lishi mumkin — "faqat sarlavha"
  /// (§13).
  final String? body;

  /// `BROADCAST` ning rasmi; boshqa turlarda deyarli har doim `null`.
  ///
  /// Absolyut `https` S3 havolasi **yoki** server-relative `/files/...`
  /// bo'lishi mumkin (Q79) — nisbiysiga base URL prefiksini qo'yish ekranning
  /// ishi, bu yerda satr o'zgartirilmaydi.
  final String? imageUrl;

  /// Video / media havolasi.
  ///
  /// **Bugun hech qachon to'ldirilmaydi** (N12, Q78): maydon qatorda bor, lekin
  /// uni to'ldiradigan ofis vositasi qurilmagan. Q78 ning qarori — pleyerni
  /// saqlab qolish, shuning uchun maydon o'qiladi va [hasMedia] bilan
  /// tekshiriladi; u paydo bo'lganda ilovada hech narsa o'zgarmaydi.
  final String? mediaUrl;

  /// [mediaUrl] ning jufti. **Qiymatlari hujjatda sanab o'tilmagan**
  /// (stories'dagi `IMAGE` / `VIDEO` shu yerga ko'chirilmaydi — bu o'ylab
  /// topish bo'lardi), shuning uchun faqat ko'rsatish uchun o'qiladi va
  /// shoxlanish [hasMedia] bo'yicha ketadi.
  final String? mediaType;

  /// Navigatsiya kaliti: `SALES_ORDER` / `DEBT_PAYMENT` / `BROADCAST` /
  /// `CASH_COLLECTION_REQUEST` (§13, §11.6).
  final String? referenceType;

  /// Ko'rsatilgan hujjatning id'si. `DEBT_PAYMENT` da **ataylab yo'q** (§13),
  /// shuning uchun `0` ga tushirilmaydi: `0` bilan buyurtma ekraniga o'tish
  /// `404` bo'lardi.
  final int? referenceId;

  /// Qator yaratilgan vaqt — Toshkent devor-soati freymida
  /// (`lib/core/parsing.dart`).
  ///
  /// Q123: buyurtmada vaqt belgisi yo'q, shuning uchun `ORDER_CREATED` uchun
  /// bu maydon **yagona vaqt manbai**.
  final DateTime? insertAt;

  /// O'qilgan vaqti; o'qilmagan qatorda `null`.
  final DateTime? readAt;

  /// Hujjat sanab o'tgan `type` qiymatlari (§13).
  ///
  /// **Bu ro'yxat "uchraydi" degani emas** (§2): `ORDER_RETURNED` hech qachon
  /// yuborilmaydi va hisob-fakturadan kelgan status o'zgarishlari umuman
  /// qator yaratmaydi (N14, Q77). Ro'yxat faqat "ilova taniydigan qiymatlar"
  /// ni bildiradi.
  static const Set<String> knownTypes = {
    'ORDER_CREATED',
    'ORDER_ACCEPTED',
    'ORDER_PROCESSING',
    'ORDER_SHIPPED',
    'ORDER_DELIVERED',
    'ORDER_COMPLETED',
    'ORDER_CANCELLED',
    'ORDER_RETURNED',
    'PAYMENT_RECEIVED',
    'GENERAL',
    'BROADCAST',
  };

  /// Ilova bu turni taniydimi. `false` bo'lsa ekran **generic** xabar
  /// ko'rsatadi (§13), qatorni yashirmaydi.
  bool get isKnownType => knownTypes.contains(type);

  /// Ofis yuborgan e'lon (§13, legacy `tezol_all_notif`).
  ///
  /// Faqat shu turda `imageUrl` to'ldiriladi va faqat shu turning matni
  /// mijozning **preferred language** ida keladi (Q81) — qolgan `ORDER_*`
  /// qatorlari qat'iy o'zbekcha.
  bool get isBroadcast => type == 'BROADCAST';

  /// Qatorda o'ynatiladigan media bor (N12 pleyeri uchun yagona shart).
  ///
  /// [mediaType] tekshirilmaydi: uning qiymatlari hujjatda sanalmagan, demak
  /// ularga tayanish mavjud bo'lmagan shartnomani o'ylab topish bo'lardi.
  bool get hasMedia => mediaUrl != null;

  /// Bosilganda buyurtma detali ochiladi (§13).
  ///
  /// [referenceId] ham tekshiriladi: idsiz `SALES_ORDER` qatori ekranni
  /// `404` ga olib borardi.
  bool get opensOrder => referenceType == 'SALES_ORDER' && referenceId != null;

  /// Bosilganda qarz / to'lovlar ekrani ochiladi. **Id yo'q** (§13) —
  /// shuning uchun bu yerda [referenceId] tekshirilmaydi.
  bool get opensDebt => referenceType == 'DEBT_PAYMENT';

  /// Bosilganda kassa yig'ish so'rovlari ro'yxati ochiladi (§11.6).
  bool get opensCashCollection =>
      referenceType == 'CASH_COLLECTION_REQUEST';

  /// Bosilganda konsignatsiya yetkazmasining detali ochiladi (§23,
  /// 2026-11-09). `type = CONSIGNMENT_FILL_UP` qatorining `referenceType` i.
  ///
  /// [referenceId] ham tekshiriladi: idsiz qator ekranni `404` ga olib
  /// borardi ([opensOrder] dagi qoida).
  bool get opensConsignment =>
      referenceType == 'TRANSFER' && referenceId != null;

  /// Bosilganda **oddiy detal** ko'rinishi ochiladi: `title`, `imageUrl`,
  /// `body`, `insertAt`. Yuklab olinadigan boshqa narsa yo'q — broadcast
  /// uchun alohida endpoint mavjud emas (§13).
  bool get opensBroadcast => referenceType == 'BROADCAST';

  /// Qator umuman bosiladimi.
  ///
  /// Noma'lum yoki `null` [referenceType] da `false`: mavjud bo'lmagan
  /// ekranga yo'naltirishdan ko'ra qatorni bosilmaydigan qilib qo'yish aniq.
  bool get isTappable =>
      opensOrder ||
      opensDebt ||
      opensCashCollection ||
      opensBroadcast ||
      opensConsignment;

  factory AppNotification.fromJson(Map<String, dynamic> json) =>
      AppNotification(
        id: parseIntField(json['id']) ?? 0,
        type: parseNonBlank(json['type']) ?? '',
        isRead: parseFlag(json['isRead']),
        title: parseNonBlank(json['title']),
        body: parseNonBlank(json['body']),
        imageUrl: parseNonBlank(json['imageUrl']),
        mediaUrl: parseNonBlank(json['mediaUrl']),
        mediaType: parseNonBlank(json['mediaType']),
        referenceType: parseNonBlank(json['referenceType']),
        referenceId: parseIntField(json['referenceId']),
        insertAt: parseServerDateTime(parseString(json['insertAt'])),
        readAt: parseServerDateTime(parseString(json['readAt'])),
      );

  /// Ro'yxat uchun: qatorni o'qiydi, o'qib bo'lmasa `null` (exception yo'q).
  ///
  /// "O'qib bo'lmadi" ataylab tor: element JSON obyekt emas, yoki `id` yo'q /
  /// musbat butun son emas. Idsiz qatorni ko'rsatib bo'lmaydi — uni o'qilgan
  /// qilish (`POST /eshop/notifications/{id}/read`) mumkin emas va badge
  /// hech qachon kamaymasdi. Boshqa maydonlar yo'q bo'lsa qator baribir
  /// qaytariladi: server yuborgan xabarni mijozdan yashirgandan ko'ra uni
  /// bo'sh sarlavha bilan ko'rsatmaslik (ekran qarori) arzonroq.
  static AppNotification? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['id']);
    if (id == null || id <= 0) return null;
    return AppNotification.fromJson(raw);
  }
}
