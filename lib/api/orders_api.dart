import 'dart:typed_data';

import '../core/api_client.dart';
import '../core/api_config.dart';
import '../core/api_exception.dart';
import '../models/credit_limit.dart';
import '../models/customer_location.dart';
import '../models/eshop_order.dart';

/// Active tab'i uchun `status` filtri (Q52 — **yakuniy**).
///
/// Q52 §21.3 dagi eski taklifni bekor qiladi: u yerda `DELIVERED` arxivda
/// turardi. Ro'yxat shu yerda [List] ko'rinishida turadi, chunki u
/// to'g'ridan-to'g'ri query'ga tushadi va takrorlanadigan `status`
/// parametrlarining tartibi shundan chiqadi; [EshopOrder.activeStatuses] esa
/// o'sha statuslarning tekshiruv uchun [Set] nusxasi.
const List<String> kActiveOrderStatuses = [
  'DRAFT',
  'ACCEPTED',
  'PROCESSING',
  'SHIPPED',
  'DELIVERED',
];

/// Archive tab'i uchun `status` filtri (Q52 — **yakuniy**). Legacy "Denied" =
/// `CANCELLED` (§21.3).
const List<String> kArchiveOrderStatuses = ['COMPLETED', 'CANCELLED'];

/// Checkout va buyurtmalar endpointlari: `/eshop/locations`,
/// `/eshop/credit-limit`, `/eshop/orders`, `/eshop/orders/{id}` va
/// `/eshop/mixed-invoice/{id}/print`.
///
/// Yupqa qobiq: headerlar, `401` da refresh va xatolarni [ApiException] ga
/// aylantirish [ApiClient] da. Bu yerda endpoint yo'llari, so'rov tanasini
/// qurish va javobni modelga aylantirish.
///
/// `409` xatolari **tarjima qilinmaydi**: ular `businessRule` si bilan
/// chaqiruvchiga o'tib ketadi ([create] ga qarang). Savat qoidalari (narx,
/// birlik, miqdor) ham bu yerda emas — bu qatlam savat haqida hech narsa
/// bilmaydi.
class OrdersApi {
  OrdersApi(this._client);

  final ApiClient _client;

  /// So'rov tanasiga tushadigan qator maydonlari — **faqat shu beshtasi**
  /// (`promoRole`, `promoId` — faqat sovg'a qatorida).
  ///
  /// Oq ro'yxat ataylab: `unitPrice` yuborilsa server uni e'tiborsiz
  /// qoldiradi (§8.1, §21.5), ya'ni narxni clientda hisoblab yuborish
  /// taqiqlangan. Chaqiruvchi savat qatorini to'g'ridan-to'g'ri uzatganda
  /// (ichida narx va summa bo'lishi mumkin) ular shu yerda tushib qoladi —
  /// aks holda tanada "server qabul qilmaydigan narx" paydo bo'lib, keyingi
  /// o'quvchi uni ishlayotgan deb o'ylardi. Legacy maydonlar (`payType`,
  /// `payedSumm`, `itogSumm`, …) ham shu sababdan o'tmaydi.
  static const List<String> _itemFields = [
    'productId',
    'qty',
    'uomId',
    'promoRole',
    'promoId',
  ];

  /// [list] bir sahifada so'raydigan maksimal buyurtma soni.
  ///
  /// Bu endpoint uchun maksimum hujjatda **ko'rsatilmagan** (§13), shuning
  /// uchun o'ylab topilgan kattaroq chegara o'rniga katalogning ma'lum
  /// chegarasi (`CatalogApi.maxPageSize`) qayta ishlatiladi: server kattasini
  /// jimgina kesib tashlasa, chaqiruvchi "sahifa to'liq keldi" deb o'ylab
  /// buyurtmalarni yo'qotardi.
  static const int maxPageSize = 100;

  /// Yetkazib berish manzillari: `GET /eshop/locations`.
  ///
  /// Parametr yo'q. Bo'sh ro'yxat — mijozda manzil yo'q: buyurtma
  /// `customerLocationId` siz yuboriladi (§12.2). Bo'sh bo'lmasa esa id
  /// **majburiy**, serverda qat'iy (Q49).
  ///
  /// Omborsiz mijozda ham ishlaydi: `409 ESHOP_NO_ROUTE_WAREHOUSE` faqat
  /// katalog va buyurtma berishda chiqadi (Q126).
  Future<List<CustomerLocation>> locations() async {
    final raw = await _client.getList('/eshop/locations');
    final items = <CustomerLocation>[];
    for (final entry in raw) {
      // Buzuq element butun pickerni bo'shatib qo'ymaydi: faqat o'sha manzil
      // tushib qoladi. `id` siz manzil chaqiruvchiga foydasiz — uni yuborish
      // `400 Manzil tanlanishi shart` beradi.
      if (entry is! Map<String, dynamic>) continue;
      final location = CustomerLocation.fromJson(entry);
      if (location.id <= 0) continue;
      items.add(location);
    }
    return items;
  }

  /// Kredit limiti: `GET /eshop/credit-limit`.
  ///
  /// Parametr yo'q. Summalar **USD** da (Q68). Har bir muvaffaqiyatli
  /// buyurtmadan keyin va pull-to-refresh da qayta o'qiladi.
  Future<CreditLimit> creditLimit() async {
    final json = await _client.getObject('/eshop/credit-limit');
    return CreditLimit.fromJson(json);
  }

  /// Buyurtma berish: `POST /eshop/orders` (§11).
  ///
  /// [clientRequestId] — UUID v4, "Buyurtma berish" bosilganda bir marta
  /// generatsiya qilinadi, pending buyurtma bilan saqlanadi va **har bir
  /// retry'da o'sha qiymat** qayta yuboriladi (§19). Idempotentlik oynasi
  /// abadiy (Q120), shuning uchun yangi buyurtma har safar yangi UUID oladi.
  ///
  /// [items] elementi: `productId` (shart), `qty` (shart), `uomId` (faqat
  /// baza birligi bo'lmaganda), `promoRole`/`promoId` (faqat bepul qatorda). Boshqa kalitlar tanaga tushmaydi
  /// ([_itemFields] ga qarang) — xususan **`unitPrice` hech qachon
  /// yuborilmaydi**.
  ///
  /// Berilmagan ixtiyoriy maydonlar tanaga **qo'shilmaydi** ham: `null`
  /// qiymatli maydon serverda "bo'sh qiymat berildi" bo'lib, masalan
  /// `customerLocationId: null` manzilni tanlamaslik bo'lib qolardi.
  ///
  /// Chaqiruvchi ushlashi kerak bo'lgan `409` lar (hammasi `businessRule` da,
  /// `errorCode` emas — jonli serverda u umumiy `DOC_BUSINESS_VIOLATION`):
  /// - `ESHOP_NO_PRICE` — ayrim mahsulotlar narxsiz, savatni yangilash kerak;
  /// - `ESHOP_UNIT_NOT_ALLOWED` — eskirgan savat, mahsulotni qayta yuklash;
  /// - `ESHOP_QTY_NOT_WHOLE_UNIT` — paket birligida kasr miqdor (Q42);
  /// - `CREDIT_LIMIT_EXCEEDED` — raqamlar `extra` da (`creditLimit`,
  ///   `currentDebt`, `openOrders`, `thisOrder`, `availableLimit`,
  ///   `currencyId`) va ular **USD** da (Q68); savat saqlanadi;
  /// - `ESHOP_DELIVERY_DATE_REQUIRED` — `CASH_ON_DELIVERY` uchun sana so'rash.
  ///
  /// Throws [ArgumentError] agar [items] bo'sh yoki [clientRequestId] bo'sh
  /// bo'lsa; qolgan hollarda [ApiException] (yoki [SessionExpired]).
  Future<EshopOrder> create({
    required String clientRequestId,
    required List<Map<String, Object>> items,
    required String paymentMethod,
    int? customerLocationId,
    String? deliveryDate,
    String? notes,
    String? creditUntilDate,
    String? paymentNotes,
    int? promotionId,
  }) async {
    // Ikkisi ham serverda `400` bo'lardi, lekin so'rov ketmaydi: bo'sh savat
    // bilan "Buyurtma berish" bosilishi ilovaning o'z xatosi, mijozga esa
    // serverning texnik matni ko'rsatilardi. Bo'sh `clientRequestId` dan
    // esa idempotentlik butunlay yo'qoladi — javob yo'qolganda retry
    // **ikkinchi** buyurtma yaratib qo'yardi (§8.1).
    if (items.isEmpty) {
      throw ArgumentError.value(items, 'items', 'savat bo\'sh bo\'lmasligi kerak');
    }
    if (clientRequestId.trim().isEmpty) {
      throw ArgumentError.value(
          clientRequestId, 'clientRequestId', 'bo\'sh bo\'lmasligi kerak');
    }

    final body = <String, Object>{
      'clientRequestId': clientRequestId,
      'paymentMethod': paymentMethod,
      'items': [
        for (final item in items)
          <String, Object>{
            for (final field in _itemFields)
              if (item[field] != null) field: item[field]!,
          },
      ],
    };
    if (customerLocationId != null) body['customerLocationId'] = customerLocationId;
    if (deliveryDate != null) body['deliveryDate'] = deliveryDate;
    if (notes != null) body['notes'] = notes;
    if (creditUntilDate != null) body['creditUntilDate'] = creditUntilDate;
    if (paymentNotes != null) body['paymentNotes'] = paymentNotes;
    // Faqat aksiya kartochkasidan boshlangan buyurtmada (§9.5); oddiy savatda
    // kalit umuman yo'q.
    if (promotionId != null) body['promotionId'] = promotionId;

    // `postObject` 2xx bo'lmagan hamma javobni [ApiException] qiladi, demak
    // bu yergacha yetgan javob **201 yoki 200**. Ikkisi ham muvaffaqiyat:
    // `200` + `Idempotent-Replayed: true` — o'sha `clientRequestId` takror
    // kelgani, ya'ni **ataylab** qayta yuborilgan retry (javob yo'lda
    // yo'qolgan) oldingi buyurtmani qaytardi. Uni xato deb ko'rsatish mijozga
    // "buyurtma o'tmadi" deb aytib, aslida o'tgan buyurtmani ikkinchi marta
    // berishga undardi. Shuning uchun statusga qarab shoxlanmaymiz.
    final json = await _client.postObject('/eshop/orders', body: body);
    return EshopOrder.fromJson(json);
  }

  /// Buyurtmalar ro'yxati: `GET /eshop/orders` (§13).
  ///
  /// [statuses] — **takrorlanadigan** `status` parametri
  /// (`status=DRAFT&status=ACCEPTED…`), vergulli bitta qiymat emas: server
  /// `"DRAFT,ACCEPTED"` ni bitta noma'lum enum deb e'tiborsiz qoldiradi va
  /// filtrsiz ro'yxat qaytarardi — ya'ni Archive tab'ida faol buyurtmalar
  /// ko'rinib ketardi. `ApiClient` query dagi [Iterable] qiymatni aynan
  /// takroriy kalitga yoyadi, shuning uchun bu yerda qo'lda URL qurilmaydi.
  /// Bo'sh ro'yxat — "hammasi": parametr **umuman yuborilmaydi**. Tayyor
  /// to'plamlar: [kActiveOrderStatuses], [kArchiveOrderStatuses].
  ///
  /// Server **eng yangisini birinchi** qaytaradi (§8.3) va boshqa `sort`
  /// parametri yo'q, demak ilova javobni qayta tartiblamasligi kerak: o'z
  /// tartibini qo'ysa, sahifalar ulanganda ro'yxat sakrab, bir xil buyurtma
  /// ikki joyda paydo bo'lardi.
  ///
  /// Buzuq element tashlab ketiladi, `content` ning **o'zi** massiv bo'lmasa
  /// esa [ApiException] — `CatalogApi.search` dagi qoida: jim bo'sh ro'yxat
  /// "buyurtma yo'q" bo'lib ko'rinib, shartnoma buzilishini yashirardi.
  Future<List<EshopOrder>> list({
    List<String> statuses = const [],
    int page = 0,
    int size = 20,
  }) async {
    final query = <String, dynamic>{};
    if (statuses.isNotEmpty) query['status'] = statuses;
    query['page'] = page;
    query['size'] = size > maxPageSize ? maxPageSize : size;

    final json = await _client.getObject('/eshop/orders', query: query);
    final raw = json['content'];
    if (raw is! List) {
      throw ApiException.serverFault('buyurtmalar ro\'yxati massiv emas');
    }
    final orders = <EshopOrder>[];
    for (final entry in raw) {
      try {
        orders.add(EshopOrder.fromJson(entry as Map<String, dynamic>));
      } catch (_) {
        // Element tashlanadi va sababi logga yozilmaydi: javob 2xx, tanasida
        // esa mijozning buyurtmasi turibdi.
        continue;
      }
    }
    return orders;
  }

  /// Buyurtma detali: `GET /eshop/orders/{id}` (§14).
  ///
  /// `404` — noma'lum buyurtma, `403` — boshqa mijozning buyurtmasi. Ikkisi
  /// ham bu yerda **tarjima qilinmaydi**: [ApiException] o'z statusi bilan
  /// chaqiruvchiga o'tadi, chunki ekran ularni "qayta urinib ko'ring" emas,
  /// ro'yxatdan o'chirish / ortga qaytish signali sifatida o'qiydi.
  Future<EshopOrder> byId(int id) async {
    final json = await _client.getObject('/eshop/orders/$id');
    return EshopOrder.fromJson(json);
  }

  /// Hisob-faktura PDF'i: `GET /eshop/mixed-invoice/{invoiceId}/print?format=PDF`.
  ///
  /// [invoiceId] — buyurtmaning `invoiceIds` elementi (§11.5), buyurtma id'si
  /// **emas**. `invoiceIds` bo'sh bo'lsa chop etadigan hujjat yo'q va
  /// chaqiruvchi print tugmasini umuman ko'rsatmasligi kerak
  /// ([EshopOrder.canPrint]).
  ///
  /// **Uzun timeout** (`ApiConfig.longTimeout`): javob JSON emas, serverda
  /// renderlanadigan hujjat — shablon bo'yicha yig'ilishi va o'nlab kilobayt
  /// bo'lib kelishi standart 25 soniyaga sig'masligi mumkin.
  ///
  /// Chaqiruvchi ushlashi kerak bo'lgan xatolar:
  /// - `404` — faktura yo'q, sizniki emas yoki hali posted emas;
  /// - `409 TEMPLATE_MISSING` (`businessRule` da, `errorCode` emas) —
  ///   kompaniya chop etish shablonini sozlamagan. Hujjatda u faqat kassa
  ///   cheki uchun sanalgan, lekin bu yerda ham ushlanadi: sozlanmagan
  ///   shablonda foydalanuvchi "server nosoz" matnini emas, "kompaniyaga
  ///   murojaat qiling" ni ko'rishi kerak.
  ///
  /// Throws [ArgumentError] agar [invoiceId] musbat bo'lmasa — so'rov
  /// yuborilmaydi: `0` yoki manfiy id serverda baribir `404` bo'lardi va
  /// mijozga "faktura topilmadi" deb ko'rsatilib, ilovaning o'z xatosi
  /// serverning xatosiga o'xshab qolardi.
  Future<Uint8List> invoicePdf(int invoiceId) async {
    if (invoiceId <= 0) {
      throw ArgumentError.value(invoiceId, 'invoiceId', 'musbat bo\'lishi kerak');
    }
    return _client.getBytes(
      '/eshop/mixed-invoice/$invoiceId/print',
      query: const {'format': 'PDF'},
      accept: 'application/pdf',
      timeout: ApiConfig.longTimeout,
    );
  }
}
