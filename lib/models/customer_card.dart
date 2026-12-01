import '../core/parsing.dart';

/// `CardOut` (§8.5.7) — **karta kitobi**ning bitta qatori.
///
/// Mijoz kartani bir marta yozadi va keyin ro'yxatdan tanlaydi. Bu faqat
/// qulaylik ro'yxati: saqlashda **bank umuman chaqirilmaydi** — na token,
/// na SMS, na tekshiruv. Noto'g'ri raqam faqat birinchi to'lovda bilinadi
/// (bankning xatosi §8.5.6.1 dan ko'rsatiladi).
///
/// **[SavedCard] bilan aralashtirmaslik kerak** (§8.6): u bankning tokeni va
/// undan to'lashda SMS so'ralmaydi. Bu yerdagi karta esa har to'lovda SMS
/// kodini talab qiladi, chunki to'lov §8.5.6 oqimidan o'tadi. Ikkala ro'yxat
/// bir vaqtda mavjud bo'lishi mumkin.
///
/// **Karta raqami ilovada saqlanmaydi:** server uni shifrlangan holda
/// saqlaydi va **hech qachon qaytarmaydi** — bizda faqat [maskedPan] bo'ladi.
/// CVV umuman yo'q (§8.5.6.5).
///
/// Parse hech qachon exception tashlamaydi.
class CustomerCard {
  const CustomerCard({
    required this.id,
    this.maskedPan,
    this.expiry,
    this.holderName,
    this.label,
    this.isDefault = false,
    this.expired = false,
    this.lastUsedAt,
    this.insertAt,
  });

  /// To'lov so'rovida `cardId` sifatida yuboriladi.
  final int id;

  /// `561468******2486` — ekranda **faqat shu** ko'rsatiladi.
  final String? maskedPan;

  /// Amal muddati, **`MM/YY`** — kartada yozilganidek.
  ///
  /// [SavedCard.expiry] dan **teskari tartibda** (u `YYMM`, §8.6). Ikkala
  /// ro'yxat bitta ekranda uchrashishi mumkin, shuning uchun bu farq shu
  /// yerda yozib qo'yildi: formatni chalkashtirish «12/29» ni «29/12» qilib
  /// ko'rsatardi.
  final String? expiry;

  /// Kartada yozilgan ism — **faqat ko'rinish uchun** (§8.5.7).
  ///
  /// Bankka **yuborilmaydi** va noto'g'ri yozilgani to'lovni to'xtatmaydi.
  /// Shuning uchun ekranda ham shunday tushuntirilishi kerak.
  final String? holderName;

  /// Mijoz bergan nom («Ish kartasi»).
  final String? label;

  /// Ro'yxatda birinchi turadi va to'lovda oldindan tanlanadi.
  ///
  /// **Birinchi saqlangan karta** o'zi default bo'ladi.
  final bool isDefault;

  /// Muddati o'tgan.
  ///
  /// Bunday karta ro'yxatdan **o'chirilmaydi** (server ham o'chirmaydi):
  /// u kulrang holda, «muddati o'tgan» izohi bilan turadi, tanlab bo'lmaydi
  /// va faqat «O'chirish» taklif qilinadi (§8.5.7).
  final bool expired;

  /// Bank shu karta bilan o'tkazmani **qabul qilgan** oxirgi vaqt.
  ///
  /// `null` — hech qachon. Bank rad etgan urinish bu yerga **yozilmaydi**,
  /// ya'ni «ishlaydi» degan belgi sifatida o'qish mumkin.
  final DateTime? lastUsedAt;

  final DateTime? insertAt;

  /// To'lov uchun tanlash mumkinmi.
  bool get isPayable => !expired;

  /// Ro'yxatdagi nom: mijozning nomi, bo'lmasa maska.
  ///
  /// Ikkalasi ham bo'lmasa `null` — chaqiruvchi o'z matnini qo'yadi
  /// (`SavedCard` dagi qoidaning o'zi).
  String? get title => label ?? maskedPan;

  factory CustomerCard.fromJson(Map<String, dynamic> json) => CustomerCard(
        id: parseIntField(json['id']) ?? 0,
        maskedPan: parseNonBlank(json['maskedPan']),
        expiry: parseNonBlank(json['expiry']),
        holderName: parseNonBlank(json['holderName']),
        label: parseNonBlank(json['label']),
        isDefault: parseFlag(json['isDefault']),
        // Kalit yo'q = muddati o'tmagan deb hisoblanadi: `true` qo'yish
        // ishlaydigan kartani jimgina to'lovdan chetlatardi.
        expired: parseFlag(json['expired']),
        lastUsedAt: parseServerDateTime(parseString(json['lastUsedAt'])),
        insertAt: parseServerDateTime(parseString(json['insertAt'])),
      );

  /// Ro'yxat elementi: o'qib bo'lmasa `null`.
  ///
  /// `id` siz karta to'lovga ham, o'chirishga ham yaramaydi — bunday qator
  /// ro'yxatda ishlamaydigan tugma bo'lib turardi ([SavedCard] dagi qoida).
  static CustomerCard? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = parseIntField(raw['id']);
    if (id == null || id <= 0) return null;
    return CustomerCard.fromJson(raw);
  }
}
