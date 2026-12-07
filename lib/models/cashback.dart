import '../core/decimal.dart';
import '../core/parsing.dart';

/// `GET /eshop/cashback` ning bitta elementi (§3) — bitta valyutadagi keshbek
/// hamyoni.
///
/// Javob **massiv**: har valyutaga bitta hamyon va kompaniya keshbek
/// valyutasini almashtirgan bo'lsa eski valyutadagi hamyon ham qator bo'lib
/// keladi, demak hammasi ko'rsatiladi (`DashboardApi.cashbackWallets`).
///
/// **Hamma summa maydoni nullable.** Hujjat ularni `bor` deb belgilaydi, lekin
/// bu yerda fabrikatsiya qilingan `0` haqiqiy `0` dan farq qilmay qoladi:
/// "sarflash mumkin: 0" — mijoz uchun to'g'ri va tushunarli xabar, shuning
/// uchun server maydonni yubormasa yoki buzuq yuborsa UI **hech narsa**
/// ko'rsatmasligi kerak, nol emas. Shu sababli tekshiruv [hasAvailable] orqali
/// ketadi.
///
/// Parse hech qachon exception tashlamaydi.
class CashbackWallet {
  const CashbackWallet({
    this.currencyId,
    this.currencyName,
    this.balance,
    this.updatedAt,
    this.held,
    this.available,
    this.pending,
  });

  /// Hamyon valyutasi — kompaniyaning `cashbackCurrency` sozlamasi (Q21).
  /// Katalog/buyurtma valyutasidan farq qilishi mumkin, shuning uchun summa
  /// har doim shu kod bilan birga ko'rsatiladi.
  final String? currencyId;

  /// Ko'rsatish uchun nom (`"So'm"`).
  final String? currencyName;

  /// Hamyon qoldig'i. **Manfiy bo'lishi mumkin va bu to'g'ri holat** (qaytarim
  /// keshbekni qaytarib oladi, Q70) — shundayligicha ko'rsatiladi, `0` ga
  /// qisilmaydi.
  final double? balance;

  /// Serverning oxirgi yangilanish vaqti — **xom satr**.
  ///
  /// Hujjatda misolda `"…"` turibdi, xolos: na tipi, na null bo'lishi
  /// yozilgan (ochiq bo'shliq). Uni `LocalDateTime` deb o'qish mavjud
  /// bo'lmagan shartnomani o'ylab topish bo'lardi, shuning uchun satr
  /// o'zgarishsiz saqlanadi; `null` bo'lsa "oxirgi yangilanish" qatori
  /// umuman ko'rsatilmaydi.
  final String? updatedAt;

  /// Ochiq `CASHBACK` buyurtmalari bloklab turgan summa.
  final double? held;

  /// `max(0, balance − held)` — **"sarflash mumkin" sifatida aynan shu**
  /// ko'rsatiladi, [balance] emas (§3). `CASHBACK` to'lov usuli tekshiruvi
  /// ham shu raqam bo'yicha, hamyon valyutasida ketadi (§8.1).
  ///
  /// Ilovada `balance − held` qilib **qayta hisoblanmaydi**: ikkala maydon
  /// ham serverdan keladi va ularning biri yetishmasa, hisoblangan raqam
  /// mijozga noto'g'ri "sarflash mumkin" bo'lib ko'rinardi.
  final double? available;

  /// Bugungi, hali to'liq to'lanmagan hisob-fakturalardan kutilayotgan
  /// keshbek — "bugun to'lansa qo'shiladi". Hamyon qoldig'iga kirmaydi.
  final double? pending;

  /// Keshbek bilan to'lash taklif qilinadimi: summa **kelgan** va noldan
  /// katta.
  ///
  /// `null` (maydon yo'q yoki buzuq) `0` dan ataylab ajratiladi: birinchisida
  /// hamyon haqida ma'lumot yo'q, ikkinchisida esa sarflash mumkin bo'lgan
  /// summa haqiqatan nol. Ikkalasida ham metod taklif qilinmaydi, lekin UI
  /// ularni har xil ko'rsatadi.
  ///
  /// Bu **keshbek bloki ko'rinishining yagona sharti emas**: Q133 bo'yicha
  /// keshbek umuman yoqilgan-yo'qligi **katalog elementidagi `cashbackPercent`
  /// kaliti** bor-yo'qligidan bilinadi, bu endpoint javobidan emas.
  bool get hasAvailable => available != null && available! > 0;

  factory CashbackWallet.fromJson(Map<String, dynamic> json) => CashbackWallet(
        currencyId: parseNonBlank(json['currencyId']),
        currencyName: parseNonBlank(json['currencyName']),
        balance: parseMoney(json['balance']),
        updatedAt: parseNonBlank(json['updatedAt']),
        held: parseMoney(json['held']),
        available: parseMoney(json['available']),
        pending: parseMoney(json['pending']),
      );

  /// Hamyon umuman yo'q holati: hamma maydon `null`.
  ///
  /// Bo'sh massiv (`[]`) — keshbegi bo'lmagan mijozda **normal javob**, xato
  /// emas, shuning uchun `DashboardApi.cashback` shuni qaytaradi. Hamma
  /// maydoni `null` bo'lgani uchun u hech qanday raqam "o'ylab topmaydi":
  /// [hasAvailable] `false`, qolgan qatorlar esa `null` bo'lgani uchun
  /// yashiriladi.
  static const CashbackWallet none = CashbackWallet();
}

/// `GET /eshop/cashback/campaigns` elementi (§4) — bugungi keshbek
/// kampaniyasi.
///
/// **Shaklning to'liq ro'yxati hujjatda yo'q:** misol `"…": "…"` bilan
/// tugaydi. Noma'lum qolgan qismlar (o'ylab topilmagan, shuning uchun
/// modellanmagan ham):
/// - [ruleType] ning `WEEKLY` dan boshqa qiymatlari — hujjat "8-mart kabi sana
///   kampaniyalari ham bor" deydi, lekin kodini aytmaydi;
/// - sana oralig'i maydonlari (sana kampaniyasi qaysi kunlarda ishlashi) —
///   nomlari ham, bor-yo'qligi ham yozilmagan;
/// - [daysOfWeek] ning raqamlash sxemasi (ISO 1=Du … 7=Ya?) — yozilmagan.
///
/// Shu sababli banner faqat [name] va [extraPercent] dan quriladi; [ruleType]
/// va [daysOfWeek] o'qiladi, lekin **talqin qilinmaydi** — raqamlarni
/// hafta kunlariga o'girish sxemasi tasdiqlanmaguncha noto'g'ri kun
/// ko'rsatish xavfi bor.
///
/// Kampaniya foizi narxga **ilovada qo'shilmaydi**: server har qatorga
/// `max(mahsulot foizi, mijoz foizi)` + o'sha kunning eng katta kampaniyasini
/// o'zi hisoblaydi (§9.3).
class CashbackCampaign {
  const CashbackCampaign({
    required this.id,
    this.name,
    this.extraPercent,
    this.ruleType = '',
    this.daysOfWeek,
  });

  final int id;

  /// Banner matni uchun ("Bugun +2 % keshbek").
  final String? name;

  /// Qo'shimcha foiz. Fabrikatsiya qilingan `0` banner matnini "+0 %" qilib
  /// qo'yardi, shuning uchun nullable.
  final double? extraPercent;

  /// Xom satr: hujjatda faqat `WEEKLY` sanab o'tilgan, boshqa qiymatlar bor
  /// deyilgan-u, kodlari berilmagan. Enum qilinsa, yangi server qiymati
  /// butun kampaniyani yo'q qilardi.
  final String ruleType;

  /// `WEEKLY` kampaniyasining kunlari (misolda `[5]`).
  ///
  /// Boshqa turlarda **kalitning o'zi bo'lmasligi mumkin**, shuning uchun
  /// `null` (= maydon yo'q yoki massiv emas) bo'sh massivdan ajratiladi:
  /// bo'sh massiv "kunlar berilmagan", `null` esa "bu kampaniya kun bo'yicha
  /// ishlamaydi" degani.
  final List<int>? daysOfWeek;

  factory CashbackCampaign.fromJson(Map<String, dynamic> json) {
    final raw = json['daysOfWeek'];
    List<int>? days;
    if (raw is List) {
      days = <int>[];
      for (final entry in raw) {
        final day = parseIntField(entry);
        if (day != null) days.add(day);
      }
    }
    return CashbackCampaign(
      id: parseIntField(json['id']) ?? 0,
      name: parseNonBlank(json['name']),
      extraPercent: parseMoney(json['extraPercent']),
      ruleType: parseNonBlank(json['ruleType']) ?? '',
      daysOfWeek: days,
    );
  }

  /// Ro'yxat elementi: o'qib bo'lmasa `null` (JSON obyekt emas yoki `id`
  /// musbat emas). `id` siz kampaniyani boshqa javoblar bilan bog'lab ham,
  /// ro'yxatda ajratib ham bo'lmaydi.
  static CashbackCampaign? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['id']);
    if (id == null || id <= 0) return null;
    return CashbackCampaign.fromJson(raw);
  }
}

/// `GET /eshop/cashback/history` ning `content[]` elementi (§5) — keshbek
/// hamyonidagi bitta harakat.
///
/// [type] qiymatlari va ularning ko'rsatilishi:
///
/// | `type` | Ishora | Ma'nosi |
/// |---|---|---|
/// | `EARNED` | + | keshbek qo'shildi |
/// | `REVERSED` | − | qo'shilgani bekor qilindi |
/// | `REDEEMED` | − | keshbek bilan to'landi |
/// | `REDEEM_CANCELLED` | + | keshbek to'lovi bekor qilindi |
/// | `RETURN_CLAWBACK` | − | qaytarim keshbekni qaytarib oldi |
/// | `RETURN_CLAWBACK_REVERSED` | + | o'sha clawback bekor qilindi |
/// | `HOLD` | — | buyurtma uchun bloklandi ([isHold]) |
/// | `RELEASE` | — | blok bo'shatildi ([isRelease]) |
///
/// **Ishora `amount` dan emas, `type` dan olinadi:** hujjat `amount` ning
/// o'zi manfiy keladimi yoki doim musbatmi — yozmagan (ochiq bo'shliq),
/// shuning uchun ro'yxat `type` bo'yicha `+` / `−` qo'yib, summani modul
/// sifatida ko'rsatadi. Model bu yerda hech narsani hisoblamaydi: serverdan
/// tasdiq kelgach qoida bitta joyda o'zgaradi.
class CashbackHistoryEntry {
  const CashbackHistoryEntry({
    required this.id,
    this.type = '',
    this.createdAt,
    this.amount,
    this.currencyId,
    this.sourceType,
    this.sourceId,
    this.sourceNumber,
    this.percentUsed,
  });

  final int id;

  /// **Xom satr**, enum emas: yangi serverning noma'lum qiymati ilovani
  /// yiqitmasligi kerak — bunday qator shunchaki hech qaysi maxsus holatga
  /// tushmaydi ([isHold] va [isRelease] ikkalasi ham `false`) va matni
  /// o'zgarishsiz ko'rsatiladi.
  final String type;

  /// `LocalDateTime` — Toshkent devor-soati freymida (`lib/core/parsing.dart`).
  final DateTime? createdAt;

  /// Summa; ishorasi uchun yuqoridagi izohga qarang.
  final double? amount;

  /// Hamyon valyutasi.
  final String? currencyId;

  /// `MIXED_INVOICE` / `SALES_ORDER` / `RETURN_INVOICE`; `INVOICE` /
  /// `REDEMPTION` **faqat eski qatorlarda** uchraydi. Bu ham xom satr.
  final String? sourceType;

  /// Manba hujjat id'si. `HOLD` / `RELEASE` qatorlarida manba bormi —
  /// hujjatda yozilmagan (ochiq bo'shliq), shuning uchun nullable.
  final int? sourceId;

  /// Manba hujjat raqami; [sourceId] bilan bir xil sababdan nullable.
  final String? sourceNumber;

  /// **Yangi qatorlarda doimo `null`** (§5) — UI uni ko'rsatmasligi kerak,
  /// eski qatorlarda esa qiymat kelishi mumkin.
  final double? percentUsed;

  /// Qator hamyon qoldig'ini emas, faqat `held` ni oshiradi.
  ///
  /// Buni "keshbek qo'shildi / ayrildi" qilib ko'rsatish **xato** bo'ladi
  /// (§5): pul hamyondan ketmagan, buyurtma uchun vaqtincha ajratilgan.
  bool get isHold => type == 'HOLD';

  /// Qator blokni bo'shatadi — [isHold] ning teskarisi, qoidasi ham o'sha:
  /// `balance` o'zgarmaydi.
  bool get isRelease => type == 'RELEASE';

  factory CashbackHistoryEntry.fromJson(Map<String, dynamic> json) =>
      CashbackHistoryEntry(
        id: parseIntField(json['id']) ?? 0,
        type: parseNonBlank(json['type']) ?? '',
        createdAt: parseServerDateTime(parseString(json['createdAt'])),
        amount: parseMoney(json['amount']),
        currencyId: parseNonBlank(json['currencyId']),
        sourceType: parseNonBlank(json['sourceType']),
        sourceId: parseIntField(json['sourceId']),
        sourceNumber: parseNonBlank(json['sourceNumber']),
        percentUsed: parseMoney(json['percentUsed']),
      );

  /// Ro'yxat elementi: o'qib bo'lmasa `null` (JSON obyekt emas yoki `id`
  /// musbat emas) — `id` siz qator ro'yxatda takrorlanib ketadi.
  static CashbackHistoryEntry? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['id']);
    if (id == null || id <= 0) return null;
    return CashbackHistoryEntry.fromJson(raw);
  }
}

/// `GET /eshop/cashback/rate` (2026-11-17, §22.17 1-qism) — buyurtma
/// valyutasidan keshbek valyutasiga bugungi ko'paytuvchi.
///
/// Savat, mahsulot sahifasi va checkout keshbek summasini shu bilan
/// `cashbackForLine` formulasida hisoblaydi. Endpoint deploy qilinmaguncha
/// `404` beradi — bu [unknown], ya'ni `rate: null` bilan bir xil: faqat foiz
/// ko'rsatiladi.
class CashbackRate {
  const CashbackRate({
    this.enabled,
    this.orderCurrencyId,
    this.cashbackCurrencyId,
    this.rate,
    this.date,
  });

  /// Endpoint javob bermadi (`404`): keshbek yoqilgan-yo'qligini katalog
  /// aytadi, summa hisoblanmaydi.
  static const CashbackRate unknown = CashbackRate();

  /// `false` — kompaniyada keshbek o'chiq: hech qanday keshbek chizilmaydi.
  /// `null` — noma'lum ([unknown]).
  final bool? enabled;

  /// Buyurtma va katalog narxlari valyutasi (`djolis` da `USD`).
  final String? orderCurrencyId;

  /// Keshbek valyutasi (`djolis` da `UZS`), hamyon ham shu valyutada.
  final String? cashbackCurrencyId;

  /// [orderCurrencyId] ning 1 birligi [cashbackCurrencyId] da. Server
  /// yuborganidek o'nlik son, yaxlitlanmaydi. Server kursni umuman bilmasa
  /// yoki keshbek o'chiq bo'lsa `null`.
  final Decimal? rate;

  /// Kurs qaysi kun uchun (`yyyy-MM-dd`, serverning bugungi kuni).
  final String? date;

  factory CashbackRate.fromJson(Map<String, dynamic> json) {
    final enabled = json['enabled'];
    return CashbackRate(
      enabled: enabled is bool ? enabled : null,
      orderCurrencyId: parseNonBlank(json['orderCurrencyId']),
      cashbackCurrencyId: parseNonBlank(json['cashbackCurrencyId']),
      rate: _parseRate(json['rate']),
      date: parseNonBlank(json['date']),
    );
  }

  /// Faqat musbat son: `0`, manfiy yoki buzuq qiymat bilan hisoblangan
  /// keshbek yolg'on bo'lardi, shuning uchun u `null` (faqat foiz).
  static Decimal? _parseRate(Object? value) {
    final Decimal? parsed;
    if (value is String) {
      parsed = Decimal.tryParse(value);
    } else if (value is int) {
      parsed = Decimal.tryParse(value.toString());
    } else if (value is double) {
      parsed = Decimal.fromDouble(value);
    } else {
      return null;
    }
    if (parsed == null || parsed.isNegative || parsed.isZero) return null;
    return parsed;
  }
}
