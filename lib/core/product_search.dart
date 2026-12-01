import '../models/product.dart';

/// Lokal katalog ustidan filtr va qidiruv.
///
/// Katalog `GET /eshop/products/all` dan bir butun kelgani uchun odatdagi
/// filtrlash serverga chiqmasdan, xotirada bajariladi: 3000 tagacha mahsulot
/// uchun bu tezroq va oflayn ham ishlaydi.
///
/// Qoidalar serverning qidiruv qoidalaridan (Q44) nusxa olingan, shunda lokal
/// va serverdagi natija bir xil ko'rinadi. Farqi faqat ikkita joyda va
/// ikkalasi ham [requiresServerSearch] orqali serverga uzatiladi.

/// Filtrlar **AND** bilan birikadi (Q111): brend subkategoriya ichida, qidiruv
/// esa ikkalasining ustidan toraytiradi.
///
/// [subcategoryId] bo'yicha filtrlanadi, `categoryId` bo'yicha **hech qachon**:
/// ERP da bitta texnik root bor va u hamma mahsulotda bir xil (Q43).
List<Product> filterProducts(
  List<Product> all, {
  int? subcategoryId,
  int? brandId,
  String? query,
}) {
  final words = _words(query);
  return all.where((p) {
    if (subcategoryId != null && p.subcategoryId != subcategoryId) return false;
    if (brandId != null && p.brandId != brandId) return false;
    for (final w in words) {
      if (!_matchesWord(p, w)) return false;
    }
    return true;
  }).toList();
}

/// Lokal qidiruv bu so'rovni qoplay olmaydi — serverga yuborish kerak.
///
/// Yagona holat: so'z `*xxx` ko'rinishida — bu **brend kodi** bo'yicha filtr
/// (Q44), brend kodi esa `EshopProductOutDTO` da umuman yo'q.
///
/// IKPU endi mahsulot javobida bor (N21, 2026-11-26) va lokal qidiriladi.
/// Deploydan oldingi serverda maydon yo'q — u holda IKPU bilan qidirilgan
/// so'z lokal topilmaydi va ekran avvalgidek serverdagi qidiruvni taklif
/// qiladi.
bool requiresServerSearch(String? query) =>
    _words(query).any((w) => w.startsWith('*'));

/// So'rovni so'zlarga ajratadi: registr tashlanadi, ketma-ket bo'shliqlar
/// bitta deb olinadi, bo'sh so'rov — bo'sh ro'yxat (hamma narsa mos keladi).
List<String> _words(String? query) {
  final q = (query ?? '').trim().toLowerCase();
  if (q.isEmpty) return const <String>[];
  return q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
}

/// Bitta so'z mahsulotning **kamida bitta** maydoniga mos kelishi kerak (Q44):
/// nomi, brend nomi, shtrix-kodi, kodi yoki IKPU si (N21).
///
/// Nom va brend bo'yicha — har doim substring. Shtrix-kod, kod va IKPU bo'yicha esa
/// server qoidasi: 5 belgidan boshlab substring, undan qisqasi **aniq moslik**.
/// Qisqa so'z uchun substring ishlatilsa, "12" terilganda kodida 12 bo'lgan
/// hamma narsa chiqib ketardi.
bool _matchesWord(Product p, String word) {
  // `*xxx` — brend **kodi** bo'yicha filtr. Bu kod lokal katalogda umuman
  // yo'q, shuning uchun bunday so'z lokal ravishda **hech narsaga mos
  // kelmaydi**. Yulduzchani tashlab, nom bo'yicha qidirish vasvasasi bor-u,
  // bu noto'g'ri bo'lardi: server boshqa natija qaytaradi va mijoz ikki
  // joyda ikki xil ro'yxat ko'rardi. Shu sababli natija bo'sh chiqadi va
  // ekran [requiresServerSearch] ga qarab serverdagi qidiruvni taklif qiladi.
  if (word.startsWith('*')) return false;

  if (p.name.toLowerCase().contains(word)) return true;
  final brand = p.brandName?.toLowerCase();
  if (brand != null && brand.contains(word)) return true;

  return _matchesCode(p.barcode, word) ||
      _matchesCode(p.code, word) ||
      _matchesCode(p.ikpu, word);
}

bool _matchesCode(String? value, String word) {
  if (value == null) return false;
  final v = value.toLowerCase();
  return word.length >= 5 ? v.contains(word) : v == word;
}
