import '../core/api_client.dart';
import '../core/api_config.dart';
import '../core/api_exception.dart';
import '../models/catalog_snapshot.dart';
import '../models/catalog_taxonomy.dart';
import '../models/product.dart';
import '../models/product_detail.dart';

/// Katalog endpointlari: `/eshop/products/**`, `/eshop/categories`,
/// `/eshop/brands`.
///
/// Yupqa qobiq: headerlar, qayta urinish va xatolarni xaritalash [ApiClient]
/// da. Bu yerda endpoint yo'llari, query qurilishi va javobni modelga
/// aylantirish. Ombor biriktirilmagan mijozda katalog chaqiruvlari
/// `409 ESHOP_NO_ROUTE_WAREHOUSE` beradi (kategoriya va brendlar esa
/// ishlashda davom etadi) — bu yerda ushlanmaydi: chaqiruvchi uni bo'sh
/// katalogdan ajratib, to'liq ekran holati sifatida ko'rsatishi kerak.
class CatalogApi {
  CatalogApi(this._client);

  final ApiClient _client;

  /// Bir sahifada so'raladigan maksimal mahsulot soni.
  ///
  /// Hujjatda maksimum yozilmagan, lekin server kattasini **jimgina** kesib
  /// tashlaydi: javobdagi `size` so'ralganidan kichik bo'lib qaytadi, chaqiruvchi
  /// esa buni sezmay "sahifa to'liq keldi" deb o'ylaydi va elementlarni
  /// yo'qotadi. Shuning uchun chegara shu yerda qo'yiladi.
  static const int maxPageSize = 100;

  /// To'liq katalog: `GET /eshop/products/all`.
  ///
  /// Parametr yo'q va **uzun timeout** bilan ketadi: ro'yxatda 3000 tagacha
  /// mahsulot bo'ladi, paging ham, `ETag` / `If-Modified-Since` ham yo'q —
  /// hamma narsa bitta javobda keladi. Shuning uchun aynan shu chaqiruvga 40
  /// soniya beriladi, qolgan katalog chaqiruvlari standart 25 soniyada qoladi.
  ///
  /// 3000 dan oshsa javobda `truncated: true` keladi: ro'yxat to'liq emas,
  /// chaqiruvchi [search] ga (paged) o'tishi kerak.
  Future<CatalogSnapshot> snapshot() async {
    final json = await _client.getObject(
      '/eshop/products/all',
      timeout: ApiConfig.longTimeout,
    );
    return CatalogSnapshot.fromJson(json);
  }

  /// Paged ro'yxat / qidiruv: `GET /eshop/products`.
  ///
  /// Filtrlar **AND** bilan birlashadi: `subcategoryId` + `brandId` + `search`
  /// birga yuborilsa, javobda uchala shartga mos mahsulotlar qoladi.
  ///
  /// Tartib: server 2026-11-26 da `sort` (`sortOrder` / `name` / `code` /
  /// `newest`) va `direction` parametrlarini oldi va har tartibni mahsulot
  /// id'si bilan tugatadi (N18) — deploydan keyin sahifalar barqaror. Bu
  /// metod ularni yubormaydi: default (`sortOrder,asc`) yetarli va hech bir
  /// ekran boshqa tartib so'ramaydi.
  ///
  /// **Deploydan oldingi** serverda esa bir xil sort raqamli mahsulotlar
  /// orasida barqaror tartib yo'q: sahifalar ulanganda bitta id ikki marta
  /// kelishi yoki tushib qolishi mumkin. Shuning uchun chaqiruvchi id bo'yicha
  /// dublikatlarni tashlashda davom etadi (deploydan keyin u zararsiz).
  /// To'liq ro'yxat baribir [snapshot] dan olinadi, bu yerdan emas.
  ///
  /// `categoryId` ataylab yo'q: ERP da kategoriya darajasi bitta texnik root
  /// («Основ.категория 1»), ya'ni u hamma mahsulotda bir xil va hech narsani
  /// filtrlamaydi. Kategoriya filtri faqat [subcategoryId] bilan.
  Future<List<Product>> search({
    int? subcategoryId,
    int? brandId,
    String? search,
    int page = 0,
    int size = 20,
  }) async {
    final query = <String, dynamic>{};
    // Berilmagan filtr parametr emas: `subcategoryId=null` yoki `search=`
    // serverda bo'sh qiymatli filtr bo'lib, natijani bo'shatib qo'yardi.
    if (subcategoryId != null) query['subcategoryId'] = subcategoryId;
    if (brandId != null) query['brandId'] = brandId;
    final term = search?.trim() ?? '';
    if (term.isNotEmpty) query['search'] = term;
    query['page'] = page;
    query['size'] = size > maxPageSize ? maxPageSize : size;

    final json = await _client.getObject('/eshop/products', query: query);
    return _parseList(json['content'], Product.fromJson, 'mahsulot');
  }

  /// Mahsulot sahifasi: `GET /eshop/products/{id}`.
  ///
  /// `404` — mahsulot aktiv emas yoki o'chirilgan. Bu yerda tarjima
  /// qilinmaydi: [ApiException] o'z statusi bilan chiqadi, chaqiruvchi esa
  /// uni offline katalogdan o'chirish signali sifatida o'qiydi (qolgan
  /// statuslar kabi "qayta urinib ko'ring" emas).
  Future<ProductDetail> product(int id) async {
    final json = await _client.getObject('/eshop/products/$id');
    return ProductDetail.fromJson(json);
  }

  /// Kategoriyalar: `GET /eshop/categories`.
  ///
  /// Server tartibi saqlanadi: ro'yxat ofisning `sortOrder` i, so'ng nomi
  /// bo'yicha keladi (N21; eski server — alifbo bo'yicha), qayta tartiblash
  /// faqat shuni buzardi. Ro'yxat tekis — `parentId` har doim `null`.
  Future<List<CatalogCategory>> categories() async {
    final json = await _client.getList('/eshop/categories');
    return _parseList(json, CatalogCategory.fromJson, 'kategoriya');
  }

  /// Brendlar: `GET /eshop/brands`. Tartib va buzuq elementlar qoidasi
  /// [categories] dagidek.
  Future<List<CatalogBrand>> brands() async {
    final json = await _client.getList('/eshop/brands');
    return _parseList(json, CatalogBrand.fromJson, 'brend');
  }

  /// JSON massivni modellarga aylantiradi.
  ///
  /// Bitta buzuq element butun katalogni yo'qotmasligi kerak: ERP dan kelgan
  /// bitta nuqson (kutilmagan tur, yetmagan maydon) bilan foydalanuvchi bo'sh
  /// ekran ko'rmaydi, faqat o'sha mahsulot tushib qoladi.
  ///
  /// Massivning **o'zi** yo'q yoki boshqa turda bo'lsa — bu shartnoma
  /// buzilishi, element nuqsoni emas: jim bo'sh ro'yxat qaytarilsa, "katalog
  /// bo'sh" bo'lib ko'rinib, xato yashirinardi.
  List<T> _parseList<T>(
    Object? raw,
    T Function(Map<String, dynamic>) fromJson,
    String what,
  ) {
    if (raw is! List) {
      throw ApiException.serverFault('$what ro\'yxati massiv emas');
    }
    final items = <T>[];
    for (final element in raw) {
      try {
        items.add(fromJson(element as Map<String, dynamic>));
      } catch (_) {
        // Element tashlanadi; sababi `ApiClient` logiga tushmaydi (javob 2xx),
        // lekin mijoz ma'lumotini logga chiqarmaslik uchun bu ataylab jim.
        continue;
      }
    }
    return items;
  }
}
