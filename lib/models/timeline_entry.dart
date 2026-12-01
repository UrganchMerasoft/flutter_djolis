import '../core/parsing.dart';
import 'debt_amount.dart';

/// `GET /eshop/timeline → items[]` qatori (§9) — dashboard tasmasining bitta
/// hujjati.
///
/// ## Eng muhim qoida: yo'q maydon ≠ `null` maydon
///
/// Qator turiga **tegishli bo'lmagan maydonlar JSON'dan umuman tushirib
/// qoldiriladi**, `null` qilib yuborilmaydi (§10.4). Ya'ni `CASH` qatorida
/// `invoiceIds` kaliti **yo'q**, `SALES_ORDER` qatorida `direction` kaliti
/// **yo'q** va hokazo. Shuning uchun:
///
/// - turga xos har bir maydon nullable va uning yo'qligi **normal holat**,
///   xato emas — hech qayerda "ma'lumot yetishmayapti" deb ko'rsatilmaydi;
/// - yo'q maydon hech qachon `0` yoki `''` ga aylanmaydi: `orderId` yo'qligi
///   "buyurtma #0" bo'lib, `cashPlaceName` yo'qligi bo'sh yorliq bo'lib
///   ekranga chiqib ketardi;
/// - [invoiceIds] da `null` (maydon yo'q — bu buyurtma emas) va bo'sh massiv
///   (buyurtma, lekin hali faktura qilinmagan) **ajratiladi**.
///
/// [notes] bu qoidadan tashqarida: hujjat uni "hamma tur" deb belgilaydi,
/// misolda esa u faqat `CASH` qatorida va `null` qiymat bilan turibdi
/// (§11 dagi hal qilinmagan ziddiyat). Ikkala holat ham "izoh yo'q" deb
/// o'qiladi.
///
/// Parse hech qachon exception tashlamaydi.
class TimelineEntry {
  const TimelineEntry({
    required this.docType,
    required this.id,
    required this.totals,
    this.number,
    this.date,
    this.time,
    this.status = '',
    this.source,
    this.notes,
    this.invoiceIds,
    this.orderId,
    this.direction,
    this.cashPlaceName,
    this.accountType,
  });

  /// JSON'dagi `type`: `SALES_ORDER`, `MIXED_INVOICE`, `CASH`,
  /// `CASH_COLLECTION_REQUEST`.
  ///
  /// **Xom satr**, enum emas: server yangi tur qo'shsa tasma yiqilmaydi —
  /// bunday qator [isOrder] / [isInvoice] / [isPayment] larning hech
  /// qaysisiga tushmaydi va umumiy ko'rinishda chiziladi.
  ///
  /// Dart tomonda `type` emas, `docType` deb nomlangan: `type` so'zi tilda
  /// ham, modelning o'z nomida ham band.
  final String docType;

  /// Hujjat id'si — tap harakati (`/eshop/orders/{id}`,
  /// `/eshop/mixed-invoice/{id}`, `/eshop/payments/{id}/print`) shu id bilan
  /// quriladi. Legacy `payment_id` ning o'rni.
  final int id;

  /// Hujjat raqami.
  final String? number;

  /// `LocalDate` — hujjat sanasi; `CASH_COLLECTION_REQUEST` uchun **yig'ish
  /// kuni**. Toshkent devor-soati freymida (`lib/core/parsing.dart`).
  final DateTime? date;

  /// `LocalDateTime` — kiritilgan vaqt va serverning **sort kaliti** (eng
  /// yangisi birinchi). Buyurtmalarda vaqt belgisi boshqa javoblarda yo'q,
  /// shuning uchun yaqin buyurtmalar uchun bu yagona vaqt manbai (N20).
  final DateTime? time;

  /// Buyurtma statusi (§8.2); hisob-faktura va kassa uchun `POSTED`;
  /// `CASH_COLLECTION_REQUEST` uchun `NEW` / `ACCEPTED` / `DONE` /
  /// `CANCELLED`.
  ///
  /// Xom satr: hujjat faktura va to'lov uchun faqat `POSTED` ni sanaydi,
  /// bekor qilingani tasmaga tushadimi — yozilmagan (ochiq bo'shliq), shuning
  /// uchun noma'lum status o'zgarishsiz ko'rsatiladi.
  final String status;

  /// `ESHOP` / `MANUAL` / `CONSIGNMENT` / … — ixtiyoriy yorliq.
  ///
  /// Faqat buyurtma va fakturada bor, boshqa turlarda **maydon yo'q**; bor
  /// bo'lganda ham `null` kelishi mumkin. Konsignatsiya aynan shu yerda
  /// ko'rinadi: `MIXED_INVOICE` + `source = "CONSIGNMENT"` (Q137).
  final String? source;

  /// Hujjat izohi. "Kalit yo'q" ham, `null` ham "izoh yo'q" degani.
  final String? notes;

  /// Valyuta bo'yicha summalar. Buyurtma va faktura **aralash valyutali**
  /// bo'lishi mumkin, shuning uchun hammasi ko'rsatiladi ("100 USD +
  /// 127 000 UZS"); legacy `summ_uzs` / `cur_name` ning o'rni.
  ///
  /// **Bo'sh bo'lishi mumkin** (hujjat buni inkor etmaydi) — summasiz qator
  /// UI ni buzmasligi kerak.
  final List<DebtAmount> totals;

  /// Faqat `SALES_ORDER` da: postlangan hisob-fakturalar id'lari.
  ///
  /// `null` = maydon yo'q, ya'ni bu qator buyurtma emas. Bo'sh massiv =
  /// buyurtma, lekin **hali faktura qilinmagan**. Ikkisi bir xil emas: print
  /// tugmasi faqat ikkinchi holatda ma'noli (bo'sh bo'lsa chop etadigan
  /// hujjat yo'q, lekin keyin paydo bo'ladi).
  final List<int>? invoiceIds;

  /// Faqat `MIXED_INVOICE` da: fakturaning buyurtmasi, bo'lsa.
  final int? orderId;

  /// Faqat `CASH` da: `INFLOW` = mijoz to'ladi, `OUTFLOW` = mijozga
  /// qaytarildi. Xom satr.
  final String? direction;

  /// Faqat `CASH` da: "Payme", "Click", "Kassa", bank nomi …
  ///
  /// **Ofis nomlaydi — ro'yxat hardcode qilinmaydi** (Q73). Ikonka tanlash
  /// uchun ishlatish mumkin, lekin noma'lum nom umumiy ikonkaga tushishi
  /// kerak.
  final String? cashPlaceName;

  /// Faqat `CASH` da: `CASH`, `CARD`, `BANK`, `TERMINAL`, … Xom satr.
  final String? accountType;

  /// Buyurtma qatori — tap `GET /eshop/orders/{id}` ga olib boradi.
  bool get isOrder => docType == 'SALES_ORDER';

  /// Yetkazilgan hisob-faktura — tap `GET /eshop/mixed-invoice/{id}`.
  bool get isInvoice => docType == 'MIXED_INVOICE';

  /// Kassa harakati (legacy `payme` / `click` / `iyb` / `pay` ning o'rni).
  ///
  /// Taqqoslash **aniq tenglik**: `CASH_COLLECTION_REQUEST` ham `CASH` bilan
  /// boshlanadi, lekin u butunlay boshqa qator (inkassatsiya so'rovi) va
  /// to'lov kvitansiyasi chop etilmaydi. `startsWith` bu yerda jim bug
  /// bo'lardi.
  bool get isPayment => docType == 'CASH';

  factory TimelineEntry.fromJson(Map<String, dynamic> json) {
    // `containsKey` emas, qiymat bo'yicha: maydon yo'q ham, `null` ham,
    // buzuq tur ham bu yerda bir xil — "ro'yxat yo'q". Ajratiladigan yagona
    // farq "yo'q" va "bo'sh massiv" orasida, u esa shu tekshiruvdan chiqadi.
    final rawInvoices = json['invoiceIds'];
    List<int>? invoiceIds;
    if (rawInvoices is List) {
      invoiceIds = <int>[];
      for (final entry in rawInvoices) {
        final invoiceId = parseIntField(entry);
        // `0` yoki manfiy id bilan print chaqiruvi `404` beradi.
        if (invoiceId != null && invoiceId > 0) invoiceIds.add(invoiceId);
      }
    }

    return TimelineEntry(
      docType: parseNonBlank(json['type']) ?? '',
      id: parseIntField(json['id']) ?? 0,
      number: parseNonBlank(json['number']),
      date: parseServerDateTime(parseString(json['date'])),
      time: parseServerDateTime(parseString(json['time'])),
      status: parseNonBlank(json['status']) ?? '',
      source: parseNonBlank(json['source']),
      notes: parseNonBlank(json['notes']),
      totals: DebtAmount.listFrom(json['totals']),
      invoiceIds: invoiceIds,
      orderId: parseIntField(json['orderId']),
      direction: parseNonBlank(json['direction']),
      cashPlaceName: parseNonBlank(json['cashPlaceName']),
      accountType: parseNonBlank(json['accountType']),
    );
  }

  /// Ro'yxat elementi: o'qib bo'lmasa `null`.
  ///
  /// Shart ataylab tor — element JSON obyekt emas, `type` yo'q, yoki `id`
  /// musbat emas. Turi noma'lum qator tasmada nima ekani ko'rsatib
  /// bo'lmaydigan qator bo'lardi, id'siz qator esa tap qilib ochilmaydi.
  /// Qolgan maydonlarning yo'qligi normal holat va qatorni tashlatmaydi.
  static TimelineEntry? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final docType = parseNonBlank(raw['type']);
    final id = parseIntField(raw['id']);
    if (docType == null || id == null || id <= 0) return null;
    return TimelineEntry.fromJson(raw);
  }
}

/// `GET /eshop/timeline` javobining tashqi qobig'i (§9).
///
/// Oyna **serverniki**: oxirgi [days] kun, har tur uchun ko'pi bilan
/// [limitPerType] qator (kompaniya sozlamasi, default 2/2 — Q24). Parametr
/// ham, paging ham yo'q, demak "ko'proq ko'rsatish" tugmasini qurib
/// bo'lmaydi: kengroq tarix faqat sverka / to'lovlar ekranlarida (§11).
///
/// [items] serverdan **`time` bo'yicha, eng yangisi birinchi** keladi va
/// ilovada **qayta tartiblanmaydi**.
class TimelineFeed {
  const TimelineFeed({
    required this.items,
    this.fromDate,
    this.days,
    this.limitPerType,
  });

  /// Oynaning boshi (`LocalDate`) — Toshkent devor-soati freymida.
  final DateTime? fromDate;

  /// Oyna kunlari. Nullable: buzuq qiymat `0` bo'lib "0 kunlik tasma"
  /// yorlig'iga aylanmasligi kerak.
  final int? days;

  /// Har tur uchun qatorlar soni; [days] bilan bir xil sababdan nullable.
  final int? limitPerType;

  /// Tasma qatorlari; o'qib bo'lmaganlari tashlab ketilgan.
  final List<TimelineEntry> items;

  factory TimelineFeed.fromJson(Map<String, dynamic> json) {
    final raw = json['items'];
    final items = <TimelineEntry>[];
    if (raw is List) {
      for (final entry in raw) {
        // Buzuq qator butun tasmani yo'qotmaydi: faqat o'sha qator tushib
        // qoladi. `items` ning o'zi massiv bo'lmasa — bu shartnoma
        // buzilishi, uni API qatlami xatoga aylantiradi
        // (`DashboardApi.timeline`), model esa hech qachon tashlamaydi.
        final item = TimelineEntry.tryParse(entry);
        if (item != null) items.add(item);
      }
    }

    return TimelineFeed(
      fromDate: parseServerDateTime(parseString(json['fromDate'])),
      days: parseIntField(json['days']),
      limitPerType: parseIntField(json['limitPerType']),
      items: items,
    );
  }
}
