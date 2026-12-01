import '../core/parsing.dart';

/// `GET /eshop/cash-payment-qr/config` — «QR orqali naqd to'lash» yoqilganmi (§9.6).
///
/// **`404` — xato emas, «o'chiq».** Backend 2026-11-09 da yozilgan, lekin
/// deploy qilinmagan: deploygacha endpoint umuman yo'q. Shuning uchun
/// chaqiruvchi `404` ni [CashQrConfig.off] ga aylantiradi va tugma shunchaki
/// ko'rinmaydi. Aks holda Main tabida deploygacha xato qizarib turardi.
class CashQrConfig {
  const CashQrConfig({
    required this.enabled,
    this.mode,
    this.debtCurrencyId,
    this.currencies = const [],
    this.rate,
    this.ttlSeconds,
  });

  /// Endpoint yo'q yoki o'chiq: tugma chizilmaydi.
  const CashQrConfig.off()
      : enabled = false,
        mode = null,
        debtCurrencyId = null,
        currencies = const [],
        rate = null,
        ttlSeconds = null;

  /// Yagona qaror maydoni: `false` → «QR orqali naqd to'lash» tugmasi butunlay yashirin.
  final bool enabled;

  /// Kompaniya sozlamasi: `OFF` | `OPTIONAL` | `REQUIRED`.
  ///
  /// Ilova uchun `REQUIRED` va `OPTIONAL` **bir xil ishlaydi** — farqi faqat
  /// shundaki, `REQUIRED` da agent naqd pulni boshqa yo'l bilan ololmaydi,
  /// ya'ni mijozga maslahat matnini ko'rsatish mumkin.
  final String? mode;

  /// Jami qaysi valyutada hisoblanadi (`men` da — `USD`).
  final String? debtCurrencyId;

  /// Formada qaysi valyuta qatorlari bo'lishi mumkin (`["USD", "UZS"]`).
  final List<String> currencies;

  /// Bugungi kurs — **faqat formadagi taxminiy jami uchun**. `null` bo'lishi
  /// mumkin; haqiqiy jamini har doim server hisoblaydi.
  final double? rate;

  /// QR qancha yashaydi (soniya). Server javobidagi `secondsLeft` ustun.
  final int? ttlSeconds;

  /// `REQUIRED` — agent boshqa yo'l bilan pul qabul qila olmaydi.
  bool get isRequired => mode == 'REQUIRED';

  /// Qator sifatida ruxsat etilgan valyutalar; server bermasa qarz valyutasi.
  List<String> get usableCurrencies {
    if (currencies.isNotEmpty) return currencies;
    final debt = debtCurrencyId;
    return debt == null ? const [] : [debt];
  }

  factory CashQrConfig.fromJson(Map<String, dynamic> json) => CashQrConfig(
        enabled: parseFlag(json['enabled']),
        mode: parseNonBlank(json['mode']),
        debtCurrencyId: parseNonBlank(json['debtCurrencyId']),
        currencies: _currencies(json['currencies']),
        rate: parseMoney(json['rate']),
        ttlSeconds: parseIntField(json['ttlSeconds']),
      );

  static List<String> _currencies(Object? raw) {
    if (raw is! List) return const [];
    final out = <String>[];
    for (final entry in raw) {
      final code = parseNonBlank(entry);
      if (code != null && !out.contains(code)) out.add(code);
    }
    return out;
  }
}

/// Formadagi bitta qator: «100 USD berdim», «50 000 so'm qaytim oldim».
///
/// [sign] — `1` berilgan pul, `-1` qaytim. **Belgi adashsa qaytim qo'shimcha
/// to'lovga aylanadi**, shuning uchun u konstruktorda nomlanmagan emas,
/// nomlangan va ikkita tayyor fabrika bor.
class CashQrLine {
  const CashQrLine({
    required this.currencyId,
    required this.sign,
    required this.amount,
  });

  /// Mijoz **bergan** pul.
  const CashQrLine.received({required String currencyId, required double amount})
      : this(currencyId: currencyId, sign: 1, amount: amount);

  /// Mijoz **qaytib olgan** pul (qaytim / сдача).
  const CashQrLine.change({required String currencyId, required double amount})
      : this(currencyId: currencyId, sign: -1, amount: amount);

  final String currencyId;
  final int sign;
  final double amount;

  /// Javobdagi qatorda ham keladi: kurs va qarz valyutasidagi qiymati.
  Map<String, dynamic> toJson() => {
        'currencyId': currencyId,
        'sign': sign,
        'amount': amount,
      };

  static CashQrLine? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final currency = parseNonBlank(raw['currencyId']);
    final amount = parseMoney(raw['amount']);
    if (currency == null || amount == null) return null;
    // Belgi noma'lum bo'lsa «berilgan pul» deb o'qiladi: bu ko'rsatish uchun,
    // qaror emas — server o'z hisobini `totalAmount` da qaytaradi.
    final sign = parseIntField(raw['sign']);
    return CashQrLine(
      currencyId: currency,
      sign: sign == -1 ? -1 : 1,
      amount: amount,
    );
  }
}

/// `POST /eshop/cash-payment-qr` javobi va keyingi holat so'rovlari (§9.6).
///
/// ## [qrPayload] va [shareText] — faqat bir marta keladi
///
/// Server o'zida faqat **hash** saqlaydi, ya'ni bu ikki maydon yaratish
/// javobida (`201`) keladi va boshqa hech qachon: holat so'rovida ular
/// `null`. Shuning uchun ular faqat xotirada, QR ekrani ochiq turgan
/// paytgacha yashaydi — diskka yozilmaydi, logga tushmaydi.
///
/// ## Vaqt
///
/// Sanoq [secondsLeft] dan yuritiladi, **telefon soatidan emas**: soati
/// noto'g'ri qo'yilgan qurilmada QR o'lik tug'ilardi yoki tugaganidan keyin
/// ham ko'rinib turardi.
class CashPaymentQr {
  const CashPaymentQr({
    required this.id,
    required this.status,
    this.reference,
    this.qrPayload,
    this.shareText,
    this.customerName,
    this.secondsLeft,
    this.currencyId,
    this.totalReceived,
    this.totalChange,
    this.totalAmount,
    this.notes,
    this.lines = const [],
    this.cashTenderNumber,
    this.salesRepName,
    this.deliverName,
    this.mixedInvoiceId,
    this.mixedInvoiceNumber,
  });

  final int id;

  /// `PENDING` | `REDEEMED` | `EXPIRED` | `CANCELLED`.
  final String status;

  final String? reference;

  /// QR ichiga chiziladigan matn (`INWENSPAY:men:…`). Faqat `201` da.
  final String? qrPayload;

  /// Ulashish matni — agent uni xodim ilovasiga qo'yadi. Faqat `201` da.
  final String? shareText;

  final String? customerName;

  /// Qancha soniya qolgani — server aytgan payt uchun.
  final int? secondsLeft;

  /// Jami qaysi valyutada.
  final String? currencyId;

  final double? totalReceived;
  final double? totalChange;

  /// Serverning hisobi — ekranda **shu** ko'rsatiladi, ilovaning taxmini emas.
  final double? totalAmount;

  final String? notes;
  final List<CashQrLine> lines;

  /// To'langanda: kassa hujjati raqami.
  final String? cashTenderNumber;

  /// To'langanda: QR ni skanerlagan **agent**.
  final String? salesRepName;

  /// To'langanda: QR ni skanerlagan **kuryer** (§9.6, 2026-11-10).
  ///
  /// Agent va kuryer bir vaqtda bo'lmaydi: kodni kim skanerlagan bo'lsa,
  /// o'shaning nomi to'ladi. Ofis kassiri skanerlasa **ikkalasi ham**
  /// `null` — bu normal holat.
  final String? deliverName;

  /// To'lov qaysi hujjat uchun ekani (§9.6, 2026-11-10).
  ///
  /// Yaratishda ilova yuborgan qiymat yoki skanerlashdan keyin kuryerning
  /// ilovasi aytgan hujjat. `null` — hisobga to'lov.
  ///
  /// **Bu qarzni bo'lmaydi:** pul baribir mijozning hisobiga tushadi,
  /// hujjat faqat havola.
  final int? mixedInvoiceId;

  final String? mixedInvoiceNumber;

  /// Pulni kim oldi — kuryer, bo'lmasa agent. Ikkalasi ham `null` bo'lishi
  /// mumkin (ofis kassiri): shunda ekranda hech narsa chizilmaydi.
  String? get takenByName => deliverName ?? salesRepName;

  bool get isPending => status == 'PENDING';

  /// **Faqat `REDEEMED`.** Noma'lum holat hech qachon «to'landi» deb
  /// ko'rsatilmaydi — karta to'lovidagi o'sha qoida (§8.5.6.2).
  bool get isPaid => status == 'REDEEMED';

  bool get isExpired => status == 'EXPIRED';
  bool get isCancelled => status == 'CANCELLED';

  /// So'rab turishni to'xtatish kerakmi.
  ///
  /// Noma'lum holat **yakuniy emas**: so'rov davom etadi va QR baribir
  /// o'z vaqtida tugaydi. Teskarisi — noma'lum holatda to'xtash — mijozni
  /// «to'lanmadi» deb o'ylatib qo'yardi.
  bool get isFinal => isPaid || isExpired || isCancelled;

  factory CashPaymentQr.fromJson(Map<String, dynamic> json) => CashPaymentQr(
        id: parseIntField(json['id']) ?? 0,
        status: parseNonBlank(json['status']) ?? '',
        reference: parseNonBlank(json['reference']),
        qrPayload: parseNonBlank(json['qrPayload']),
        shareText: parseNonBlank(json['shareText']),
        customerName: parseNonBlank(json['customerName']),
        secondsLeft: parseIntField(json['secondsLeft']),
        currencyId: parseNonBlank(json['currencyId']),
        totalReceived: parseMoney(json['totalReceived']),
        totalChange: parseMoney(json['totalChange']),
        totalAmount: parseMoney(json['totalAmount']),
        notes: parseNonBlank(json['notes']),
        lines: _lines(json['lines']),
        cashTenderNumber: parseNonBlank(json['cashTenderNumber']),
        salesRepName: parseNonBlank(json['salesRepName']),
        deliverName: parseNonBlank(json['deliverName']),
        mixedInvoiceId: parseIntField(json['mixedInvoiceId']),
        mixedInvoiceNumber: parseNonBlank(json['mixedInvoiceNumber']),
      );

  static List<CashQrLine> _lines(Object? raw) {
    if (raw is! List) return const [];
    final out = <CashQrLine>[];
    for (final entry in raw) {
      final line = CashQrLine.tryParse(entry);
      if (line != null) out.add(line);
    }
    return out;
  }
}
