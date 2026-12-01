import '../core/parsing.dart';

/// `ResolvedRetailPriceDTO` (§20.4) — bitta mahsulot uchun **bugungi** chakana
/// narx: dilerning o'z mijozlari (bemorlari) to'laydigan narx.
///
/// **Bu narx bizning narximiz emas** (§20.1): mahsulot va buyurtmadagi
/// `unitPrice` / `currencyId` — biz dilerdan oladigan summa va u o'zgarmaydi.
/// Chakana narx faqat ma'lumot uchun ko'rsatiladi.
///
/// `GET /eshop/retail-prices?productIds=` **so'ralgan har bir id uchun aynan
/// bitta element** qaytaradi, **so'rov tartibida** — shu sababli [productId]
/// elementni mahsulotga bog'laydigan yagona kalit bo'lib qoladi.
///
/// Buzuq maydon exception tashlamaydi: bitta nuqson butun katalog narxlarini
/// yo'qotmasligi kerak.
class RetailPrice {
  const RetailPrice({
    required this.productId,
    required this.source,
    required this.converted,
    this.unitPrice,
    this.currencyId,
    this.originalUnitPrice,
    this.originalCurrencyId,
    this.retailPriceId,
  });

  /// So'ralgan mahsulot id'si.
  final int productId;

  /// `CUSTOMER` / `RRP` / `NONE`.
  ///
  /// Xom satr sifatida saqlanadi: server yangi manba qo'shsa ilova yiqilmaydi
  /// — faqat [isCustomerPrice] va [isRecommended] ikkisi ham `false` bo'ladi.
  final String source;

  /// Saqlangan narx boshqa valyutada edi va **bugungi kurs** bilan o'girildi.
  /// Shunda [originalUnitPrice] / [originalCurrencyId] saqlangan qiymatni
  /// ko'rsatadi (§20.4).
  final bool converted;

  /// Mahsulotning **baza birligi** (`baseUomName`) uchun narx.
  ///
  /// `source = NONE` da `null` — hujjatdagi misol buni aniq ko'rsatadi.
  final double? unitPrice;

  /// **Har doim kompaniyaning chakana valyutasi** (global `retailCurrency`,
  /// default `UZS`), mahsulotning sotish valyutasi emas (§20.4).
  final String? currencyId;

  final double? originalUnitPrice;
  final String? originalCurrencyId;

  /// Narx ro'yxatining id'si. **Hech bir endpoint uni parametr sifatida
  /// olmaydi** — o'qiladi, lekin ishlatilmaydi.
  final int? retailPriceId;

  /// §20.4 sanab o'tgan manbalar.
  static const String sourceCustomer = 'CUSTOMER';
  static const String sourceRrp = 'RRP';
  static const String sourceNone = 'NONE';

  /// Narx ko'rsatiladimi.
  ///
  /// Mezon — [unitPrice] ning o'zi, [source] emas: ikkalasi ziddiyatga tushsa
  /// (`NONE` bo'lib narx kelsa yoki `CUSTOMER` bo'lib narx kelmasa) ekran
  /// ko'rsatadigan narsa aynan summa bo'lgani uchun shunisi xavfsiz — aks
  /// holda «1 000 000» o'rniga bo'sh joy chizilardi yoki teskarisi.
  bool get hasPrice => unitPrice != null;

  /// Narx dilerning **o'zi qo'ygan** narxi.
  bool get isCustomerPrice => source == sourceCustomer;

  /// Narx distribyutorning **tavsiya etilgan** narxi (RRP): diler hali o'z
  /// narxini qo'ymagan. Ekranda «tavsiya etilgan» deb belgilanadi (§20.7).
  ///
  /// RRP **umuman mavjud bo'lmasligi** mumkin: u ERP da mijozsiz saqlangan
  /// narx ro'yxati va kompaniya uni yuritmasa manba faqat `CUSTOMER` yoki
  /// `NONE` bo'ladi (Q85).
  bool get isRecommended => source == sourceRrp;

  factory RetailPrice.fromJson(Map<String, dynamic> json) => RetailPrice(
        productId: parseIntField(json['productId']) ?? 0,
        source: parseNonBlank(json['source']) ?? '',
        // `parseFlag`: faqat haqiqiy `true` qabul qilinadi — `"true"` yoki `1`
        // bilan "o'girilgan" belgisi jimgina paydo bo'lib, ekranda asl narx
        // haqida noto'g'ri izoh chiqarardi.
        converted: parseFlag(json['converted']),
        unitPrice: parseMoney(json['unitPrice']),
        currencyId: parseNonBlank(json['currencyId']),
        originalUnitPrice: parseMoney(json['originalUnitPrice']),
        originalCurrencyId: parseNonBlank(json['originalCurrencyId']),
        retailPriceId: parseIntField(json['retailPriceId']),
      );

  /// Ro'yxat uchun: elementni o'qiydi, o'qib bo'lmasa `null` (exception yo'q).
  ///
  /// "O'qib bo'lmadi" ataylab tor: element JSON obyekt emas, yoki `productId`
  /// yo'q / musbat butun son emas. Narxsiz element (`NONE`) **tashlanmaydi** —
  /// u «chakana narx yo'q» degan to'liq javob va uni yashirish mahsulot
  /// kartasida eski narxni ko'rsatib qo'yardi.
  static RetailPrice? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final productId = parseIntField(raw['productId']);
    if (productId == null || productId <= 0) return null;
    return RetailPrice.fromJson(raw);
  }
}
