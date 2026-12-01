import '../core/api_client.dart';
import '../models/online_payment.dart';

/// Ilovada terilgan karta: `/eshop/online-payments` (§8.5.6).
///
/// Oqim uch qadam: karta (yoki karta kitobidagi `cardId`) + summa →
/// bank **kartaga bog'langan telefonga SMS kod** yuboradi → kod ilovada
/// kiritiladi va to'lov darhol yopiladi. Faqat Ipak Yo'li, faqat UzCard /
/// Humo; Visa / Mastercard bankda rad etiladi.
///
/// ## Karta ma'lumoti qoidalari (§8.5.6.5 — majburiy)
///
/// - Karta raqami, muddati va SMS kodi **hech qayerda saqlanmaydi**:
///   diskda, `SharedPreferences` da, keshda, analitikada, crash hisobotida
///   ham. Ular faqat bitta so'rov uchun xotirada turadi.
/// - Ular **faqat tana**da ketadi — hech qachon URL yoki query'da.
/// - **Loglanmaydi.** [ApiClient] muvaffaqiyatli chaqiruvda hech narsa
///   yozmaydi, xatoda esa faqat yo'l va status; bu sinfga log qo'shilmaydi.
/// - **CVV yo'q** va qo'shilmaydi: bank bu oqimda uni so'ramaydi.
///
/// ## Gateway bayrog'i
///
/// Ekran faqat `payment-providers` da `cardApi: true` qatori bo'lganda
/// ochiladi (§8.5.2). Bayroqsiz mijozda to'lov `503
/// ONLINE_PAYMENT_NOT_CONFIGURED` beradi.
///
/// ## Xatolarni tarmoqlash — `businessRule` bo'yicha, bitta istisno bilan
///
/// `409` lar bu yerda **tarjima qilinmaydi**, ular `businessRule` si bilan
/// chaqiruvchiga o'tadi (`PaymentsApi` dagi qoida). **`429` istisno**: u
/// `businessRule` siz keladi (Q161) va faqat status bo'yicha ajratiladi —
/// mijozga soatiga 10 ta urinish chegarasi. U buyurtmadan ham, bankdan ham
/// **oldin** tekshiriladi, ya'ni o'sha `clientRequestId` bilan qayta
/// urinish ham `429` oladi.
class OnlinePaymentsApi {
  OnlinePaymentsApi(this._client);

  final ApiClient _client;

  /// To'lovni boshlaydi: `POST /eshop/online-payments/card` (§8.5.6.1).
  ///
  /// **Yo [cardId], yo [pan] + [expiry]** — ikkalasi ham yoki hech biri
  /// serverda `400` beradi, shuning uchun bunday so'rov bu yerdan
  /// **umuman chiqmaydi**.
  ///
  /// [amount] — **hisob to'lovida majburiy**, buyurtmada esa
  /// **yuborilmaydi**: jamini server buyurtmadan o'zi hisoblaydi.
  /// [salesOrderId] berilgan bo'lsa summa tashlab ketiladi.
  ///
  /// [currencyId] — qaysi qarz to'lanayotgani; berilmasa gateway valyutasi
  /// (UZS). Boshqa valyuta kun kursi bilan so'mda yechiladi va javobda
  /// ikkala summa ham keladi — **ilovada hech qachon konvertatsiya
  /// qilinmaydi** (§19, Q90.11).
  ///
  /// [clientRequestId] — har «To'lash» bosilishiga bitta yangi UUID; o'sha
  /// qiymat bilan qayta urinish **yangi SMS yubormaydi** va o'sha to'lovni
  /// qaytaradi.
  ///
  /// Javobdagi `status`:
  /// - `PENDING` — kod kartaning telefoniga ketdi, kod ekrani ochiladi;
  /// - `FAILED` — bank o'tkazmani yaratib, darhol rad etdi: sababi
  ///   ko'rsatiladi va yangi urinishga ruxsat beriladi.
  ///
  /// Chaqiruvchi ushlashi kerak bo'lgan xatolar: `400` (karta yoki muddat
  /// yaroqsiz — xabar kartani **takrorlamaydi**), `409
  /// ONLINE_PAYMENT_CARD_REJECTED` (`bankCode`: `100` karta yaroqsiz,
  /// `101` muddat xato, `102` bloklangan, `103` kartada SMS-xabarnoma yo'q,
  /// `405` Visa/Mastercard), `409 ONLINE_PAYMENT_AMOUNT_OUT_OF_RANGE`,
  /// `429` (yuqoriga qarang), `502` (bank javob bermadi — o'sha
  /// [clientRequestId] bilan qayta urinish), `503` (bayroq yo'q — ekran
  /// yashiriladi).
  ///
  /// Throws [ArgumentError] agar karta ham, `cardId` ham berilmasa yoki
  /// ikkalasi birga berilsa, [pan] 16–19 raqam bo'lmasa, [expiry] bo'sh
  /// bo'lsa yoki id'lar musbat bo'lmasa.
  Future<OnlinePayment> payWithCard({
    int? cardId,
    String? pan,
    String? expiry,
    double? amount,
    String? currencyId,
    int? salesOrderId,
    int? gatewayId,
    String? clientRequestId,
  }) async {
    final hasCardId = cardId != null;
    final hasTyped = pan != null || expiry != null;
    if (hasCardId == hasTyped) {
      throw ArgumentError(
        'yo cardId, yo pan + expiry berilishi kerak (ikkalasi ham emas)',
      );
    }

    final body = <String, Object>{};

    if (hasCardId) {
      _requirePositive(cardId, 'cardId');
      body['cardId'] = cardId;
    } else {
      final digits = (pan ?? '').replaceAll(RegExp(r'[\s-]'), '');
      if (!RegExp(r'^\d{16,19}$').hasMatch(digits)) {
        // Qiymatning **o'zi** xabarga qo'shilmaydi: xato matni log yoki
        // crash hisobotiga tushib ketardi (§8.5.6.5 p.1).
        throw ArgumentError.value('***', 'pan', '16-19 raqam bo\'lishi kerak');
      }
      final term = (expiry ?? '').trim();
      if (term.isEmpty) {
        throw ArgumentError.value('***', 'expiry', 'bo\'sh bo\'lmasligi kerak');
      }
      body['pan'] = digits;
      body['expiry'] = term;
    }

    if (salesOrderId != null) {
      _requirePositive(salesOrderId, 'salesOrderId');
      body['salesOrderId'] = salesOrderId;
      // Buyurtmada summa **yuborilmaydi** (§8.5.6.1): server jamini o'zi
      // hisoblaydi va yuborilgan qiymat jimgina e'tiborsiz qolardi.
    } else if (amount != null) {
      if (!(amount > 0)) {
        throw ArgumentError.value(amount, 'amount', 'musbat bo\'lishi kerak');
      }
      body['amount'] = amount;
    }

    final currency = currencyId?.trim();
    if (currency != null && currency.isNotEmpty) body['currencyId'] = currency;
    if (gatewayId != null) body['gatewayId'] = gatewayId;
    if (clientRequestId != null && clientRequestId.trim().isNotEmpty) {
      body['clientRequestId'] = clientRequestId;
    }

    final json = await _client.postObject(
      '/eshop/online-payments/card',
      body: body,
    );
    return OnlinePayment.fromJson(json);
  }

  /// SMS kodini tasdiqlaydi: `POST /eshop/online-payments/{id}/confirm`
  /// (§8.5.6.2).
  ///
  /// [code] — 4–6 raqam. Kod **tanada** ketadi, URL'da emas.
  ///
  /// Javobning `result` i:
  /// - `APPROVED` — to'landi (`payment.status` `PAID` yoki ikki bosqichli
  ///   gateway'da `AUTHORISED`);
  /// - `WRONG_CODE` — **kodning o'zi** xato (`bankCode` `202`),
  ///   `attemptsLeft` ta urinish qoldi (jami 3);
  /// - `DECLINED` — kod to'g'ri, lekin bank pulni bermadi (`205` mablag'
  ///   yetarli emas, `203` kod muddati tugadi, …): urinish **sarflanmaydi**
  ///   va `payment.status` `PENDING` bo'lsa o'sha to'lovni qayta tasdiqlash
  ///   mumkin. Sabab `bankMessage` da, ko'rsatishga tayyor;
  /// - `FAILED` — bank o'tkazmani yiqitdi (3-marta xato kod yoki rad etish):
  ///   oqim boshidan boshlanadi va **yangi** `clientRequestId` kerak;
  /// - `NOT_PENDING` — tasdiqlaydigan narsa qolmagan (allaqachon to'langan,
  ///   yiqilgan yoki muddati o'tgan): holat `payment.status` bo'yicha
  ///   ko'rsatiladi.
  ///
  /// **Notanish `result` xato kod emas, `DECLINED` deb olinadi**
  /// ([CardConfirmResult.isDeclined]): 2026-10-31 gacha server bilmagan har
  /// bir bank kodi `WRONG_CODE` bo'lib kelardi va kartasida puli yo'q mijoz
  /// «kod xato» degan xabarni olib, uchala urinishini bekorga yoqardi.
  ///
  /// **«Kodni qayta yuborish» yo'q** (bank API'sida ham yo'q): kod kelmasa
  /// yoki muddat o'tsa, to'lov noldan boshlanadi.
  ///
  /// `502` da hech narsa o'zgarmagan — foydalanuvchi **o'sha kod** bilan
  /// qayta bosishi mumkin.
  ///
  /// Throws [ArgumentError] agar [id] musbat bo'lmasa yoki [code] 4–6 raqam
  /// bo'lmasa.
  Future<CardConfirmResult> confirm(int id, String code) async {
    _requirePositive(id, 'id');
    final digits = code.trim();
    if (!RegExp(r'^\d{4,6}$').hasMatch(digits)) {
      // Kodning o'zi xabarga qo'shilmaydi.
      throw ArgumentError.value('***', 'code', '4-6 raqam bo\'lishi kerak');
    }

    final json = await _client.postObject(
      '/eshop/online-payments/$id/confirm',
      body: <String, Object>{'code': digits},
    );
    return CardConfirmResult.fromJson(json);
  }

  /// Bugungi online karta to'lovlari:
  /// `GET /eshop/online-payments/today[?date=YYYY-MM-DD]` (§8.5.6.3).
  ///
  /// Mijozning o'z to'lovlari, **hamma kanal** bo'yicha (bank sahifasi,
  /// saqlangan karta, ilovada terilgan karta), yangisi birinchi. Holatni
  /// bankning xabari va har daqiqalik qayta o'qish yangilab turadi, shuning
  /// uchun holat **shu yerdan** o'qiladi, bankdan emas.
  ///
  /// [date] — Toshkent sanasi; berilmasa bugun. Yarim tunga yaqin soatlik
  /// chegarani sanashda kechagi kun ham shu parametr bilan o'qiladi.
  Future<List<OnlinePayment>> today({DateTime? date}) async {
    final raw = await _client.getList(
      '/eshop/online-payments/today',
      query: date == null ? null : {'date': _isoDate(date)},
    );
    final items = <OnlinePayment>[];
    for (final entry in raw) {
      // Sabab logga yozilmaydi: tanasida maskalangan karta turibdi.
      final payment = OnlinePayment.tryParse(entry);
      if (payment != null) items.add(payment);
    }
    return items;
  }

  /// Bitta to'lov: `GET /eshop/online-payments/{id}` (§8.5.6.3).
  ///
  /// Boshqa mijozning to'lovi uchun `404`.
  ///
  /// Throws [ArgumentError] agar [id] musbat bo'lmasa.
  Future<OnlinePayment> payment(int id) async {
    _requirePositive(id, 'id');
    final json = await _client.getObject('/eshop/online-payments/$id');
    return OnlinePayment.fromJson(json);
  }

  static String _isoDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static void _requirePositive(int value, String name) {
    if (value <= 0) {
      throw ArgumentError.value(value, name, 'musbat bo\'lishi kerak');
    }
  }
}
