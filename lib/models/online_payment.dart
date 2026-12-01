import '../core/parsing.dart';

/// `EshopOnlinePaymentOutDTO` (§8.5.6) — **ilovada terilgan karta** oqimining
/// to'lovi.
///
/// [PaymentIntent] dan **boshqa DTO**: u bank sahifasi oqiminiki va
/// `COMPLETED` / `CANCELLED` qiymatlari bilan ishlaydi, bu yerda esa
/// `PAID` / `AUTHORISED` / `FAILED` … keladi (§8.5.6.4). Ikkalasini bitta
/// sinfga yig'ish statuslarni aralashtirib yuborardi.
///
/// **Karta ma'lumoti bu yerda ham yo'q:** javobda faqat [maskedPan] bo'ladi.
/// Karta raqami serverga faqat so'rov tanasida ketadi va u yerdan
/// qaytmaydi (§8.5.6.5).
///
/// Parse hech qachon exception tashlamaydi.
class OnlinePayment {
  const OnlinePayment({
    required this.id,
    this.provider,
    this.gatewayId,
    this.purpose,
    this.salesOrderId,
    this.channel,
    this.status = '',
    this.appStatus,
    this.amount,
    this.currencyId,
    this.settlesAmount,
    this.settlesCurrencyId,
    this.fxRate,
    this.maskedPan,
    this.cardNetwork,
    this.failureMessage,
    this.fiscalUrl,
    this.paidAt,
    this.expiresAt,
    this.insertAt,
    this.gatewayRef,
    this.otpAttemptsLeft,
  });

  /// Tasdiqlash chaqiruvining yo'lida ishlatiladi.
  final int id;

  final String? provider;
  final int? gatewayId;

  /// `CUSTOMER_ACCOUNT` yoki buyurtma to'lovi — **xom satr**.
  final String? purpose;

  final int? salesOrderId;

  /// `CARD_API` — ilovada terilgan karta. `today` ro'yxatida kanalni
  /// ajratish uchun kerak (soatlik chegara faqat shu kanalga taalluqli).
  final String? channel;

  /// §8.5.6.4 jadvalidagi qiymat — **xom satr**, enum emas: serverning
  /// noma'lum qiymati ilovani yiqitmasligi kerak.
  final String status;

  /// Qisqartirilgan holat — faqat ko'rsatish uchun; qaror [status] bo'yicha.
  final String? appStatus;

  final double? amount;
  final String? currencyId;

  /// Boshqa valyutadagi hujjat yopilganda server ikkala summani beradi
  /// ([PaymentIntent] dagi qoidaning o'zi, §8.5.2). Ilovada kurs hisobi yo'q.
  final double? settlesAmount;
  final String? settlesCurrencyId;
  final double? fxRate;

  /// `860012******1234` — ekranda **faqat shu** ko'rsatiladi.
  final String? maskedPan;

  final String? cardNetwork;

  /// Rad etilish sababi — bankning o'z matni.
  final String? failureMessage;

  /// Chek linki (Q63, §8.5.5): `COMPLETED` dan keyin ham `null` bo'lishi
  /// mumkin — kutilmaydi, faqat kelganda ko'rsatiladi.
  final String? fiscalUrl;

  final DateTime? paidAt;

  /// Kodni kiritish muddati. O'tib ketgach **qayta yuborish yo'q** — to'lov
  /// noldan boshlanadi (§8.5.6.2).
  final DateTime? expiresAt;

  final DateTime? insertAt;

  /// Bankdagi o'tkazma id'si.
  final String? gatewayRef;

  /// Qolgan **kod urinishlari** (3 tadan). To'lov `PENDING` bo'lmay qolsa
  /// `null`.
  ///
  /// Tasdiqlash javobidagi `attemptsLeft` bilan **bitta hisoblagich**, ikki
  /// nomda (Q165): ekranda bitta raqam ko'rsatiladi.
  final int? otpAttemptsLeft;

  /// Kod kutilmoqda — kod ekrani ochiladi.
  bool get isPending => status == 'PENDING';

  /// Pul yechildi.
  ///
  /// `AUTHORISED` — ikki bosqichli gateway'da kartada ushlab turilgan, va
  /// `BOOKING_FAILED` — pul olingan, buxgalteriyani ofis yakunlayapti
  /// (§8.5.6.4: «show as paid»). Mijoz uchun uchalasi ham «to'landi».
  bool get isPaid =>
      status == 'PAID' || status == 'AUTHORISED' || status == 'BOOKING_FAILED';

  /// To'lov amalga oshmadi; sababi [failureMessage] da bo'lishi mumkin.
  ///
  /// `EXPIRED` — kod vaqtida kiritilmadi, `CREATE_FAILED` — bank o'tkazmani
  /// umuman yaratmadi. Hech narsa yechilmagan.
  bool get isFailed =>
      status == 'FAILED' ||
      status == 'EXPIRED' ||
      status == 'CANCELLED' ||
      status == 'CREATE_FAILED';

  /// Pul qaytarilgan (to'liq yoki qisman).
  bool get isRefunded =>
      status == 'REFUNDED' || status == 'PARTIALLY_REFUNDED';

  factory OnlinePayment.fromJson(Map<String, dynamic> json) => OnlinePayment(
        id: parseIntField(json['id']) ?? 0,
        provider: parseNonBlank(json['provider']),
        gatewayId: parseIntField(json['gatewayId']),
        purpose: parseNonBlank(json['purpose']),
        salesOrderId: parseIntField(json['salesOrderId']),
        channel: parseNonBlank(json['channel']),
        status: parseNonBlank(json['status']) ?? '',
        appStatus: parseNonBlank(json['appStatus']),
        amount: parseMoney(json['amount']),
        currencyId: parseNonBlank(json['currencyId']),
        settlesAmount: parseMoney(json['settlesAmount']),
        settlesCurrencyId: parseNonBlank(json['settlesCurrencyId']),
        fxRate: parseMoney(json['fxRate']),
        maskedPan: parseNonBlank(json['maskedPan']),
        cardNetwork: parseNonBlank(json['cardNetwork']),
        failureMessage: parseNonBlank(json['failureMessage']),
        fiscalUrl: parseNonBlank(json['fiscalUrl']),
        paidAt: parseServerDateTime(parseString(json['paidAt'])),
        expiresAt: parseServerDateTime(parseString(json['expiresAt'])),
        insertAt: parseServerDateTime(parseString(json['insertAt'])),
        gatewayRef: parseNonBlank(json['gatewayRef']),
        otpAttemptsLeft: parseIntField(json['otpAttemptsLeft']),
      );

  /// Ro'yxat elementi: o'qib bo'lmasa `null` (`id` siz to'lovning holatini
  /// so'rab ham bo'lmaydi).
  static OnlinePayment? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['id']);
    if (id == null || id <= 0) return null;
    return OnlinePayment.fromJson(raw);
  }
}

/// `EshopCardConfirmOutDTO` (§8.5.6.2) — SMS kodini tasdiqlash javobi.
class CardConfirmResult {
  const CardConfirmResult({
    this.result = '',
    this.attemptsLeft,
    this.bankCode,
    this.bankMessage,
    this.payment,
  });

  /// `APPROVED` | `WRONG_CODE` | `DECLINED` | `FAILED` | `NOT_PENDING` —
  /// **xom satr**.
  final String result;

  /// Qolgan urinishlar. `WRONG_CODE` va `DECLINED` da ma'noli; `APPROVED`,
  /// `FAILED` va `NOT_PENDING` dan keyin u `0` bo'ladi (Q165).
  final int? attemptsLeft;

  /// Bankning biznes kodi: `202` kod xato, `205` mablag' yetarli emas,
  /// `203` kod muddati tugadi, `405` karta turi, `30x` bank javob bermadi.
  ///
  /// `APPROVED` da `null`. Shu kod bo'yicha **o'z matnimizni** yozish mumkin,
  /// lekin qaror [result] bo'yicha chiqariladi.
  final String? bankCode;

  /// Ko'rsatishga tayyor sabab: bank o'z matnini yuborgan bo'lsa o'sha,
  /// aks holda serverning shu kod uchun o'zbekcha matni.
  ///
  /// **Erkin matn** — unga qarab shoxlanmaydi.
  final String? bankMessage;

  /// To'lovning o'zi — yakuniy holat shu yerdan o'qiladi.
  final OnlinePayment? payment;

  /// To'lov o'tdi.
  bool get isApproved => result == 'APPROVED';

  /// **Kodning o'zi** noto'g'ri (`bankCode` `202`) — maydon tozalanadi va
  /// [attemptsLeft] ko'rsatiladi.
  bool get isWrongCode => result == 'WRONG_CODE';

  /// Oqim tugadi: tasdiqlaydigan narsa qolmadi, to'lov noldan boshlanadi.
  bool get isTerminal => result == 'FAILED' || result == 'NOT_PENDING';

  /// Kod to'g'ri edi, lekin bank pulni yechishdan bosh tortdi — `DECLINED`
  /// (2026-10-31, §8.5.6.2).
  ///
  /// Urinish **sarflanmaydi** va to'lov `PENDING` bo'lib qoladi: sabab
  /// bartaraf etilgach (masalan kartaga pul tashlansa) o'sha to'lovni qayta
  /// tasdiqlash mumkin. Shuning uchun bu yerda «kod noto'g'ri» deyilmaydi.
  ///
  /// **Notanish qiymat ham shu yerga tushadi** — ataylab: shu kungacha
  /// server bilmagan har bir bank kodini `WRONG_CODE` deb yuborardi va
  /// kartasida puli yo'q mijozga «kod xato» deb aytilib, uchala urinishi
  /// bekorga yoqilardi. Bank yangi kod qo'shganda bu xato qaytmasligi uchun
  /// tanilmagan natija xato kod emas, rad etish deb qaraladi.
  bool get isDeclined => !isApproved && !isWrongCode && !isTerminal;

  factory CardConfirmResult.fromJson(Map<String, dynamic> json) {
    final raw = json['payment'];
    return CardConfirmResult(
      result: parseNonBlank(json['result']) ?? '',
      attemptsLeft: parseIntField(json['attemptsLeft']),
      bankCode: _parseBankCode(json['bankCode']),
      bankMessage: parseNonBlank(json['bankMessage']),
      payment: raw is Map<String, dynamic> ? OnlinePayment.fromJson(raw) : null,
    );
  }

  /// `bankCode` satr bo'lib keladi, lekin xato javoblarida (`extra`) u son
  /// ham bo'lgan — ikkalasi ham o'qiladi.
  static String? _parseBankCode(Object? value) =>
      value is num ? '${value.toInt()}' : parseNonBlank(value);
}
