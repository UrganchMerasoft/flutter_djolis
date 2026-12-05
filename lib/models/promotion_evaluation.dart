import '../core/parsing.dart';

List<int> _intList(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final e in raw)
      if (parseIntField(e) case final int v) v,
  ];
}

/// Serverning tuzatishi: savatdagi (`evaluate`) yoki saqlangan buyurtmadagi
/// (`promotionAdjustments[]`) bepul qator qisqartirildi, olib tashlandi yoki
/// qo'shildi (spec §2, §7).
///
/// [kind] (`GIFT_TRIMMED` / `GIFT_REMOVED` / `GIFT_ADDED`) va [reason] xom
/// satr: server yangi qiymat qo'shsa ilova yiqilmaydi, [text] ko'rsatiladi.
class PromotionAdjustment {
  const PromotionAdjustment({
    required this.key,
    required this.productId,
    required this.kind,
    required this.before,
    required this.after,
    required this.text,
    this.promoId,
    this.reason,
  });

  /// So'rovdagi qatorning `key` i (buyurtmada — `items[]` indeksi).
  final int key;
  final int productId;
  final String kind;
  final int? promoId;

  /// Qator birligida; yo'q bo'lsa `0`.
  final double before;
  final double after;
  final String? reason;

  /// Tayyor matn (bir marta ko'rsatiladi). Bo'sh bo'lishi mumkin — UI uni
  /// chizmaydi, lekin tuzatishning o'zi baribir saqlanadi.
  final String text;

  /// `key` yo'q yoki JSON obyekt emas bo'lsa `null`.
  static PromotionAdjustment? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final key = parseIntField(raw['key']);
    if (key == null) return null;
    return PromotionAdjustment(
      key: key,
      productId: parseIntField(raw['productId']) ?? 0,
      kind: parseNonBlank(raw['kind']) ?? '',
      promoId: parseIntField(raw['promoId']),
      before: parseMoney(raw['before']) ?? 0,
      after: parseMoney(raw['after']) ?? 0,
      reason: parseNonBlank(raw['reason']),
      text: parseNonBlank(raw['text']) ?? '',
    );
  }
}

/// `evaluate` javobidagi `applied[]` elementi: `{ "applied": {...}, "text" }`.
///
/// Dvigatel uchun mo'ljallangan maydonlar (`version`, `type`, `giftSet`, ...)
/// o'qilmaydi.
class AppliedPromotion {
  const AppliedPromotion({
    required this.promotionId,
    required this.times,
    required this.giftEntitled,
    required this.giftGiven,
    required this.giftUnclaimed,
    required this.value,
    required this.lineKeys,
    required this.text,
    this.name,
    this.rewardKind,
    this.discountPercent,
    this.currencyId,
  });

  final int promotionId;
  final String? name;

  /// `GIFT` / `DISCOUNT_PERCENT` / `FIXED_PRICE`; xom satr.
  final String? rewardKind;

  /// Necha marta qo'llandi.
  final int times;

  /// Bepul dona (baza birligida): topilgan / bepul qatorlarda turgan /
  /// hali tanlanmagan.
  final double giftEntitled;
  final double giftGiven;
  final double giftUnclaimed;

  /// Foiz aksiyasi uchun.
  final double? discountPercent;

  /// Bepul qatorlardagi tovarlar narxi (yoki chegirma puli) [currencyId] da.
  final double value;
  final String? currencyId;

  /// Aksiya hisoblagan qatorlar (`key`).
  final List<int> lineKeys;

  /// Serverdan tayyor matn; o'zgartirmasdan ko'rsatiladi.
  final String text;

  static AppliedPromotion? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final a = raw['applied'];
    if (a is! Map<String, dynamic>) return null;
    final id = parseIntField(a['promotionId']);
    if (id == null) return null;
    return AppliedPromotion(
      promotionId: id,
      name: parseNonBlank(a['name']),
      rewardKind: parseNonBlank(a['rewardKind']),
      times: parseIntField(a['times']) ?? 0,
      giftEntitled: parseMoney(a['giftEntitled']) ?? 0,
      giftGiven: parseMoney(a['giftGiven']) ?? 0,
      giftUnclaimed: parseMoney(a['giftUnclaimed']) ?? 0,
      discountPercent: parseMoney(a['discountPercent']),
      value: parseMoney(a['value']) ?? 0,
      currencyId: parseNonBlank(a['currencyId']),
      lineKeys: _intList(a['lineKeys']),
      text: parseNonBlank(raw['text']) ?? '',
    );
  }
}

/// `notApplied[]`: ko'rib chiqilgan, lekin berilmagan aksiya.
class NotAppliedPromotion {
  const NotAppliedPromotion({
    required this.promotionId,
    required this.reason,
    this.name,
    this.blockedByPromotionId,
  });

  final int promotionId;
  final String? name;

  /// Xom satr (`CUSTOMER_LIMIT_REACHED`, `BUDGET_EXHAUSTED`,
  /// `NOT_COMBINABLE`, `NOT_SELECTED`, ...).
  final String reason;
  final int? blockedByPromotionId;

  static NotAppliedPromotion? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['promotionId']);
    if (id == null) return null;
    return NotAppliedPromotion(
      promotionId: id,
      name: parseNonBlank(raw['name']),
      reason: parseNonBlank(raw['reason']) ?? '',
      blockedByPromotionId: parseIntField(raw['blockedByPromotionId']),
    );
  }
}

/// `hints[]`: `{ "hint": { "promotionId", "kind", ... }, "text" }`.
class PromotionHint {
  const PromotionHint({
    required this.promotionId,
    required this.kind,
    required this.text,
  });

  final int promotionId;

  /// `QUALIFY` / `NEXT_LEVEL` / `NEXT_TIER`; xom satr.
  final String kind;
  final String text;

  static PromotionHint? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final h = raw['hint'];
    if (h is! Map<String, dynamic>) return null;
    final id = parseIntField(h['promotionId']);
    if (id == null) return null;
    return PromotionHint(
      promotionId: id,
      kind: parseNonBlank(h['kind']) ?? '',
      text: parseNonBlank(raw['text']) ?? '',
    );
  }
}

/// `lines[]`: so'rovdagi qator `key` bo'yicha nimaga aylanadi.
class PromotionLineResult {
  const PromotionLineResult({
    required this.key,
    this.promoRole,
    this.promoId,
    this.qty,
  });

  final int key;

  /// `GIFT` / `DISCOUNT` / `null` (oddiy qator).
  final String? promoRole;
  final int? promoId;

  /// `GIFT` qator uchun ruxsat etilgan miqdor (qator birligida); `0` — olib
  /// tashlanadi.
  final double? qty;

  static PromotionLineResult? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final key = parseIntField(raw['key']);
    if (key == null) return null;
    return PromotionLineResult(
      key: key,
      promoRole: parseNonBlank(raw['promoRole']),
      promoId: parseIntField(raw['promoId']),
      qty: parseMoney(raw['qty']),
    );
  }
}

/// `gifts[]`: savatga hali qo'yilmagan bepul tovar (spec §7, javoblar §2).
class GiftDue {
  const GiftDue({
    required this.promotionId,
    required this.qtyDue,
    required this.boughtProductIds,
    this.giftChoice,
    this.productId,
    this.allowedProductIds,
  });

  final int promotionId;
  final String? giftChoice;

  /// Qo'shilishi kerak bepul dona (baza birligida).
  final double qtyDue;

  /// Berilgan bo'lsa — aynan bitta tovar mumkin, ilova o'zi qo'shadi.
  final int? productId;

  /// `LIST` uchun; `SAME_SET` da `null` (kartochkaning `giftAllowed` tovarlari).
  final List<int>? allowedProductIds;
  final List<int> boughtProductIds;

  /// Mijoz sovg'ani o'zi tanlashi kerak.
  bool get needsChoice => productId == null && qtyDue > 0;

  static GiftDue? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['promotionId']);
    if (id == null) return null;
    return GiftDue(
      promotionId: id,
      giftChoice: parseNonBlank(raw['giftChoice']),
      qtyDue: parseMoney(raw['qtyDue']) ?? 0,
      productId: parseIntField(raw['productId']),
      allowedProductIds: raw['allowedProductIds'] is List
          ? _intList(raw['allowedProductIds'])
          : null,
      boughtProductIds: _intList(raw['boughtProductIds']),
    );
  }
}

/// `POST /eshop/promotions/evaluate` javobi (`EshopPromotionEvaluateOut`,
/// spec §7). Hech narsa saqlanmaydi; summalar serverniki, telefonda
/// hisoblanmaydi.
///
/// Ro'yxatlar `null` kelsa `[]`, buzuq elementlar tashlanadi. Summa maydonlari
/// eski deployda yo'q bo'lishi mumkin — `null`, xato emas.
class PromotionEvaluation {
  const PromotionEvaluation({
    required this.applied,
    required this.notApplied,
    required this.hints,
    required this.lines,
    required this.adjustments,
    required this.gifts,
    this.subtotalAmount,
    this.discountAmount,
    this.totalAmount,
    this.currencyId,
  });

  final List<AppliedPromotion> applied;
  final List<NotAppliedPromotion> notApplied;
  final List<PromotionHint> hints;
  final List<PromotionLineResult> lines;
  final List<PromotionAdjustment> adjustments;
  final List<GiftDue> gifts;

  /// Pullik qatorlar, aksiya chegirmalaridan oldin.
  final double? subtotalAmount;

  /// Aksiya chegirmalari; bepul tovarlar qiymati bunga kirmaydi.
  final double? discountAmount;

  /// Mijoz to'laydigan summa.
  final double? totalAmount;

  /// Uch summaning valyutasi.
  final String? currencyId;

  /// «Ваша выгода»: faqat javob valyutasidagi `value` lar yig'indisi (boshqa
  /// valyutadagi qator qo'shilmaydi).
  double get benefit => applied
      .where((a) => a.currencyId == currencyId)
      .fold(0.0, (sum, a) => sum + a.value);

  /// Jim «... qo'llanmadi» qatori uchun: **faqat** `CUSTOMER_LIMIT_REACHED`
  /// va `BUDGET_EXHAUSTED` (allowlist). Boshqa sabablar — `NOT_COMBINABLE`,
  /// `NOT_SELECTED` va serverga keyin qo'shiladigan noma'lumlari ham —
  /// ko'rsatilmaydi.
  List<NotAppliedPromotion> get quietNotApplied => [
        for (final n in notApplied)
          if (_quietReasons.contains(n.reason)) n,
      ];

  static const Set<String> _quietReasons = {
    'CUSTOMER_LIMIT_REACHED',
    'BUDGET_EXHAUSTED',
  };

  /// Kamida bitta sovg'ani mijoz tanlashi kerak.
  bool get needsGiftChoice => gifts.any((g) => g.needsChoice);

  factory PromotionEvaluation.fromJson(Map<String, dynamic> json) =>
      PromotionEvaluation(
        applied: parseList(json['applied'], AppliedPromotion.tryParse),
        notApplied: parseList(json['notApplied'], NotAppliedPromotion.tryParse),
        hints: parseList(json['hints'], PromotionHint.tryParse),
        lines: parseList(json['lines'], PromotionLineResult.tryParse),
        adjustments:
            parseList(json['adjustments'], PromotionAdjustment.tryParse),
        gifts: parseList(json['gifts'], GiftDue.tryParse),
        subtotalAmount: parseMoney(json['subtotalAmount']),
        discountAmount: parseMoney(json['discountAmount']),
        totalAmount: parseMoney(json['totalAmount']),
        currencyId: parseNonBlank(json['currencyId']),
      );
}
