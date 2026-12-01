// Summalar yonida ko'rsatiladigan valyuta yorlig'i.
//
// Ilova egasining qarori (2026-11-07): **`USD` ekranda umuman
// ko'rsatilmaydi**. Eski ilova ham valyuta kodini hech qachon chizmagan
// (`NumberFormat.simpleCurrency(name: "")`), ya'ni bu eski ko'rinishga
// qaytish. Boshqa kodlar (`UZS` va h.k.) o'z holicha qoladi.
//
// Bu **faqat ko'rinish**: serverga ketadigan `currencyId` o'zgarmaydi —
// `payDebt` va to'lov so'rovlari valyutasiz umuman ishlamaydi.

/// Ekranda yashiriladigan valyuta kodlari.
const Set<String> kHiddenCurrencies = {'USD'};

/// [currencyId] ni summa yoniga qo'shish uchun tayyorlaydi.
///
/// Yashiriladigan kod yoki bo'sh qiymat uchun **bo'sh satr** qaytaradi, ya'ni
/// chaqiruvchi joyda «summa + bo'shliq + kod» umuman yozilmaydi. Kod
/// `trim` qilinadi va solishtirish registrga bog'liq emas.
String currencyLabel(String? currencyId) {
  final code = currencyId?.trim() ?? '';
  return kHiddenCurrencies.contains(code.toUpperCase()) ? '' : code;
}
