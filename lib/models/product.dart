import '../core/parsing.dart';


/// `EshopProductOutDTO.salesUnit` — mahsulot sotiladigan paket birligi.
///
/// `null` salesUnit = mahsulot baza birligida sotiladi (§3). Bu obyekt kelganda
/// savat qatori shu `uomId` bilan yuboriladi va miqdor **butun** bo'lishi shart
/// (aks holda `409 ESHOP_QTY_NOT_WHOLE_UNIT`, Q42).
class SalesUnit {
  const SalesUnit({
    required this.uomId,
    required this.name,
    required this.factor,
    required this.base,
    this.barcode,
  });

  /// Savat qatorining `uomId` si. `0` = server buzuq qiymat yubordi
  /// (buyurtmada `409 ESHOP_UNIT_NOT_ALLOWED` beradi), o'ylab topilmaydi.
  final int uomId;

  /// Ko'rsatiladigan nom (`"кор"`). Buzuq bo'lsa bo'sh satr.
  final String name;

  /// Bitta paketdagi baza birliklar soni: qator summasi
  /// `qty × factor × unitPrice`, qoldiq tekshiruvi `qty × factor ≤ stock` (§7).
  ///
  /// Shuning uchun `0` yoki manfiy factor **qabul qilinmaydi**: u summani
  /// jimgina `0` qilib qo'yadi. Bunday holda `1` ga tushadi — paket baza
  /// birligiga teng deb hisoblanadi, bu eng kam zarar.
  final double factor;

  /// Bu birlik baza birligining o'ziqmi.
  final bool base;

  final String? barcode;

  factory SalesUnit.fromJson(Map<String, dynamic> json) {
    final factor = parseMoney(json['factor']);
    return SalesUnit(
      uomId: parseIntField(json['uomId']) ?? 0,
      name: parseNonBlank(json['name']) ?? '',
      factor: factor == null || factor <= 0 ? 1 : factor,
      base: parseFlag(json['base']),
      barcode: parseNonBlank(json['barcode']),
    );
  }
}

/// `EshopProductOutDTO` — katalog elementi (`/eshop/products/all`,
/// `/eshop/products`, `/eshop/products/highlights`).
///
/// Parse **hech qachon exception tashlamaydi**: `/all` bitta javobda minglab
/// element beradi va bitta buzuq maydon butun katalogni yo'q qilmasligi kerak.
/// Noto'g'ri turdagi maydon `null` deb o'qiladi (`CompanyInfo` dagi qoida).
///
/// Shartnomada `id` va `name` null bo'lmaydi, shuning uchun ular bu yerda ham
/// null bo'lmaydi: ularsiz element ishlatib bo'lmaydi (id'siz savatga ham,
/// mahsulot sahifasiga ham yo'l yo'q). Buzuq qatorda `id = 0` / `name = ''`
/// bo'ladi va [CatalogSnapshot] bunday elementni ro'yxatdan tashlab ketadi.
class Product {
  const Product({
    required this.id,
    required this.name,
    required this.featured,
    required this.bestseller,
    this.code,
    this.barcode,
    this.ikpu,
    this.format,
    this.categoryId,
    this.categoryName,
    this.subcategoryId,
    this.subcategoryName,
    this.brandId,
    this.brandName,
    this.baseUomName,
    this.imageUrl,
    this.thumbnailUrl,
    this.mediumUrl,
    this.currencyId,
    this.unitPrice,
    this.stock,
    this.salesUnit,
    this.stockInSalesUnits,
    this.stockText,
    this.orderedByCustomers30d,
    this.cashbackPercent,
    this.cashbackExtraPercent,
    this.retailPrice,
    this.retailCurrencyId,
    this.retailPriceSource,
  });

  final int id;
  final String? code;
  final String? barcode;

  /// IKPU (MXIK soliq klassifikatori kodi), masalan `"10101001001000000"`
  /// (N21). Ofis kiritmagan bo'lsa yoki deploydan oldingi serverda `null`.
  /// Faqat lokal qidiruv uchun o'qiladi — eski ilovada ekranda ko'rsatilmagan.
  final String? ikpu;
  final String name;

  /// O'lcham yorlig'i, masalan `"50 ml"`.
  final String? format;

  /// Kategoriya **filtrda ishlatilmaydi** — hamma mahsulotda bir xil texnik
  /// root (Q43). Faqat ma'lumot uchun o'qiladi.
  final int? categoryId;
  final String? categoryName;

  /// Kategoriya filtrining yagona kaliti (legacy `groupId` ning o'rni, §21.4).
  final int? subcategoryId;
  final String? subcategoryName;

  final int? brandId;
  final String? brandName;

  /// Stepper qadamini tanlash uchun: `кг` / `м` kasrli miqdorni bildiradi (Q42).
  /// API da "o'lchanadigan mahsulot" bayrog'i yo'q.
  final String? baseUomName;

  /// Server-relative yo'l yoki absolute S3 havolasi; bo'sh = rasm yo'q (Q19).
  final String? imageUrl;

  /// Ro'yxat/grid uchun kichik rasm; bo'sh bo'lsa [listImageUrl] orqali
  /// [imageUrl] ga tushadi.
  final String? thumbnailUrl;

  /// Asosiy rasmning **ro'yxat o'lchamidagi** (600 px) nusxasi (N24). Server
  /// 600 px nusxa bo'lmasa `imageUrl` ni beradi, rasm yo'q bo'lsa `null`.
  /// Deploydan oldingi server bu maydonni umuman bermaydi.
  final String? mediumUrl;

  /// Katalog valyutasi kodi — "у.е" o'rniga shu ko'rsatiladi (Q18).
  final String? currencyId;

  /// **Baza birligi** uchun narx. `null` = narx yo'q ([isBuyable] ga qarang).
  final double? unitPrice;

  /// Baza birliklarida qoldiq; mijozning route omborlari yig'indisi, snapshot.
  final double? stock;

  /// `null` = mahsulot baza birligida sotiladi.
  final SalesUnit? salesUnit;

  /// Paketlardagi qoldiq (3 kasr); [salesUnit] bo'lmasa serverda ham `null`.
  final double? stockInSalesUnits;

  /// Qoldiq yorlig'i: UI shu satrni ko'rsatadi (`"5 кор 3 шт"`), o'zi
  /// hisoblamaydi.
  final String? stockText;

  /// «Рекомендуем» badge.
  final bool featured;

  /// «Хит продаж» badge; tungi job (02:15 Asia/Tashkent) ishlamaguncha `false`
  /// keladi (Q25).
  final bool bestseller;

  /// `null` = hech kim sotib olmagan; `≥ 2` bo'lganda «N клиентов купили»
  /// ko'rsatiladi (Q25).
  final int? orderedByCustomers30d;

  /// Kompaniyada cashback o'chiq bo'lsa maydonning o'zi **kelmaydi** (Q21).
  final double? cashbackPercent;

  /// Bugungi kampaniya ulushi; `0` = kampaniya yo'q.
  ///
  /// **[cashbackPercent] ning ichida allaqachon hisoblangan**, uni
  /// almashtirmaydi (2026-10-24 javobi, §6.3): asosiy 5% + juma 2% bo'lsa
  /// `cashbackPercent: 7`, `cashbackExtraPercent: 2`. Shuning uchun ekranda
  /// «Keshbek 7%» yoziladi va yoniga «+2% bugun» qo'shiladi — ikkisi
  /// qo'shilmaydi.
  final double? cashbackExtraPercent;

  /// End-customer feature yoniq bo'lganda qo'shiladi, o'chiqda maydonlar
  /// **umuman kelmaydi** (§20.5, Q22).
  final double? retailPrice;
  final String? retailCurrencyId;
  final String? retailPriceSource;

  /// Mahsulot savatga tushadimi.
  ///
  /// Qoida modelda, chunki u widgetda emas, **shartnomada**: `unitPrice == null`
  /// = "mavjud emas" va bunday qator baribir `409 ESHOP_NO_PRICE` bilan rad
  /// etiladi (§3, §6.3). Kartochka, mahsulot sahifasi va savatga qo'shish
  /// tugmasi bir xil javobni ko'rishi kerak.
  bool get isBuyable => unitPrice != null;

  /// Cashback badge'i ko'rsatiladimi.
  ///
  /// Kompaniyada cashback o'chirilganda `cashbackPercent` JSON'da **umuman
  /// bo'lmaydi** (Q21), yoniq-u foiz berilmaganda esa `0` keladi — ikkisi ham
  /// "cashback yo'q" degani. Shu ikki holni har bir widgetda alohida tekshirish
  /// o'rniga qoida shu yerda yashaydi.
  bool get hasCashback => (cashbackPercent ?? 0) > 0;

  /// Bugun kampaniya ulushi bormi — «+N% bugun» yozuvi uchun.
  ///
  /// Ulush [cashbackPercent] ichida bo'lgani uchun bu faqat *qo'shimcha
  /// yozuv* uchun kerak, foizni hisoblash uchun emas.
  bool get hasExtraCashback => (cashbackExtraPercent ?? 0) > 0;

  /// Tavsiya etilgan chakana narx bloki ko'rsatiladimi. Feature o'chiq bo'lsa
  /// maydon kelmaydi, shuning uchun tekshiruv modelda — UI «0 so'm» chizmasin.
  bool get hasRetailPrice => retailPrice != null;

  /// Foydalanuvchi ko'radigan birlikdagi qoldiq.
  ///
  /// Paket birligi bo'lsa qoldiq paketlarda ([stockInSalesUnits]), bo'lmasa
  /// baza birligida ([stock]). Tanlash modelda: kartochka, mahsulot sahifasi va
  /// savat bir xil raqamni ko'rsatishi kerak.
  double? get stockInSellingUnit => salesUnit != null ? stockInSalesUnits : stock;

  /// Ro'yxat/grid uchun rasm: `thumbnailUrl`, bo'sh bo'lsa `imageUrl` (§3).
  /// Ikkisi ham bo'sh bo'lsa `null` — placeholder chiziladi.
  String? get listImageUrl => thumbnailUrl ?? imageUrl;

  /// Ekranda ko'rsatiladigan rasm: **to'liq** `imageUrl`, bo'sh bo'lsa
  /// `thumbnailUrl`.
  ///
  /// [listImageUrl] dan farqi tartibda, va buning sababi bor: serverning
  /// `thumbnailUrl` i kvadrat qilib **qirqilgan** — shisha va bankalarning
  /// usti bilan osti kesilib qolyapti (simulatorda tekshirilgan). Eski
  /// ilovada bitta to'liq rasm ishlatilgan va mahsulot butun ko'ringan,
  /// shuning uchun ko'rsatishda to'liq rasm afzal.
  ///
  /// [listImageUrl] o'z joyida qoldirildi: u §3/Q19 dagi kelishuvni
  /// ifodalaydi va backend kichik rasmni tuzatsa, qaytib shunga o'tiladi.
  String? get displayImageUrl => imageUrl ?? thumbnailUrl;

  /// Katalog kartasi va savat qatori uchun rasm: 600 px [mediumUrl], bo'lmasa
  /// [displayImageUrl] (N24).
  ///
  /// To'liq rasm kichik kartaga ortiqcha trafik edi, 150 px [thumbnailUrl]
  /// esa qirqilgan — 600 px nusxa ikkisining o'rtasi. Deploydan oldin maydon
  /// kelmaydi va avvalgidek to'liq rasm ishlatiladi.
  String? get tileImageUrl => mediumUrl ?? displayImageUrl;

  factory Product.fromJson(Map<String, dynamic> json) {
    final unit = json['salesUnit'];
    return Product(
      id: parseIntField(json['id']) ?? 0,
      code: parseNonBlank(json['code']),
      barcode: parseNonBlank(json['barcode']),
      ikpu: parseNonBlank(json['ikpu']),
      name: parseNonBlank(json['name']) ?? '',
      format: parseNonBlank(json['format']),
      categoryId: parseIntField(json['categoryId']),
      categoryName: parseNonBlank(json['categoryName']),
      subcategoryId: parseIntField(json['subcategoryId']),
      subcategoryName: parseNonBlank(json['subcategoryName']),
      brandId: parseIntField(json['brandId']),
      brandName: parseNonBlank(json['brandName']),
      baseUomName: parseNonBlank(json['baseUomName']),
      imageUrl: parseNonBlank(json['imageUrl']),
      thumbnailUrl: parseNonBlank(json['thumbnailUrl']),
      mediumUrl: parseNonBlank(json['mediumUrl']),
      currencyId: parseNonBlank(json['currencyId']),
      unitPrice: parseMoney(json['unitPrice']),
      stock: parseMoney(json['stock']),
      // Obyekt bo'lmagan qiymat (satr, massiv) — buzuq: baza birligida
      // sotiladi deb olinadi.
      salesUnit: unit is Map<String, dynamic> ? SalesUnit.fromJson(unit) : null,
      stockInSalesUnits: parseMoney(json['stockInSalesUnits']),
      stockText: parseNonBlank(json['stockText']),
      featured: parseFlag(json['featured']),
      bestseller: parseFlag(json['bestseller']),
      orderedByCustomers30d: parseIntField(json['orderedByCustomers30d']),
      cashbackPercent: parseMoney(json['cashbackPercent']),
      cashbackExtraPercent: parseMoney(json['cashbackExtraPercent']),
      retailPrice: parseMoney(json['retailPrice']),
      retailCurrencyId: parseNonBlank(json['retailCurrencyId']),
      retailPriceSource: parseNonBlank(json['retailPriceSource']),
    );
  }
}
