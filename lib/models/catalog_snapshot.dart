import '../core/parsing.dart';
import 'product.dart';

/// `GET /eshop/products/all` javobi — to'liq katalog snapshot'i (§1).
///
/// Parametr yo'q, `ETag` / `If-Modified-Since` ham yo'q (N16, Q48): qisman
/// yangilash imkoni yo'q, har safar butun ro'yxat keladi. Shu sababli bu
/// obyekt "bir paytdagi katalog" deb o'qiladi va app start, pull-to-refresh
/// hamda ~10 daqiqadan keyin qaytganda yangilanadi (polling yo'q).
class CatalogSnapshot {
  const CatalogSnapshot({
    required this.currencyId,
    required this.total,
    required this.truncated,
    required this.items,
    this.generatedAt,
  });

  /// Serverning `LocalDateTime` i — Toshkent devor-soati, zona konvertatsiyasi
  /// yo'q (`lib/core/parsing.dart` sarlavhasiga qarang). Buzuq bo'lsa `null`:
  /// "qachon yuklangani" yorlig'i yo'qolishi katalogni yo'qotishdan arzon.
  final DateTime? generatedAt;

  /// Kompaniyaning eshop valyutasi kodi — narxlar yonida "у.е" o'rniga shu
  /// ko'rsatiladi (Q18).
  ///
  /// Server bermasa bo'sh satr qoladi va **`UZS` deb o'ylab topilmaydi**:
  /// noto'g'ri valyuta kodi bilan narx ko'rsatish kodni umuman ko'rsatmaslikdan
  /// yomonroq.
  final String currencyId;

  /// Serverdagi mahsulotlar soni. Tashlab ketilgan buzuq elementlar bu raqamni
  /// o'zgartirmaydi, shuning uchun u [items] uzunligidan farq qilishi mumkin.
  final int total;

  /// `true` **faqat 3000 mahsulotdan oshganda** keladi va u shuni bildiradi:
  /// `/all` ro'yxati to'liq emas, ro'yxatlar uchun paged `GET /eshop/products`
  /// ga o'tish **majburiy** (§2, Q48). Ya'ni bu ko'rsatma, oddiy bayroq emas.
  final bool truncated;

  /// O'qib bo'lingan mahsulotlar. Buzuq elementlar bu ro'yxatga tushmaydi.
  final List<Product> items;

  factory CatalogSnapshot.fromJson(Map<String, dynamic> json) {
    final raw = json['items'];
    final items = <Product>[];
    if (raw is List) {
      for (final entry in raw) {
        // Buzuq element butun katalogni bo'shatib qo'ymaydi: faqat o'sha qator
        // tashlab ketiladi. `id` yoki `name` siz element ishlatib bo'lmaydi —
        // id'siz savatga ham, mahsulot sahifasiga ham yo'l yo'q.
        if (entry is! Map<String, dynamic>) continue;
        final product = Product.fromJson(entry);
        if (product.id <= 0 || product.name.isEmpty) continue;
        items.add(product);
      }
    }

    return CatalogSnapshot(
      generatedAt: parseServerDateTime(parseString(json['generatedAt'])),
      currencyId: parseNonBlank(json['currencyId']) ?? '',
      // `total` buzuq bo'lsa o'qilgan element soni ko'rsatiladi: "0 mahsulot"
      // deb yozib qo'yish ro'yxat bilan ziddiyat beradi.
      total: parseIntField(json['total']) ?? items.length,
      truncated: parseFlag(json['truncated']),
      items: items,
    );
  }
}
