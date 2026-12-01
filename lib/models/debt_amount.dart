import '../core/parsing.dart';

/// `{ currencyId, amount }` — bitta valyutadagi summa.
///
/// Shakl uch joyda **aynan bir xil**, shuning uchun model bitta:
/// `GET /eshop/debt` (§1), `GET /eshop/profile → debts[]` (§7) va
/// `GET /eshop/timeline → items[].totals[]` (§9).
///
/// [amount] ning **ishorasi ma'noli**: musbat = mijoz qarzdor, manfiy =
/// oldindan to'lov (legacy `dolg` bilan bir xil ishora, §1). Shuning uchun
/// bu qiymat hech qayerda `abs()` qilinmaydi va modulini ko'rsatadigan UI
/// ishorani alohida matn bilan aytishi kerak.
///
/// Mijozda bir nechta valyutada qarz bo'lishi mumkin — ro'yxat hech qachon
/// bitta qatorga siqilmaydi (valyuta pickeri kerak, Q66).
class DebtAmount {
  const DebtAmount({required this.currencyId, required this.amount});

  /// ISO valyuta kodi (`"USD"`). Hujjatda `bor`.
  final String currencyId;

  /// Summa. Hujjatda `bor`; `0` haqiqiy qiymat (hujjat bo'yicha nol summali
  /// qatorlar yashiriladi), shuning uchun u **hech qachon "ma'lumot yo'q"**
  /// ma'nosida ishlatilmaydi — buzuq qator [tryParse] bilan butunlay
  /// tashlanadi.
  final double amount;

  /// Hech qachon exception tashlamaydi: buzuq maydon `''` / `0` bo'lib qoladi.
  ///
  /// Ro'yxatlarda bu konstruktor **to'g'ridan-to'g'ri chaqirilmaydi** —
  /// [tryParse] ishlatiladi, aks holda buzuq qator "0 USD" plitkasi bo'lib
  /// ekranda paydo bo'lardi.
  factory DebtAmount.fromJson(Map<String, dynamic> json) => DebtAmount(
        currencyId: parseNonBlank(json['currencyId']) ?? '',
        amount: parseMoney(json['amount']) ?? 0,
        );

  /// Ro'yxat elementi uchun: o'qib bo'lmasa `null`.
  ///
  /// "O'qib bo'lmadi" ataylab tor — element JSON obyekt emas, valyuta kodi
  /// yo'q, yoki summa son emas. Valyutasiz summa ham, summasiz valyuta ham
  /// ko'rsatib bo'lmaydigan qator: birinchisi "190" bo'lib qaysi pulda
  /// ekani noma'lum qoladi, ikkinchisi esa fabrikatsiya qilingan `0` bo'lib
  /// mijozga "qarzingiz yo'q" deb ko'rsatilardi.
  static DebtAmount? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final currencyId = parseNonBlank(raw['currencyId']);
    final amount = parseMoney(raw['amount']);
    if (currencyId == null || amount == null) return null;
    return DebtAmount(currencyId: currencyId, amount: amount);
  }

  /// JSON massivni qatorlarga aylantiradi; buzuqlari tashlab ketiladi.
  ///
  /// Massivning o'zi yo'q yoki boshqa turda bo'lsa — bo'sh ro'yxat. Bu yerda
  /// exception yo'q, chunki model qatlami hech qachon tashlamaydi; shartnoma
  /// buzilishini xatoga aylantirish API qatlamining ishi
  /// (`DashboardApi._parseList`).
  static List<DebtAmount> listFrom(Object? raw) {
    if (raw is! List) return const [];
    final items = <DebtAmount>[];
    for (final entry in raw) {
      final amount = tryParse(entry);
      if (amount != null) items.add(amount);
    }
    return items;
  }
}
