import 'package:flutter/foundation.dart';

/// Maxfiy ma'lumotlarni logdan va ekrandan olib tashlash uchun yordamchilar.
///
/// Qoida: karta raqami, token va server manzili hech qachon logga ham,
/// SnackBar/Dialog ga ham tushmasligi kerak.

// Bearer token — faqat tokenning o'zi kesiladi, "Bearer" so'zi qoladi.
final RegExp _bearerRe = RegExp(r'(Bearer\s+)[A-Za-z0-9\-._~+/=]+');

// To'liq URL (sxema bilan).
final RegExp _schemeUrlRe = RegExp(r'https?://\S+');

// Sxemasiz host:port yoki IP — ClientException/SocketException matnlarida uchraydi.
final RegExp _bareIpRe =
    RegExp(r'\b(?:\d{1,3}\.){3}\d{1,3}(?::\d+)?(?:/[^\s,;"\)]*)?');

// Karta raqami: 16–19 raqam, orasida probel yoki chiziqcha bo'lishi mumkin.
// 16 dan kam raqam maskalanmaydi — `request_id` 13 xonali va u karta emas.
final RegExp _panRe = RegExp(r'\b\d{4}[ -]?\d{4}[ -]?\d{4}[ -]?\d{4,7}\b');

/// Karta raqamidan faqat oxirgi 4 ta raqamni qoldiradi.
String maskPan(String pan) {
  final digits = pan.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 4) return '****';
  return '**** **** **** ${digits.substring(digits.length - 4)}';
}

/// Ixtiyoriy matndan maxfiy ma'lumotlarni olib tashlaydi.
///
/// Bank qaytargan `message` ekranga chiqishdan oldin ham shu filtrdan o'tadi —
/// uning ichida nima kelishini biz nazorat qilmaymiz.
String maskSensitive(String input) {
  if (input.isEmpty) return input;

  var out = input.replaceAllMapped(_bearerRe, (m) => '${m[1]}[redacted]');
  out = out.replaceAll(_schemeUrlRe, '[url]');
  out = out.replaceAll(_bareIpRe, '[url]');
  out = out.replaceAllMapped(_panRe, (m) => maskPan(m[0]!));
  return out;
}

class SafeLog {
  SafeLog._();

  /// Istisnalarni loglash. `$e` to'g'ridan-to'g'ri yozilmaydi:
  /// FormatException javob tanasini, ClientException esa URL ni o'z ichiga oladi.
  static void error(String tag, Object e) {
    if (!kDebugMode) return;
    debugPrint('$tag: ${e.runtimeType}: ${maskSensitive(_short(e.toString()))}');
  }

  /// Diagnostika xabari. Chaqiruvchi bu yerga faqat oq ro'yxatdagi
  /// maydonlarni uzatadi — hech qachon `response.body` ni emas.
  static void debug(String tag, [Object? detail]) {
    if (!kDebugMode) return;
    debugPrint(detail == null
        ? tag
        : '$tag: ${maskSensitive(_short(detail.toString()))}');
  }

  static String _short(String s) =>
      s.length <= 300 ? s : '${s.substring(0, 300)}…';
}
