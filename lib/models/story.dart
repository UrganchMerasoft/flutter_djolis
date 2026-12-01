import '../core/parsing.dart';

/// `GET /eshop/stories` elementi (`ESHOP_API_NOTIFICATIONS.md` §7, §14).
///
/// **Bitta story — bitta obyekt.** Shartnomada slayd / sahifa ichki ro'yxati
/// **yo'q**: javob tekis massiv (`[{ id, caption, mediaType, mediaUrl,
/// thumbnailUrl, durationSeconds, expiresAt }]`). Shuning uchun bu yerda
/// "slide" klassi ham yaratilmaydi — u mavjud bo'lmagan shartnomani o'ylab
/// topish bo'lardi; ekran ro'yxatning o'zini ketma-ket ko'rsatadi.
///
/// Legacy `getall → d.news[]` (dashboard rasm karuseli) **aynan shu bilan
/// almashtirilgan**: news endpointi qurilmaydi (Q143, Q90.9, §14).
///
/// Parse hech qachon exception tashlamaydi.
class Story {
  const Story({
    required this.id,
    this.caption,
    this.mediaType,
    this.mediaUrl,
    this.thumbnailUrl,
    this.durationSeconds,
    this.expiresAt,
  });

  final int id;

  /// Sarlavha / izoh. Hujjat uning majburiyligini aytmagan — nullable.
  final String? caption;

  /// `IMAGE` yoki `VIDEO` (§14) — hujjat faqat shu ikkitasini sanaydi.
  ///
  /// Xom satr sifatida saqlanadi: server uchinchi qiymat qo'shsa story
  /// ro'yxatdan tushib ketmasligi kerak, [isImage] va [isVideo] ikkisi ham
  /// `false` bo'lib qoladi.
  final String? mediaType;

  /// Ko'rsatiladigan fayl. Absolyut `https` yoki server-relative `/files/...`
  /// (Q79) — prefiks qo'yish ekranning ishi.
  final String? mediaUrl;

  /// Ro'yxatdagi doirachaning rasmi; `VIDEO` uchun ayniqsa kerak.
  final String? thumbnailUrl;

  /// Bitta story ekranda qancha turishi.
  ///
  /// Maydon yo'q bo'lsa `null` bo'lib qoladi va **`0` ga tushirilmaydi**:
  /// `0` soniyalik story ko'z ochib yumguncha o'tib ketardi. `null` da ekran
  /// o'z defaultini qo'yadi.
  final int? durationSeconds;

  /// Amal qilish muddati — Toshkent devor-soati freymida.
  ///
  /// Server **faqat aktiv va muddati o'tmagan** stories qaytaradi (§14),
  /// shuning uchun ilova bu maydon bo'yicha **qayta filtrlamaydi**: filtrni
  /// takrorlash server bilan ilova soatlari farq qilganda to'g'ri story'ni
  /// yashirib qo'yardi. Maydon faqat "qolgan vaqt" ni ko'rsatish uchun.
  final DateTime? expiresAt;

  bool get isImage => mediaType == 'IMAGE';

  bool get isVideo => mediaType == 'VIDEO';

  /// Ko'rsatish uchun fayl bor.
  ///
  /// [mediaType] tekshirilmaydi: noma'lum tur bilan ham havolani ochib
  /// ko'rsatish mumkin, lekin havolasiz story'ni ko'rsatib bo'lmaydi.
  bool get isDisplayable => mediaUrl != null;

  factory Story.fromJson(Map<String, dynamic> json) => Story(
        id: parseIntField(json['id']) ?? 0,
        caption: parseNonBlank(json['caption']),
        mediaType: parseNonBlank(json['mediaType']),
        mediaUrl: parseNonBlank(json['mediaUrl']),
        thumbnailUrl: parseNonBlank(json['thumbnailUrl']),
        durationSeconds: parseIntField(json['durationSeconds']),
        expiresAt: parseServerDateTime(parseString(json['expiresAt'])),
      );

  /// Ro'yxat uchun: o'qib bo'lmasa `null` (exception yo'q).
  ///
  /// Tashlab ketish sharti ikkita: element obyekt emas, yoki `id` musbat
  /// butun son emas. `mediaUrl` yo'qligi **tashlash sababi emas** — ekran
  /// [isDisplayable] bo'yicha o'zi hal qiladi va shunda "nechta story bor"
  /// hisobi server bilan bir xil qoladi.
  static Story? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['id']);
    if (id == null || id <= 0) return null;
    return Story.fromJson(raw);
  }
}
