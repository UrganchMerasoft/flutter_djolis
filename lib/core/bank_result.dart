import 'dart:convert';

import 'safe_log.dart';

/// Ipak Yo'li to'lov endpointlarining javobi.
///
/// `/new-ipak`, `/new-ipak-sms` va `/new-ipak-get` uchun bir xil ishlaydi,
/// HTTP 200 va HTTP 500 javoblarini birdek tushunadi.
///
/// Backend qoidasi:
///   HTTP 200 && ok == 1  -> `d` ichidan o'qiladi (`success` 1 yoki true)
///   aks holda            -> yuqori darajadagi `message` / `reason` / `code`
class BankResult {
  /// Xatolik sababi — backend beradigan barqaror maydon (matn solishtirish shart emas).
  static const String reasonBankDeclined = 'bank_declined';
  static const String reasonBankUnavailable = 'bank_unavailable';
  static const String reasonClientNotFound = 'client_not_found';
  static const String reasonPaidNotSaved = 'paid_not_saved';
  static const String reasonServerError = 'server_error';

  /// Bu sabablarda qayta urinish taqiqlanadi:
  /// `paid_not_saved` — pul allaqachon yechilgan, retry ikki marta yechadi;
  /// `client_not_found` — qayta urinish baribir muvaffaqiyatsiz bo'ladi.
  static const Set<String> _noRetryReasons = {
    reasonPaidNotSaved,
    reasonClientNotFound,
  };

  final bool success;

  /// Bankning matni, maskalangan holda. Muvaffaqiyatda bo'sh bo'lishi mumkin.
  final String message;

  /// `null` — eski server buildi yoki notanish holat.
  final String? reason;

  /// To'lov endpointlarida int yoki null; karta endpointlarida String bo'lishi mumkin.
  final dynamic code;

  final String? transferId;
  final int? requestId;

  const BankResult({
    required this.success,
    required this.message,
    this.reason,
    this.code,
    this.transferId,
    this.requestId,
  });

  factory BankResult.fromResponse(int statusCode, dynamic body) {
    if (body is! Map) {
      return const BankResult(success: false, message: '');
    }

    if (statusCode == 200 && body['ok'] == 1 && body['d'] is Map) {
      final d = body['d'] as Map;
      final s = d['success'];
      return BankResult(
        success: s == 1 || s == true,
        message: maskSensitive(_asString(d['message'])),
        reason: _asStringOrNull(d['reason']),
        code: d['code'],
        transferId: _asStringOrNull(d['transfer_id']),
        requestId: d['request_id'] is int ? d['request_id'] as int : null,
      );
    }

    return BankResult(
      success: false,
      message: maskSensitive(_asString(body['message'])),
      reason: _asStringOrNull(body['reason']),
      code: body['code'],
    );
  }

  /// HTTP javobini to'g'ridan-to'g'ri o'qiydi.
  ///
  /// Tana JSON bo'lmasa (masalan proksidan kelgan HTML 502) — bo'sh natija
  /// qaytadi, UI umumiy matnni ko'rsatadi. Xom tana hech qayerga saqlanmaydi:
  /// uning ichida karta raqami bo'lishi mumkin.
  factory BankResult.fromHttp(int statusCode, String rawBody) {
    dynamic decoded;
    try {
      decoded = jsonDecode(rawBody);
    } catch (e) {
      SafeLog.debug('BankResult', 'javob tanasi JSON emas (${e.runtimeType})');
      return const BankResult(success: false, message: '');
    }
    return BankResult.fromResponse(statusCode, decoded);
  }

  /// Pul yechilgan, lekin bazaga yozilmagan — qayta urinish taqiqlanadi.
  bool get isPaidNotSaved => reason == reasonPaidNotSaved;

  /// Notanish yoki `null` sabab xavfsiz standart sifatida retry ga ruxsat beradi.
  bool get canRetry => !_noRetryReasons.contains(reason);

  /// `code` int bo'lsa qaytaradi, String yoki null bo'lsa — null.
  int? get codeAsInt => code is int ? code as int : null;

  /// Faqat diagnostika maydonlari. `message` bu yerda yo'q — u foydalanuvchi
  /// matni, va bankdan kelgani uchun logga tushmasligi kerak.
  @override
  String toString() => 'BankResult(success: $success, reason: $reason, '
      'code: $code, transfer_id: $transferId, request_id: $requestId)';

  static String _asString(dynamic v) => v is String ? v : '';

  static String? _asStringOrNull(dynamic v) =>
      v is String && v.isNotEmpty ? v : null;
}
