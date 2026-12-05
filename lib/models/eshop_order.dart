import '../core/parsing.dart';
import 'promotion_evaluation.dart';

/// `EshopOrderOutDTO.promotions[]`: buyurtma aksiyadan nima olgani.
///
/// Buyurtmaga ergashadi: ofis tahrirlasa yoki bekor qilsa, keyingi yuklashda
/// yangi holat keladi.
class OrderPromotion {
  const OrderPromotion({
    required this.promotionId,
    required this.times,
    required this.giftEntitled,
    required this.giftQty,
    required this.value,
    this.code,
    this.name,
    this.currencyId,
  });

  final int promotionId;
  final String? code;
  final String? name;
  final int times;

  /// Baza birligida: topilgan / bepul qatorlardagi.
  final double giftEntitled;
  final double giftQty;

  /// [currencyId] dagi qiymat.
  final double value;
  final String? currencyId;

  static OrderPromotion? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['promotionId']);
    if (id == null) return null;
    return OrderPromotion(
      promotionId: id,
      code: parseNonBlank(raw['code']),
      name: parseNonBlank(raw['name']),
      times: parseIntField(raw['times']) ?? 0,
      giftEntitled: parseMoney(raw['giftEntitled']) ?? 0,
      giftQty: parseMoney(raw['giftQty']) ?? 0,
      value: parseMoney(raw['value']) ?? 0,
      currencyId: parseNonBlank(raw['currencyId']),
    );
  }
}

/// `EshopOrderOutDTO.items[]` elementi (§12) — buyurtmaning bitta qatori.
///
/// [qty] va [unitPrice] **qator birligida** keladi (baza birligida emas):
/// "2 кор × 126.00" ko'rinishida ko'rsatiladi, qayta hisoblash kerak emas.
/// [cashbackPercent] / [cashbackAmount] — buyurtma paytida muzlatilgan
/// qiymatlar, buyurtma sarlavhasining valyutasida.
class EshopOrderItem {
  const EshopOrderItem({
    required this.productId,
    this.productCode,
    this.productName,
    this.qty,
    this.unitPrice,
    this.amount,
    this.uomId,
    this.uomName,
    this.cashbackPercent,
    this.cashbackAmount,
    this.promoRole,
    this.promoId,
    this.free = false,
    this.discountAmount,
    this.amountTotal,
  });

  /// `GIFT` / `DISCOUNT` / `null` (oddiy qator).
  final String? promoRole;
  final int? promoId;

  /// Bepul qator: narx va summa ko'rsatilmaydi. Yo'q/null (eski buyurtma) —
  /// `false`.
  final bool free;

  /// Qatorning chegirmasi (aksiya yoki ofis).
  final double? discountAmount;

  /// `amount − discountAmount`; bepul qatorda `0`.
  final double? amountTotal;

  /// Mijoz to'laydigan summa; eski javobda `amountTotal` yo'q — [amount].
  double? get payable => amountTotal ?? amount;

  final int productId;
  final String? productCode;
  final String? productName;
  final double? qty;
  final double? unitPrice;
  final double? amount;
  final int? uomId;
  final String? uomName;
  final double? cashbackPercent;
  final double? cashbackAmount;

  factory EshopOrderItem.fromJson(Map<String, dynamic> json) => EshopOrderItem(
        productId: parseIntField(json['productId']) ?? 0,
        productCode: parseNonBlank(json['productCode']),
        productName: parseNonBlank(json['productName']),
        qty: parseMoney(json['qty']),
        unitPrice: parseMoney(json['unitPrice']),
        amount: parseMoney(json['amount']),
        uomId: parseIntField(json['uomId']),
        uomName: parseNonBlank(json['uomName']),
        cashbackPercent: parseMoney(json['cashbackPercent']),
        cashbackAmount: parseMoney(json['cashbackAmount']),
        promoRole: parseNonBlank(json['promoRole']),
        promoId: parseIntField(json['promoId']),
        free: parseFlag(json['free']),
        discountAmount: parseMoney(json['discountAmount']),
        amountTotal: parseMoney(json['amountTotal']),
      );

  /// Ro'yxat uchun: qatorni o'qiydi, o'qib bo'lmasa `null` (exception yo'q).
  ///
  /// "O'qib bo'lmadi" ataylab tor: element JSON obyekt emas, yoki `productId`
  /// yo'q / musbat butun son emas. Boshqa maydonlar yo'q bo'lsa qator baribir
  /// qaytariladi — mijoz haqiqatan bergan qatorni ro'yxatdan yashirish uni
  /// sarlavhadagi `totalAmount` bilan ziddiyatga olib keladi; `productId` siz
  /// esa qator mahsulot sahifasiga ham, qayta buyurtmaga ham yaramaydi.
  static EshopOrderItem? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final productId = parseIntField(raw['productId']);
    if (productId == null || productId <= 0) return null;
    return EshopOrderItem.fromJson(raw);
  }
}

/// `EshopOrderOutDTO` (§12) — `POST /eshop/orders`, `GET /eshop/orders` va
/// `GET /eshop/orders/{id}` qaytaradigan buyurtma obyekti.
///
/// **Mijoz buyurtmani ilovadan bekor ham, tahrir ham qila olmaydi** (Q53,
/// Q54): serverda bunday endpoint yo'q, bekor qilishni ofis bajaradi. Shuning
/// uchun bu modelda "bekor qilish" / "tahrirlash" amali **yo'q** va
/// qo'shilmaydi ham — model ilova qila oladigan ishlarni ko'rsatadi, aks holda
/// ekranlar mavjud bo'lmagan chaqiruvga tugma chizib qo'yardi.
///
/// Summalar telefonda qayta hisoblanmaydi: yakuniy raqamlar shu javobdan
/// olinadi (§7).
///
/// Buzuq maydon exception tashlamaydi: bitta nuqson butun buyurtmalar
/// ro'yxatini bo'shatib qo'ymasligi kerak.
class EshopOrder {
  const EshopOrder({
    required this.id,
    required this.status,
    required this.items,
    required this.invoiceIds,
    this.orderNumber,
    this.orderDate,
    this.deliveryDate,
    this.currencyId,
    this.totalAmount,
    this.notes,
    this.customerLocationId,
    this.customerLocationAddress,
    this.paymentMethod,
    this.creditUntilDate,
    this.paymentNotes,
    this.cashbackCurrencyId,
    this.cashbackAmount,
    this.cashbackHoldAmount,
    this.promotionId,
    this.promotions = const [],
    this.promotionAdjustments = const [],
  });

  /// Buyurtma aksiya kartochkasidan berilgan bo'lsa — shu aksiya; oddiy
  /// savatda `null`.
  final int? promotionId;

  /// Buyurtma olgan aksiyalar; hech qachon `null`.
  final List<OrderPromotion> promotions;

  /// Faqat `POST /eshop/orders` javobida: server bepul qatorlarni qisqartirdi,
  /// olib tashladi yoki qo'shdi. Ro'yxat/tafsilot/replayda `[]`.
  final List<PromotionAdjustment> promotionAdjustments;

  final int id;

  /// `DRAFT` / `ACCEPTED` / `PROCESSING` / `SHIPPED` / `DELIVERED` /
  /// `COMPLETED` / `CANCELLED`.
  ///
  /// Xom satr sifatida saqlanadi: server yangi status qo'shsa ilova yiqilmaydi
  /// — faqat [isActive] va [isArchived] ikkisi ham `false` bo'ladi (pastga
  /// qarang). Buzuq/yo'q qiymat ham shu holatga tushadi.
  final String status;

  /// Qatorlar; o'qib bo'lmaganlari tashlab ketilgan.
  final List<EshopOrderItem> items;

  /// Shu buyurtmadan chiqqan **posted** hisob-fakturalar id'lari; bo'sh
  /// bo'lishi mumkin. Legacy `invoice_id` ning o'rni.
  final List<int> invoiceIds;

  /// Masalan `"SO-009012"`.
  final String? orderNumber;

  /// `LocalDate` — Toshkent devor-soati freymida (`lib/core/parsing.dart`).
  ///
  /// Buyurtmada vaqt belgisi **yo'q**, faqat sana (Q123, N20).
  final DateTime? orderDate;

  final DateTime? deliveryDate;

  /// Buyurtma valyutasi — [cashbackCurrencyId] dan farq qilishi mumkin.
  final String? currencyId;

  final double? totalAmount;
  final String? notes;
  final int? customerLocationId;
  final String? customerLocationAddress;

  /// `CASH_ON_DELIVERY` / `CARD` / `CASHBACK` / `CREDIT`. Ofis kiritgan
  /// buyurtmalarda `null`.
  final String? paymentMethod;

  /// Faqat `CREDIT` da to'ldiriladi, aks holda `null`.
  final DateTime? creditUntilDate;

  final String? paymentNotes;

  /// Kompaniyaning cashback valyutasi; buyurtma [currencyId] dan farq qilishi
  /// mumkin.
  final String? cashbackCurrencyId;

  /// Buyurtma topishi kutilgan cashback; cashback o'chiq yoki v2 dan oldingi
  /// buyurtmalarda `null`.
  final double? cashbackAmount;

  /// `paymentMethod = CASHBACK` da hamyonda bloklangan summa.
  final double? cashbackHoldAmount;

  /// Active tab'i statuslari (Q52 — yakuniy).
  ///
  /// Bu ro'yxat §21.3 dagi eski taklifni **bekor qiladi**: unda `DELIVERED`
  /// arxivda turardi, Q52 esa uni Active'da qoldirgan — "yetkazildi" hali
  /// yopilmagan buyurtma, mijoz uni faol ishlar orasida ko'rishi kerak.
  /// `SHIPPED` / `DELIVERED` faqat ofis qo'lda ko'chirganda paydo bo'ladi.
  /// Buyurtmani onlayn to'lash mumkinmi.
  ///
  /// Serverning to'lanadigan statuslari: `DRAFT`, `ACCEPTED`, `PROCESSING`
  /// (`ESHOP_API_PAYMENTS.md` §3). `SHIPPED` va `DELIVERED` faol tab'da
  /// turadi-yu, to'lov uchun yopiq — shuning uchun bu ro'yxat
  /// [activeStatuses] dan **alohida**, ularni birlashtirish mijozga
  /// ishlamaydigan tugma ko'rsatardi.
  bool get isPayable =>
      status == 'DRAFT' || status == 'ACCEPTED' || status == 'PROCESSING';

  static const Set<String> activeStatuses = {
    'DRAFT',
    'ACCEPTED',
    'PROCESSING',
    'SHIPPED',
    'DELIVERED',
  };

  /// Archive tab'i statuslari (Q52). Legacy "Denied" = `CANCELLED` (§21.3).
  static const Set<String> archivedStatuses = {'COMPLETED', 'CANCELLED'};

  /// Buyurtma Active tab'ida ko'rinadi.
  bool get isActive => activeStatuses.contains(status);

  /// Buyurtma Archive tab'ida ko'rinadi.
  ///
  /// [isActive] ning teskarisi **emas**: ikkala ro'yxatda ham yo'q status
  /// (server yangi qiymat qo'shsa) hech qaysi tab'ga qo'shilmaydi — noma'lum
  /// buyurtmani arxivga tashlab, mijozdan yashirgandan ko'ra, ikki tab'da ham
  /// ko'rsatmaslik aniqroq xato bo'ladi va darhol sezildi.
  bool get isArchived => archivedStatuses.contains(status);

  /// Print tugmasi chiziladimi.
  ///
  /// Hisob-faktura bo'lmasa (`invoiceIds` bo'sh) chop etish uchun hujjat yo'q:
  /// tugma bosilsa server hech narsa qaytarmaydi, shuning uchun u umuman
  /// ko'rsatilmaydi.
  bool get canPrint => invoiceIds.isNotEmpty;

  factory EshopOrder.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = <EshopOrderItem>[];
    if (rawItems is List) {
      for (final entry in rawItems) {
        // Buzuq qator butun buyurtmani yo'qotmaydi: faqat o'sha qator
        // tushib qoladi.
        final item = EshopOrderItem.tryParse(entry);
        if (item != null) items.add(item);
      }
    }

    final rawInvoices = json['invoiceIds'];
    final invoiceIds = <int>[];
    if (rawInvoices is List) {
      for (final entry in rawInvoices) {
        final invoiceId = parseIntField(entry);
        // `0` yoki manfiy id bilan print chaqiruvi `404` beradi: bunday
        // element print tugmasini yoqmasligi kerak.
        if (invoiceId != null && invoiceId > 0) invoiceIds.add(invoiceId);
      }
    }

    return EshopOrder(
      id: parseIntField(json['id']) ?? 0,
      status: parseNonBlank(json['status']) ?? '',
      items: items,
      invoiceIds: invoiceIds,
      orderNumber: parseNonBlank(json['orderNumber']),
      orderDate: parseServerDateTime(parseString(json['orderDate'])),
      deliveryDate: parseServerDateTime(parseString(json['deliveryDate'])),
      currencyId: parseNonBlank(json['currencyId']),
      totalAmount: parseMoney(json['totalAmount']),
      notes: parseNonBlank(json['notes']),
      customerLocationId: parseIntField(json['customerLocationId']),
      customerLocationAddress: parseNonBlank(json['customerLocationAddress']),
      paymentMethod: parseNonBlank(json['paymentMethod']),
      creditUntilDate: parseServerDateTime(parseString(json['creditUntilDate'])),
      paymentNotes: parseNonBlank(json['paymentNotes']),
      cashbackCurrencyId: parseNonBlank(json['cashbackCurrencyId']),
      cashbackAmount: parseMoney(json['cashbackAmount']),
      cashbackHoldAmount: parseMoney(json['cashbackHoldAmount']),
      promotionId: parseIntField(json['promotionId']),
      promotions: _parseList(json['promotions'], OrderPromotion.tryParse),
      promotionAdjustments: _parseList(
        json['promotionAdjustments'],
        PromotionAdjustment.tryParse,
      ),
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
