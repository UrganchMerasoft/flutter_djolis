import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../models/add_card_intent.dart';
import '../models/payment_intent.dart';
import '../models/payment_provider.dart';
import '../models/saved_card.dart';

/// Online to'lov endpointlari: `/eshop/payment-providers`,
/// `/eshop/orders/{id}/payment(/status)`, `/eshop/debt/payment(/status)` va
/// `/eshop/saved-cards`.
///
/// Yupqa qobiq: headerlar, `401` da refresh va xatolarni [ApiException] ga
/// aylantirish [ApiClient] da. Bu yerda endpoint yo'llari, so'rov tanasini
/// qurish va javobni modelga aylantirish.
///
/// **Xatolarni tarmoqlash — `businessRule` bo'yicha, `errorCode` emas.**
/// Jonli server hamma biznes qoidasida `errorCode: "DOC_BUSINESS_VIOLATION"`
/// yuboradi (§0, Q92), ya'ni `errorCode` ga qarab shoxlansa, ilova
/// «summa chegaradan tashqarida» bilan «buyurtma allaqachon to'langan» ni
/// ajrata olmaydi. `409` lar bu yerda **tarjima qilinmaydi** — ular
/// [ApiException] bo'lib, `businessRule` si bilan chaqiruvchiga o'tadi.
/// Foydalanuvchiga faqat `message`; `detail` — log uchun ingliz matni.
///
/// **Valyuta ilovada hech qachon konvertatsiya qilinmaydi** (§19, Q90.11):
/// server har doim ikkala summani beradi ([PaymentIntent] ga qarang). Shu
/// sababli bu qatlamda hech qanday kurs hisobi yo'q va qo'shilmaydi ham.
///
/// **Chegaralar hard-code qilinmaydi:** `minAmount` / `maxAmount` faqat
/// [providers] javobidan olinadi (Q65, §21.3). Bu yerdagi yagona oldindan
/// tekshiruv — ilovaning o'z xatosi bo'lgan qiymatlar (`orderId <= 0`, bo'sh
/// `provider`, `amount <= 0`): ular serverga bormaydi, chunki javobda mijoz
/// ilovaning xatosini serverning xatosi deb o'qirdi.
///
/// ## §8.5.6 — appda terilgan karta — **ataylab yo'q**
///
/// Bu sinfda `POST /eshop/online-payments/card`,
/// `POST /eshop/online-payments/{id}/confirm`, `GET /eshop/online-payments/{id}`
/// va `GET /eshop/online-payments/today` chaqiruvlari **yo'q**.
///
/// Sababi — kontrakt emas, holat: §8.5.6 (V865) backendda qurilgan va
/// unit-test qilingan, lekin **deploy qilinmagan**, **bank bilan sinalmagan**
/// va **owner tasdiqlamagan** (§7, §0 dagi deploy jadvali). §21.10 savollari
/// bu funksiyani umuman muhokama qilmaydi — ya'ni bitta ham tasdiqlangan
/// javob yo'q. Deploy qilinmagan endpointga client yozib qo'yish uni
/// «tayyor» ko'rsatardi: `cardApi` rubilnigi yoqilgan kunda hech kim
/// sinalmagan oqimni qayta ko'rib chiqmas edi.
///
/// Deploy tasdiqlangach yo'lni `PaymentProvider.takesCardInApp` o'zi ochadi
/// va shu yerga alohida sinf / metodlar qo'shiladi. O'shanda §8.5.6.5
/// qoidalari majburiy: karta raqami va amal muddati hech qayerda
/// **saqlanmaydi va log qilinmaydi**, **CVV so'ralmaydi**, ular faqat
/// `POST /eshop/online-payments/card` tanasida ketadi — **hech qachon URL yoki
/// query string'da emas**.
///
/// Saqlangan kartalar (§8.6) bunga kirmaydi: ular **jonli** va shu yerda
/// ([savedCards], [addSavedCard], [deleteSavedCard], hamda [payOrder] /
/// [payDebt] ning `savedCardId` parametri). Karta ma'lumoti u yerda ham
/// ilovaga tushmaydi — u bank sahifasida kiritiladi, bizda faqat token va
/// `maskedPan` qoladi.
class PaymentsApi {
  PaymentsApi(this._client);

  final ApiClient _client;

  /// Online karta gateway'lari: `GET /eshop/payment-providers` (§1).
  ///
  /// Parametr yo'q. Javob — oddiy massiv (`PageResponse` emas) va server
  /// qatorlarni shu mijoz uchun allaqachon filtrlagan, shuning uchun bu yerda
  /// qayta filtrlash ham, tartiblash ham qilinmaydi: o'z tartibimiz
  /// servernikidan ajralib, keyingi versiyada jimgina o'zgarardi.
  ///
  /// **Bo'sh ro'yxat — xato emas:** bu mijozda online karta to'lovi yo'q va
  /// karta tugmalari butunlay yashiriladi (Q57). Payme / Click bu ro'yxatda
  /// umuman yo'q — ularning tugmalari `503` bo'yicha yashiriladi (§1).
  ///
  /// `provider` siz qator tashlab ketiladi; massivning **o'zi** massiv
  /// bo'lmasa [ApiException] — jim bo'sh ro'yxat «to'lov usuli yo'q» bo'lib
  /// ko'rinib, shartnoma buzilishini yashirardi.
  ///
  /// Hujjatda bu `GET` uchun alohida xato ko'rsatilmagan: faqat umumiy
  /// `401` / `403` / `426`, ularni [ApiClient] o'zi ishlaydi.
  Future<List<PaymentProvider>> providers() async {
    final raw = await _client.getList('/eshop/payment-providers');
    return _parseList(raw, PaymentProvider.tryParse, 'to\'lov provayderi');
  }

  /// Buyurtmani to'lash: `POST /eshop/orders/{orderId}/payment` (§2).
  ///
  /// **Summa yuborilmaydi** — buyurtma jamini server o'zi hisoblaydi (§2.2).
  /// [provider] — **uzun shakl**: `PAYME` | `CLICK` | `IPAK_YULI` |
  /// `NGENIUS` (javobdagi `iyb` kabi qisqa kod emas, §11); boshqasi `400`
  /// beradi.
  ///
  /// [savedCardId] — **faqat IPAK_YULI**: saqlangan kartadan darhol yechadi,
  /// bank sahifasi ham, SMS ham yo'q, `checkoutUrl` `null` va `status`
  /// **darhol yakuniy** (§2.5). Shuning uchun uni yuborishdan oldin ekran
  /// aniq tasdiq so'rashi shart («HUMO •••• 1234 dan … yechilsinmi?») — bu
  /// qatlam tasdiqni tekshira olmaydi, §19 qoidasi ekranda bajariladi.
  ///
  /// [clientRequestId] — har «To'lash» bosilishiga **bitta yangi UUID**,
  /// qayta urinishda (502, timeout) esa **o'sha** qiymat: shunda server o'sha
  /// to'lovni qaytaradi, ikkinchi to'lov yaratmaydi (§0). Hujjatda u
  /// «majburiy emas, lekin yuboring» deb belgilangan, shuning uchun bu yerda
  /// ixtiyoriy, lekin berilmasa ikki marta bosish ikkita to'lov ochadi.
  ///
  /// [gatewayId] — [providers] qatoridan; bitta qator bo'lsa shart emas
  /// (§2.2).
  ///
  /// Berilmagan ixtiyoriy maydonlar tanaga **qo'shilmaydi** ham: `null`
  /// qiymatli maydon serverda «bo'sh qiymat berildi» bo'lib qolardi.
  ///
  /// Chaqiruvchi ushlashi kerak bo'lgan xatolar (`409` lar `businessRule` da):
  /// - `ONLINE_PAYMENT_ORDER_ALREADY_PAID` — buyurtma qayta yuklanadi;
  /// - `ONLINE_PAYMENT_AMOUNT_OUT_OF_RANGE` — chegaralar `extra` da
  ///   (`minAmount`, `maxAmount`, `currencyId`, `amount`);
  /// - `ONLINE_PAYMENT_NO_FX_RATE` — kun kursi yo'q, tugma yashiriladi;
  /// - `SAVED_CARD_NOT_ACTIVE` — [savedCards] qayta o'qiladi;
  /// - `ONLINE_PAYMENT_GATEWAY_REFUSED` — bank to'lov yaratishdan bosh tortdi;
  /// - `businessRule` **siz** `409` — buyurtma `DRAFT`/`ACCEPTED`/`PROCESSING`
  ///   emas yoki jami nol; hujjat bu holatga kod bermagan (ochiq bo'shliq),
  ///   shuning uchun faqat `message` ko'rsatiladi;
  /// - `502 ONLINE_PAYMENT_GATEWAY_ERROR` — o'sha [clientRequestId] bilan
  ///   qayta urinish; `503 ONLINE_PAYMENT_NOT_CONFIGURED` — tugma yashiriladi.
  ///
  /// Throws [ArgumentError] agar [orderId] musbat bo'lmasa, [provider] bo'sh
  /// bo'lsa yoki [savedCardId] musbat bo'lmasa.
  Future<PaymentIntent> payOrder({
    required int orderId,
    required String provider,
    int? savedCardId,
    String? clientRequestId,
    int? gatewayId,
  }) async {
    _requirePositive(orderId, 'orderId');
    final name = _requireProvider(provider);
    _requireOptionalPositive(savedCardId, 'savedCardId');

    final body = <String, Object>{'provider': name};
    if (clientRequestId != null && clientRequestId.trim().isNotEmpty) {
      body['clientRequestId'] = clientRequestId;
    }
    if (savedCardId != null) body['savedCardId'] = savedCardId;
    if (gatewayId != null) body['gatewayId'] = gatewayId;

    final json = await _client.postObject('/eshop/orders/$orderId/payment', body: body);
    return PaymentIntent.fromJson(json);
  }

  /// Qarzni to'lash: `POST /eshop/debt/payment` (§3).
  ///
  /// Buyurtmadan farqli o'laroq **summani ilova yuboradi**: mijoz istalgan
  /// summani o'z hisobiga to'laydi, oldindan va qisman to'lov ruxsat etilgan
  /// (Q62). [amount] `GET /eshop/debt` dan default qo'yiladi, lekin
  /// tahrirlanadi va yuborishdan oldin [providers] ning `minAmount` /
  /// `maxAmount` i bo'yicha **ilovada** tekshiriladi (§3.3).
  ///
  /// **[currencyId] har doim yuboriladi (Q60)** — u *qaysi* qarz
  /// to'layotganini bildiradi. Yuborilmasa server [amount] ni so'm deb olib,
  /// kompaniyaning **asosiy valyutadagi** qarzini kamaytiradi (sozlama
  /// `forcePrimaryCurrencyLedgerCurrency`; bo'sh bo'lsa server baza
  /// valyutasi — **USD**), ya'ni mijozning puli **boshqa qarzga** tushadi va
  /// buni ekranda ham, javobda ham sezib bo'lmaydi. Shuning uchun bu yerda u
  /// ixtiyoriy emas va bo'sh bo'lsa so'rov umuman ketmaydi.
  ///
  /// Noma'lum valyuta → `400`; kun kursi yo'q → `409
  /// ONLINE_PAYMENT_NO_FX_RATE` (§3.1).
  ///
  /// Qolgan parametrlar [payOrder] dagidek. Xatolar ham o'sha (`409
  /// ONLINE_PAYMENT_ORDER_ALREADY_PAID` dan tashqari), ustiga:
  /// - `409 ESHOP_DEBT_PAYMENT_NO_ACCOUNT` — kompaniya bu mijozdan online
  ///   to'lov ololmaydi (INN yo'q yoki umumiy). **Faqat Payme / Click uchun**
  ///   (§9.4.1): `message` ko'rsatiladi va shu sessiya davomida o'sha
  ///   tugmalar yashiriladi (Q61);
  /// - `503` — kompaniya Payme / Click ni hisob to'lovi uchun sozlamagan,
  ///   tugma yashiriladi (Q58).
  ///
  /// Throws [ArgumentError] agar [provider] yoki [currencyId] bo'sh bo'lsa,
  /// [amount] musbat bo'lmasa yoki [savedCardId] musbat bo'lmasa.
  Future<PaymentIntent> payDebt({
    required String provider,
    required double amount,
    required String currencyId,
    int? savedCardId,
    String? clientRequestId,
    int? gatewayId,
  }) async {
    final name = _requireProvider(provider);
    if (!(amount > 0)) {
      throw ArgumentError.value(amount, 'amount', 'musbat bo\'lishi kerak');
    }
    final currency = currencyId.trim();
    if (currency.isEmpty) {
      // Serverda bu `400` emas, **jim noto'g'ri qarz** bo'lardi (Q60).
      throw ArgumentError.value(currencyId, 'currencyId', 'bo\'sh bo\'lmasligi kerak');
    }
    _requireOptionalPositive(savedCardId, 'savedCardId');

    final body = <String, Object>{
      'provider': name,
      'amount': amount,
      'currencyId': currency,
    };
    if (clientRequestId != null && clientRequestId.trim().isNotEmpty) {
      body['clientRequestId'] = clientRequestId;
    }
    if (savedCardId != null) body['savedCardId'] = savedCardId;
    if (gatewayId != null) body['gatewayId'] = gatewayId;

    final json = await _client.postObject('/eshop/debt/payment', body: body);
    return PaymentIntent.fromJson(json);
  }

  /// Buyurtma to'lovining holati: `GET /eshop/orders/{orderId}/payment/status`
  /// (§5.1).
  ///
  /// Istalgan provayderning (Payme, Click, IYB, N-Genius) **oxirgi** to'lovini
  /// qaytaradi. `status` — `NONE` | `PENDING` | `COMPLETED` | `CANCELLED`;
  /// `NONE` da `provider` ham `null`.
  ///
  /// **Return link'dagi `status` ga ishonilmaydi** (§4 p.5, §19): bank
  /// sahifasidan qaytgandan keyin ham, ilova resume bo'lganda ham natija
  /// aynan shu endpointdan o'qiladi. Polling bank sahifasi oqimida **3 s**,
  /// shift **60 s** va **hech qachon fon rejimida emas** (§5.4) — interval bu
  /// qatlamda emas, chaqiruvchida.
  ///
  /// Throws [ArgumentError] agar [orderId] musbat bo'lmasa.
  Future<PaymentIntent> orderPaymentStatus(int orderId) async {
    _requirePositive(orderId, 'orderId');
    final json = await _client.getObject('/eshop/orders/$orderId/payment/status');
    return PaymentIntent.fromJson(json);
  }

  /// Qarz to'lovining holati: `GET /eshop/debt/payment/status` (§5.2).
  ///
  /// Hisobdagi **eng yangi** to'lovni qaytaradi — «to'lovlar tarixi» emas.
  /// DTO buyurtmanikidan uchta maydon nomi bilan farq qiladi (`state`,
  /// `transactionId`, `performTime`), ikkalasini ham [PaymentIntent] o'qiydi.
  ///
  /// **[paymentId] serverga yuborilmaydi.** Hujjat (§5.2) bu endpointga
  /// **birorta parametr bermaydi**: na yo'lda, na query'da — u har doim
  /// hisobning oxirgi to'lovini qaytaradi. O'ylab topilgan `?paymentId=`
  /// serverda jim e'tiborsiz qolardi va keyingi o'quvchi javob aynan shu
  /// to'lovga tegishli deb o'ylardi. Qiymat shu sababli faqat chaqiruvchi
  /// uchun: «To'lash» bosilganda eslab qolingan `paymentId` bilan javobning
  /// [PaymentIntent.paymentId] ini solishtirib, javob **o'sha** to'lovniki
  /// ekanini tekshirish mumkin (return link'da `orderId` yo'q, faqat
  /// `paymentId` keladi — «Ochiq bo'shliqlar»).
  ///
  /// Throws [ArgumentError] agar [paymentId] musbat bo'lmasa.
  Future<PaymentIntent> debtPaymentStatus({required int paymentId}) async {
    _requirePositive(paymentId, 'paymentId');
    final json = await _client.getObject('/eshop/debt/payment/status');
    return PaymentIntent.fromJson(json);
  }

  /// Saqlangan kartalar: `GET /eshop/saved-cards` (§6).
  ///
  /// Parametr yo'q; server **aktiv** kartalarni qaytaradi. Faqat IPAK_YULI va
  /// faqat UzCard / Humo — Visa / Mastercard bank qoidasi bo'yicha
  /// saqlanmaydi.
  ///
  /// Ro'yxat **resume'da qayta o'qiladi**: bank serverni alohida xabardor
  /// qiladi, shuning uchun foydalanuvchi karta biriktirish sahifasini yopib
  /// yuborsa ham karta ro'yxatda paydo bo'ladi (§6).
  ///
  /// `id` siz qator tashlab ketiladi; massivning o'zi massiv bo'lmasa
  /// [ApiException] — jim bo'sh ro'yxat «kartangiz yo'q» bo'lib ko'rinardi.
  ///
  /// Yangi karta [addSavedCard] bilan biriktiriladi va shu ro'yxatda paydo
  /// bo'ladi.
  Future<List<SavedCard>> savedCards() async {
    final raw = await _client.getList('/eshop/saved-cards');
    return _parseList(raw, SavedCard.tryParse, 'saqlangan karta');
  }

  /// Karta biriktirishni boshlaydi: `POST /eshop/saved-cards` (§6).
  ///
  /// Javobdagi [AddCardIntent.addCardUrl] **tizim brauzerida** ochiladi va
  /// mijoz kartani bankning o'z sahifasida kiritadi (§6 p.2–p.3). Link 24
  /// soat yashaydi.
  ///
  /// **Karta ma'lumoti bu so'rovda yo'q:** tanada faqat ixtiyoriy [label]
  /// ketadi. PAN, muddat va CVV ilovaga umuman kirmaydi — ular bank
  /// sahifasida kiritiladi (§8.5.6.5, §19), shuning uchun bu metodga karta
  /// maydonlari **qo'shilmaydi**.
  ///
  /// [label] — mijoz bergan nom («Ish kartasi»). Bo'sh yoki faqat
  /// bo'shliqdan iborat bo'lsa tanaga **umuman qo'shilmaydi**: `label: ""`
  /// serverda «nom berildi, u ham bo'sh» bo'lib qolardi ([payOrder] dagi
  /// qoida).
  ///
  /// Natijani **link'dan o'qib bo'lmaydi**: qaytish manzilidagi
  /// `?savedCardId=…&status=ACTIVE` ga ishonilmaydi (§6 p.4, §19 ning
  /// to'lovdagi qoidasi bilan bir xil). Karta paydo bo'lganini [savedCards]
  /// aytadi va bank serverni alohida xabardor qilgani uchun mijoz brauzerni
  /// yopib yuborsa ham qator ro'yxatga tushadi (§6 p.5).
  ///
  /// Chaqiruvchi ushlashi kerak bo'lgan xatolar:
  /// - `409 SAVED_CARD_LIMIT` — eng ko'pi **5 ta** aktiv karta; mijoz avval
  ///   birini o'chirishi kerak ([deleteSavedCard]);
  /// - `503 ONLINE_PAYMENT_NOT_CONFIGURED` — karta saqlash yoqilmagan,
  ///   tugma yashiriladi;
  /// - `502` — bank javob bermadi.
  ///
  /// Bu `409` lar ham bu yerda **tarjima qilinmaydi**: sinf sarlavhasidagi
  /// qoida bo'yicha ular `businessRule` si bilan chaqiruvchiga o'tadi.
  Future<AddCardIntent> addSavedCard({String? label}) async {
    final body = <String, Object>{};
    final name = label?.trim();
    if (name != null && name.isNotEmpty) body['label'] = name;

    final json = await _client.postObject('/eshop/saved-cards', body: body);
    return AddCardIntent.fromJson(json);
  }

  /// Saqlangan kartani o'chirish: `DELETE /eshop/saved-cards/{id}` → `204`
  /// (§6).
  ///
  /// Token **bankda ham** o'chiriladi, ya'ni amal qaytarib bo'lmaydi va ekran
  /// oldin tasdiq so'rashi kerak.
  ///
  /// Javob tanasi bo'sh: `204` dan boshqa 2xx kelsa ham tana o'qilmaydi,
  /// chunki bu yerda qaytariladigan model yo'q. Non-2xx — [ApiException]
  /// ([ApiClient] da).
  ///
  /// Throws [ArgumentError] agar [id] musbat bo'lmasa — bunday so'rov
  /// serverda `404` bo'lib, mijozga «karta topilmadi» bo'lib ko'rinardi.
  Future<void> deleteSavedCard(int id) async {
    _requirePositive(id, 'id');
    await _client.deleteJson('/eshop/saved-cards/$id');
  }

  /// Ilovaning o'z xatosi: so'rov yuborilmaydi.
  static void _requirePositive(int value, String name) {
    if (value <= 0) {
      throw ArgumentError.value(value, name, 'musbat bo\'lishi kerak');
    }
  }

  static void _requireOptionalPositive(int? value, String name) {
    if (value != null && value <= 0) {
      throw ArgumentError.value(value, name, 'musbat bo\'lishi kerak');
    }
  }

  /// Provayder nomini tekshiradi va bo'shliqlarini olib tashlaydi.
  ///
  /// Ro'yxat (`PAYME` | `CLICK` | `IPAK_YULI` | `NGENIUS`) bu yerda **qattiq
  /// tekshirilmaydi**: qiymat [providers] javobidan keladi va serverda yangi
  /// gateway paydo bo'lsa, ilovaning oq ro'yxati uni ishlashdan to'xtatib
  /// qo'yardi. Noma'lum nom serverda `400` bo'ladi.
  static String _requireProvider(String provider) {
    final name = provider.trim();
    if (name.isEmpty) {
      throw ArgumentError.value(provider, 'provider', 'bo\'sh bo\'lmasligi kerak');
    }
    return name;
  }

  /// JSON massivni modellarga aylantiradi; [tryParse] `null` qaytargan
  /// element tashlab ketiladi.
  ///
  /// Massivning **o'zi** boshqa turda bo'lsa — shartnoma buzilishi, element
  /// nuqsoni emas (`DashboardApi` dagi qoida).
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
      // Sabab logga yozilmaydi: javob 2xx, tanasida esa mijozning to'lov
      // ma'lumoti (maskalangan karta raqami ham) turibdi.
      final item = tryParse(entry);
      if (item != null) items.add(item);
    }
    return items;
  }
}
