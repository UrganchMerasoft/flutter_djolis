import '../core/parsing.dart';

/// `GET /eshop/payment-providers` ning bitta qatori (§1) — bitta online karta
/// gateway'i.
///
/// Javob oddiy massiv (`PageResponse` emas) va server qatorlarni **shu mijoz
/// uchun allaqachon filtrlagan** (telefon prefiksi bo'yicha), shuning uchun
/// ilova ro'yxatni qayta filtrlamaydi: Dubay mijozi faqat N-Genius ni,
/// O'zbekistondagi mijoz faqat Ipak Yo'lini ko'rishi mumkin.
///
/// **Payme / Click bu ro'yxatda yo'q** (§1): ularning tugmalari alohida
/// mantiq bilan ko'rsatiladi — urinib ko'riladi, `503` kelsa yashiriladi.
/// Ya'ni bo'sh ro'yxat "online to'lov umuman yo'q" degani emas, "online
/// **karta** gateway'i yo'q" degani.
///
/// Hech narsa hard-code qilinmaydi: qaysi gateway sozlangani kompaniya ishi
/// (Q57–Q59) va ilova buni faqat shu javobdan biladi. Legacy appdagi qattiq
/// chegaralar (Payme / Click > 1999, N-Genius > 50) ham shu sababdan
/// o'chirilgan — chegara [minAmount] / [maxAmount] dan olinadi (§21.3, Q65).
class PaymentProvider {
  const PaymentProvider({
    required this.provider,
    this.gatewayId,
    this.name,
    this.orderPayment = false,
    this.accountPayment = false,
    this.savedCards = false,
    this.currencyId,
    this.minAmount,
    this.maxAmount,
    this.cardApi = false,
  });

  /// **Uzun shakl**: `IPAK_YULI` | `NGENIUS` — to'lov so'rovida aynan shu
  /// yuboriladi.
  ///
  /// Xom satr: to'lov va status javoblarida o'sha gateway **qisqa kod** bilan
  /// qaytadi (`iyb`, `ngenius`), ya'ni ikkalasini to'g'ridan-to'g'ri `==`
  /// bilan solishtirib bo'lmaydi (§11). Noma'lum uzun shakl ham ilovani
  /// yiqitmasligi kerak, shuning uchun enum emas.
  final String provider;

  /// To'lov so'rovida yuboriladigan gateway id'si.
  ///
  /// Hujjatda `bor`, lekin nullable: fabrikatsiya qilingan `0` serverga
  /// mavjud bo'lmagan gateway bo'lib ketardi. Bitta qator bo'lsa uni umuman
  /// yubormasa ham bo'ladi (§2.2), shuning uchun `null` qoldirish xavfsiz.
  final int? gatewayId;

  /// Ekranda ko'rsatiladigan nom («Ipak Yo'li — main»).
  ///
  /// Bitta provayderning bir nechta qatori bo'lishi mumkin va ular aynan shu
  /// nom bilan ajratiladi. Nullable: bo'sh satr tugmani nomsiz qoldirardi,
  /// `null` esa chaqiruvchiga [provider] ga qaytishga imkon beradi.
  final String? name;

  /// `true` → **buyurtma** ekranida bu gateway tugmasi ko'rsatiladi.
  ///
  /// Kalit yo'q yoki buzuq bo'lsa `false`: tugmani ko'rsatmaslik — xavfsiz
  /// tomon, aks holda mijoz server qabul qilmaydigan to'lovni boshlardi.
  final bool orderPayment;

  /// `true` → **qarz / balans** ekranida tugma. Qoidasi [orderPayment] dagidek.
  final bool accountPayment;

  /// `true` → «Karta qo'shish» ko'rinadi (§8.6). [supportsSavedCards] orqali
  /// o'qiladi.
  final bool savedCards;

  /// Gateway qaysi valyutada yechadi; [minAmount] / [maxAmount] ham shu
  /// valyutada.
  ///
  /// Nullable: bo'sh satr summani valyutasiz chizib qo'yardi, `null` esa
  /// chaqiruvchiga valyuta qatorini umuman ko'rsatmaslikka imkon beradi.
  final String? currencyId;

  /// Eng kichik summa. Hujjatda «har doim to'ladi, default `1`» (Q65).
  ///
  /// Shunga qaramay nullable: kalit kelmasa `0` qo'yish «chegara yo'q» degan
  /// o'ylab topilgan ma'noni berardi va ilova serverning haqiqiy minimumidan
  /// kichik summani o'tkazib yuborardi. `null` = chegara noma'lum, oldindan
  /// tekshiruv o'tkazib yuboriladi va server `409
  /// ONLINE_PAYMENT_AMOUNT_OUT_OF_RANGE` bilan javob beradi.
  final double? minAmount;

  /// Eng katta summa; `null` = **yuqori chegara yo'q** (Q65).
  ///
  /// Bu yerda `null` serverning aniq javobi, "ma'lumot yetishmadi" emas.
  final double? maxAmount;

  /// Shu IYB gateway'i **appda terilgan kartani** oladimi (§8.5.6, V865).
  ///
  /// JSON'da **kalitning o'zi bo'lmasligi mumkin** va bu holda `false`:
  /// kalitsiz javob — eski server, `false` esa yangi serverda o'chirilgan
  /// rubilnik. Ikkalasi ham ekranni yashiradi (diagnostikasi boshqa, §0).
  ///
  /// Hozircha faqat o'qiladi — [takesCardInApp] ga qarang.
  final bool cardApi;

  /// «Karta qo'shish» va saqlangan kartadan to'lash shu gateway'da mumkinmi
  /// (§8.6). Faqat IPAK_YULI, faqat UzCard / Humo.
  bool get supportsSavedCards => savedCards;

  /// Gateway appda terilgan karta oqimini (§8.5.6) qo'llab-quvvatlaydimi.
  ///
  /// **Ilova bu oqimni hozircha ishlatmaydi:** §8.5.6 backendda qurilgan,
  /// lekin **deploy qilinmagan** va bank bilan sinalmagan, owner ham
  /// tasdiqlamagan (§7). Shuning uchun `PaymentsApi` da unga mos chaqiruv
  /// yo'q va ekran ochilmaydi. Bayroq shu yerda turadi, chunki deploy
  /// tasdiqlangach yo'lni aynan shu ochadi — boshqa kod o'zgarmaydi.
  bool get takesCardInApp => cardApi;

  factory PaymentProvider.fromJson(Map<String, dynamic> json) => PaymentProvider(
        provider: parseNonBlank(json['provider']) ?? '',
        gatewayId: parseIntField(json['gatewayId']),
        name: parseNonBlank(json['name']),
        orderPayment: parseFlag(json['orderPayment']),
        accountPayment: parseFlag(json['accountPayment']),
        savedCards: parseFlag(json['savedCards']),
        currencyId: parseNonBlank(json['currencyId']),
        minAmount: parseMoney(json['minAmount']),
        maxAmount: parseMoney(json['maxAmount']),
        // Kalit yo'q = eski server = `false` (§0, §1).
        cardApi: parseFlag(json['cardApi']),
      );

  /// Ro'yxat elementi: o'qib bo'lmasa `null` (JSON obyekt emas yoki
  /// [provider] bo'sh).
  ///
  /// `provider` siz qator yaroqsiz: u to'lov so'rovining yagona majburiy
  /// maydoni, ya'ni bunday tugma bosilganda `400` dan boshqa narsa bera
  /// olmaydi.
  static PaymentProvider? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final provider = parseNonBlank(raw['provider']);
    if (provider == null) return null;
    return PaymentProvider.fromJson(raw);
  }
}
