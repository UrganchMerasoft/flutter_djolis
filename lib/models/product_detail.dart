import '../core/parsing.dart';
import 'product.dart';

/// Mahsulot sahifasining birligi (`units[]` elementi).
///
/// Baza birligi birinchi keladi, keyin paketlar (kichikdan kattaga); [factor]
/// — bitta paketdagi baza birliklar soni, shuning uchun miqdor hisobi aynan
/// shu maydonga tayanadi.
class ProductUnit {
  const ProductUnit({
    required this.uomId,
    required this.name,
    required this.factor,
    required this.base,
    this.barcode,
  });

  final int uomId;
  final String name;
  final double factor;
  final bool base;
  final String? barcode;

  factory ProductUnit.fromJson(Map<String, dynamic> json) => ProductUnit(
    uomId: _parseInt(json['uomId']) ?? 0,
    name: parseNonBlank(json['name']) ?? '',
    factor: parseMoney(json['factor']) ?? 0,
    base: _parseBool(json['base']),
    barcode: parseNonBlank(json['barcode']),
  );

  /// Ro'yxat uchun: `uomId`, `name` yoki musbat `factor` dan biri yo'q bo'lsa
  /// `null`.
  ///
  /// Bunday birlik chaqiruvchiga foydasiz — nomsiz tugma chiziladi va
  /// `factor` siz miqdor baza birligiga o'girilmaydi (0 bilan hisoblash
  /// savatga jim nol qiymat kiritadi). Shuning uchun element tashlab
  /// yuboriladi, lekin exception tashlanmaydi.
  static ProductUnit? _tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final uomId = _parseInt(raw['uomId']);
    final name = parseNonBlank(raw['name']);
    final factor = parseMoney(raw['factor']);
    if (uomId == null || name == null || factor == null || factor <= 0) {
      return null;
    }
    return ProductUnit.fromJson(raw);
  }
}

/// Mahsulot galereyasining rasmi (`images[]` elementi).
///
/// Uchta o'lcham ham `null` bo'lishi mumkin; `main: true` bo'lgani birinchi
/// keladi. Ro'yxat bo'sh bo'lsa sahifa `item.imageUrl` ga tushadi.
class ProductImage {
  const ProductImage({
    this.imageUrl,
    this.mediumUrl,
    this.thumbnailUrl,
    this.main = false,
  });

  final String? imageUrl;
  final String? mediumUrl;
  final String? thumbnailUrl;
  final bool main;

  factory ProductImage.fromJson(Map<String, dynamic> json) => ProductImage(
    imageUrl: parseNonBlank(json['imageUrl']),
    mediumUrl: parseNonBlank(json['mediumUrl']),
    thumbnailUrl: parseNonBlank(json['thumbnailUrl']),
    main: _parseBool(json['main']),
  );
}

/// Mahsulot xususiyati (`specs[]` elementi).
///
/// [group] `null` bo'lishi mumkin — guruhsiz xususiyatlar bitta umumiy
/// bo'limda chiziladi. Ro'yxat bo'sh bo'lsa blokning o'zi yashiriladi.
///
/// UI [type] bo'yicha shoxlanadi: `BOOLEAN` (belgi/chiziq), `URL` (havola),
/// `EMAIL` (`mailto:`), `PHONE` (`tel:`), `COLOR` ([colorCode] bo'yicha
/// kvadrat), `SELECT` (yorliq). Bundan boshqa (yoki `null`) har qanday
/// qiymat — oddiy matn: tanilmagan tur ekran buzilishiga olib kelmaydi,
/// shuning uchun tur satr holida saqlanadi va enum'ga aylantirilmaydi.
class ProductSpec {
  const ProductSpec({
    this.code,
    this.group,
    this.name,
    this.type,
    this.value,
    this.colorCode,
  });

  final String? code;
  final String? group;
  final String? name;
  final String? type;
  final String? value;
  final String? colorCode;

  factory ProductSpec.fromJson(Map<String, dynamic> json) => ProductSpec(
    code: parseNonBlank(json['code']),
    group: parseNonBlank(json['group']),
    name: parseNonBlank(json['name']),
    type: parseNonBlank(json['type']),
    value: parseNonBlank(json['value']),
    colorCode: parseNonBlank(json['colorCode']),
  );
}

/// Mahsulotga ilova qilingan fayl (`files[]` elementi).
///
/// [type]: `VIDEO` / `PDF` / `IMAGE` / `OTHER`; videolar birinchi ko'rsatiladi
/// ([ProductDetail.videosFirst]).
///
/// ## [url] bilan ishlash qoidalari (chaqiruvchiga muhim)
///
/// - Havola **`Authorization` headerisiz** ochiladi: bu presigned S3 manzili
///   yoki server-relative `/files/...` yo'l. Header qo'shilsa S3 so'rovni
///   rad etadi.
/// - Havola yaratilganidan 60 daqiqa yashaydi va 10 daqiqagacha cache'da
///   turadi — ilova qo'liga tekkanda taxminan 50 daqiqa qoladi. Lokal
///   `/files/...` havola eskirmaydi.
/// - `403` kelsa: `GET /eshop/products/{id}/files` **bir marta** chaqirilib
///   yangi havolalar olinadi va so'rov **bir marta** qayta urinib ko'riladi.
///   Cheksiz tsikl bo'lmasligi uchun ikkinchi `403` xato sifatida
///   ko'rsatiladi.
/// - [url] offline katalogga **hech qachon yozilmaydi**: saqlangan havola
///   baribir eskirgan bo'ladi va foydalanuvchiga ishlamaydigan fayl
///   ko'rsatadi. Fayl ro'yxatlari ham faqat detal sahifasida o'qiladi.
/// - Bo'sh ro'yxat — ERP da to'ldirilmagani, bug emas.
class ProductFile {
  const ProductFile({
    required this.id,
    this.type,
    this.name,
    this.description,
    this.mimeType,
    this.size,
    this.url,
  });

  final int id;
  final String? type;
  final String? name;
  final String? description;
  final String? mimeType;
  final int? size;
  final String? url;

  /// `VIDEO` turi (server katta harf yuboradi, lekin taqqoslash
  /// registrga bog'liq emas).
  bool get isVideo => type?.toUpperCase() == 'VIDEO';

  factory ProductFile.fromJson(Map<String, dynamic> json) => ProductFile(
    id: _parseInt(json['id']) ?? 0,
    type: parseNonBlank(json['type']),
    name: parseNonBlank(json['name']),
    description: parseNonBlank(json['description']),
    mimeType: parseNonBlank(json['mimeType']),
    size: _parseInt(json['size']),
    url: parseNonBlank(json['url']),
  );

  /// Ro'yxat uchun: `id` yo'q bo'lsa `null`.
  ///
  /// `id` siz fayl `403` dan keyin yangi havola bilan moslanmaydi, ya'ni
  /// qayta urinish imkonsiz — element tashlab yuboriladi.
  static ProductFile? _tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    if (_parseInt(raw['id']) == null) return null;
    return ProductFile.fromJson(raw);
  }
}

/// Mahsulot tavsifi (`description` obyekti).
///
/// Mahsulotning tavsifi bo'lmasa **maydonning o'zi javobda yo'q bo'ladi** —
/// bu xato emas, shunda [ProductDetail.description] `null` bo'ladi va blok
/// yashiriladi. Maydon kelganda ham uchta tilning hammasi `null` bo'lishi
/// mumkin.
///
/// Matn Markdown: render qilinganda **raw HTML o'chirilgan** holda, ≤ 20 000
/// belgi.
class ProductDescription {
  const ProductDescription({this.uz, this.ru, this.en});

  final String? uz;
  final String? ru;
  final String? en;

  factory ProductDescription.fromJson(Map<String, dynamic> json) =>
      ProductDescription(
        uz: parseNonBlank(json['uz']),
        ru: parseNonBlank(json['ru']),
        en: parseNonBlank(json['en']),
      );

  /// Shartnoma belgilagan tartib: app tili → `ru` → `uz` → `en`.
  ///
  /// Tanilmagan til kodi (yoki shu tilda tavsif yo'qligi) xato emas — shunchaki
  /// keyingi bosqichga tushadi. [code] `ru_RU` / `ru-RU` ko'rinishida ham
  /// kelishi mumkin, shuning uchun faqat til qismi olinadi.
  String? forLanguage(String code) {
    final lang = code.split(RegExp('[_-]')).first.toLowerCase();
    final preferred = switch (lang) {
      'uz' => uz,
      'ru' => ru,
      'en' => en,
      _ => null,
    };
    return preferred ?? ru ?? uz ?? en;
  }
}

/// `GET /eshop/products/{id}` javobi — mahsulot sahifasi.
///
/// Javob §3 dagi mahsulot elementining **o'zi** bo'lib, ustiga faqat detal
/// sahifasida bo'ladigan 6 maydon qo'shiladi. Shu sababli [item] aynan shu
/// map'dan o'qiladi: alohida ichma-ich obyekt yo'q.
///
/// Ro'yxatlardagi buzuq elementlar tashlab yuboriladi va hech qachon
/// exception tashlanmaydi: bitta noto'g'ri satr butun mahsulot sahifasini
/// ochilmay qoldirmasligi kerak.
class ProductDetail {
  const ProductDetail({
    required this.item,
    required this.units,
    required this.images,
    required this.similarProductIds,
    required this.specs,
    required this.files,
    this.description,
  });

  final Product item;
  final List<ProductUnit> units;
  final List<ProductImage> images;
  final List<int> similarProductIds;
  final List<ProductSpec> specs;
  final ProductDescription? description;
  final List<ProductFile> files;

  /// Birlik tanlagich faqat birliklar bittadan ko'p bo'lganda ko'rsatiladi.
  bool get hasUnitSelector => units.length > 1;

  /// Videolar birinchi; qolganlarining server bergan tartibi saqlanadi.
  List<ProductFile> get videosFirst => [
    ...files.where((f) => f.isVideo),
    ...files.where((f) => !f.isVideo),
  ];

  /// Galereyaning asosiy rasmi: `main: true` bo'lgani, bo'lmasa birinchisi,
  /// ro'yxat bo'sh bo'lsa `null` (sahifa `item.imageUrl` ga tushadi).
  ProductImage? get mainImage {
    for (final image in images) {
      if (image.main) return image;
    }
    return images.isEmpty ? null : images.first;
  }

  factory ProductDetail.fromJson(Map<String, dynamic> json) {
    final rawDescription = json['description'];
    return ProductDetail(
      // Umumiy maydonlar ham xuddi shu map'da.
      item: Product.fromJson(json),
      units: _parseList(json['units'], ProductUnit._tryParse),
      images: _parseList(
        json['images'],
        (raw) => raw is Map<String, dynamic> ? ProductImage.fromJson(raw) : null,
      ),
      // Butun son bo'lmagan id — tanib bo'lmaydigan mahsulot, tashlanadi.
      similarProductIds: _parseList(json['similarProductIds'], _parseInt),
      specs: _parseList(
        json['specs'],
        (raw) => raw is Map<String, dynamic> ? ProductSpec.fromJson(raw) : null,
      ),
      description: rawDescription is Map<String, dynamic>
          ? ProductDescription.fromJson(rawDescription)
          : null,
      files: _parseList(json['files'], ProductFile._tryParse),
    );
  }
}

/// JSON ro'yxatini o'qiydi: ro'yxat bo'lmasa bo'sh, [parse] `null` qaytargan
/// elementlar tashlab yuboriladi.
List<T> _parseList<T>(Object? raw, T? Function(Object? raw) parse) {
  if (raw is! List) return const [];
  final result = <T>[];
  for (final element in raw) {
    final parsed = parse(element);
    if (parsed != null) result.add(parsed);
  }
  return result;
}

/// Butun sonni o'qiydi. Satr yoki kasrli son — `null`: id va o'lcham
/// maydonlari server shartnomasida `int`, "tuzatish" buzuq qiymatni
/// yashirgan bo'lardi.
int? _parseInt(Object? value) {
  if (value is int) return value;
  if (value is double && value.isFinite && value == value.roundToDouble()) {
    return value.toInt();
  }
  return null;
}

/// `bool` bo'lmasa `false`: `main` va `base` bayroqlari yo'q bo'lsa ham
/// sahifa chiziladi.
bool _parseBool(Object? value) => value is bool && value;
