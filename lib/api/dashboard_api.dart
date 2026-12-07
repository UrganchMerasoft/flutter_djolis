import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../models/cashback.dart';
import '../models/customer_profile.dart';
import '../models/debt_amount.dart';
import '../models/timeline_entry.dart';

/// Dashboard endpointlari: `/eshop/debt`, `/eshop/cashback**`,
/// `/eshop/profile`, `/eshop/timeline`.
///
/// Yupqa qobiq: headerlar, `401` da refresh va xatolarni [ApiException] ga
/// aylantirish [ApiClient] da. Bu yerda endpoint yo'llari, query qurilishi va
/// javobni modelga aylantirish.
///
/// **Yagona "dashboard" endpointi yo'q** (§6): ekran shu chaqiruvlardan
/// yig'iladi va ularning biri yiqilsa qolgani ko'rinishda qolishi kerak —
/// chaqiruvlarni birlashtirib bitta future qilish shuning uchun bu yerda
/// qilinmaydi.
///
/// **Ombor biriktirilmagan mijoz (Q126):** bu chaqiruvlarning hammasi
/// omborsiz mijozda ham **normal ishlaydi**. `409 ESHOP_NO_ROUTE_WAREHOUSE`
/// faqat katalog va buyurtma berishda chiqadi, shuning uchun dashboard, qarz,
/// keshbek, profil va timeline bunday mijozda ham ochilishi kerak: bu yerda
/// hech bir chaqiruv "ombor yo'q" holatini tekshirmaydi va shu sababli
/// bloklanmaydi ham ([ApiException.isNoRouteWarehouse] ga qarang).
///
/// Xatolarni tarmoqlash: biznes qoidalari uchun **`businessRule`**,
/// `errorCode` emas — jonli serverda u hamma biznes xatosida umumiy
/// `DOC_BUSINESS_VIOLATION` bo'lib keladi (§0, Q92). Bu blokdagi
/// endpointlarning hujjatda sanab o'tilgan **o'ziga xos xatosi yo'q**: faqat
/// umumiy `401` / `403 ESHOP_DISABLED` / `426` — ularni [ApiClient] o'zi
/// ishlaydi.
class DashboardApi {
  DashboardApi(this._client);

  final ApiClient _client;

  /// [cashbackHistory] bir sahifada so'raydigan maksimal qator soni.
  ///
  /// Hujjatda maksimum **yozilmagan** (misolda `size=20`), shuning uchun
  /// o'ylab topilgan kattaroq chegara o'rniga `CatalogApi.maxPageSize` /
  /// `OrdersApi.maxPageSize` dagi ma'lum chegara qayta ishlatiladi: server
  /// kattasini jimgina kesib tashlasa, chaqiruvchi "sahifa to'liq keldi" deb
  /// o'ylab qatorlarni yo'qotardi.
  static const int maxPageSize = 100;

  /// Mijozning qarzi: `GET /eshop/debt` (§1).
  ///
  /// Parametr yo'q. Javob — oddiy massiv (`PageResponse` **emas**), har
  /// valyutaga bitta qator: mijozda bir nechta valyutada qarz bo'lishi mumkin
  /// (Q66), shuning uchun ro'yxat bitta qiymatga siqilmaydi.
  ///
  /// Tartiblash hujjatda **ko'rsatilmagan**, shuning uchun serverning tartibi
  /// saqlanadi: o'z tartibimizni qo'ysak, u serverniki bilan ziddiyatga
  /// tushib, keyingi versiyada jimgina o'zgarardi.
  ///
  /// Nol summali valyutalar qaytadimi — hujjatda yozilmagan; bu yerda
  /// **filtrlanmaydi**, chunki `amount == 0` qatorini yashirish ekran
  /// qarori (plitka chizilmaydi), API qarori emas.
  Future<List<DebtAmount>> debt() async {
    final raw = await _client.getList('/eshop/debt');
    return _parseList(raw, DebtAmount.tryParse, 'qarz');
  }

  /// Keshbek hamyoni: `GET /eshop/cashback` (§3).
  ///
  /// Parametr yo'q. Javob — **massiv**, har valyutaga bitta hamyon; bu metod
  /// shundan **birinchisini** (asosiy hamyon) qaytaradi. Kompaniya keshbek
  /// valyutasini almashtirgan mijozda eski valyutadagi hamyon ham qator bo'lib
  /// keladi va hujjat hammasini ko'rsatishni talab qiladi — buning uchun
  /// [cashbackWallets] bor, bu metod esa uning ustidagi qulaylik.
  ///
  /// Bo'sh massiv — **xato emas**: keshbegi bo'lmagan mijozda normal javob,
  /// shuning uchun [CashbackWallet.none] qaytadi (hamma maydoni `null`, ya'ni
  /// hech qanday raqam o'ylab topilmaydi). Keshbek blokini umuman ko'rsatish
  /// qarori baribir bu javobdan emas, **katalogdagi `cashbackPercent` kaliti**
  /// bor-yo'qligidan olinadi (Q133).
  Future<CashbackWallet> cashback() async {
    final wallets = await cashbackWallets();
    return wallets.isEmpty ? CashbackWallet.none : wallets.first;
  }

  /// Hamma keshbek hamyonlari: `GET /eshop/cashback` (§3).
  ///
  /// Server tartibi saqlanadi. Buzuq hamyon tashlab ketiladi, massivning
  /// **o'zi** massiv bo'lmasa [ApiException] — [_parseList] ga qarang.
  Future<List<CashbackWallet>> cashbackWallets() async {
    final raw = await _client.getList('/eshop/cashback');
    return _parseList(
      raw,
      (entry) =>
          entry is Map<String, dynamic> ? CashbackWallet.fromJson(entry) : null,
      'keshbek hamyoni',
    );
  }

  /// Keshbek kursi: `GET /eshop/cashback/rate` (2026-11-17, §22.17 1-qism).
  ///
  /// Parametr yo'q, javob kompaniyadagi hamma mijozga bir xil. Endpoint
  /// deploy qilinmaguncha `404` beradi: backend uni `rate: null` deb olishni
  /// aytgan, shuning uchun [CashbackRate.unknown] qaytadi va ekran faqat
  /// foizni ko'rsatadi. Boshqa xato chaqiruvchiga o'tadi.
  Future<CashbackRate> cashbackRate() async {
    try {
      final json = await _client.getObject('/eshop/cashback/rate');
      return CashbackRate.fromJson(json);
    } on ApiException catch (e) {
      if (e.status == 404) return CashbackRate.unknown;
      rethrow;
    }
  }

  /// Bugungi kampaniyalar: `GET /eshop/cashback/campaigns` (§4).
  ///
  /// Parametr yo'q. Ro'yxat **tartiblangan holda keladi — eng katta foiz
  /// birinchi**, shuning uchun qayta tartiblanmaydi va banner uchun birinchi
  /// qator olinadi. Bo'sh ro'yxat = banner ko'rsatilmaydi.
  Future<List<CashbackCampaign>> cashbackCampaigns() async {
    final raw = await _client.getList('/eshop/cashback/campaigns');
    return _parseList(raw, CashbackCampaign.tryParse, 'kampaniya');
  }

  /// Keshbek harakatlari: `GET /eshop/cashback/history` (§5).
  ///
  /// `?fromDate=&toDate=&page=&size=` — [fromDate] va [toDate] `LocalDate`
  /// (`yyyy-MM-dd`) satrlari. Ikkalasi ham **ixtiyoriy** va berilmaganda
  /// query'ga **umuman qo'shilmaydi**: bo'sh qiymatli `fromDate=` serverda
  /// bo'sh filtr bo'lib, natijani kutilmaganda o'zgartirishi mumkin, default
  /// oyna esa hujjatda yozilmagan — uni ilovada o'ylab topish server
  /// defaultini jimgina bekor qilardi.
  ///
  /// Javob — `PageResponse`: qatorlar `content` ichida. Tartiblash hujjatda
  /// **yozilmagan** (`sort` qiymati ham), shuning uchun serverning tartibi
  /// saqlanadi.
  Future<List<CashbackHistoryEntry>> cashbackHistory({
    String? fromDate,
    String? toDate,
    int page = 0,
    int size = 20,
  }) async {
    final query = <String, dynamic>{};
    if (fromDate != null && fromDate.isNotEmpty) query['fromDate'] = fromDate;
    if (toDate != null && toDate.isNotEmpty) query['toDate'] = toDate;
    query['page'] = page;
    query['size'] = size > maxPageSize ? maxPageSize : size;

    final json = await _client.getObject('/eshop/cashback/history', query: query);
    return _parseList(
      json['content'],
      CashbackHistoryEntry.tryParse,
      'keshbek harakati',
    );
  }

  /// Mijoz profili: `GET /eshop/profile` (§7).
  ///
  /// Parametr yo'q. **Javobdagi `creditLimit` dashboard'da ishlatilmaydi** —
  /// u xom, korrektirovkalarsiz raqam; kredit limiti bloki
  /// `GET /eshop/credit-limit` (`OrdersApi.creditLimit`) dan olinadi, aks
  /// holda bir ekranda ikki xil limit chiqadi ([CustomerProfile] ga qarang).
  Future<CustomerProfile> profile() async {
    final json = await _client.getObject('/eshop/profile');
    return CustomerProfile.fromJson(json);
  }

  /// Dashboard tasmasi: `GET /eshop/timeline` (§9).
  ///
  /// **Parametr yo'q va paging yo'q**: oynani (necha kun, har tur uchun necha
  /// qator) server kompaniya sozlamasidan belgilaydi, ilova faqat kelganini
  /// ko'rsatadi. Shu sababli bu metodda `page` / `days` kabi argumentlar
  /// bo'lmaydi — ular serverga yetib bormaydi.
  ///
  /// Qatorlar `time` bo'yicha, eng yangisi birinchi keladi va qayta
  /// tartiblanmaydi. Buzuq qator tashlab ketiladi; `items` ning **o'zi**
  /// massiv bo'lmasa [ApiException] — jim bo'sh tasma "harakat yo'q" bo'lib
  /// ko'rinib, shartnoma buzilishini yashirardi.
  Future<TimelineFeed> timeline() async {
    final json = await _client.getObject('/eshop/timeline');
    if (json['items'] is! List) {
      throw ApiException.serverFault('timeline qatorlari massiv emas');
    }
    return TimelineFeed.fromJson(json);
  }

  /// JSON massivni modellarga aylantiradi; [tryParse] `null` qaytargan
  /// element tashlab ketiladi.
  ///
  /// Bitta buzuq element butun ro'yxatni yo'qotmasligi kerak: ERP dan kelgan
  /// bitta nuqson bilan mijoz bo'sh ekran emas, faqat o'sha qatorsiz ro'yxat
  /// ko'radi.
  ///
  /// Massivning **o'zi** yo'q yoki boshqa turda bo'lsa — bu shartnoma
  /// buzilishi, element nuqsoni emas: jim bo'sh ro'yxat "qarz yo'q" /
  /// "keshbek yo'q" bo'lib ko'rinib, xatoni yashirardi (`CatalogApi` dagi
  /// qoida).
  List<T> _parseList<T>(
    Object? raw,
    T? Function(Object? entry) tryParse,
    String what,
  ) {
    if (raw is! List) {
      throw ApiException.serverFault('$what ro\'yxati massiv emas');
    }
    final items = <T>[];
    for (final entry in raw) {
      // Sabab logga yozilmaydi: javob 2xx, tanasida esa mijozning pul
      // ma'lumoti turibdi.
      final item = tryParse(entry);
      if (item != null) items.add(item);
    }
    return items;
  }
}
