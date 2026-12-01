import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../models/cash_payment_qr.dart';

/// «QR orqali naqd to'lash» — naqd to'lovni QR bilan tasdiqlash (§9.6).
///
/// Mijoz agentga naqd pul beradi va berganini ilovada o'zi yozadi; ilova QR
/// chizadi, agent uni xodim ilovasida skanerlaydi va to'lov shu zahoti
/// «Приём оплаты» bo'lib tushadi. **Bankning ham, kartaning ham aloqasi
/// yo'q** — bu online to'lov emas, naqd to'lovning tasdig'i.
///
/// Yupqa qobiq: headerlar, `401` da refresh va xatolarni [ApiException] ga
/// aylantirish [ApiClient] da.
///
/// **Xatolarni tarmoqlash — `businessRule` bo'yicha** (`PaymentsApi` dagi
/// qoida): jonli server hamma biznes qoidasiga
/// `errorCode: "DOC_BUSINESS_VIOLATION"` yuboradi. `409` lar bu yerda
/// tarjima qilinmaydi, `businessRule` si bilan ekranga o'tadi.
///
/// **Valyuta konvertatsiyasi bu yerda yo'q** (§19, Q90.11): jami har doim
/// serverning `totalAmount` i. Config dagi `rate` faqat formadagi taxminiy
/// jami uchun va u shu qatlamda ishlatilmaydi.
class CashPaymentQrApi {
  CashPaymentQrApi(this._client);

  final ApiClient _client;

  static const String _base = '/eshop/cash-payment-qr';

  /// Xususiyat yoqilganmi: `GET /eshop/cash-payment-qr/config`.
  ///
  /// **`404` — «o'chiq», xato emas.** Backend V938 yozilgan, lekin deploy
  /// qilinmagan: deploygacha endpoint umuman yo'q. Shu sababli bu yerda
  /// `404` [CashQrConfig.off] ga aylanadi va tugma ko'rinmaydi. Aks holda
  /// deploygacha har bir Main tab ochilishida xato chiqardi.
  ///
  /// Boshqa har qanday xato ham **o'chiq** deb o'qiladi: bu qo'shimcha
  /// chaqiruv, uning yiqilishi qolgan ekranni buzmasligi kerak. Yagona
  /// oqibat — tugma chizilmaydi, mijoz esa avvalgidek ishlayveradi.
  Future<CashQrConfig> config() async {
    try {
      final json = await _client.getObject('$_base/config');
      return CashQrConfig.fromJson(json);
    } on ApiException {
      return const CashQrConfig.off();
    }
  }

  /// QR yaratish: `POST /eshop/cash-payment-qr` → `201`.
  ///
  /// [lines] — formadagi qatorlar. **Nol va manfiy summali qatorlar bu yerda
  /// tushib qoladi** (§9.6: «Empty or zero rows are left out»), shuning uchun
  /// ekran bo'sh maydonni alohida tozalamasligi mumkin.
  ///
  /// [currencyId] berilmasa — asosiy valyutadagi qarz (odatdagi hol).
  /// [customerLocationId] — `GET /eshop/locations` dan; boshqa mijozning
  /// manzili `400` beradi.
  ///
  /// [mixedInvoiceId] — mijozning o'z hisob-fakturasi, ya'ni kuryer olib
  /// kelgan yetkazma (§9.6, 2026-11-10). **Majburiy emas:** berilmasa
  /// kuryerning ilovasi hujjatni o'zi aniqlaydi. Berilsa server uni kodga
  /// yozadi, `shareText` ga «Hujjat / Накладная: №» qatorini qo'shadi.
  /// Boshqa mijozning hujjati — `409 CASH_QR_INVOICE_NOT_FOUND`.
  ///
  /// **Pul baribir hisobga tushadi:** hujjat qarzni bo'lmaydi, u faqat
  /// havola.
  ///
  /// Javobdagi `qrPayload` / `shareText` **faqat shu chaqiruvda** keladi.
  /// Ularni saqlash mumkin emas: server o'zida faqat hash tutadi.
  ///
  /// Chaqiruvchi ushlashi kerak bo'lgan `409` lar (`businessRule`):
  /// `CASH_QR_OFF` (tugmani yashirish), `CASH_TENDER_DISABLED` (yashirish),
  /// `CASH_TENDER_NO_LINES`, `CASH_TENDER_TOTAL_NOT_POSITIVE` (qaytim
  /// berilgan puldan katta), `CASH_TENDER_LINE_INVALID`,
  /// `CASH_TENDER_CURRENCY_NOT_ALLOWED`, `CASH_TENDER_RATE_INVALID`,
  /// `CASH_QR_NO_ACCOUNT`.
  ///
  /// Throws [ArgumentError] agar yuboradigan qator qolmasa — bu ilovaning o'z
  /// xatosi va serverga bormaydi.
  Future<CashPaymentQr> create({
    required List<CashQrLine> lines,
    String? currencyId,
    int? customerLocationId,
    String? notes,
    int? mixedInvoiceId,
  }) async {
    final payable = [
      for (final line in lines)
        if (line.amount > 0) line,
    ];
    if (payable.isEmpty) {
      throw ArgumentError('kamida bitta musbat qator kerak', 'lines');
    }
    if (customerLocationId != null && customerLocationId <= 0) {
      throw ArgumentError.value(
          customerLocationId, 'customerLocationId', 'musbat bo\'lishi kerak');
    }
    if (mixedInvoiceId != null && mixedInvoiceId <= 0) {
      throw ArgumentError.value(
          mixedInvoiceId, 'mixedInvoiceId', 'musbat bo\'lishi kerak');
    }

    // Berilmagan ixtiyoriy maydon tanaga **qo'shilmaydi** ham: `null` qiymat
    // serverda «bo'sh qiymat berildi» bo'lib qolardi (`PaymentsApi` qoidasi).
    final body = <String, dynamic>{
      'lines': [for (final line in payable) line.toJson()],
    };
    final currency = currencyId?.trim();
    if (currency != null && currency.isNotEmpty) body['currencyId'] = currency;
    if (customerLocationId != null) {
      body['customerLocationId'] = customerLocationId;
    }
    final note = notes?.trim();
    if (note != null && note.isNotEmpty) body['notes'] = note;
    if (mixedInvoiceId != null) body['mixedInvoiceId'] = mixedInvoiceId;

    final json = await _client.postObject(_base, body: body);
    return CashPaymentQr.fromJson(json);
  }

  /// Holatni so'rash: `GET /eshop/cash-payment-qr/{id}`.
  ///
  /// QR ekranda turganida 2–3 soniyada bir chaqiriladi. Javobda `qrPayload`
  /// va `shareText` **`null`** — ular faqat yaratishda keladi.
  Future<CashPaymentQr> status(int id) async {
    _requireId(id);
    final json = await _client.getObject('$_base/$id');
    return CashPaymentQr.fromJson(json);
  }

  /// Bekor qilish: `POST /eshop/cash-payment-qr/{id}/cancel`.
  ///
  /// `PENDING` bo'lmasa `409 CASH_QR_NOT_CANCELLABLE` — ya'ni agent ulgurgan
  /// yoki vaqt tugagan. Ekran bunda holatni qayta o'qiydi.
  Future<CashPaymentQr> cancel(int id) async {
    _requireId(id);
    final json = await _client.postObject('$_base/$id/cancel');
    return CashPaymentQr.fromJson(json);
  }

  static void _requireId(int id) {
    if (id <= 0) {
      throw ArgumentError.value(id, 'id', 'musbat bo\'lishi kerak');
    }
  }
}
