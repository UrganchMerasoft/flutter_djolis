import '../core/parsing.dart';

/// `GET /eshop/end-customers/limit` javobi (N6, 2026-11-26) — legacy
/// `allowedMijozCount` ning o'rni.
///
/// Bu faqat ekran uchun ishora: yakuniy so'z baribir yaratishdagi
/// `409 END_CUSTOMER_LIMIT_REACHED` da, chunki boshqa qurilma oraliqda mijoz
/// qo'shib qo'yishi mumkin.
class EndCustomerLimit {
  const EndCustomerLimit({required this.used, this.limit});

  /// `null` — cheklov yo'q; `0` — mijoz oxirgi mijoz saqlay olmaydi;
  /// N — ko'pi bilan N ta.
  final int? limit;

  /// `ACTIVE` + `INACTIVE` oxirgi mijozlar (anonimlashtirilganlar sanalmaydi).
  final int used;

  /// Yangi mijoz qo'shib bo'lmaydi.
  bool get isFull {
    final max = limit;
    return max != null && used >= max;
  }

  factory EndCustomerLimit.fromJson(Map<String, dynamic> json) =>
      EndCustomerLimit(
        limit: parseIntField(json['limit']),
        used: parseIntField(json['used']) ?? 0,
      );
}
