import '../core/parsing.dart';

/// `SavedCardOut` (§8.6) — `GET /eshop/saved-cards` ning bitta qatori.
///
/// Faqat **IPAK_YULI**, faqat **UzCard / Humo**: Visa / Mastercard bank
/// qoidasi bo'yicha saqlanmaydi (bank sahifasida to'lash baribir mumkin).
/// Ro'yxat ko'rinishining sharti — `payment-providers` qatorida
/// `savedCards: true` (`PaymentProvider.supportsSavedCards`).
///
/// **Bu yerda karta raqami ham, CVV ham yo'q va qo'shilmaydi** (§8.5.6.5,
/// §19): bizda faqat bankning tokeni va serverdan kelgan [maskedPan] turadi.
/// Legacy appdagi `cards-*` endpointlari PAN, muddat va CVV ni o'z serverida
/// saqlardi — o'sha ekranlar butunlay olib tashlandi (§10).
///
/// Saqlangan kartadan to'lash **har safar aniq tasdiq** so'raydi: tap'siz
/// karta hech qachon yechilmaydi (§2.5, §19).
///
/// Parse hech qachon exception tashlamaydi.
class SavedCard {
  const SavedCard({
    required this.id,
    this.customerId,
    this.provider,
    this.status = '',
    this.maskedPan,
    this.expiry,
    this.cardNetwork,
    this.cardForm,
    this.label,
    this.activatedAt,
    this.insertAt,
  });

  /// To'lov so'rovida `savedCardId` sifatida yuboriladi.
  final int id;

  final int? customerId;

  /// **Uzun shakl**: `IPAK_YULI` (§11). Xom satr.
  final String? provider;

  /// `ACTIVE` | `PENDING` | `FAILED` — **xom satr**, enum emas.
  ///
  /// Karta biriktirish return link'ida yana `EXPIRED` va **`CANCELED`**
  /// (bitta `L` bilan — to'lovdagi `CANCELLED` dan imlosi farq qiladi, §11)
  /// uchraydi, ya'ni ro'yxat o'sib ketishi mumkin.
  ///
  /// Kalit yo'q bo'lsa bo'sh satr: [isActive] `false` bo'ladi va karta
  /// to'lovga taklif qilinmaydi.
  final String status;

  /// `9860********1234` — ekranda **faqat shu** ko'rsatiladi.
  final String? maskedPan;

  /// Amal muddati, **`YYMM`** formatida (`2912` = 12/29).
  ///
  /// Xom satr: appda terilgan karta oqimidagi `MM/YY` ga nisbatan **teskari
  /// tartib** (§8.6) va ularni bir joyda ishlatish eng oson yo'qoladigan
  /// xato. Ko'rsatish uchun [expiryDisplay] dan foydalaning.
  final String? expiry;

  /// `HUMO` / `UZCARD`.
  final String? cardNetwork;

  /// `PERSONAL` … — to'liq ro'yxat hujjatda berilmagan, shuning uchun
  /// o'qiladi, lekin talqin qilinmaydi.
  final String? cardForm;

  /// Mijoz bergan nom; `POST` da berilmagan bo'lsa `null`.
  final String? label;

  /// `PENDING` kartada hali yo'q (`LocalDateTime`, Toshkent devor-soati
  /// freymi).
  final DateTime? activatedAt;

  final DateTime? insertAt;

  /// Karta to'lovga yaroqli.
  ///
  /// `GET /eshop/saved-cards` hujjat bo'yicha **aktiv** kartalarni qaytaradi,
  /// lekin qiymat baribir tekshiriladi: `409 SAVED_CARD_NOT_ACTIVE`
  /// to'lashda chiqadigan haqiqiy xato (§2.6).
  bool get isActive => status == 'ACTIVE';

  /// Muddatni kartada yozilganidek — **`MM/YY`** — ko'rsatadi.
  ///
  /// Server bu yerda `YYMM` beradi (`2912`), karta oqimi esa `MM/YY` bilan
  /// ishlaydi (§8.6): raqamlarni shundayligicha chizish mijozga «29/12»
  /// bo'lib ko'rinardi, ya'ni to'g'ri kartani muddati o'tgan deb o'ylab
  /// qolardi. Shuning uchun format bitta joyda, shu yerda o'giriladi.
  ///
  /// Kutilmagan shakl (4 ta raqam emas, oy `01`–`12` oralig'ida emas) —
  /// `null`: o'ylab topilgan oy ko'rsatishdan ko'ra qatorni yashirgan
  /// ma'qul. Xom qiymat [expiry] da qoladi.
  String? get expiryDisplay {
    final raw = expiry;
    if (raw == null || raw.length != 4) return null;
    if (!_fourDigits.hasMatch(raw)) return null;
    final year = raw.substring(0, 2);
    final month = raw.substring(2);
    final monthNumber = int.parse(month);
    if (monthNumber < 1 || monthNumber > 12) return null;
    return '$month/$year';
  }

  static final RegExp _fourDigits = RegExp(r'^\d{4}$');

  factory SavedCard.fromJson(Map<String, dynamic> json) => SavedCard(
        id: parseIntField(json['id']) ?? 0,
        customerId: parseIntField(json['customerId']),
        provider: parseNonBlank(json['provider']),
        status: parseNonBlank(json['status']) ?? '',
        maskedPan: parseNonBlank(json['maskedPan']),
        expiry: parseNonBlank(json['expiry']),
        cardNetwork: parseNonBlank(json['cardNetwork']),
        cardForm: parseNonBlank(json['cardForm']),
        label: parseNonBlank(json['label']),
        activatedAt: parseServerDateTime(parseString(json['activatedAt'])),
        insertAt: parseServerDateTime(parseString(json['insertAt'])),
      );

  /// Ro'yxat elementi: o'qib bo'lmasa `null` (JSON obyekt emas yoki `id`
  /// musbat emas).
  ///
  /// `id` siz karta to'lovga yaramaydi (`savedCardId` aynan shu) va uni
  /// o'chirib ham bo'lmaydi — bunday qator ro'yxatda ishlamaydigan tugma
  /// bo'lib turardi.
  static SavedCard? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['id']);
    if (id == null || id <= 0) return null;
    return SavedCard.fromJson(raw);
  }
}
