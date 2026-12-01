import '../core/parsing.dart';

/// `GET /eshop/credit-limit` javobi (§9) — checkout oldidagi kredit holati.
///
/// Summalar **har doim USD** da: bu serverning baza valyutasi va u katalog
/// valyutasidan farq qilishi mumkin (Q68, §15 dagi ziddiyat §21.10 foydasiga
/// hal qilingan). Valyuta kursi endpointi **yo'q** (Q119, N19), demak savat
/// summasini USD ga o'girib limitdan oshganini o'zimiz hisoblab bo'lmaydi:
/// katalog boshqa valyutada bo'lsa ilova faqat **ogohlantira** oladi, "limitdan
/// shuncha oshdingiz" deb aytolmaydi. Aniq raqamlar faqat serverning
/// `409 CREDIT_LIMIT_EXCEEDED` javobida keladi (§11).
///
/// Shu sababli savat summasini o'zimiz hisoblab checkout'ni **bloklamaymiz**:
/// qarorni serverga qoldiramiz (§10.1).
///
/// Buzuq maydon exception tashlamaydi, `null` deb o'qiladi: kredit bloki
/// ko'rinmay qolishi checkout'ni ochilmay qoldirishdan arzon.
class CreditLimit {
  const CreditLimit({
    required this.hasLimit,
    required this.exceeded,
    required this.enforced,
    required this.currencyId,
    this.creditLimit,
    this.currentDebt,
    this.openOrders,
    this.availableLimit,
    this.asOfDate,
    this.creditOrderingOpen = true,
    this.creditCutoffDay,
    this.creditReopensOn,
    this.serverDate,
  });

  /// `false` → mijozda limit sozlanmagan: blok butunlay yashiriladi va
  /// [creditLimit] / [availableLimit] `null` bo'lib keladi.
  final bool hasLimit;

  /// Tuzatishlar bilan amaldagi limit. [hasLimit] `false` da `null`.
  final double? creditLimit;

  /// Qarz; manfiy qiymat — oldindan to'langan.
  final double? currentDebt;

  /// Hali hisob-fakturaga aylanmagan buyurtmalar summasi.
  final double? openOrders;

  /// `creditLimit − currentDebt − openOrders`; **manfiy bo'lishi mumkin**.
  /// [hasLimit] `false` da `null`.
  final double? availableLimit;

  /// Mijoz limitdan oshib ketgan.
  final bool exceeded;

  /// `true` → limitdan oshgan buyurtma `409 CREDIT_LIMIT_EXCEEDED` bilan rad
  /// etiladi; `false` → raqamlar faqat ma'lumot uchun (Q67).
  final bool enforced;

  /// Serverning baza valyutasi — hujjat bo'yicha **har doim `USD`** (Q68).
  ///
  /// Server bermasa bo'sh satr qoladi va `USD` deb **o'ylab topilmaydi**:
  /// noto'g'ri valyuta kodi bilan summa ko'rsatish kodni umuman ko'rsatmaslikdan
  /// yomonroq — mijoz USD limitni so'm deb o'qib qolishi mumkin.
  final String currencyId;

  /// `LocalDate` — Toshkent devor-soati freymida (`lib/core/parsing.dart`).
  /// Buzuq bo'lsa `null`: sana yorlig'i yo'qolishi raqamlarni yo'qotishdan
  /// arzon.
  final DateTime? asOfDate;

  /// Bugun qarzga buyurtma berish mumkinmi (§10.1, §21.17, Q180).
  ///
  /// Eski ilovaning «oyning 25-sanasidan keyin "Qarzga" yo'q» qoidasi —
  /// endi **serverda**: kompaniya sozlamasi `creditOrderCutoffDay`, bo'sh
  /// bo'lsa qoida yo'q.
  ///
  /// **Maydon yo'q bo'lsa `true`** — deploygacha eski serverda bu maydonlar
  /// umuman kelmaydi va u paytda qoida ham yo'q. Yo'qligini "yopiq" deb
  /// o'qish mijozni bor-yo'q sababsiz qarzga buyurtma berolmaydigan qilib
  /// qo'yardi.
  ///
  /// Bu faqat **ko'rsatish** uchun: haqiqiy qaror serverda, `POST
  /// /eshop/orders` → `409 CREDIT_CLOSED_FOR_PERIOD` (ekran yarim tunni
  /// ochiq holda o'tkazib yuborishi mumkin).
  final bool creditOrderingOpen;

  /// Oyning qaysi kunigacha qarzga buyurtma ochiq (kompaniya sozlamasi);
  /// `null` = qoida yo'q. Kunning o'zi **ruxsat etilgan**.
  ///
  /// Ilovada qaror shu raqam bo'yicha chiqarilmaydi — buning uchun
  /// [creditOrderingOpen] bor. Raqam faqat matn uchun.
  final int? creditCutoffDay;

  /// Yopiq bo'lsa — qachon qayta ochilishi (keyingi oyning 1-sanasi);
  /// ochiq bo'lsa `null`.
  final DateTime? creditReopensOn;

  /// Server sanasi (Asia/Tashkent) — qoida shu kun bo'yicha hisoblangan.
  ///
  /// Qurilma soati **hech qachon** ishlatilmaydi: mijoz uni o'zgartira
  /// oladi, eski ilovada ham sana serverdan kelardi.
  final DateTime? serverDate;

  /// Checkout'dan **oldin** mijozni ogohlantirish kerakmi (Q68, §9).
  ///
  /// Shart ataylab ikkita: `exceeded` server hisoblagan haqiqat, `availableLimit
  /// <= 0` esa "yana bitta buyurtma albatta oshiradi" holati — ikkinchisi
  /// `exceeded` hali `false` bo'lganda ham ogohlantirishni yoqadi.
  /// Qolgan hollarda qaror serverda: hisobni ilova takrorlamaydi, chunki
  /// savat katalog valyutasida va kurs yo'q (Q119).
  bool get shouldWarn => exceeded || (availableLimit != null && availableLimit! <= 0);

  /// Buyurtma berishni umuman to'sish kerakmi (Q132).
  ///
  /// `enforced` **majburiy**: u yoqilgan va limit oshib ketgan bo'lsa, server
  /// **har qanday** yangi buyurtmani rad etadi — to'lov usuli ahamiyatsiz,
  /// `CARD` ham, `CASHBACK` ham istisno emas. Shunday paytda tugmani ochiq
  /// qoldirish mijozni formani to'ldirib, so'ng `409` ga urilishga majbur
  /// qiladi.
  ///
  /// `enforced: false` bo'lsa raqamlar faqat ma'lumot — hech qachon
  /// to'silmaydi. `enforced: true`, lekin hali oshmagan bo'lsa ham
  /// to'silmaydi: buyurtma o'tishi mumkin, oshib ketsa server
  /// `409 CREDIT_LIMIT_EXCEEDED` qaytaradi va uni alohida ishlaymiz.
  bool get blocksCheckout => enforced && exceeded;

  factory CreditLimit.fromJson(Map<String, dynamic> json) => CreditLimit(
        hasLimit: parseFlag(json['hasLimit']),
        creditLimit: parseMoney(json['creditLimit']),
        currentDebt: parseMoney(json['currentDebt']),
        openOrders: parseMoney(json['openOrders']),
        availableLimit: parseMoney(json['availableLimit']),
        // `parseFlag` faqat haqiqiy `true` ni qabul qiladi: `"true"` yoki `1`
        // kelsa ogohlantirish jimgina chizilib ketmasin.
        exceeded: parseFlag(json['exceeded']),
        enforced: parseFlag(json['enforced']),
        currencyId: parseNonBlank(json['currencyId']) ?? '',
        asOfDate: parseServerDateTime(parseString(json['asOfDate'])),
        // Kalit yo'q = qoida yo'q: `parseFlag` dan farqli, bu yerda
        // yo'qlik `true` ni bildiradi (deploygacha eski server).
        creditOrderingOpen: json['creditOrderingOpen'] is bool
            ? json['creditOrderingOpen'] as bool
            : true,
        creditCutoffDay: parseIntField(json['creditCutoffDay']),
        creditReopensOn:
            parseServerDateTime(parseString(json['creditReopensOn'])),
        serverDate: parseServerDateTime(parseString(json['serverDate'])),
      );
}
