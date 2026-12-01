import '../core/parsing.dart';

/// `GET /eshop/consignment/config` — konsignatsiya bo'limi yoqilganmi (§23).
///
/// **`404` — xato emas, «o'chiq».** Backend V941 yozilgan, lekin deploy
/// qilinmagan bo'lishi mumkin. Shu sababli chaqiruvchi har qanday xatoni
/// [ConsignmentConfig.off] ga aylantiradi va bo'lim shunchaki ko'rinmaydi.
class ConsignmentConfig {
  const ConsignmentConfig({
    required this.enabled,
    this.mode,
    this.canConfirm = false,
    this.openCount = 0,
  });

  /// Endpoint yo'q yoki o'chiq.
  const ConsignmentConfig.off()
      : enabled = false,
        mode = null,
        canConfirm = false,
        openCount = 0;

  /// `mode != OFF` **va** mijozda konsignatsiya do'koni bor. `false` →
  /// hamma narsa yashiriladi.
  final bool enabled;

  /// Kompaniya sozlamasi: `OFF` | `OPTIONAL` | `REQUIRED`.
  ///
  /// Ilova uchun `OPTIONAL` va `REQUIRED` **bir xil ishlaydi**: ikkalasida
  /// ham bo'lim ko'rinadi va tasdiqlash mumkin. Farqi faqat maslahat
  /// matnida — `REQUIRED` da omborxona mijozning tasdig'isiz qabul qila
  /// olmaydi.
  final String? mode;

  /// Server mijozga tasdiqlashga ruxsat beradimi.
  final bool canConfirm;

  /// Kutayotgan yetkazmalar soni — bo'lim yonidagi belgi uchun.
  final int openCount;

  bool get isRequired => mode == 'REQUIRED';

  factory ConsignmentConfig.fromJson(Map<String, dynamic> json) =>
      ConsignmentConfig(
        enabled: parseFlag(json['enabled']),
        mode: parseNonBlank(json['mode']),
        canConfirm: parseFlag(json['canConfirm']),
        openCount: parseIntField(json['openCount']) ?? 0,
      );
}

/// Yetkazma qatori — ro'yxatdagi va detaldagi `head` (§23).
///
/// ## Bu yerda pul yo'q
///
/// Konsignatsiya yetkazmasida **narx ham, summa ham yo'q** va bo'lishi ham
/// kerak emas: tovar sotilmaguncha kompaniyaniki bo'lib qoladi, tasdiqlash
/// qarz hosil qilmaydi. Shuning uchun bu modelda pul maydoni **ataylab
/// yo'q** — kelajakda ham qo'shilmasin: ekranda tasodifan summa chiqishi
/// mijozga «qarz paydo bo'ldi» degan noto'g'ri xabar berardi.
class ConsignmentTransfer {
  const ConsignmentTransfer({
    required this.id,
    required this.status,
    required this.direction,
    this.transferNumber,
    this.transferDate,
    this.receiveDate,
    this.storeName,
    this.storeAddress,
    this.lineCount,
    this.totalQty,
    this.driverName,
    this.vehicle,
    this.customerConfirmedAt,
    this.canConfirm = false,
  });

  final int id;

  /// `APPROVED` rejalashtirilgan · `DISPATCHED` yo'lda · `ARRIVED` yetib
  /// kelgan, tasdiqlanmagan · `RECEIVED` qabul qilingan · `CANCELED` ·
  /// `REJECTED`. **Xom satr:** server yangi status qo'shsa ekran yiqilmaydi.
  final String status;

  /// `IN` — tovar mening do'konimga kelyapti (tasdiqlanadi);
  /// `OUT` — kompaniya tovarni qaytarib olyapti (faqat ko'rish).
  final String direction;

  final String? transferNumber;

  /// Jo'natilgan kun — tasdiqlash sanasining **quyi chegarasi**.
  final DateTime? transferDate;

  final DateTime? receiveDate;
  final String? storeName;
  final String? storeAddress;
  final int? lineCount;

  /// Jami miqdor — **dona**, pul emas.
  final double? totalQty;

  final String? driverName;
  final String? vehicle;
  final DateTime? customerConfirmedAt;

  /// Tasdiqlash tugmasi ko'rinadimi.
  ///
  /// **Qaror serverniki.** Ilova uni `direction` yoki `status` dan o'zi
  /// hisoblamaydi: kompaniya xususiyatni o'chirib qo'ygan bo'lishi yoki
  /// omborxona yetkazmani allaqachon qabul qilgan bo'lishi mumkin, va buni
  /// faqat server biladi.
  final bool canConfirm;

  /// Mijozning tasdig'ini kutyaptimi — «Tasdiqlashingiz kutilmoqda».
  bool get isAwaiting => status == 'DISPATCHED' || status == 'ARRIVED';

  bool get isReceived => status == 'RECEIVED';

  /// Kompaniya tovarni qaytarib olyapti — tasdiqlanmaydi.
  bool get isPickup => direction == 'OUT';

  static ConsignmentTransfer? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['id']);
    if (id == null || id <= 0) return null;
    return ConsignmentTransfer.fromJson(raw);
  }

  factory ConsignmentTransfer.fromJson(Map<String, dynamic> json) =>
      ConsignmentTransfer(
        id: parseIntField(json['id']) ?? 0,
        status: parseNonBlank(json['status']) ?? '',
        direction: parseNonBlank(json['direction']) ?? '',
        transferNumber: parseNonBlank(json['transferNumber']),
        transferDate: parseServerDateTime(parseString(json['transferDate'])),
        receiveDate: parseServerDateTime(parseString(json['receiveDate'])),
        storeName: parseNonBlank(json['storeName']),
        storeAddress: parseNonBlank(json['storeAddress']),
        lineCount: parseIntField(json['lineCount']),
        totalQty: parseMoney(json['totalQty']),
        driverName: parseNonBlank(json['driverName']),
        vehicle: parseNonBlank(json['vehicle']),
        customerConfirmedAt:
            parseServerDateTime(parseString(json['customerConfirmedAt'])),
        canConfirm: parseFlag(json['canConfirm']),
      );
}

/// Yetkazmadagi bitta tovar — **miqdor, narx emas**.
class ConsignmentLine {
  const ConsignmentLine({
    required this.productName,
    required this.qty,
    this.productId,
    this.productCode,
    this.uomName,
    this.batchNo,
  });

  final int? productId;
  final String productName;
  final String? productCode;
  final double qty;
  final String? uomName;
  final String? batchNo;

  static ConsignmentLine? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final name = parseNonBlank(raw['productName']);
    final qty = parseMoney(raw['qty']);
    // Nomsiz yoki miqdorsiz qator ko'rsatishga yaroqsiz: mijoz uni sanab
    // chiqa olmaydi.
    if (name == null || qty == null) return null;
    return ConsignmentLine(
      productId: parseIntField(raw['productId']),
      productName: name,
      productCode: parseNonBlank(raw['productCode']),
      qty: qty,
      uomName: parseNonBlank(raw['uomName']),
      batchNo: parseNonBlank(raw['batchNo']),
    );
  }
}

/// `GET /eshop/consignment/transfers/{id}` javobi: sarlavha + qatorlar.
class ConsignmentTransferDetail {
  const ConsignmentTransferDetail({
    required this.head,
    this.notes,
    this.customerConfirmNote,
    this.lines = const [],
  });

  final ConsignmentTransfer head;

  /// Kompaniyaning izohi («2 ta quti, siniluvchan»).
  final String? notes;

  /// Mijozning tasdiqlashdagi izohi — kompaniyaga ko'rinadi.
  final String? customerConfirmNote;

  final List<ConsignmentLine> lines;

  factory ConsignmentTransferDetail.fromJson(Map<String, dynamic> json) {
    final head = json['head'];
    return ConsignmentTransferDetail(
      head: head is Map<String, dynamic>
          ? ConsignmentTransfer.fromJson(head)
          : const ConsignmentTransfer(id: 0, status: '', direction: ''),
      notes: parseNonBlank(json['notes']),
      customerConfirmNote: parseNonBlank(json['customerConfirmNote']),
      lines: _lines(json['lines']),
    );
  }

  static List<ConsignmentLine> _lines(Object? raw) {
    if (raw is! List) return const [];
    final out = <ConsignmentLine>[];
    for (final entry in raw) {
      final line = ConsignmentLine.tryParse(entry);
      if (line != null) out.add(line);
    }
    return out;
  }
}
