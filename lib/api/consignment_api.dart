import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../models/consignment.dart';

/// Konsignatsiya: kelayotgan yetkazmani ko'rish va qabul qilganini
/// tasdiqlash (§23, V941).
///
/// Q137 da «konsignatsiya ilovaga kirmaydi» deyilgan edi; egasi uning **bir
/// qismini** qaytardi. Agentning tovarni sanashi va sotuvni yozishi
/// avvalgidek ilovaga kirmaydi — bu yerda faqat **yetkazmaning yetib
/// kelgani** tasdiqlanadi.
///
/// ## Tasdiqlash qarz hosil qilmaydi
///
/// Tovar sotilmaguncha kompaniyanikiligicha qoladi. Shuning uchun bu
/// blokdagi hech bir javobda narx yo'q va ilova ham hech qayerda summa
/// ko'rsatmaydi.
///
/// Yupqa qobiq: headerlar, `401` da refresh va xatolarni [ApiException] ga
/// aylantirish [ApiClient] da. Xatolarni tarmoqlash — `businessRule`
/// bo'yicha (`PaymentsApi` dagi qoida).
class ConsignmentApi {
  ConsignmentApi(this._client);

  final ApiClient _client;

  static const String _base = '/eshop/consignment';

  /// Bo'lim yoqilganmi: `GET /eshop/consignment/config`.
  ///
  /// **`404` — «o'chiq», xato emas** (deploygacha endpoint yo'q). Boshqa
  /// har qanday xato ham o'chiq deb o'qiladi: bu qo'shimcha chaqiruv va
  /// uning yiqilishi dashboardni buzmasligi kerak.
  Future<ConsignmentConfig> config() async {
    try {
      final json = await _client.getObject('$_base/config');
      return ConsignmentConfig.fromJson(json);
    } on ApiException {
      return const ConsignmentConfig.off();
    }
  }

  /// Yetkazmalar ro'yxati:
  /// `GET /eshop/consignment/transfers?scope=open|all&page=&size=`.
  ///
  /// [openOnly] `true` — mening do'konimga kelayotgan va tasdiqlashimni
  /// kutayotganlari; `false` — hammasi (tarix, shu jumladan kompaniya
  /// qaytarib olganlari, `direction = OUT`).
  ///
  /// Javob `PageResponse`: qatorlar `content` ichida. Buzuq qator tashlab
  /// ketiladi, `content` ning **o'zi** massiv bo'lmasa [ApiException] —
  /// jim bo'sh ro'yxat «yetkazma yo'q» bo'lib ko'rinib, shartnoma
  /// buzilishini yashirardi.
  ///
  /// Throws [ArgumentError] agar [page] manfiy yoki [size] chegaradan
  /// tashqarida bo'lsa (server `size` ni 200 tagacha qabul qiladi).
  Future<List<ConsignmentTransfer>> transfers({
    bool openOnly = true,
    int page = 0,
    int size = 20,
  }) async {
    if (page < 0) {
      throw ArgumentError.value(page, 'page', 'manfiy bo\'lmasligi kerak');
    }
    if (size <= 0 || size > 200) {
      throw ArgumentError.value(size, 'size', '1..200 oralig\'ida bo\'lsin');
    }
    final json = await _client.getObject('$_base/transfers', query: {
      'scope': openOnly ? 'open' : 'all',
      'page': page,
      'size': size,
    });
    final content = json['content'];
    if (content is! List) {
      throw ApiException.serverFault('yetkazmalar ro\'yxati massiv emas');
    }
    final out = <ConsignmentTransfer>[];
    for (final entry in content) {
      final row = ConsignmentTransfer.tryParse(entry);
      if (row != null) out.add(row);
    }
    return out;
  }

  /// Bitta yetkazma: `GET /eshop/consignment/transfers/{id}`.
  ///
  /// Boshqa mijozning yetkazmasi uchun **`404`** keladi (`403` emas) —
  /// ekran ro'yxatga qaytib, uni qayta o'qiydi.
  Future<ConsignmentTransferDetail> transfer(int id) async {
    _requireId(id);
    final json = await _client.getObject('$_base/transfers/$id');
    return ConsignmentTransferDetail.fromJson(json);
  }

  /// Qabul qilganini tasdiqlash:
  /// `POST /eshop/consignment/transfers/{id}/confirm`.
  ///
  /// [receiveDate] — `YYYY-MM-DD`; berilmasa server bugungi kunni oladi.
  /// U **`transferDate` … bugun** oralig'ida bo'lishi shart, aks holda
  /// `409 RECEIVE_DATE_INVALID`.
  ///
  /// [note] — 500 belgigacha; serverda `customerConfirmNote` bo'lib
  /// saqlanadi va kompaniyaga ko'rinadi. Bo'sh izoh tanaga **umuman
  /// qo'shilmaydi**: `note: ""` serverda «izoh berildi, u ham bo'sh» bo'lib
  /// qolardi.
  ///
  /// **Idempotent:** allaqachon tasdiqlangan yetkazmani qayta tasdiqlash
  /// o'sha javobni qaytaradi, xato emas.
  ///
  /// Chaqiruvchi ushlashi kerak bo'lgan xatolar:
  /// - `404` — meniki emas yoki o'chirilgan → ro'yxatga qaytish;
  /// - `409 TRANSFER_NOT_CONFIRMABLE` — qaytarib olish (`OUT`), yoki
  ///   yetkazma endi yo'lda emas (omborxona qabul qilgan / bekor qilingan),
  ///   yoki kompaniya xususiyatni o'chirgan → holatni qayta o'qish;
  /// - `409 RECEIVE_DATE_INVALID` — sana oralig'idan tashqarida.
  Future<ConsignmentTransferDetail> confirm(
    int id, {
    DateTime? receiveDate,
    String? note,
  }) async {
    _requireId(id);
    final body = <String, dynamic>{};
    if (receiveDate != null) body['receiveDate'] = formatDate(receiveDate);
    final trimmed = note?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      if (trimmed.length > 500) {
        throw ArgumentError.value(
            trimmed.length, 'note', '500 belgidan oshmasligi kerak');
      }
      body['note'] = trimmed;
    }
    final json = await _client.postObject(
      '$_base/transfers/$id/confirm',
      body: body,
    );
    return ConsignmentTransferDetail.fromJson(json);
  }

  static void _requireId(int id) {
    if (id <= 0) {
      throw ArgumentError.value(id, 'id', 'musbat bo\'lishi kerak');
    }
  }
}

/// `YYYY-MM-DD` — serverning `LocalDate` shakli.
///
/// Zona konvertatsiyasi **yo'q**: qiymat allaqachon Toshkent devor-soati
/// freymida (`lib/core/parsing.dart`), ya'ni maydonlar o'zgarishsiz
/// yoziladi. `toIso8601String()` ishlatilmaydi — u `Z` qo'shib yuborardi.
String formatDate(DateTime date) {
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '${date.year}-$m-$d';
}
