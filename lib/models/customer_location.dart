import '../core/parsing.dart';

/// `GET /eshop/locations` elementi — mijozning yetkazib berish manzili (§8).
///
/// Ro'yxat bo'sh bo'lmasa buyurtma shu id'lardan **bittasini** olib yurishi
/// shart (Q49), shuning uchun [id] dan boshqa hech narsa buyurtma uchun kerak
/// emas: qolgan maydonlar faqat ko'rsatish uchun.
///
/// **[id] dan boshqa hamma maydon `null` bo'lishi mumkin** (Q125). Noto'g'ri
/// turdagi maydon ham `null` deb o'qiladi va exception tashlamaydi: bitta
/// buzuq manzil checkout'ni ochilmay qoldirmasligi kerak.
///
/// [latitude], [longitude] va [isDefault] — 2026-11-26 da qo'shilgan (N21);
/// deploydan oldingi server ularni bermaydi.
class CustomerLocation {
  const CustomerLocation({
    required this.id,
    this.address,
    this.landmark,
    this.code,
    this.phone,
    this.regionName,
    this.areaName,
    this.latitude,
    this.longitude,
    this.isDefault = false,
  });

  /// Serverga yuboriladigan `customerLocationId`.
  ///
  /// Javobda `id` buzuq bo'lsa `0` bo'lib qoladi — bunday manzil chaqiruvchiga
  /// foydasiz (`0` ni yuborish `400 Manzil tanlanishi shart` beradi), shuning
  /// uchun ro'yxatni o'qiyotgan `OrdersApi.locations()` uni tashlab ketadi.
  final int id;

  final String? address;
  final String? landmark;
  final String? code;
  final String? phone;
  final String? regionName;
  final String? areaName;

  /// Hujjatda "hech qachon `null` emas" deyilgan, lekin ofis kiritishi kerak
  /// va eski server bermaydi — shuning uchun nullable. Hozircha xaritada
  /// ko'rsatilmaydi (eski ilovada bunday ekran yo'q edi).
  final double? latitude;
  final double? longitude;

  /// Ro'yxatda **bittasi** `true`: mijozning oxirgi buyurtmasidagi manzil,
  /// u bo'lmasa birinchisi (N21). Checkout'da oldindan tanlanadi.
  final bool isDefault;

  /// Pickerda va checkout sarlavhasida ko'rsatiladigan yagona yorliq.
  ///
  /// Backend tasdiqlashiga ko'ra `id` dan boshqa **har bir** maydon `null`
  /// bo'lishi mumkin (Q125), ya'ni "manzilni ko'rsatish" har safar zahira
  /// zanjirini talab qiladi: `address` -> `landmark` -> `code` -> `#<id>`.
  /// Zanjir shu yerda, widgetda emas: aks holda har bir ekran (picker, savat
  /// yakuni, buyurtma detali) o'z zahirasini o'ylab topardi va bir xil manzil
  /// har joyda boshqacha ko'rinardi. `#<id>` — oxirgi chegara: bo'sh qator
  /// chizishdan ko'ra, mijoz hech bo'lmasa ikki manzilni bir-biridan ajrata
  /// olishi kerak.
  String get displayName => address ?? landmark ?? code ?? '#$id';

  factory CustomerLocation.fromJson(Map<String, dynamic> json) => CustomerLocation(
        id: parseIntField(json['id']) ?? 0,
        // `parseNonBlank`: bo'sh satr ham "yo'q" deb o'qiladi, aks holda
        // `"address": ""` zahira zanjirini to'xtatib, bo'sh yorliq berardi.
        address: parseNonBlank(json['address']),
        landmark: parseNonBlank(json['landmark']),
        code: parseNonBlank(json['code']),
        phone: parseNonBlank(json['phone']),
        regionName: parseNonBlank(json['regionName']),
        areaName: parseNonBlank(json['areaName']),
        latitude: parseMoney(json['latitude']),
        longitude: parseMoney(json['longitude']),
        isDefault: parseFlag(json['isDefault']),
      );
}
