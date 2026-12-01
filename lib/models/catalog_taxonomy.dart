import '../core/parsing.dart';

/// `GET /eshop/categories` elementi (§6).
///
/// Ro'yxat **tekis**: `parentId` har doim `null`, chunki ERP da kategoriya
/// darajasi bitta texnik root («Основ.категория 1») va yagona real daraja —
/// subkategoriya (Q43). Shuning uchun:
/// - mahsulot filtri **faqat `subcategoryId` = bu `id`** bilan quriladi,
///   `categoryId` bo'yicha filtr **hech qachon** ishlatilmaydi;
/// - ikki darajali navigatsiya yoki daraxt qurib bo'lmaydi.
///
/// Tartib: server ro'yxatni ofisning tartib raqami ([sortOrder]), so'ng nomi,
/// so'ng id bo'yicha beradi (N21, 2026-11-26; undan oldin alifbo tartibida
/// edi). Ikkala holatda ham server bergan tartib o'zgartirmay ko'rsatiladi,
/// appda qayta saralash yo'q.
///
/// `productCount == 0` bo'lgan kategoriya ro'yxatda yashiriladi (§21.3).
class CatalogCategory {
  const CatalogCategory({
    required this.id,
    required this.name,
    required this.productCount,
    this.parentId,
    this.sortOrder,
  });

  /// Filtr kaliti: mahsulotlar `subcategoryId` = shu `id` bilan so'raladi.
  /// `0` = buzuq qator (shartnomada `id` null bo'lmaydi).
  final int id;

  final String name;

  /// Shartnomaga ko'ra **har doim `null`**. Maydon shunchaki sodiq o'qiladi:
  /// server kelajakda daraja qo'shsa, qiymat yo'qolib qolmaydi — lekin UI
  /// hozircha tekis ro'yxat chizadi.
  final int? parentId;

  final int productCount;

  /// Ofisning tartib raqami (N21). Faqat ma'lumot uchun: ro'yxat allaqachon
  /// shu tartibda keladi. Deploydan oldingi serverda `null`.
  final int? sortOrder;

  factory CatalogCategory.fromJson(Map<String, dynamic> json) => CatalogCategory(
        id: parseIntField(json['id']) ?? 0,
        name: parseNonBlank(json['name']) ?? '',
        parentId: parseIntField(json['parentId']),
        productCount: parseIntField(json['productCount']) ?? 0,
        sortOrder: parseIntField(json['sortOrder']),
      );
}

/// `GET /eshop/brands` elementi (§7) — faqat aktiv mahsuloti bor brendlar.
/// Filtr kaliti: `brandId` = bu `id`.
///
/// Kategoriyalar va brendlar ombor biriktirilmagan mijozda ham ishlashda davom
/// etadi (`409 ESHOP_NO_ROUTE_WAREHOUSE` faqat katalog va buyurtmada) — shu
/// sababli bu ikki ro'yxat katalogdan alohida o'qiladi.
class CatalogBrand {
  const CatalogBrand({
    required this.id,
    required this.name,
    required this.productCount,
  });

  final int id;
  final String name;
  final int productCount;

  factory CatalogBrand.fromJson(Map<String, dynamic> json) => CatalogBrand(
        id: parseIntField(json['id']) ?? 0,
        name: parseNonBlank(json['name']) ?? '',
        productCount: parseIntField(json['productCount']) ?? 0,
      );
}
