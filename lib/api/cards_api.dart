import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../models/customer_card.dart';

/// Karta kitobi: `GET` / `POST` / `PUT` / `DELETE /eshop/cards` (§8.5.7).
///
/// Mijoz kartani **bir marta** yozadi va keyin to'lovda ro'yxatdan tanlaydi.
/// Bu faqat qulaylik ro'yxati: saqlashda **bank umuman chaqirilmaydi** — na
/// token, na SMS, na tekshiruv. Noto'g'ri raqam birinchi to'lovda bilinadi.
///
/// ## Karta ma'lumoti qoidalari (§8.5.6.5 — majburiy)
///
/// - Karta raqami va muddati **hech qayerda saqlanmaydi**: diskda ham,
///   `SharedPreferences` da ham, keshda ham, analitika yoki crash
///   hisobotida ham. Ular faqat bitta so'rov uchun xotirada turadi.
/// - Ular **faqat tana**da ketadi — hech qachon URL yoki query string'da.
/// - **Loglanmaydi.** [ApiClient] muvaffaqiyatli chaqiruvda hech narsa
///   yozmaydi, xatoda esa faqat yo'l va status — tana emas. Shu sinfga
///   log qo'shilmaydi.
/// - **CVV yo'q** va qo'shilmaydi: bank bu oqimda uni so'ramaydi.
///
/// Serverga ketgan raqam u yerda **shifrlangan** holda saqlanadi va
/// **hech qachon qaytarilmaydi** — javobda faqat `maskedPan` bo'ladi.
///
/// ## Gateway tekshiruvi — ilova zimmasida
///
/// Bu endpointlar **gateway'ga qaramaydi** (Q159): `cardApi: true` qatori
/// bo'lmasa ham `GET` `200` va ro'yxat, `POST` esa kartani saqlayveradi.
/// Faqat **to'lov** `503 ONLINE_PAYMENT_NOT_CONFIGURED` beradi. Shuning
/// uchun «Karta qo'shish» ni `payment-providers` da `cardApi: true` qatori
/// bo'lmasa **ko'rsatmaslik** — ekranning ishi, serverniki emas.
///
/// ## [SavedCard] bilan aralashtirmaslik kerak
///
/// `/eshop/saved-cards` (§8.6) — bankning **tokenlari**, ulardan to'lashda
/// SMS yo'q. Bu yerdagi kartalar esa har to'lovda SMS kodini talab qiladi
/// (§8.5.6). Ikkala ro'yxat bir vaqtda mavjud bo'lishi mumkin.
class CardsApi {
  CardsApi(this._client);

  final ApiClient _client;

  /// Karta kitobi: `GET /eshop/cards`.
  ///
  /// Tartibi serverniki — avval default karta, keyin yangilari. Bo'sh
  /// ro'yxat xato emas. Qayta tartiblanmaydi: o'z tartibimiz servernikidan
  /// ajralib, keyingi versiyada jimgina o'zgarardi.
  ///
  /// `id` siz qator tashlab ketiladi. Javobning **o'zi** massiv bo'lmasa
  /// [ApiClient] ning o'zi [ApiException] tashlaydi (`_Shape.list`) — jim
  /// bo'sh ro'yxat «kartangiz yo'q» bo'lib ko'rinardi.
  Future<List<CustomerCard>> cards() async {
    final raw = await _client.getList('/eshop/cards');
    final items = <CustomerCard>[];
    for (final entry in raw) {
      // Sabab logga yozilmaydi: javob 2xx, tanasida esa maskalangan karta.
      final card = CustomerCard.tryParse(entry);
      if (card != null) items.add(card);
    }
    return items;
  }

  /// Kartani saqlaydi: `POST /eshop/cards`.
  ///
  /// [pan] — 16–19 raqam; bo'shliq va chiziqcha ruxsat etilgan va bu yerda
  /// olib tashlanadi. [expiry] — kartada yozilganidek `MM/YY` (`MMYY`,
  /// `MM/YYYY` ham o'qiladi). Muddati o'tgan karta serverda `400` beradi.
  ///
  /// [holderName] — **faqat ko'rinish uchun**: bankka yuborilmaydi va
  /// noto'g'ri yozilgani to'lovni to'xtatmaydi (§8.5.7). Ekranda ham shunday
  /// tushuntiriladi.
  ///
  /// [makeDefault] — `true` bo'lsa shu karta default bo'ladi; **birinchi**
  /// saqlangan karta baribir default.
  ///
  /// Bo'sh yoki faqat bo'shliqdan iborat [holderName] / [label] tanaga
  /// **umuman qo'shilmaydi**: serverda ular «nom berildi, u ham bo'sh»
  /// bo'lib qolardi.
  ///
  /// Throws [ArgumentError] agar [pan] 16–19 raqam bo'lmasa yoki [expiry]
  /// bo'sh bo'lsa — bunday so'rov serverda `400` bo'lib, mijozga ilovaning
  /// o'z xatosi serverning xatosi bo'lib ko'rinardi.
  Future<CustomerCard> addCard({
    required String pan,
    required String expiry,
    String? holderName,
    String? label,
    bool? makeDefault,
  }) async {
    final digits = pan.replaceAll(RegExp(r'[\s-]'), '');
    if (!RegExp(r'^\d{16,19}$').hasMatch(digits)) {
      // Qiymatning **o'zi** xabarga qo'shilmaydi (§8.5.6.5 p.1).
      throw ArgumentError.value('***', 'pan', '16-19 raqam bo\'lishi kerak');
    }
    final term = expiry.trim();
    if (term.isEmpty) {
      throw ArgumentError.value('***', 'expiry', 'bo\'sh bo\'lmasligi kerak');
    }

    final body = <String, Object>{'pan': digits, 'expiry': term};
    final holder = holderName?.trim();
    if (holder != null && holder.isNotEmpty) body['holderName'] = holder;
    final name = label?.trim();
    if (name != null && name.isNotEmpty) body['label'] = name;
    if (makeDefault != null) body['makeDefault'] = makeDefault;

    final json = await _client.postObject('/eshop/cards', body: body);
    return CustomerCard.fromJson(json);
  }

  /// Kartaning nomini / default bayrog'ini o'zgartiradi:
  /// `PUT /eshop/cards/{id}`.
  ///
  /// **Raqam va muddatni tahrirlab bo'lmaydi** (§8.5.7): mijoz kartani
  /// o'chirib, yangisini saqlaydi.
  ///
  /// Berilmagan parametr tanaga **qo'shilmaydi** (serverda «qiymatni saqlab
  /// qol» degani), **bo'sh satr** esa maydonni **tozalaydi** — ikkisi har
  /// xil ma'noda, shuning uchun `null` va `''` bu yerda aralashtirilmaydi.
  ///
  /// [makeDefault] `false` serverda e'tiborsiz qoladi: defaultni ko'chirish
  /// uchun boshqa kartani default qilish kerak.
  ///
  /// Throws [ArgumentError] agar [id] musbat bo'lmasa.
  Future<CustomerCard> updateCard(
    int id, {
    String? holderName,
    String? label,
    bool? makeDefault,
  }) async {
    _requirePositive(id, 'id');

    final body = <String, Object>{};
    if (holderName != null) body['holderName'] = holderName;
    if (label != null) body['label'] = label;
    if (makeDefault != null) body['makeDefault'] = makeDefault;

    final json = await _client.putJson('/eshop/cards/$id', body: body);
    if (json is! Map<String, dynamic>) {
      throw ApiException.serverFault('PUT /eshop/cards/{id}: obyekt emas');
    }
    return CustomerCard.fromJson(json);
  }

  /// Kartani ro'yxatdan olib tashlaydi: `DELETE /eshop/cards/{id}` → `204`.
  ///
  /// Bank chaqirilmaydi va o'tgan to'lovlarga ta'sir qilmaydi. O'chirilgani
  /// default bo'lsa, qolganlarning eng yangisi default bo'ladi — ro'yxat
  /// qayta o'qiladi.
  ///
  /// Throws [ArgumentError] agar [id] musbat bo'lmasa.
  Future<void> deleteCard(int id) async {
    _requirePositive(id, 'id');
    await _client.deleteJson('/eshop/cards/$id');
  }

  static void _requirePositive(int value, String name) {
    if (value <= 0) {
      throw ArgumentError.value(value, name, 'musbat bo\'lishi kerak');
    }
  }
}
