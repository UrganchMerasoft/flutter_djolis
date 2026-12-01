import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../models/end_customer.dart';
import '../models/end_customer_limit.dart';
import '../models/retail_price.dart';

/// Oxirgi mijozlar va chakana narxlar bloki: `/eshop/end-customers**` va
/// `/eshop/retail-prices` (`docs/ESHOP_API_CUSTOMERS.md`, §20).
///
/// Yupqa qobiq: headerlar, `401` da refresh va xatolarni [ApiException] ga
/// aylantirish [ApiClient] da. Bu yerda endpoint yo'llari, query/tana qurilishi
/// va javobni modelga aylantirish.
///
/// **Faqat 1 va 2-bosqich qurilgan** (Q135): dilerning o'z oxirgi mijozlari
/// ro'yxati va chakana narxlar. Oxirgi mijozning **o'z ilovasi** 5-bosqich va
/// u **mavjud emas** — shuning uchun bu klassda vaqtinchalik kirish kodi
/// (legacy `mijoz-qr`), oxirgi mijoz nomidan buyurtma (3-bosqich) va uning
/// karta to'lovi (4-bosqich) uchun **hech qanday metod yo'q** va
/// qo'shilmaydi: `/eshop/end-customer/**` serverda yo'q, chaqiradigan narsa
/// ham yo'q.
///
/// **O'chirish yo'q** (§20.3): `DELETE` endpointi mavjud emas, uning o'rnida
/// [deactivate] turadi. Anonimlashtirish — ERP dagi xodim amali.
///
/// **Feature flag** (§20.2): butun blok kompaniyaning `endCustomerEnabled`
/// sozlamasi bilan yoqiladi va uni o'qiydigan endpoint **yo'q**. Aniqlash
/// yo'li — `list(size: 1)`: `200` ⇒ bo'lim ko'rsatiladi,
/// `409 END_CUSTOMER_DISABLED` ⇒ yashiriladi. Shu sababli bu klass flagni
/// o'zi keshlamaydi — qaror va keshning muddati ekran qatlamining ishi.
///
/// Xatolarni tarmoqlash: biznes qoidalari uchun **`businessRule`**,
/// `errorCode` emas — jonli serverda u hamma biznes xatosida umumiy
/// `DOC_BUSINESS_VIOLATION` bo'lib keladi (§3, §20.6, Q92). Bu blokning
/// `409` lari: `END_CUSTOMER_DISABLED`, `END_CUSTOMER_LIMIT_REACHED`,
/// `END_CUSTOMER_PHONE_TAKEN`, `END_CUSTOMER_ANONYMIZED`. Ularning hech biri
/// bu yerda tarjima qilinmaydi: [ApiException] o'z `businessRule` si bilan
/// chaqiruvchiga o'tadi.
class CustomersApi {
  CustomersApi(this._client);

  final ApiClient _client;

  /// Oxirgi mijoz tanasiga tushadigan maydonlar — **faqat shu to'qqiztasi**
  /// (`EndCustomerInDTO`, §20.3).
  ///
  /// Oq ro'yxat ataylab: [create] va [update] chaqiruvchidan tayyor `Map`
  /// oladi va UI modeli (yoki legacy `DicClients`) ichida serverga
  /// tegishli bo'lmagan kalitlar bo'lishi mumkin. Eng muhimi ikkitasi:
  /// legacy `psw` (oxirgi mijozda **parol yo'q**, §21.3) va `customerId`
  /// (egani server tokendan oladi va tanadagi qiymatni e'tiborsiz qoldiradi,
  /// §20.3). Ular tanada qolsa, keyingi o'quvchi ularni ishlayotgan deb
  /// o'ylardi. `status`, `source`, `id`, `insertAt` kabi javob maydonlari ham
  /// shu sababdan o'tmaydi — status faqat [activate] / [deactivate] bilan
  /// o'zgaradi.
  static const List<String> endCustomerFields = [
    'name',
    'phone',
    'email',
    'address',
    'latitude',
    'longitude',
    'attributes',
    'notes',
    'consentAt',
  ];

  /// `PUT /eshop/retail-prices` ning qator maydonlari — **faqat shu ikkitasi**
  /// (§20.4).
  ///
  /// Oq ro'yxat ataylab: bulk muharrir mahsulot modelini uzatganda unda
  /// `currencyId`, `productName`, bizning `unitPrice` imiz va `retailPriceId`
  /// bo'lishi mumkin. Ayniqsa xavflisi — **mahsulotning sotish narxi**: u
  /// tanaga tushsa, dilerning chakana narxi jimgina bizning narximizga
  /// aylanardi. Valyuta esa qator darajasida umuman mavjud emas (pastga
  /// qarang).
  static const List<String> retailPriceItemFields = ['productId', 'unitPrice'];

  /// [list] bir sahifada so'raydigan maksimal qator soni.
  ///
  /// §20.3 ning **aniq yozilgan** chegarasi (`size ≤ 500`) — bu blokdagi
  /// yagona shunday son, shuning uchun boshqa ro'yxatlardagi `100` taxmini
  /// bu yerda ishlatilmaydi. Server kattasini jimgina kesib tashlasa,
  /// chaqiruvchi "sahifa to'liq keldi" deb o'ylab mijozlarni yo'qotardi.
  static const int maxPageSize = 500;

  /// `EndCustomerInDTO` maydonlarining uzunlik chegaralari (§20.3).
  static const int maxNameLength = 255;
  static const int maxPhoneLength = 32;
  static const int maxEmailLength = 255;
  static const int maxAddressLength = 1000;
  static const int maxNotesLength = 1000;

  /// Telefonning **raqamlar** soni: 9 tadan kam yoki 15 tadan ko'p ⇒ `400`
  /// (§20.3). 9 ta raqam o'zbek raqami deb olinadi.
  static const int minPhoneDigits = 9;
  static const int maxPhoneDigits = 15;

  /// Oxirgi mijozlar ro'yxati: `GET /eshop/end-customers` (§20.3).
  ///
  /// Server **eng yangisini birinchi** qaytaradi va boshqa `sort` parametri
  /// yo'q, demak javob qayta tartiblanmaydi: o'z tartibimizni qo'ysak,
  /// sahifalar ulanganda bitta qator ikki joyda paydo bo'lardi.
  ///
  /// [status] — `ACTIVE` / `INACTIVE` / `ANONYMIZED` ([EndCustomer.statuses]);
  /// `null` — hammasi. [search] ism va email bo'yicha mos keladi, raqamlar esa
  /// telefon ichida ham qidiriladi; bo'sh satr parametr sifatida
  /// **yuborilmaydi** (bo'sh `search=` bilan serverning xatti-harakati
  /// hujjatda yo'q).
  ///
  /// **Feature detektori ham shu metod** (§20.2): `list(size: 1)` ning `200`
  /// i — feature yoqiq, `409 END_CUSTOMER_DISABLED` — o'chiq.
  ///
  /// Javob — `PageResponse`: qatorlar `content` ichida. Buzuq qator tashlab
  /// ketiladi, `content` ning **o'zi** massiv bo'lmasa [ApiException] — jim
  /// bo'sh ro'yxat "mijoz yo'q" bo'lib ko'rinib, shartnoma buzilishini
  /// yashirardi va foydalanuvchi bor mijozini qaytadan qo'shishga urinardi.
  ///
  /// Throws [ArgumentError] (so'rov yuborilmaydi): [page] manfiy, [size]
  /// musbat emas, yoki [status] noma'lum qiymat — oxirgisi serverda jimgina
  /// filtrsiz ro'yxat berib, "Anonim" tab'ida hamma mijozni ko'rsatardi.
  Future<List<EndCustomer>> list({
    int page = 0,
    int size = 20,
    String? status,
    String? search,
  }) async {
    if (page < 0) {
      throw ArgumentError.value(page, 'page', 'manfiy bo\'lmasligi kerak');
    }
    if (size <= 0) {
      throw ArgumentError.value(size, 'size', 'musbat bo\'lishi kerak');
    }
    if (status != null && !EndCustomer.statuses.contains(status)) {
      throw ArgumentError.value(
        status,
        'status',
        'faqat ${EndCustomer.statuses.join(" / ")}',
      );
    }

    final query = <String, dynamic>{};
    if (status != null) query['status'] = status;
    final trimmedSearch = search?.trim();
    if (trimmedSearch != null && trimmedSearch.isNotEmpty) {
      query['search'] = trimmedSearch;
    }
    query['page'] = page;
    query['size'] = size > maxPageSize ? maxPageSize : size;

    final json = await _client.getObject('/eshop/end-customers', query: query);
    final raw = json['content'];
    if (raw is! List) {
      throw ApiException.serverFault('oxirgi mijozlar ro\'yxati massiv emas');
    }
    final items = <EndCustomer>[];
    for (final entry in raw) {
      // Sabab logga yozilmaydi: javob 2xx, tanasida esa mijozning shaxsiy
      // ma'lumoti (ism, telefon, manzil) turibdi.
      final item = EndCustomer.tryParse(entry);
      if (item != null) items.add(item);
    }
    return items;
  }

  /// Mijozning limiti: `GET /eshop/end-customers/limit` (N6, 2026-11-26).
  ///
  /// Token va feature flag ro'yxatnikidek: o'chiq kompaniyada
  /// `409 END_CUSTOMER_DISABLED`. **Deploydan oldingi** server bu yo'lni
  /// `{id}` deb o'qiydi va `400` / `404` beradi — chaqiruvchi har qanday
  /// xatoda hisoblagichni shunchaki ko'rsatmaydi.
  Future<EndCustomerLimit> limit() async {
    final json = await _client.getObject('/eshop/end-customers/limit');
    return EndCustomerLimit.fromJson(json);
  }

  /// Bitta oxirgi mijoz: `GET /eshop/end-customers/{id}` (§20.3).
  ///
  /// **Boshqa mijozning id'si `403` emas, `404` beradi** — ya'ni "sizniki
  /// emas" va "yo'q" farq qilmaydi. Bu yerda tarjima qilinmaydi:
  /// [ApiException] o'z statusi bilan chaqiruvchiga o'tadi, chunki ekran uni
  /// "qayta urinib ko'ring" emas, ro'yxatni qayta yuklash signali sifatida
  /// o'qiydi.
  ///
  /// Throws [ArgumentError] agar [id] musbat bo'lmasa — so'rov yuborilmaydi:
  /// `0` yoki manfiy id serverda baribir `404` bo'lib, ilovaning o'z xatosi
  /// "mijoz topilmadi" bo'lib ko'rinardi.
  Future<EndCustomer> byId(int id) async {
    _requirePositiveId(id);
    final json = await _client.getObject('/eshop/end-customers/$id');
    return _requireEndCustomer(json, 'GET /eshop/end-customers/{id}');
  }

  /// Yangi oxirgi mijoz: `POST /eshop/end-customers` → `201` (§20.3).
  ///
  /// Tana chaqiruvchining `Map` idan **qayta quriladi**: faqat
  /// [endCustomerFields] o'tadi (sabab — o'sha konstantada). Egani server
  /// tokendan oladi, `source` esa serverda `ESHOP` bo'ladi — ikkalasi ham
  /// yuborilmaydi.
  ///
  /// Chaqiruvchi ushlashi kerak bo'lgan `409` lar (hammasi `businessRule` da):
  /// - `END_CUSTOMER_DISABLED` — feature o'chiq, bo'limni yashirish;
  /// - `END_CUSTOMER_LIMIT_REACHED` — xodim qo'ygan limit to'lgan; **limitning
  ///   o'z qiymati qaytarilmaydi** (N6, Q84), shuning uchun oldindan
  ///   ogohlantirish berib bo'lmaydi;
  /// - `END_CUSTOMER_PHONE_TAKEN` — shu telefonli mijoz allaqachon bor.
  ///
  /// Throws [ArgumentError] — [_buildEndCustomerBody] ga qarang.
  Future<EndCustomer> create(Map<String, Object?> body) async {
    final payload = _buildEndCustomerBody(body);
    final json = await _client.postJson('/eshop/end-customers', body: payload);
    return _requireEndCustomer(json, 'POST /eshop/end-customers');
  }

  /// Tahrirlash: `PUT /eshop/end-customers/{id}` (§20.3).
  ///
  /// **To'liq almashtirish, `PATCH` emas:** qoldirib ketilgan maydon serverda
  /// **tozalanadi** — `attributes` va `consentAt` bundan mustasno (ularning
  /// yo'qligi saqlangan qiymatni o'zgartirmaydi). Shuning uchun chaqiruvchi
  /// **formaning hamma maydonini** uzatishi shart; bu yerda saqlangan qiymat
  /// bilan birlashtirish **qilinmaydi**, chunki bu qatlamda "oldingi holat"
  /// yo'q va uni taxmin qilish foydalanuvchi ko'rmagan maydonni jimgina
  /// tiriltirib qo'yardi.
  ///
  /// Tana oq ro'yxat bo'yicha qayta quriladi ([endCustomerFields]). Qiymati
  /// `null` bo'lgan maydon tanaga **qo'shilmaydi**: server uchun "yo'q" va
  /// "null" bir xil ma'noni beradi (biri tozalaydi, ikkinchisi saqlaydi —
  /// maydonga qarab), shuning uchun ortiqcha kalit yuborilmaydi.
  ///
  /// `409 END_CUSTOMER_ANONYMIZED` — anonimlashtirilgan qator o'zgarmaydi
  /// ([EndCustomer.isEditable] bilan tugma oldindan chizilmaydi).
  ///
  /// Throws [ArgumentError] agar [id] musbat bo'lmasa yoki tana yaroqsiz
  /// bo'lsa.
  Future<EndCustomer> update(int id, Map<String, Object?> body) async {
    _requirePositiveId(id);
    final payload = _buildEndCustomerBody(body);
    final json = await _client.putJson('/eshop/end-customers/$id', body: payload);
    return _requireEndCustomer(json, 'PUT /eshop/end-customers/{id}');
  }

  /// Aktivlashtirish: `POST /eshop/end-customers/{id}/activate` → `ACTIVE`
  /// (§20.3). **Tana yo'q.**
  ///
  /// Javob yangilangan qatorni qaytaradi, lekin **o'qilmaydi**: amaldan keyin
  /// ro'yxat baribir qayta so'raladi (`status` filtri bilan ochilgan ekranda
  /// qator o'z joyidan chiqib ketishi mumkin) va bitta javobdan yangilangan
  /// yagona qatorni ro'yxatga qo'yish sahifa chegaralarini buzardi.
  ///
  /// Anonimlashtirilgan qatorda `409 END_CUSTOMER_ANONYMIZED`.
  ///
  /// Throws [ArgumentError] agar [id] musbat bo'lmasa.
  Future<void> activate(int id) async {
    _requirePositiveId(id);
    await _client.postJson('/eshop/end-customers/$id/activate');
  }

  /// Deaktivlashtirish: `POST /eshop/end-customers/{id}/deactivate` →
  /// `INACTIVE` (§20.3). **Tana yo'q.**
  ///
  /// **O'chirishning o'rnida shu turadi:** `DELETE` endpointi yo'q.
  ///
  /// Javob [activate] dagi sabab bilan o'qilmaydi.
  ///
  /// Throws [ArgumentError] agar [id] musbat bo'lmasa.
  Future<void> deactivate(int id) async {
    _requirePositiveId(id);
    await _client.postJson('/eshop/end-customers/$id/deactivate');
  }

  /// Bugungi chakana narxlar: `GET /eshop/retail-prices?productIds=` (§20.4).
  ///
  /// Server **so'ralgan har bir id uchun aynan bitta element** qaytaradi,
  /// **so'rov tartibida** — shuning uchun javob qayta tartiblanmaydi va
  /// narxsiz (`NONE`) element ham tashlanmaydi.
  ///
  /// **[page] va [size] bu endpointda mavjud emas.** §20.4 na paging, na
  /// `PageResponse`, na `sort` beradi: javob oddiy massiv va yagona tanlov
  /// mezoni — [productIds]. Ikkala parametr imzoda ekranlar bilan kelishilgan
  /// umumiy shakl uchun turibdi, lekin **jimgina e'tiborsiz qoldirilmaydi**:
  /// `page > 0` [ArgumentError] beradi, chunki "keyingi sahifa" so'ragan
  /// ekran aks holda o'sha narxlarni qayta olib, cheksiz aylanardi.
  ///
  /// Throws [ArgumentError] (so'rov yuborilmaydi):
  /// - [productIds] bo'sh — `productIds` siz chaqiruvning natijasi hujjatda
  ///   **ta'riflanmagan**, ya'ni "hamma chakana narxlarni o'qish" bu API da
  ///   yo'q; bunday so'rov ilovaning o'z xatosi;
  /// - [productIds] da musbat bo'lmagan id;
  /// - [page] `0` emas yoki [size] musbat emas.
  Future<List<RetailPrice>> retailPrices({
    int page = 0,
    int size = 20,
    List<int> productIds = const [],
  }) async {
    if (page != 0) {
      throw ArgumentError.value(
        page,
        'page',
        'bu endpointda paging yo\'q (§20.4): faqat 0',
      );
    }
    if (size <= 0) {
      throw ArgumentError.value(size, 'size', 'musbat bo\'lishi kerak');
    }
    if (productIds.isEmpty) {
      throw ArgumentError.value(
        productIds,
        'productIds',
        'bo\'sh bo\'lmasligi kerak (§20.4: har bir id uchun bitta element)',
      );
    }
    for (final id in productIds) {
      if (id <= 0) {
        throw ArgumentError.value(id, 'productIds', 'musbat bo\'lishi kerak');
      }
    }

    // `ApiClient` query dagi [Iterable] ni **takroriy kalitga** yoyadi
    // (`productIds=501&productIds=502`). §20.4 ikkala shaklni ham qabul
    // qiladi, takroriy kalit esa qo'lda vergul qo'shishdan xavfsizroq: URL
    // kodlashi klientda qoladi.
    final raw = await _client.getList(
      '/eshop/retail-prices',
      query: {'productIds': productIds},
    );
    final items = <RetailPrice>[];
    for (final entry in raw) {
      // Buzuq element butun katalog narxlarini yo'qotmaydi: faqat o'sha
      // mahsulot narxsiz ko'rinadi.
      final item = RetailPrice.tryParse(entry);
      if (item != null) items.add(item);
    }
    return items;
  }

  /// O'z chakana narxlarini saqlash: `PUT /eshop/retail-prices` (§20.4).
  ///
  /// **Har saqlash — yangi narx ro'yxati** (bugungi sana bilan, tarix
  /// saqlanadi, eng yangisi yutadi), shuning uchun **faqat foydalanuvchi
  /// o'zgartirgan mahsulotlar** yuboriladi: qolganlari oldingi narxini
  /// saqlab qoladi.
  ///
  /// `currencyId` tanaga **doimo `null`** bo'lib tushadi (§20.4 ning tavsiyasi):
  /// bo'sh valyuta kompaniyaning chakana valyutasini bildiradi va narxlar
  /// baribir `GET` qaytargan `currencyId` da ko'rsatiladi. Valyutani ilovadan
  /// tanlash imkoni **ataylab yo'q** — noto'g'ri valyutada saqlangan narx
  /// keyin bugungi kurs bilan o'girilib (`converted: true`) butunlay boshqa
  /// summa bo'lib ko'rinardi.
  ///
  /// Har bir element oq ro'yxat bo'yicha qayta quriladi
  /// ([retailPriceItemFields]).
  ///
  /// Javob (`RetailPriceOutDTO`) **o'qilmaydi**: §20.4 ning o'zi uni
  /// e'tiborsiz qoldirib `GET /eshop/retail-prices` ni qayta o'qishni
  /// aytadi. Javobdan o'qish "qaysi narx amalda" degan ikkinchi manbani
  /// yaratardi — `converted` va `RRP` mantig'i faqat `GET` da hisoblanadi.
  ///
  /// Throws [ArgumentError] (so'rov yuborilmaydi):
  /// - [items] bo'sh — serverda `400` bo'lardi va foydalanuvchi hech narsa
  ///   o'zgartirmay "Saqlash" bosganida texnik xato ko'rardi;
  /// - element `productId` siz yoki musbat bo'lmagan id bilan;
  /// - `unitPrice` yo'q, son emas yoki **manfiy** — N7 ning qoidasi: server
  ///   har qanday `≥ 0` narxni qabul qiladi, minimal narx tekshiruvi
  ///   **yo'q**, shuning uchun mahalliy tekshiradigan yagona narsa shu.
  Future<void> setRetailPrices(List<Map<String, Object?>> items) async {
    if (items.isEmpty) {
      throw ArgumentError.value(items, 'items', 'bo\'sh bo\'lmasligi kerak');
    }

    final payloadItems = <Map<String, Object?>>[];
    for (final item in items) {
      final productId = item['productId'];
      if (productId is! int || productId <= 0) {
        throw ArgumentError.value(
          productId,
          'productId',
          'musbat butun son bo\'lishi kerak',
        );
      }
      final unitPrice = item['unitPrice'];
      if (unitPrice is! num || !unitPrice.isFinite || unitPrice < 0) {
        throw ArgumentError.value(
          unitPrice,
          'unitPrice',
          'manfiy bo\'lmagan son bo\'lishi kerak',
        );
      }
      payloadItems.add(<String, Object?>{
        for (final field in retailPriceItemFields) field: item[field],
      });
    }

    await _client.putJson('/eshop/retail-prices', body: <String, Object?>{
      'currencyId': null,
      'items': payloadItems,
    });
  }

  // --- Ichki yordamchilar ---------------------------------------------------

  /// Chiqadigan `EndCustomerInDTO` ni oq ro'yxat bo'yicha **qaytadan**
  /// quradi.
  ///
  /// Chaqiruvchining `Map` i o'zgarishsiz uzatilmaydi: unda UI modelining
  /// yoki legacy `DicClients` ning kalitlari (`psw`, `id`, `customerId`,
  /// `status`) bo'lishi mumkin va ular serverga tushsa, keyingi o'quvchi
  /// ularni ishlayotgan deb o'ylardi.
  ///
  /// Satr maydonlarining atrofidagi bo'shliqlar olib tashlanadi, bo'sh satr
  /// esa "yo'q" deb qaraladi: `"email": ""` yuborish serverda bo'sh qiymat
  /// saqlab, keyin ekranda bo'sh qator chizilardi.
  ///
  /// Throws [ArgumentError] (so'rov yuborilmaydi):
  /// - `name` yo'q yoki bo'sh — **har doim majburiy** (§20.3);
  /// - `phone` yo'q yoki bo'sh — `endCustomerRequiredFields` ning defaulti
  ///   `["name","phone"]` va ilova uni o'qiy olmaydi, shuning uchun Q86
  ///   aynan shu ikkisini mahalliy tekshirishni buyuradi;
  /// - `phone` da birorta raqam yo'q;
  /// - satr maydoni uzunlik chegarasidan oshsa;
  /// - `latitude` / `longitude` dan **faqat bittasi** berilsa (serverda
  ///   `400`), yoki ular son bo'lmasa;
  /// - `attributes` obyekt bo'lmasa.
  Map<String, Object?> _buildEndCustomerBody(Map<String, Object?> source) {
    final body = <String, Object?>{};

    final name = _stringField(source, 'name', maxNameLength);
    if (name == null) {
      throw ArgumentError.value(
        source['name'],
        'name',
        'bo\'sh bo\'lmasligi kerak',
      );
    }
    body['name'] = name;

    final phone = _stringField(source, 'phone', maxPhoneLength);
    if (phone == null) {
      throw ArgumentError.value(
        source['phone'],
        'phone',
        'bo\'sh bo\'lmasligi kerak',
      );
    }
    // **Raqamlar soni tekshirilmaydi** (§20.3, 2026-11-11). Avval bu yerda
    // 9–15 qoidasi bor edi — serverning o'sha paytdagi qoidasi. Endi server
    // raqamni faqat tozalaydi va kompaniya qo'ygan **shablonga** solishtiradi
    // (`409 PHONE_FORMAT_MISMATCH`). Shablonni ilova oldindan o'qiy olmaydi,
    // shuning uchun bu yerda taxmin qilish — boshqa mamlakat raqamini yoki
    // qisqa ichki raqamni asossiz rad etish bo'lardi.
    //
    // Mamlakat kodi bilan yozish qoidasi **formada** turadi: u qulaylik
    // masalasi, transport qoidasi emas.
    if (!phone.contains(RegExp(r'\d'))) {
      throw ArgumentError.value(phone, 'phone', 'raqam bo\'lishi kerak');
    }
    body['phone'] = phone;

    final email = _stringField(source, 'email', maxEmailLength);
    if (email != null) body['email'] = email;

    final address = _stringField(source, 'address', maxAddressLength);
    if (address != null) body['address'] = address;

    final notes = _stringField(source, 'notes', maxNotesLength);
    if (notes != null) body['notes'] = notes;

    final latitude = _coordinate(source['latitude'], 'latitude');
    final longitude = _coordinate(source['longitude'], 'longitude');
    // §20.3: "ikkalasi yoki hech qaysi" — bittasi serverda `400` beradi.
    // Tekshiruv shu yerda, chunki mijozga "xarita pinini qayta qo'ying"
    // deyish serverning texnik matnidan tushunarliroq.
    if ((latitude == null) != (longitude == null)) {
      throw ArgumentError(
        'latitude va longitude ikkalasi birga yoki umuman berilmasligi kerak',
      );
    }
    if (latitude != null && longitude != null) {
      body['latitude'] = latitude;
      body['longitude'] = longitude;
    }

    final attributes = source['attributes'];
    if (attributes != null) {
      if (attributes is! Map) {
        throw ArgumentError.value(
          attributes,
          'attributes',
          'obyekt bo\'lishi kerak',
        );
      }
      body['attributes'] = attributes;
    }

    final consentAt = _stringField(source, 'consentAt', null);
    if (consentAt != null) body['consentAt'] = consentAt;

    return body;
  }

  /// Satr maydonini o'qiydi: bo'sh yoki yo'q bo'lsa `null`.
  ///
  /// Throws [ArgumentError] agar qiymat satr bo'lmasa yoki [maxLength] dan
  /// uzun bo'lsa.
  String? _stringField(Map<String, Object?> source, String field, int? maxLength) {
    final value = source[field];
    if (value == null) return null;
    if (value is! String) {
      throw ArgumentError.value(value, field, 'satr bo\'lishi kerak');
    }
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    if (maxLength != null && trimmed.length > maxLength) {
      throw ArgumentError.value(
        trimmed.length,
        field,
        'uzunligi $maxLength belgidan oshmasligi kerak',
      );
    }
    return trimmed;
  }

  /// Koordinatani o'qiydi: yo'q bo'lsa `null`.
  ///
  /// Throws [ArgumentError] agar qiymat chekli son bo'lmasa — `NaN` xaritada
  /// pin'ni ko'rinmas joyga qo'yardi.
  double? _coordinate(Object? value, String field) {
    if (value == null) return null;
    if (value is! num || !value.isFinite) {
      throw ArgumentError.value(value, field, 'son bo\'lishi kerak');
    }
    return value.toDouble();
  }

  void _requirePositiveId(int id) {
    if (id <= 0) {
      throw ArgumentError.value(id, 'id', 'musbat bo\'lishi kerak');
    }
  }

  /// 2xx javobdan [EndCustomer] ni oladi.
  ///
  /// Tana obyekt bo'lmasa yoki ichida ishlatib bo'ladigan `id` bo'lmasa — bu
  /// **shartnoma buzilishi**: idsiz mijozni na tahrirlab, na aktivlashtirib
  /// bo'ladi, ya'ni ekran yaratilgan qatorni ro'yxatda "o'lik" qilib
  /// ko'rsatardi. Jim o'tkazib yubormay [ApiException] qilinadi.
  EndCustomer _requireEndCustomer(Object? json, String what) {
    final customer = EndCustomer.tryParse(json);
    if (customer == null) {
      throw ApiException.serverFault('$what javobi oxirgi mijoz obyekti emas');
    }
    return customer;
  }
}
