import '../core/parsing.dart';

/// `EndCustomerOutDTO` (§20.3) — dilerning **o'z** oxirgi mijozi (legacy
/// «mijoz» / `dic_mijoz`): klinikaning bemori, salonning mijozi, dorixonaning
/// xaridori.
///
/// Oxirgi mijoz **aynan bitta** mijozga (chaqiruvchiga) tegishli: u kontragent
/// emas va bizda qarzi yo'q. Boshqa mijozning id'si `403` emas, **`404`**
/// beradi (§20.3).
///
/// **Bu model 1-bosqichniki** (dilerning ro'yxati). Oxirgi mijozning **o'z
/// ilovasi** — 5-bosqich va u **qurilmagan** (Q135, N5): shuning uchun bu
/// modelda vaqtinchalik kirish kodi, QR yoki parol maydoni **yo'q** va
/// qo'shilmaydi ham — legacy `mijoz-qr` va `psw: "1"` ning serverda ekvivalenti
/// umuman mavjud emas (`docs/ESHOP_API_CUSTOMERS.md` §0, §9).
///
/// Buzuq maydon exception tashlamaydi: bitta nuqson butun mijozlar ro'yxatini
/// bo'shatib qo'ymasligi kerak.
class EndCustomer {
  const EndCustomer({
    required this.id,
    required this.name,
    required this.status,
    this.customerId,
    this.customerName,
    this.phone,
    this.email,
    this.address,
    this.latitude,
    this.longitude,
    this.attributes,
    this.notes,
    this.consentAt,
    this.source,
    this.insertAt,
    this.updatedAt,
    this.insertUserId,
    this.lastUpdateUserId,
    this.insertCustomerId,
  });

  /// Detal, `PUT`, `activate` / `deactivate` uchun kalit.
  final int id;

  /// Majburiy maydon (§20.3). Anonimlashtirilgan qatorda `Anonymized #<id>`.
  final String name;

  /// `ACTIVE` / `INACTIVE` / `ANONYMIZED`.
  ///
  /// Xom satr sifatida saqlanadi: server yangi status qo'shsa ilova yiqilmaydi
  /// — faqat [isActive] va [isAnonymized] ikkisi ham `false` bo'ladi. Buzuq /
  /// yo'q qiymat ham shu holatga tushadi.
  final String status;

  /// Egasi — har doim chaqiruvchining o'zi: `POST` da tanadagi `customerId`
  /// e'tiborsiz qoldiriladi (§20.3). Ekranda ko'rsatilmaydi.
  final int? customerId;

  final String? customerName;

  /// **Faqat raqamlar, mamlakat kodi bilan** (`998901234567`) — server shunday
  /// saqlaydi. Ekranda formatlab ko'rsatiladi (`+998 90 123 45 67`).
  /// Anonimlashtirilgan qatorda `null`.
  final String? phone;

  final String? email;

  /// Keyingi bosqichlarning yetkazish manzili (§20.3); bugun faqat saqlanadi.
  final String? address;

  /// [longitude] bilan **juft**: serverda ikkalasi yoki hech qaysi (§20.3).
  final double? latitude;

  final double? longitude;

  /// Erkin biznes maydonlari. **Tibbiy ma'lumot hech qachon emas** (§20.3).
  ///
  /// Sxemasi hujjatda yo'q (misolda faqat `birthYear`), shuning uchun xom
  /// `Map` bo'lib qoladi va ekranda talqin qilinmaydi.
  final Map<String, Object?>? attributes;

  final String? notes;

  /// Shaxsiy ma'lumotni qayta ishlashga rozilik berilgan vaqt. Formada
  /// checkbox bosilgan payt yuboriladi (§20.3).
  final DateTime? consentAt;

  /// `ESHOP` (ilovada yaratilgan) yoki `STAFF` (xodim shu mijoz uchun
  /// yaratgan). **Ilova ikkalasini ham ko'rsatadi** (§20.3).
  final String? source;

  final DateTime? insertAt;
  final DateTime? updatedAt;

  /// ERP xodimining id'si; ilova ishlatmaydi (misolda `null`).
  final int? insertUserId;
  final int? lastUpdateUserId;
  final int? insertCustomerId;

  /// §20.3 sanab o'tgan statuslar.
  static const String statusActive = 'ACTIVE';
  static const String statusInactive = 'INACTIVE';
  static const String statusAnonymized = 'ANONYMIZED';

  /// `status` filtri sifatida yuborilishi mumkin bo'lgan qiymatlar (§20.3).
  static const Set<String> statuses = {
    statusActive,
    statusInactive,
    statusAnonymized,
  };

  /// Qator faol: `status == "ACTIVE"`.
  ///
  /// Shartnomada «faol» boshqa hech qanday maydon bilan belgilanmaydi — na
  /// bayroq, na sana: `POST /{id}/activate` aynan `status` ni `ACTIVE` ga,
  /// `deactivate` esa `INACTIVE` ga o'tkazadi (§20.3). Shuning uchun bu
  /// getter faqat `status` ga tayanadi.
  bool get isActive => status == statusActive;

  /// Qator ERP da anonimlashtirilgan: **o'qish uchun ochiq, o'zgartirish
  /// mumkin emas** (§20.3).
  ///
  /// Anonimlashtirish — ilovada emas, **xodimning ERP dagi amali**; bunday
  /// qatorning ismi `Anonymized #<id>`, kontakt maydonlari `null`.
  bool get isAnonymized => status == statusAnonymized;

  /// Tahrir / aktivlashtirish tugmalari chiziladimi.
  ///
  /// [isActive] ning teskarisi **emas**: `INACTIVE` qator tahrirlanadi va
  /// qayta aktivlashtiriladi, `ANONYMIZED` esa ikkalasida ham
  /// `409 END_CUSTOMER_ANONYMIZED` beradi — tugmani ko'rsatib, mijozni
  /// ishlamaydigan amalga olib borishdan ko'ra uni umuman chizmaslik aniqroq.
  bool get isEditable => !isAnonymized;

  factory EndCustomer.fromJson(Map<String, dynamic> json) {
    final rawAttributes = json['attributes'];

    return EndCustomer(
      id: parseIntField(json['id']) ?? 0,
      name: parseNonBlank(json['name']) ?? '',
      status: parseNonBlank(json['status']) ?? '',
      customerId: parseIntField(json['customerId']),
      customerName: parseNonBlank(json['customerName']),
      phone: parseNonBlank(json['phone']),
      email: parseNonBlank(json['email']),
      address: parseNonBlank(json['address']),
      // `parseMoney` — fayldagi yagona "cheksiz bo'lmagan double" o'quvchisi:
      // `NaN` / `Infinity` xaritaga tushib qolmasligi uchun koordinatalar ham
      // shu bilan o'qiladi.
      latitude: parseMoney(json['latitude']),
      longitude: parseMoney(json['longitude']),
      attributes: rawAttributes is Map<String, dynamic> ? rawAttributes : null,
      notes: parseNonBlank(json['notes']),
      consentAt: parseServerDateTime(parseString(json['consentAt'])),
      source: parseNonBlank(json['source']),
      insertAt: parseServerDateTime(parseString(json['insertAt'])),
      updatedAt: parseServerDateTime(parseString(json['updatedAt'])),
      insertUserId: parseIntField(json['insertUserId']),
      lastUpdateUserId: parseIntField(json['lastUpdateUserId']),
      insertCustomerId: parseIntField(json['insertCustomerId']),
    );
  }

  /// Ro'yxat uchun: qatorni o'qiydi, o'qib bo'lmasa `null` (exception yo'q).
  ///
  /// "O'qib bo'lmadi" ataylab tor: element JSON obyekt emas, yoki `id` yo'q /
  /// musbat butun son emas. Boshqa maydonlar yo'q bo'lsa qator baribir
  /// qaytariladi — idsiz qator esa na detalga, na tahrirga, na
  /// `activate` / `deactivate` ga yaramaydi va ro'yxatda faqat chalg'itardi.
  static EndCustomer? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['id']);
    if (id == null || id <= 0) return null;
    return EndCustomer.fromJson(raw);
  }
}
