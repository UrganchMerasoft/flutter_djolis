/// Server javoblarini o'qish qoidalari.
///
/// Pul JSON **number** sifatida keladi; yumaloq qiymat `1E+3` ko'rinishida
/// kelishi mumkin, shuning uchun hech qachon `int.parse` ishlatilmaydi.
///
/// `LocalDateTime` zonasiz keladi va **Asia/Tashkent** mahalliy vaqtini
/// bildiradi — har qanday kompaniya uchun, kelajakdagi Dubai ham shunday.
///
/// ## Devor-soat freymi (o'qing, "tuzatib" qo'ymang)
///
/// Bu faylning sana qiymatlari **UTC-bayroqli, lekin haqiqiy UTC emas**:
/// maydonlari (yil, soat, ...) Toshkent devor-soatini bildiradi. UTC bayrog'i
/// faqat DST'siz freymni belgilaydi — undan boshqa ma'no yo'q. Shu sababli
/// maydonlar hech qachon "normalizatsiya" qilinmaydi va `difference` maydonlar
/// farqiga aynan teng bo'ladi (local `DateTime` bilan DST chegarasida bunday
/// emas: 2026-03-08 da Nyu-Yorkdagi qurilma 24 soat o'rniga 23 soat beradi).
///
/// - Bu qiymatlarda hech qachon `.toLocal()` yoki `.toUtc()` chaqirmang va
///   ularni `DateTime.now()` bilan taqqoslamang.
/// - Ko'rsatish uchun maydonlar bo'yicha formatlang (masalan `DateFormat`) —
///   u o'zgarishsiz ishlaydi.
/// - Ofset UTC+5 ga **ataylab** qotirilgan: serverning zonasi har qanday
///   kompaniya (kelajakdagi Dubai ham) uchun Toshkent, qurilma zonasiga
///   ergashmaydi, O'zbekistonda 1991 dan beri DST yo'q. Faqat backend zona
///   shartnomasini o'zgartirsagina qayta ko'rib chiqing.
library;

/// O'zbekiston yil bo'yi UTC+5; yozgi vaqt yo'q.
const Duration tashkentOffset = Duration(hours: 5);

/// Matn maydonini o'qiydi. Satr bo'lmasa (yo'q yoki noto'g'ri turda) `null`.
///
/// `json['x'] as String?` server noto'g'ri turdagi qiymat yuborsa exception
/// tashlaydi; modellar o'rniga shuni ishlatadi.
String? parseString(Object? value) => value is String ? value : null;

/// [parseString] ga o'xshaydi, lekin bo'sh yoki faqat bo'shliqdan iborat satrni
/// ham `null` deb oladi va atrofidagi bo'shliqlarni olib tashlaydi.
///
/// Ko'rsatiladigan maydonlar uchun: `"phone": ""` bo'sh "Qo'ng'iroq qilish"
/// tugmasini chizmasligi, "null qatorlar yashiriladi" qoidasi bo'sh satrda ham
/// ishlashi kerak.
String? parseNonBlank(Object? value) {
  final s = parseString(value)?.trim();
  return s == null || s.isEmpty ? null : s;
}

/// Pul qiymatini o'qiydi. Yaroqsiz yoki yo'q bo'lsa `null`.
double? parseMoney(Object? value) {
  if (value == null) return null;
  final double? parsed;
  if (value is num) {
    parsed = value.toDouble();
  } else if (value is String) {
    parsed = double.tryParse(value);
  } else {
    return null;
  }
  // 'NaN' / 'Infinity' savat hisobiga jim kirib ketmasligi uchun.
  return parsed != null && parsed.isFinite ? parsed : null;
}

/// Serverning zonasiz `LocalDateTime` satrini o'qiydi.
///
/// Qaytgan qiymat UTC-bayroqli devor-soat (fayl sarlavhasiga qarang): uning
/// **maydonlari** Toshkent devor-soatini bildiradi, zona konvertatsiyasi yo'q.
DateTime? parseServerDateTime(String? value) {
  if (value == null || value.isEmpty) return null;
  final d = DateTime.tryParse(value);
  if (d == null) return null;
  // Backend shartnomasiga ko'ra ofset kelmasligi kerak (Java `LocalDateTime`
  // ofset chiqarmaydi). Agar `Z` yoki `+05:00` kelib qolsa, Dart uni haqiqiy
  // instant sifatida o'qiydi (`isUtc == true`): maydonlarini jimgina olmay,
  // Toshkent devor-soatiga o'giramiz.
  if (d.isUtc) return tashkentWallClock(d);
  // Zonasiz satrni local sifatida o'qish xavfli: qurilma zonasining DST
  // bo'shlig'ida (masalan Nyu-York 2026-03-08 02:30) Dart maydonlarni jimgina
  // surib yuboradi. Shuning uchun maydonlarni `d` dan ko'chirmay, aynan shu
  // satrni UTC deb qayta o'qiymiz — UTC'da bo'shliq yo'q.
  final hasTime = value.contains('T') || value.contains(' ');
  return DateTime.tryParse(hasTime ? '${value}Z' : '${value}T00:00:00Z');
}

/// Berilgan instantni Toshkent devor-soatiga o'giradi.
///
/// Natija UTC-bayroqli devor-soat (haqiqiy UTC emas), maydonlari UTC+5
/// bo'yicha — shu sababli uni [parseServerDateTime] natijasi bilan to'g'ridan
/// to'g'ri taqqoslash va ayirish mumkin.
DateTime tashkentWallClock(DateTime instant) =>
    instant.toUtc().add(tashkentOffset);

/// Hozirgi Toshkent devor-soati.
DateTime nowTashkent() => tashkentWallClock(DateTime.now());

/// Server bergan `expiresAt` gacha qolgan vaqt. O'tib ketgan bo'lsa manfiy.
Duration? remainingUntil(String? serverDateTime, {DateTime? nowInstant}) {
  final target = parseServerDateTime(serverDateTime);
  if (target == null) return null;
  final now = nowInstant == null ? nowTashkent() : tashkentWallClock(nowInstant);
  return target.difference(now);
}

/// 2^53 - 1: double aniq ifodalay oladigan eng katta butun son.
const int _maxSafeInt = 9007199254740991;

/// Butun son maydonini o'qiydi. Son bo'lmasa, cheksiz bo'lsa, butun bo'lmasa
/// yoki double aniq ifodalay olmaydigan darajada katta bo'lsa — `null`.
///
/// `as int?` noto'g'ri turda exception tashlaydi, `4410.5` esa jimgina `4410`
/// bo'lib ketmasligi va `1e300` int64 maksimumiga aylanmasligi kerak —
/// `TokenResponse.customerId` dagi qoidaning o'zi.
int? parseIntField(Object? value) {
  if (value is! num || !value.isFinite) return null;
  if (value.abs() > _maxSafeInt || value != value.truncate()) return null;
  return value.toInt();
}

/// Bool maydonini o'qiydi. Faqat haqiqiy `true` / `false` qabul qilinadi;
/// `"true"` yoki `1` kabi qiymatlar `false` beradi — badge jimgina chizilib
/// ketmasin.
bool parseFlag(Object? value) => value is bool && value;

/// JSON ro'yxatini o'qiydi: ro'yxat bo'lmasa bo'sh, [parse] `null` qaytargan
/// (o'qib bo'lmagan) elementlar tashlab yuboriladi.
List<T> parseList<T>(Object? raw, T? Function(Object? raw) parse) {
  if (raw is! List) return const [];
  final result = <T>[];
  for (final element in raw) {
    final parsed = parse(element);
    if (parsed != null) result.add(parsed);
  }
  return result;
}
