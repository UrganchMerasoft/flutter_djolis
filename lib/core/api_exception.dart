import 'dart:convert';

/// Serverning xato javobi (RFC 7807 Problem JSON).
///
/// [message] — foydalanuvchiga ko'rsatiladigan, lokalizatsiya qilingan matn.
/// U faqat serverning `message` maydonidan olinadi; yo'q yoki bo'sh bo'lsa
/// status bo'yicha umumiy matn ishlatiladi, `detail` hech qachon o'rniga
/// qo'yilmaydi.
/// [businessRule] — barqaror kod; ekranlar shunga qarab shoxlanadi.
/// [extra] — endpointga xos qo'shimcha maydonlar (`creditLimit`, `minVersion`, …).
class ApiException implements Exception {
  ApiException({
    required this.status,
    required this.message,
    this.errorCode,
    this.businessRule,
    this.detail,
    this.violations = const [],
    this.extra = const {},
  });

  final int status;
  final String message;
  final String? errorCode;
  final String? businessRule;

  /// Texnik matn — faqat log uchun, foydalanuvchiga ko'rsatilmaydi va
  /// [message] ning zahirasi sifatida ham ishlatilmaydi.
  final String? detail;

  /// Xato bo'lgan forma maydonlari nomlari.
  ///
  /// Faqat nomlar: `violations[].message` framework matni (ingliz yoki rus)
  /// bo'lgani uchun foydalanuvchiga ko'rsatilmaydi. Nomlar takrorlanmaydi,
  /// bo'sh nomlar tashlanadi.
  ///
  /// Spring ichma-ich yo'llarni ham beradi (masalan `items[0].quantity`),
  /// shuning uchun maydonni belgilashda buni hisobga olish kerak.
  final List<String> violations;

  final Map<String, dynamic> extra;

  bool get isValidation => errorCode == 'VALIDATION_FAILED';
  bool get isEshopDisabled => errorCode == 'ESHOP_DISABLED';

  /// `401 ESHOP_SESSION_ENDED` (N15, 2026-11-26): ofis parolni o'zgartirgan,
  /// o'chirgan yoki sessiyalarni yopgan. Oqim oddiy `401` niki: refresh ham rad
  /// etiladi va login ekrani ochiladi; farqi — [message] o'sha ekranda chiqadi.
  bool get isSessionEnded => errorCode == 'ESHOP_SESSION_ENDED';

  /// `400 ESHOP_UNKNOWN_TENANT` (N17, 2026-11-26): `X-Tenant-ID` dagi kod
  /// hech bir kompaniyaga tegishli emas — ilova build'i yoki QR xatosi,
  /// mijozniki emas. Qayta urinish yordam bermaydi. Do'koni o'chirilgan
  /// haqiqiy kompaniya esa avvalgidek [isEshopDisabled] (`403`).
  bool get isUnknownTenant => errorCode == 'ESHOP_UNKNOWN_TENANT';
  bool get isAppVersionUnsupported => errorCode == 'APP_VERSION_UNSUPPORTED';
  bool get isRateLimited => errorCode == 'RATE_LIMITED' || status == 429;

  /// Mijozga ombor biriktirilmagan: katalog va buyurtma ishlamaydi, qolgan
  /// ekranlar ishlaydi (Q126).
  ///
  /// **`errorCode` emas, `businessRule` tekshiriladi.** Jonli serverda bu
  /// javob `errorCode: "DOC_BUSINESS_VIOLATION"` bilan keladi va aniq sabab
  /// faqat `businessRule` da turadi; `errorCode` ga qarab shoxlansak, mijoz
  /// "ombor biriktirilmagan" o'rniga umumiy xatoni ko'radi va bu bo'sh
  /// katalogdan farq qilmay qoladi.
  bool get isNoRouteWarehouse => businessRule == 'ESHOP_NO_ROUTE_WAREHOUSE';

  /// Endpoint hali deploy qilinmagan: kodsiz, biznes qoidasiz oddiy `404`
  /// (framework javobi). Kodli `404` (masalan [isPromotionNotAvailable])
  /// bundan farq qiladi.
  bool get isEndpointMissing =>
      status == 404 && errorCode == null && businessRule == null;

  /// `404 ESHOP_PROMOTION_NOT_AVAILABLE`: aksiya kartochkasi ochilmaydi
  /// (tugagan, to'xtatilgan, mijoz uchun emas). Kartochka tashlanadi, ro'yxat
  /// qayta yuklanadi.
  bool get isPromotionNotAvailable =>
      errorCode == 'ESHOP_PROMOTION_NOT_AVAILABLE';

  /// `409` — `promotionId` bilan `evaluate` yoki buyurtma: aksiya tugagan yoki
  /// mijoz uchun emas. Sabab `businessRule` da (`errorCode` umumiy).
  bool get isPromotionGone =>
      businessRule == 'ESHOP_PROMOTION_ENDED' ||
      businessRule == 'ESHOP_PROMOTION_NOT_FOR_CUSTOMER';

  static const Set<String> _known = {
    'status', 'message', 'errorCode', 'businessRule', 'detail',
    'violations', 'type', 'title', 'instance', 'module', 'timestamp', 'traceId',
  };

  /// Server (yoki yo'l) nosozligi: foydalanuvchiga umumiy "server vaqtincha javob
  /// bermayapti" matni, sabab esa faqat [detail] da (log uchun).
  ///
  /// Javob 2xx bo'lsa-yu, tanasi kutilganday bo'lmasa, yoki transport yiqilsa
  /// ishlatiladi. [detail] ga server tanasi emas, faqat o'z tavsifingiz yoziladi.
  factory ApiException.serverFault(String detail) =>
      ApiException(status: 503, message: _fallbackMessage(503), detail: detail);

  /// [keepDetail] `false` bo'lsa serverning texnik `detail` matni tashlanadi:
  /// `/eshop/auth/**` javoblarida u kiritilgan ma'lumotni (parol, telefon)
  /// aks-sado qilishi mumkin, istisno esa `debugPrint('$e')` bilan logga tushadi.
  /// `message`, `errorCode` va `extra` saqlanadi.
  factory ApiException.fromResponse(int status, String body, {bool keepDetail = true}) {
    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {
      json = null;
    }

    if (json == null) {
      return ApiException(status: status, message: _fallbackMessage(status));
    }

    final violations = <String>[];
    final rawViolations = json['violations'];
    if (rawViolations is List) {
      for (final v in rawViolations) {
        final field = v is Map ? _str(v['field']) : null;
        if (field != null && field.trim().isNotEmpty && !violations.contains(field)) {
          violations.add(field);
        }
      }
    }

    final extra = <String, dynamic>{
      for (final e in json.entries)
        if (!_known.contains(e.key)) e.key: e.value,
    };

    final message = _str(json['message'])?.trim();
    final detail = _str(json['detail'])?.trim();

    return ApiException(
      status: status,
      message: (message != null && message.isNotEmpty)
          ? message
          : _fallbackMessage(status),
      errorCode: _str(json['errorCode']),
      businessRule: _str(json['businessRule']),
      detail: keepDetail ? detail : null,
      violations: violations,
      extra: extra,
    );
  }

  /// Noto'g'ri turdagi maydon yo'q deb hisoblanadi: xato yo'lida istisno
  /// tashlanmasligi kerak, aks holda asl server xatosi yo'qoladi.
  static String? _str(Object? v) => v is String ? v : null;

  static String _fallbackMessage(int status) {
    if (status >= 500) return 'Server vaqtincha javob bermayapti';
    if (status == 404) return 'Topilmadi';
    return 'So\'rovni bajarib bo\'lmadi';
  }

  @override
  String toString() =>
      'ApiException($status, errorCode: $errorCode, businessRule: $businessRule, '
      'message: $message, violations: $violations, detail: $detail)';
}

/// Refresh ham yiqildi — foydalanuvchi qaytadan kirishi kerak.
class SessionExpired implements Exception {
  const SessionExpired();
  @override
  String toString() => 'SessionExpired';
}
