import '../core/parsing.dart';
import 'product.dart';

/// `yyyy-MM-dd` → vaqtsiz `DateTime(y, m, d)`. Yaroqsiz bo'lsa `null`.
///
/// Aksiya sanalari kalendar kunlari (oxirgi kun ham kiradi), shuning uchun
/// zona konvertatsiyasi kerak emas: `DateTime(y, m, d)` maydonlarni o'zgarishsiz
/// saqlaydi.
DateTime? _parseDay(Object? value) {
  final s = parseString(value);
  if (s == null) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
  if (m == null) return null;
  final y = int.parse(m[1]!);
  final mo = int.parse(m[2]!);
  final d = int.parse(m[3]!);
  final date = DateTime(y, mo, d);
  // 2026-02-31 kabi sanalar jimgina 03-03 ga o'tib ketmasin.
  if (date.year != y || date.month != mo || date.day != d) return null;
  return date;
}

/// `GET /eshop/promotions` elementi (`EshopPromotionItem`, spec §5).
///
/// [rewardKind] xom satr sifatida saqlanadi (`GIFT` / `DISCOUNT_PERCENT` /
/// `FIXED_PRICE`): server yangi tur qo'shsa ilova yiqilmaydi, ekran oddiy
/// kartochka sifatida [summary] ni ko'rsatadi.
///
/// Aksiyaning qoidasi va auditoriyasi serverdan umuman kelmaydi; telefonda
/// hech narsa hisoblanmaydi — hisob `evaluate` orqali.
class PromotionItem {
  const PromotionItem({
    required this.id,
    required this.code,
    required this.name,
    required this.summary,
    required this.rewardKind,
    required this.dateFrom,
    required this.dateTo,
    required this.standalone,
    this.giftText,
    this.daysOfWeekMask,
    this.imageUrl,
    this.imageThumbnailUrl,
    this.imageMediumUrl,
    this.limitPerCustomer,
    this.limitPeriod,
    this.timesUsed,
    this.timesLeft,
  });

  final int id;
  final String code;
  final String name;

  /// Nima berishi — so'rov tilida; **o'zgartirmasdan** ko'rsatiladi.
  final String summary;
  final String rewardKind;

  /// Faqat `GIFT` uchun: bepul tovarlar so'z bilan.
  final String? giftText;

  /// Birinchi kun (kalendar sanasi, vaqtsiz).
  final DateTime dateFrom;

  /// **Oxirgi** kun (shu kun ham kiradi).
  final DateTime dateTo;

  /// Bit 0 = dushanba ... bit 6 = yakshanba; `null` = har kuni.
  final int? daysOfWeekMask;

  /// «Faqat tanlov bo'yicha, jamlanmaydi»: faqat shu kartochkadan berilgan
  /// buyurtmada, yolg'iz amal qiladi.
  final bool standalone;

  /// Server-nisbiy URL'lar (mahsulot rasmlari kabi).
  final String? imageUrl;
  final String? imageThumbnailUrl;
  final String? imageMediumUrl;

  /// `null` = cheklov yo'q.
  final int? limitPerCustomer;
  final String? limitPeriod;
  final int? timesUsed;
  final int? timesLeft;

  /// `timesLeft == 0` — mijoz limitni to'liq ishlatgan (aksiya ro'yxatda
  /// qoladi). `null` — cheklovsiz, ishlatilgan emas.
  bool get usedUp => timesLeft != null && timesLeft! <= 0;

  /// Elementni o'qiydi, o'qib bo'lmasa `null` (exception yo'q).
  ///
  /// "O'qib bo'lmadi": JSON obyekt emas, `id` musbat butun emas, `name`
  /// bo'sh, yoki sanalardan biri yaroqsiz. Qolgan maydonlar yo'q bo'lsa
  /// element baribir qaytariladi.
  static PromotionItem? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['id']);
    final name = parseNonBlank(raw['name']);
    final dateFrom = _parseDay(raw['dateFrom']);
    final dateTo = _parseDay(raw['dateTo']);
    if (id == null || id <= 0 || name == null) return null;
    if (dateFrom == null || dateTo == null) return null;
    return PromotionItem(
      id: id,
      code: parseNonBlank(raw['code']) ?? '',
      name: name,
      summary: parseNonBlank(raw['summary']) ?? '',
      rewardKind: parseNonBlank(raw['rewardKind']) ?? '',
      giftText: parseNonBlank(raw['giftText']),
      dateFrom: dateFrom,
      dateTo: dateTo,
      daysOfWeekMask: parseIntField(raw['daysOfWeekMask']),
      standalone: parseFlag(raw['standalone']),
      imageUrl: parseNonBlank(raw['imageUrl']),
      imageThumbnailUrl: parseNonBlank(raw['imageThumbnailUrl']),
      imageMediumUrl: parseNonBlank(raw['imageMediumUrl']),
      limitPerCustomer: parseIntField(raw['limitPerCustomer']),
      limitPeriod: parseNonBlank(raw['limitPeriod']),
      timesUsed: parseIntField(raw['timesUsed']),
      timesLeft: parseIntField(raw['timesLeft']),
    );
  }
}

/// Hafta kunlari maskasini `DateTime.monday..DateTime.sunday` (1..7)
/// qiymatlariga aylantiradi. Bit 0 = dushanba. `null` — har kuni.
List<int> promotionWeekdays(int? mask) {
  if (mask == null) {
    return [for (var d = DateTime.monday; d <= DateTime.sunday; d++) d];
  }
  return [
    for (var bit = 0; bit < 7; bit++)
      if (mask & (1 << bit) != 0) DateTime.monday + bit,
  ];
}

/// Aksiya sharti (`conditions[]`). Barcha shartlar birga bajarilishi kerak.
class PromotionCondition {
  const PromotionCondition({
    required this.index,
    required this.measure,
    required this.min,
    required this.setText,
  });

  /// 0 dan boshlanadi; [PromotionProduct.conditionIndexes] shunga ishora qiladi.
  final int index;

  /// `QTY` (baza birligida dona) / `AMOUNT` / `DISTINCT_PRODUCTS`; xom satr.
  final String measure;
  final double min;

  /// Qaysi tovarlar — so'z bilan, o'zgartirmasdan ko'rsatiladi.
  final String setText;

  static PromotionCondition? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final index = parseIntField(raw['index']);
    final min = parseMoney(raw['min']);
    if (index == null || min == null) return null;
    return PromotionCondition(
      index: index,
      measure: parseNonBlank(raw['measure']) ?? '',
      min: min,
      setText: parseNonBlank(raw['setText']) ?? '',
    );
  }
}

/// Aksiya tovari (`products[]`): [product] — `GET /eshop/products` elementining
/// o'zi (narx, qoldiq, birliklar shu yerdan).
class PromotionProduct {
  const PromotionProduct({
    required this.conditionIndexes,
    required this.giftAllowed,
    required this.product,
  });

  /// Tovar qaysi shartlar uchun hisoblanadi; `[]` — faqat bepul tovar.
  final List<int> conditionIndexes;

  /// Bepul tovar sifatida tanlash mumkin.
  final bool giftAllowed;
  final Product product;

  /// Hech bir shartga hisoblanmaydi — faqat sovg'a sifatida ro'yxatda.
  bool get giftOnly => conditionIndexes.isEmpty;

  /// `product` yo'q yoki `id` yaroqsiz bo'lsa `null`.
  static PromotionProduct? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final productRaw = raw['product'];
    if (productRaw is! Map<String, dynamic>) return null;
    final id = parseIntField(productRaw['id']);
    if (id == null || id <= 0) return null;
    return PromotionProduct(
      conditionIndexes: _intList(raw['conditionIndexes']),
      giftAllowed: parseFlag(raw['giftAllowed']),
      product: Product.fromJson(productRaw),
    );
  }
}

/// Aksiya fayli (`files[]`). [url] — **qisqa muddatli imzolangan havola**:
/// darhol ochiladi, saqlanmaydi va keshlanmaydi.
class PromotionFile {
  const PromotionFile({
    required this.id,
    required this.name,
    required this.kind,
    required this.url,
    this.mimeType,
    this.size,
  });

  final int id;
  final String name;
  final String? mimeType;

  /// Bayt; `null` bo'lishi mumkin.
  final int? size;
  final String kind;
  final String url;

  /// `id` yoki `url` yo'q bo'lsa `null` — havolasiz fayl ko'rsatib bo'lmaydi.
  static PromotionFile? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['id']);
    final url = parseNonBlank(raw['url']);
    if (id == null || url == null) return null;
    return PromotionFile(
      id: id,
      name: parseNonBlank(raw['name']) ?? '',
      mimeType: parseNonBlank(raw['mimeType']),
      size: parseIntField(raw['size']),
      kind: parseNonBlank(raw['kind']) ?? '',
      url: url,
    );
  }
}

/// `GET /eshop/promotions/{id}` (`EshopPromotionDetail`, spec §6).
///
/// Ro'yxat maydonlari `null` kelsa `[]`; buzuq elementlar tashlanadi, bitta
/// nuqson butun kartochkani yiqitmaydi. Faqat [promotion] o'qib bo'lmasa
/// [FormatException] tashlanadi — usiz kartochka ma'nosiz.
class PromotionDetail {
  const PromotionDetail({
    required this.promotion,
    required this.conditions,
    required this.repeat,
    required this.giftProductIds,
    required this.products,
    required this.productsTruncated,
    required this.files,
    this.description,
    this.currencyId,
    this.maxTimesPerDocument,
    this.giftQty,
    this.giftChoice,
    this.budgetGiftLeft,
    this.budgetAmountLeft,
  });

  final PromotionItem promotion;

  /// Ofisning uzun matni (oddiy matn, qator uzilishlari bilan).
  final String? description;

  /// Pul shartlari va byudjet valyutasi; `null` — buyurtma valyutasi.
  final String? currencyId;
  final List<PromotionCondition> conditions;

  /// `true` — mukofot har `min` uchun takrorlanadi.
  final bool repeat;
  final int? maxTimesPerDocument;

  /// Faqat `GIFT`: bir qo'llashga bepul dona (baza birligida).
  final double? giftQty;

  /// `SAME_SET` / `LIST` / `SAME_PRODUCT`; xom satr.
  final String? giftChoice;

  /// `LIST` bo'lsa bepul tovarlar id'lari, aks holda `[]`.
  final List<int> giftProductIds;
  final double? budgetGiftLeft;
  final double? budgetAmountLeft;
  final List<PromotionProduct> products;

  /// `true` — tovarlar 500 tadan ko'p, faqat 500 tasi keldi.
  final bool productsTruncated;
  final List<PromotionFile> files;

  factory PromotionDetail.fromJson(Map<String, dynamic> json) {
    final promotion = PromotionItem.tryParse(json['promotion']);
    if (promotion == null) {
      throw const FormatException('Aksiya kartochkasida promotion yaroqsiz');
    }
    return PromotionDetail(
      promotion: promotion,
      description: parseNonBlank(json['description']),
      currencyId: parseNonBlank(json['currencyId']),
      conditions: _parseList(json['conditions'], PromotionCondition.tryParse),
      repeat: parseFlag(json['repeat']),
      maxTimesPerDocument: parseIntField(json['maxTimesPerDocument']),
      giftQty: parseMoney(json['giftQty']),
      giftChoice: parseNonBlank(json['giftChoice']),
      giftProductIds: _intList(json['giftProductIds']),
      budgetGiftLeft: parseMoney(json['budgetGiftLeft']),
      budgetAmountLeft: parseMoney(json['budgetAmountLeft']),
      products: _parseList(json['products'], PromotionProduct.tryParse),
      productsTruncated: parseFlag(json['productsTruncated']),
      files: _parseList(json['files'], PromotionFile.tryParse),
    );
  }
}

List<T> _parseList<T>(Object? raw, T? Function(Object?) parse) {
  if (raw is! List) return const [];
  return [
    for (final e in raw)
      if (parse(e) case final T v) v,
  ];
}

List<int> _intList(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final e in raw)
      if (parseIntField(e) case final int v) v,
  ];
}
