import '../core/parsing.dart';

/// Online to'lovning holati — **to'rtta endpointning bitta modeli**:
///
/// | Endpoint | § | Nomlash |
/// |---|---|---|
/// | `POST /eshop/orders/{id}/payment` | §2.3 | `status` |
/// | `POST /eshop/debt/payment` | §3.2 | `status` |
/// | `GET /eshop/orders/{id}/payment/status` | §5.1 | `status`, `providerTransactionId`, `paidAt` |
/// | `GET /eshop/debt/payment/status` | §5.2 | **`state`**, **`transactionId`**, **`performTime`** |
///
/// Qarzning status DTO'si buyurtmanikidan **faqat uchta maydon nomi** bilan
/// farq qiladi (§3.3): `state`, `transactionId`, `performTime`. Shuning uchun
/// bu yerda ikkita deyarli bir xil sinf emas, **bitta** sinf turadi va u
/// ikkala imloni ham o'qiydi: ikki sinf bo'lsa, ekran va polling mantig'i ham
/// ikkiga bo'linib, biri tuzatilganda ikkinchisi orqada qolardi.
///
/// To'lov yaratish javobida bo'lmaydigan maydonlar (`providerTransactionId`,
/// `paidAt`, `detailStatus`, `fiscalUrl`) `null` bo'lib qoladi, status
/// javobida bo'lmaydiganlari (`checkoutUrl`, `deepLink`, `expiresAt`,
/// `existingTransactionId`) ham shunday — hech qaysi maydon o'ylab
/// topilmaydi.
///
/// **Valyuta:** ilovada **hech qachon** konvertatsiya qilinmaydi (§19, Q90.11).
/// [amount] + [currencyId] = kartadan **yechiladigan** summa, [settlesAmount] +
/// [settlesCurrencyId] = shu pul **nimani yopishi**, [fxRate] = kurs. «N so'm =
/// M USD» matni faqat [settlesCurrencyId] kelganda ko'rsatiladi.
///
/// Parse hech qachon exception tashlamaydi.
class PaymentIntent {
  const PaymentIntent({
    this.orderId,
    this.provider,
    this.amount,
    this.currencyId,
    this.checkoutUrl,
    this.deepLink,
    this.providerServiceId,
    this.existingTransactionId,
    this.paymentId,
    this.status = '',
    this.detailStatus,
    this.expiresAt,
    this.settlesAmount,
    this.settlesCurrencyId,
    this.fxRate,
    this.failureMessage,
    this.providerTransactionId,
    this.paidAt,
    this.fiscalUrl,
  });

  /// Buyurtma id'si. Qarz to'lovida **yo'q** (§3.2) — o'sha yerda `null`.
  final int? orderId;

  /// **Qisqa kod**: `payme` / `click` / `iyb` / `ngenius` — so'rovdagi uzun
  /// shakl (`IPAK_YULI`) emas (§11).
  ///
  /// Xom satr: uzun shakl bilan to'g'ridan-to'g'ri solishtirib bo'lmaydi va
  /// noma'lum kod ilovani yiqitmasligi kerak. Status javobida `NONE`
  /// holatida `null` keladi.
  final String? provider;

  /// Kartadan **yechiladigan** summa.
  final double? amount;

  /// [amount] ning valyutasi (Payme / Click / IYB — doim `UZS`).
  final String? currencyId;

  /// Bank / provayder sahifasi.
  ///
  /// **Faqat tizim in-app brauzerida ochiladi** — Android: Chrome Custom
  /// Tabs, iOS: `SFSafariViewController` / `ASWebAuthenticationSession`.
  /// Oddiy WebView taqiqlanadi: unda 3-D Secure bank ilovalari va Apple Pay
  /// ishlamaydi (§0, §8.5.1, §19).
  ///
  /// `savedCardId` bilan to'langanda `null` — bank sahifasi ham, SMS ham
  /// yo'q, natija darhol keladi (§2.5).
  final String? checkoutUrl;

  /// Provayder ilovasi o'rnatilgan bo'lsa shu ochiladi (Payme / Click).
  ///
  /// IYB misolida [checkoutUrl] bilan bir xil. **Qarz to'lovi javobida bu
  /// maydon hujjatda umuman ko'rsatilmagan** (ochiq bo'shliq) — shuning uchun
  /// nullable o'qiladi va bo'lmasa [checkoutUrl] ochiladi.
  final String? deepLink;

  final int? providerServiceId;

  /// To'lov allaqachon ochilgan bo'lsa — serverning **eski ochiq linki**
  /// (§2.3).
  ///
  /// Hujjatda tipi `string/number`, shuning uchun raqam ham satrga keltirib
  /// saqlanadi: ikki xil tip bitta maydonda chaqiruvchini `is num` tekshirishga
  /// majburlardi.
  final String? existingTransactionId;

  /// IYB / N-Genius da keladi. Payme / Click da **kalitning o'zi
  /// bo'lmasligi** mumkin (§8.4 ro'yxatida yo'q, §9.4 misolida `null`) —
  /// ikkalasi ham `null`.
  final int? paymentId;

  /// `NONE` | `PENDING` | `COMPLETED` | `CANCELLED` — **xom satr**, enum
  /// emas: serverning noma'lum qiymati ilovani yiqitmasligi kerak.
  ///
  /// `GET …/payment/status` da `status`, `GET /eshop/debt/payment/status` da
  /// esa **`state`** deb ataladi (§3.3) — ikkalasi ham shu yerga tushadi.
  ///
  /// To'lov yaratish javobida Payme / Click uchun `null` yoki kalitsiz
  /// keladi; bunda qiymat **bo'sh satr** bo'ladi va [isPaid] / [isPending] /
  /// [isFailed] ning uchalasi ham `false`. Bo'sh satr ataylab `PENDING` ga
  /// aylantirilmaydi: «kutilmoqda» deb ko'rsatish serverning aytmagan gapini
  /// o'ylab topish bo'lardi.
  final String status;

  /// 5.5 jadvalidagi batafsil holat — **faqat ko'rsatish uchun**.
  ///
  /// Qaror hech qachon shu maydon bo'yicha qabul qilinmaydi ([status] ga
  /// qarang): ro'yxat o'sishi mumkin va `BOOKING_FAILED` kabi qiymat mijoz
  /// uchun baribir `COMPLETED` degani.
  final String? detailStatus;

  /// Link / narx muddati (`LocalDateTime`, Toshkent devor-soati freymida —
  /// `lib/core/parsing.dart`).
  ///
  /// IYB: odatda 60 daqiqa. Payme / Click UZS buyurtmasida `null`, boshqa
  /// valyutada 24 soat. Muddat o'tgach **eski [checkoutUrl] ishlatilmaydi** —
  /// endpoint qayta chaqiriladi (§2.4).
  final DateTime? expiresAt;

  /// Shu pul **nimani yopadi** — hujjat o'z valyutasidagi summa.
  final double? settlesAmount;

  /// [settlesAmount] ning valyutasi. Faqat **shu maydon kelganda** «N so'm =
  /// M USD» matni ko'rsatiladi.
  final String? settlesCurrencyId;

  /// Bir birlikka to'g'ri keladigan [currencyId]. Ilova u bilan hech narsa
  /// hisoblamaydi — server ikkala summani o'zi beradi.
  final double? fxRate;

  /// `CANCELLED` sababi («Insufficient funds») — saqlangan kartadan to'lashda
  /// darhol keladi (§2.5).
  final String? failureMessage;

  /// Provayderdagi tranzaksiya id'si.
  ///
  /// Buyurtma statusida `providerTransactionId`, qarz statusida esa
  /// **`transactionId`** (§3.3) — ikkalasi ham shu yerga tushadi.
  final String? providerTransactionId;

  /// To'langan vaqt.
  ///
  /// Buyurtma statusida `paidAt`, qarz statusida **`performTime`** (§3.3), va
  /// ikkalasi ham **epoch millisekund** (Payme / Click protokolidan qolgan),
  /// `LocalDateTime` emas (§5.1, §11). Shu sababli u instant sifatida
  /// o'qilib, qolgan sanalar bilan solishtirsa bo'ladigan Toshkent
  /// devor-soatiga o'giriladi (`lib/core/parsing.dart`).
  final DateTime? paidAt;

  /// Chek linki — **faqat IYB** to'ldiradi; Payme, Click, N-Genius da doim
  /// `null` (Q63).
  final String? fiscalUrl;

  /// To'lov o'tdi: pul yechildi va server uni kitob qildi.
  ///
  /// Hujjat bu uchala endpoint uchun bitta qiymat beradi — `COMPLETED` (§8).
  /// §8.5.6 dagi `PAID` / `AUTHORISED` boshqa DTO'ga tegishli va bu yerda
  /// hech qachon kelmaydi, shuning uchun ro'yxatga qo'shilmagan.
  bool get isPaid => status == 'COMPLETED';

  /// Natija hali ma'lum emas — polling davom etadi (3 s / 60 s, §5.4).
  bool get isPending => status == 'PENDING';

  /// To'lov amalga oshmadi; sababi [failureMessage] da bo'lishi mumkin.
  ///
  /// `NONE` (hech qachon to'lanmagan) bu emas: u holatda uchala getter ham
  /// `false` bo'ladi, chunki «yiqildi» deb ko'rsatish mijozni bo'lmagan
  /// to'lov haqida ogohlantirardi.
  bool get isFailed => status == 'CANCELLED';

  factory PaymentIntent.fromJson(Map<String, dynamic> json) => PaymentIntent(
        orderId: parseIntField(json['orderId']),
        provider: parseNonBlank(json['provider']),
        amount: parseMoney(json['amount']),
        currencyId: parseNonBlank(json['currencyId']),
        checkoutUrl: parseNonBlank(json['checkoutUrl']),
        deepLink: parseNonBlank(json['deepLink']),
        providerServiceId: parseIntField(json['providerServiceId']),
        existingTransactionId: _parseId(json['existingTransactionId']),
        paymentId: parseIntField(json['paymentId']),
        // Qarz status DTO'sida maydon `state` deb ataladi (§3.3).
        status: parseNonBlank(json['status']) ?? parseNonBlank(json['state']) ?? '',
        detailStatus: parseNonBlank(json['detailStatus']),
        expiresAt: parseServerDateTime(parseString(json['expiresAt'])),
        settlesAmount: parseMoney(json['settlesAmount']),
        settlesCurrencyId: parseNonBlank(json['settlesCurrencyId']),
        fxRate: parseMoney(json['fxRate']),
        failureMessage: parseNonBlank(json['failureMessage']),
        providerTransactionId: _parseId(json['providerTransactionId']) ??
            _parseId(json['transactionId']),
        paidAt: _parseEpochMillis(json['paidAt']) ??
            _parseEpochMillis(json['performTime']),
        fiscalUrl: parseNonBlank(json['fiscalUrl']),
      );

  /// `string/number` bo'lishi mumkin bo'lgan id — har doim satr sifatida.
  ///
  /// Raqam kelsa `1.7E+12` ko'rinishida chiqib ketmasligi uchun avval butun
  /// son sifatida o'qiladi; butun bo'lmasa (bunday id bo'lmaydi) tashlanadi.
  static String? _parseId(Object? value) {
    if (value is String) return parseNonBlank(value);
    final asInt = parseIntField(value);
    return asInt?.toString();
  }

  /// Epoch millisekundni Toshkent devor-soatiga o'giradi.
  ///
  /// Satr ham qabul qilinadi: hujjat tipni `number` deydi, lekin JSON'da
  /// katta sonlar satr bo'lib kelishi odatiy hol va bu yerda yo'qotish
  /// to'lov vaqtini ko'rsatmay qo'yardi. Noldan kichik yoki butun bo'lmagan
  /// qiymat `null`.
  static DateTime? _parseEpochMillis(Object? value) {
    final millis = value is String ? parseIntField(num.tryParse(value)) : parseIntField(value);
    if (millis == null || millis <= 0) return null;
    return tashkentWallClock(
      DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true),
    );
  }
}
