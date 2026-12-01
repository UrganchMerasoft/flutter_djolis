import 'package:package_info_plus/package_info_plus.dart';

import '../api/auth_api.dart';
import '../api/notifications_api.dart';
import 'api_client.dart';
import 'app_version.dart';
import 'update_gate.dart';
import 'secure_store.dart';
import 'session.dart';

/// Yangi `/eshop` backendi uchun yagona ishga tushirish nuqtasi.
///
/// Sessiya butun ilova uchun bitta bo'lishi shart: ikkita [Session] bo'lsa
/// ikkita refresh token oilasi paydo bo'ladi va server ikkinchisini
/// ishlatilgan tokenning qayta yuborilishi deb hisoblab, mijozni sababsiz
/// chiqarib yuborishi mumkin. Shuning uchun bu yerda bitta nusxa saqlanadi.
///
/// [ApiClient] ham shu bitta sessiya ustida quriladi — `api_client.dart` ning
/// bosh izohida yozilganidek, bir sessiya ustidagi ikki mijoz bir vaqtda
/// refresh qilsa, xuddi shu muammo chiqadi.
class Eshop {
  Eshop._({required this.session, required this.client})
      : auth = AuthApi(client),
        notifications = NotificationsApi(client);

  final Session session;
  final ApiClient client;
  final AuthApi auth;
  final NotificationsApi notifications;

  /// Qurilmani push uchun ro'yxatdan o'tkazadi (§13).
  ///
  /// Xato **yutiladi**: push ro'yxati kirishning sharti emas, u yiqilgani
  /// uchun mijozni ilovaga kiritmay qo'yish noto'g'ri bo'lardi. Token FCM
  /// tomonidan almashtirilganda qayta chaqiriladi.
  Future<void> registerPush({
    required String token,
    required String deviceId,
    required String deviceType,
  }) async {
    try {
      await notifications.registerFcmToken(
        token: token,
        deviceId: deviceId,
        deviceType: deviceType,
      );
    } catch (_) {
      // Jimgina o'tiladi: pastda `logSink` allaqachon yozgan.
    }
  }

  /// Chiqishdan **oldin** qurilmani push ro'yxatidan chiqaradi (§13).
  ///
  /// Tartib muhim: `auth.logout` tokenni bekor qiladi, shundan keyin bu
  /// chaqiruv `401` beradi. Chiqarilmasa qurilma serverda qolib, mijoz
  /// chiqib ketgandan keyin ham push kelaverardi — va bitta telefonda
  /// ikkinchi mijoz kirsa, birinchisining buyurtmasi haqidagi xabarni
  /// ko'rardi.
  ///
  /// Bu ham xatoni yutadi: chiqish har qanday holatda bajarilishi kerak.
  Future<void> unregisterPush(String token) async {
    if (token.trim().isEmpty) return;
    try {
      await notifications.removeFcmToken(token);
    } catch (_) {
      // Chiqishni to'xtatmaydi.
    }
  }

  static Eshop? _instance;
  static Future<Eshop>? _pending;

  /// Nusxani qaytaradi, kerak bo'lsa yaratadi.
  ///
  /// [languageCode] har so'rovda qayta o'qiladi: foydalanuvchi tilni
  /// almashtirsa, keyingi so'rov yangi `Accept-Language` bilan ketadi.
  ///
  /// Bir vaqtda ikki chaqiruv kelsa ham bitta nusxa quriladi: `await` orasida
  /// ikkinchi chaqiruv kirib, ikkinchi [Session] yaratib yuborishi mumkin edi.
  static Future<Eshop> instance({
    required String Function() languageCode,
  }) {
    final ready = _instance;
    if (ready != null) return Future.value(ready);
    // `whenComplete` — **muvaffaqiyatda ham, xatoda ham** tozalaydi. Avval
    // `_pending` faqat muvaffaqiyatda nolga tushardi: birinchi qurish
    // yiqilsa (masalan ishga tushganda tarmoq yo'q), o'sha yiqilgan future
    // `_pending` da abadiy qolib, keyingi har bir chaqiruv o'sha eski
    // xatoni qaytaraverardi — ya'ni butun `/eshop` qatlami ilova qayta
    // ishga tushgunicha o'lik bo'lardi.
    return _pending ??= _create(languageCode).whenComplete(() => _pending = null);
  }

  static Future<Eshop> _create(String Function() languageCode) async {
    final info = await PackageInfo.fromPlatform();
    final session = Session(store: FlutterSecureStore());
    await session.restore();
    final eshop = Eshop._(
      session: session,
      client: ApiClient(
        session: session,
        appVersion: formatAppVersion(info.version, info.buildNumber),
        languageCode: languageCode,
        // `426` qaysi ekrandan kelishidan qat'i nazar butun ilovani
        // to'sadi — holat shuning uchun ildizda, singleton bo'lib turadi.
        onVersionUnsupported: (e) => updateGate.require(message: e.message),
      ),
    );
    _instance = eshop;
    // `_pending` ni [instance] dagi `whenComplete` tozalaydi — bu yerda
    // takrorlanmaydi, aks holda xato yo'lida tozalanmay qolgani bilinmay
    // ketardi.
    return eshop;
  }
}
