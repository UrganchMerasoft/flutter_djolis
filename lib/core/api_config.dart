/// Server manzili va tenant tanlash.
class ApiConfig {
  const ApiConfig._();

  static const String baseUrl = 'https://api.inwens.djolis.com';

  /// `+998` mijozlari uchun kompaniya.
  static const String tenantUz = 'djolis';

  /// Dubai — faqat UZ cutover (egasi qarori 2026-12-01); `dubai` tenanti
  /// tasdiqlansa alohida build'da (BACKEND_QUESTIONS Q2).
  static const String tenantDubai = '';

  static const Duration defaultTimeout = Duration(seconds: 25);

  /// `/eshop/products/all` va printlar uchun.
  static const Duration longTimeout = Duration(seconds: 40);
}

/// Telefonni `+<raqamlar>` ko'rinishiga keltiradi.
///
/// Server rate-limit kalitini telefon yozilishiga qarab hisoblaydi, shuning
/// uchun hamma joyda aynan shu ko'rinish yuboriladi. Raqamlar `00` bilan
/// boshlansa, bu xalqaro prefiks: `00998…` — `+998…` bilan bir xil.
///
/// Bu kanonlashtiruvchi, tekshiruvchi emas: raqam bo'lmagan hamma belgini
/// tashlaydi, shuning uchun `+99890123456a7` ham `+998901234567` bo'lib
/// qoladi. Foydalanuvchi kiritganini tekshirish login ekranining ishi.
String normalizePhone(String raw) {
  var digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('00')) digits = digits.substring(2);
  if (digits.isEmpty) return '';
  return '+$digits';
}

/// Telefon prefiksiga qarab `X-Tenant-ID`. Qo'llab-quvvatlanmasa `null`.
///
/// Uzunlik ham tekshiriladi (mamlakat kodi + aniq 9 raqam): operator kodi
/// `99` bilan boshlanadigan mahalliy raqam (`99 812 34 56`) uzunligi
/// tekshirilmasa `+998…` deb o'qilib, boshqa abonentning raqamiga aylanib
/// qolardi.
String? tenantForPhone(String raw) {
  final phone = normalizePhone(raw);
  if (RegExp(r'^\+998\d{9}$').hasMatch(phone)) return ApiConfig.tenantUz;
  if (RegExp(r'^\+971\d{9}$').hasMatch(phone)) {
    return ApiConfig.tenantDubai.isEmpty ? null : ApiConfig.tenantDubai;
  }
  return null;
}
