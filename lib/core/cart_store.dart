import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/cart_line.dart';

/// Savat: qatorlar va buyurtmaning `clientRequestId` si.
///
/// Savat serverda **yo'q** — savat endpointi ham, uni oldindan tekshirish
/// endpointi ham yo'q (Q118, N19). Shuning uchun u butunlay shu yerda yashaydi
/// va SharedPreferences ga saqlanadi: ilova o'chib qolsa mijozning yig'gan
/// savati yo'qolmasligi kerak.
///
/// Faqat ikki kalit yoziladi: [cartKey] va [pendingOrderKey].
///
/// Hisoblangan summalar ([total], [CartLine.amount]) **faqat ko'rsatish
/// uchun**: yakuniy summa buyurtma javobidan olinadi va ilova serverga narx
/// yubormaydi (§7, §8.1).
class CartStore extends ChangeNotifier {
  CartStore(this._prefs);

  /// Savat qatorlari (JSON massiv).
  static const String cartKey = 'eshop_cart';

  /// Boshlangan, lekin hali tugamagan buyurtmaning UUID si va u yaratilgan
  /// paytdagi savat/checkout barmoq izi (JSON obyekt).
  static const String pendingOrderKey = 'eshop_pending_order';

  /// Qatorlarning mijoz tomonidagi chegarasi.
  ///
  /// Server `items[]` ni cheklamaydi (Q121) — bu ataylab qo'yilgan client
  /// chegarasi: xato bosilgan tugma yoki skaner absurd buyurtma yasab
  /// qo'ymasligi uchun.
  static const int maxLines = 200;

  /// Bitta qatordagi miqdorning mijoz tomonidagi chegarasi (Q121).
  static const double maxQty = 1000000;

  /// Baza birligida ruxsat etilgan kasr xonalar soni (Q42): server `qty` ni
  /// 3 kasr bilan saqlaydi.
  static const int _qtyDecimals = 3;

  final SharedPreferences _prefs;

  final List<CartLine> _lines = [];
  String? _pendingOrderId;
  String? _pendingFingerprint;

  /// Savat qatorlari. O'zgartirilmaydigan ko'rinish: qator qo'shish faqat
  /// [addOrUpdate] orqali bo'ladi, aks holda saqlash ham, tinglovchilar ham
  /// chetda qolib ketardi.
  List<CartLine> get lines => UnmodifiableListView(_lines);

  bool get isEmpty => _lines.isEmpty;

  int get lineCount => _lines.length;

  /// Savatning ko'rsatiladigan summasi — qator summalarining yig'indisi (§10).
  /// Buyurtmaning yakuniy summasi emas (§7).
  double get total {
    var sum = 0.0;
    for (final line in _lines) {
      sum += line.amount;
    }
    return sum;
  }

  /// Savatning valyutasi: birinchi qatorning valyutasi.
  ///
  /// Savat bo'sh bo'lsa yoki qatorlar har xil valyutada bo'lsa `null` — bunda
  /// UI bitta valyuta belgisini ko'rsatmasligi kerak. Amalda katalog bitta
  /// valyutada keladi (`CatalogSnapshot.currencyId`), shuning uchun aralash
  /// savat faqat valyuta almashgandan keyin qolgan eski qatorlardan chiqadi.
  String? get currencyId {
    if (_lines.isEmpty) return null;
    final first = _lines.first.currencyId;
    if (first == null) return null;
    for (final line in _lines) {
      if (line.currencyId != first) return null;
    }
    return first;
  }

  /// Boshlangan buyurtmaning `clientRequestId` si; boshlanmagan bo'lsa `null`.
  String? get pendingOrderId => _pendingOrderId;

  /// Mahsulot + birlik bo'yicha qator. Yo'q bo'lsa `null`.
  ///
  /// Kalit **ikki** maydondan: bitta mahsulot savatda ham dona, ham korobka
  /// bilan turishi mumkin (`units[]` dagi har bir birlik alohida qator).
  CartLine? lineFor(int productId, int uomId) {
    for (final line in _lines) {
      if (line.productId == productId && line.uomId == uomId) return line;
    }
    return null;
  }

  /// Qator qo'shadi yoki o'sha mahsulot+birlikdagi qatorni **almashtiradi**.
  ///
  /// Miqdor qo'shilmaydi, ustiga yoziladi: stepper ham, "savatga" tugmasi ham
  /// yakuniy miqdorni biladi, qo'shish esa ikki marta bosilganda jimgina
  /// ikkilantirib yuborardi.
  ///
  /// Qoidalarni buzgan qator [ArgumentError] bilan rad etiladi — savatga
  /// serverda `409` oladigan qator **tushmasligi** kerak (§11).
  Future<void> addOrUpdate(CartLine line) async {
    _validate(line);
    final index = _lines.indexWhere(
      (l) => l.productId == line.productId && l.uomId == line.uomId,
    );
    if (index >= 0) {
      _lines[index] = line;
    } else {
      // Chegara faqat yangi qatorga: to'lgan savatdagi miqdorni o'zgartirish
      // har doim mumkin bo'lishi kerak.
      if (_lines.length >= maxLines) {
        throw ArgumentError.value(
          _lines.length,
          'lines',
          'Savatga eng ko\'pi bilan $maxLines xil qator sig\'adi',
        );
      }
      _lines.add(line);
    }
    await _persistLines();
    notifyListeners();
  }

  void _validate(CartLine line) {
    if (!line.qty.isFinite || line.qty <= 0) {
      throw ArgumentError.value(
        line.qty,
        'qty',
        'Miqdor noldan katta bo\'lishi kerak',
      );
    }
    if (line.qty > maxQty) {
      throw ArgumentError.value(
        line.qty,
        'qty',
        'Miqdor ${maxQty.toStringAsFixed(0)} dan oshmasligi kerak',
      );
    }
    if (line.isWholeUnit) {
      // Paketda kasr miqdor serverda `409 ESHOP_QTY_NOT_WHOLE_UNIT` beradi
      // (Q42) — xatoni savatga qo'shilgan joyda ko'rsatamiz.
      if (line.qty != line.qty.roundToDouble()) {
        throw ArgumentError.value(
          line.qty,
          'qty',
          'Paket birligida ("${line.uomName}") miqdor butun son bo\'lishi kerak',
        );
      }
    } else if (!_hasAllowedDecimals(line.qty)) {
      throw ArgumentError.value(
        line.qty,
        'qty',
        'Miqdor eng ko\'pi bilan $_qtyDecimals kasr xona bilan kiritiladi',
      );
    }
  }

  /// Baza birligidagi miqdor 3 kasrga sig'adimi (Q42).
  ///
  /// Taqqoslash dopuskli: `0.001` kabi qiymatlar double'da aynan ifodalanmaydi
  /// va qat'iy tenglik mijozning to'g'ri kiritgan miqdorini rad etardi.
  static bool _hasAllowedDecimals(double qty) {
    const scale = 1000.0; // 10^_qtyDecimals
    final scaled = qty * scale;
    if (!scaled.isFinite) return false;
    return (scaled - scaled.roundToDouble()).abs() < 1e-6;
  }

  /// Qatorni o'chiradi. Bunday qator bo'lmasa hech narsa qilmaydi (saqlash ham,
  /// xabar ham yo'q — bekorga qayta qurilish bo'lmasin).
  Future<void> remove(int productId, int uomId) async {
    final before = _lines.length;
    _lines.removeWhere((l) => l.productId == productId && l.uomId == uomId);
    if (_lines.length == before) return;
    await _persistLines();
    notifyListeners();
  }

  /// Savatni bo'shatadi.
  ///
  /// Boshlangan buyurtmaning UUID siga **tegmaydi**: uni faqat
  /// [completeOrder] o'chiradi. Bo'shagan savat baribir boshqa barmoq izi
  /// beradi, ya'ni keyingi [beginOrder] yangi UUID chiqaradi.
  Future<void> clear() async {
    if (_lines.isEmpty) return;
    _lines.clear();
    await _persistLines();
    notifyListeners();
  }

  /// Saqlangan savatni va boshlangan buyurtma yozuvini o'qiydi.
  ///
  /// O'qilmagan qator **tashlab ketiladi**, exception tashlanmaydi: bitta
  /// buzuq yozuv (eski sxema, qo'lda tahrir qilingan prefs) butun savatni
  /// ochilmay qoldirmasligi kerak.
  Future<void> load() async {
    _lines
      ..clear()
      ..addAll(_readLines());
    _readPendingOrder();
    notifyListeners();
  }

  List<CartLine> _readLines() {
    final raw = _prefs.getString(cartKey);
    if (raw == null) return const [];
    final decoded = _tryDecode(raw);
    if (decoded is! List) return const [];
    final result = <CartLine>[];
    for (final element in decoded) {
      final line = CartLine.fromJson(element);
      if (line != null) result.add(line);
    }
    return result;
  }

  void _readPendingOrder() {
    _pendingOrderId = null;
    _pendingFingerprint = null;
    final raw = _prefs.getString(pendingOrderKey);
    if (raw == null) return;
    final decoded = _tryDecode(raw);
    if (decoded is! Map<String, dynamic>) return;
    final id = decoded['id'];
    final fingerprint = decoded['fingerprint'];
    // Barmoq izisiz UUID ishlatib bo'lmaydi: u qaysi savatga tegishli ekani
    // bilinmasa, o'zgargan savat uchun eski buyurtma qaytib kelardi (Q120).
    if (id is! String || id.isEmpty || fingerprint is! String) return;
    _pendingOrderId = id;
    _pendingFingerprint = fingerprint;
  }

  static Object? _tryDecode(String raw) {
    try {
      return jsonDecode(raw);
    } on FormatException {
      return null;
    }
  }

  /// "Buyurtma berish" bosilganda ishlatiladigan `clientRequestId` (§11).
  ///
  /// Saqlangan barmoq izi [fingerprint] bilan bir xil bo'lsa — **o'sha** UUID
  /// qaytadi, aks holda yangi v4 UUID yaratiladi, barmoq izi bilan birga
  /// saqlanadi (ilova o'chib-yonsa ham qoladi) va qaytariladi.
  ///
  /// Nega shunday:
  /// - Bitta bosishning har bir **retry**'ida aynan o'sha UUID ketishi kerak:
  ///   javob yo'lda yo'qolsa server `200 Idempotent-Replayed` bilan o'sha
  ///   buyurtmani qaytaradi va ikkinchi buyurtma yaratilmaydi (§11, §19).
  /// - Server `clientRequestId` ni **abadiy** eslab qoladi (Q120): o'zgargan
  ///   savat / manzil / sana / izoh **yangi** UUID olishi shart, aks holda
  ///   server eski buyurtmani qaytarib, yangi kontentni jimgina e'tiborsiz
  ///   qoldiradi.
  ///
  /// Shu sababli UUID savatning o'zi bilan emas, [fingerprintOf] bergan
  /// barmoq izi bilan juftlanadi: qaytgan UUID faqat o'sha holat uchun
  /// haqiqiy.
  String beginOrder({required String fingerprint}) {
    final existing = _pendingOrderId;
    if (existing != null && _pendingFingerprint == fingerprint) return existing;
    final fresh = const Uuid().v4();
    _pendingOrderId = fresh;
    _pendingFingerprint = fingerprint;
    // Metod sinxron (tugma bosilganda darhol UUID kerak), yozuv esa fonda
    // ketadi: SharedPreferences qiymatni xotira keshiga darhol qo'yadi,
    // diskka yozish keyin tugaydi.
    unawaited(_persistPendingOrder());
    notifyListeners();
    return fresh;
  }

  /// Buyurtma muvaffaqiyatli o'tgandan keyin: savat ham, saqlangan UUID ham
  /// tozalanadi (`201`, shuningdek `200 Idempotent-Replayed` — ikkisi ham
  /// muvaffaqiyat, §11).
  ///
  /// UUID aynan shu yerda o'chadi: keyingi buyurtma hech qachon eski UUID ni
  /// qayta ishlatmasligi kerak — server uni abadiy eslaydi (Q120) va yangi
  /// savat o'rniga eski buyurtmani qaytarardi.
  Future<void> completeOrder() async {
    _lines.clear();
    _pendingOrderId = null;
    _pendingFingerprint = null;
    await _persistLines();
    await _persistPendingOrder();
    notifyListeners();
  }

  /// Buyurtma **yaratilmagani aniq** bo'lgan rad javobidan keyin (masalan
  /// `409 CUSTOMER_ON_SALES_HOLD`): savat qoladi, saqlangan UUID esa
  /// tashlanadi, shunda keyingi urinish (blok olingach) yangi
  /// `clientRequestId` bilan ketadi (§8.1, 2026-12-03 yangilanishi).
  ///
  /// Javobi yo'qolgan so'rovdan keyin **chaqirilmaydi**: u holda o'sha UUID
  /// qayta yuborilishi shart (§11, §19).
  Future<void> discardPendingOrder() async {
    if (_pendingOrderId == null) return;
    _pendingOrderId = null;
    _pendingFingerprint = null;
    await _persistPendingOrder();
    notifyListeners();
  }

  Future<void> _persistLines() async {
    await _prefs.setString(
      cartKey,
      jsonEncode(_lines.map((l) => l.toJson()).toList()),
    );
  }

  Future<void> _persistPendingOrder() async {
    final id = _pendingOrderId;
    if (id == null) {
      await _prefs.remove(pendingOrderKey);
      return;
    }
    await _prefs.setString(
      pendingOrderKey,
      jsonEncode({'id': id, 'fingerprint': _pendingFingerprint}),
    );
  }

  /// Buyurtmaning `clientRequestId` si bog'lanadigan holatning barmoq izi.
  ///
  /// Serverga ketadigan hamma narsa (§11): qatorlar, manzil, yetkazib berish
  /// sanasi, izohlar, to'lov usuli va kredit sanasi. Narx va nom kirmaydi —
  /// ular serverga yuborilmaydi, ya'ni ularning o'zgarishi boshqa buyurtma
  /// yasamaydi.
  ///
  /// Qatorlar **tartibga bog'liq emas**: `productId`, keyin `uomId` bo'yicha
  /// saralanadi, shunda savatni qayta tartiblash (yoki qatorni o'chirib, o'sha
  /// miqdor bilan qayta qo'shish) UUID ni bekorga yangilab yubormaydi.
  ///
  /// Miqdor 3 kasr bilan yoziladi (server ham shuncha saqlaydi, Q121): bu
  /// double'ning `0.30000000000000004` kabi ko'rinishi barmoq izini
  /// o'zgartirib yuborishini oldini oladi.
  static String fingerprintOf({
    required List<CartLine> lines,
    int? locationId,
    String? deliveryDate,
    String? notes,
    String? paymentMethod,
    String? creditUntilDate,
    String? paymentNotes,
  }) {
    final sorted = [...lines]..sort((a, b) {
      final byProduct = a.productId.compareTo(b.productId);
      return byProduct != 0 ? byProduct : a.uomId.compareTo(b.uomId);
    });
    // JSON: maydon ichidagi `|` yoki `,` ikki xil holatni bir xil satrga
    // keltirib qo'ymasin (izohni mijoz yozadi).
    return jsonEncode([
      [
        for (final line in sorted)
          [line.productId, line.uomId, line.qty.toStringAsFixed(_qtyDecimals)],
      ],
      locationId,
      deliveryDate,
      notes,
      paymentMethod,
      creditUntilDate,
      paymentNotes,
    ]);
  }
}
