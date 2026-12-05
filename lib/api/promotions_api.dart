import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../models/cart_line.dart';
import '../models/promotion.dart';
import '../models/promotion_evaluation.dart';

/// Aksiyalar endpointlari: `/eshop/promotions`, `/eshop/promotions/{id}` va
/// `/eshop/promotions/evaluate`.
///
/// Yupqa qobiq: headerlar (til ham — `Accept-Language`, alohida `?lang=` yo'q),
/// `401` da refresh va xatolarni [ApiException] ga aylantirish [ApiClient] da.
/// Aksiya qoidasi clientda **hisoblanmaydi**: ro'yxat va kartochka faqat
/// matn, narx va summani `evaluate` beradi.
class PromotionsApi {
  PromotionsApi(this._client);

  final ApiClient _client;

  /// Aksiyalar ro'yxati: `GET /eshop/promotions`.
  ///
  /// Bo'sh ro'yxat — aksiya yo'q (server `404` bermaydi). Kodsiz `404`
  /// ([ApiException.isEndpointMissing]) — server hali deploy qilinmagan:
  /// `null` qaytadi, chaqiruvchi bo'limni yashiradi. Qolgan xatolar (masalan
  /// `403 CUSTOMER_BLOCKED`) [ApiException] bo'lib o'tadi.
  ///
  /// Buzuq element tashlanadi; massivning **o'zi** bo'lmasa — shartnoma
  /// buzilishi, [ApiException].
  Future<List<PromotionItem>?> list() async {
    final List<dynamic> raw;
    try {
      raw = await _client.getList('/eshop/promotions');
    } on ApiException catch (e) {
      if (e.isEndpointMissing) return null;
      rethrow;
    }
    return [
      for (final entry in raw)
        if (PromotionItem.tryParse(entry) case final PromotionItem item) item,
    ];
  }

  /// Aksiya kartochkasi: `GET /eshop/promotions/{id}`.
  ///
  /// `404 ESHOP_PROMOTION_NOT_AVAILABLE` ([ApiException.isPromotionNotAvailable])
  /// o'z holicha o'tadi. `promotion` o'qilmasa [ApiException.serverFault]
  /// (xom [FormatException] emas).
  Future<PromotionDetail> detail(int id) async {
    final json = await _client.getObject('/eshop/promotions/$id');
    try {
      return PromotionDetail.fromJson(json);
    } on FormatException {
      throw ApiException.serverFault('aksiya kartochkasi o\'qilmadi');
    }
  }

  /// Savatni tekshirish: `POST /eshop/promotions/evaluate` (hech narsa
  /// saqlanmaydi).
  ///
  /// [promotionId] — **faqat** aksiya kartochkasidan boshlangan savatda; `null`
  /// bo'lsa tanada kalit yo'q. Har qatorga `key` — uning 0 dan boshlanadigan
  /// indeksi qo'yiladi, javobdagi `lines[].key` va `adjustments[].key` shu
  /// bo'yicha qatorga bog'lanadi.
  ///
  /// Chaqiruvchi ushlashi kerak: `409 ESHOP_PROMOTION_ENDED` /
  /// `ESHOP_PROMOTION_NOT_FOR_CUSTOMER` ([ApiException.isPromotionGone]).
  Future<PromotionEvaluation> evaluate({
    int? promotionId,
    required List<CartLine> lines,
  }) async {
    final body = <String, Object>{
      if (promotionId != null) 'promotionId': promotionId,
      'items': [
        for (var i = 0; i < lines.length; i++)
          <String, Object>{'key': i, ...lines[i].toOrderItem()},
      ],
    };
    final json = await _client.postObject('/eshop/promotions/evaluate', body: body);
    return PromotionEvaluation.fromJson(json);
  }
}
