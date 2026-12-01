import '../core/parsing.dart';

/// 2^53 - 1: double aniq ifodalay oladigan eng katta butun son.
const int _maxSafeId = 9007199254740991;

/// `EshopTokenResponse` — login, SMS tasdiqlash va refresh javobi.
class TokenResponse {
  const TokenResponse({
    required this.accessToken,
    required this.refreshToken,
    required this.accessExpiresInMinutes,
    this.refreshExpiresAt,
    this.customerId,
    this.customerName,
  });

  final String accessToken;
  final String refreshToken;

  /// Kompaniya sozlamasi; hard-code qilinmaydi (default 15).
  final int accessExpiresInMinutes;

  final DateTime? refreshExpiresAt;
  final int? customerId;
  final String? customerName;

  /// Token juftligi ishlatishga yaroqlimi.
  ///
  /// Server 200 qaytarib, tanasi buzuq bo'lishi mumkin: `fromJson` bunday holda
  /// bo'sh satr beradi. Bo'sh tokenni saqlash mavjud sessiyani jimgina o'chiradi,
  /// shuning uchun chaqiruvchi avval shuni tekshiradi.
  bool get isUsable => accessToken.isNotEmpty && refreshToken.isNotEmpty;

  factory TokenResponse.fromJson(Map<String, dynamic> json) {
    // `as num?` noto'g'ri turda exception tashlaydi, `Infinity.toInt()` ham
    // (jsonDecode `1e999` ni Infinity qiladi) — shuning uchun tur va
    // chekliligi avval tekshiriladi.
    final minutes = json['accessExpiresInMinutes'];
    final id = json['customerId'];

    return TokenResponse(
      accessToken: parseString(json['accessToken']) ?? '',
      refreshToken: parseString(json['refreshToken']) ?? '',
      accessExpiresInMinutes: minutes is num && minutes.isFinite ? minutes.toInt() : 15,
      refreshExpiresAt: parseServerDateTime(parseString(json['refreshExpiresAt'])),
      // Faqat butun va "xavfsiz" son: `1.5` jimgina `1` bo'lmasin, `1e300`
      // int64 maksimumiga aylanmasin.
      customerId: id is num && id.isFinite && id > 0 && id <= _maxSafeId && id == id.truncate()
          ? id.toInt()
          : null,
      customerName: parseString(json['customerName']),
    );
  }
}
