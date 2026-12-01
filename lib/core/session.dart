import 'package:flutter/foundation.dart';

import '../models/token_response.dart';
import 'secure_store.dart';

/// Joriy sessiya: tokenlar, tenant va mijoz kimligi.
///
/// Access token **faqat xotirada** turadi; refresh token secure storage da.
/// Parol hech qachon saqlanmaydi.
///
/// Ikki holat ongli ravishda ikki metodga ajratilgan:
/// - [signIn] — yangi login: hamma narsa almashtiriladi, oldingi mijozdan
///   hech narsa qolmaydi;
/// - [rotate] — refresh: faqat tokenlar almashadi, tenant va mijoz kimligi
///   sessiyaning o'zida qoladi (refresh tenant yoki mijozni almashtira olmaydi).
///
/// Secure storage yozuvi yiqilsa xotiradagi sessiya ishlashda davom etadi:
/// serverda muvaffaqiyatli o'tgan refresh ilovada saqlagich xatosi tufayli
/// muvaffaqiyatsiz bo'lmasligi kerak. Faqat keyingi sovuq startda qayta kirish
/// kerak bo'lishi mumkin.
///
/// Tinglovchilar faqat `isLoggedIn`, `tenant`, `customerId` yoki `customerName`
/// o'zgarganda xabardor qilinadi — oddiy token aylanishi hech kimni bezovta
/// qilmaydi (router va widgetlar bekorga qayta qurilmasligi uchun).
class Session extends ChangeNotifier {
  Session({required SecureStore store}) : _store = store;

  static const _kRefresh = 'eshop_refresh_token';
  static const _kTenant = 'eshop_tenant';
  static const _kLogin = 'eshop_login';

  final SecureStore _store;

  String? _accessToken;
  String? _refreshToken;
  String? _tenant;
  int? _customerId;
  String? _customerName;

  /// Kirishda ishlatilgan login — kanonlashgan telefon raqami.
  ///
  /// Sessiya bilan birga saqlanadi va tiklanadi, chunki ekranlar unga
  /// qarab qaror qiladi (`MySettings.isVipAccount`), token javobida esa
  /// u yo'q. Oldin u faqat login ekranida `MySettings` ga yozilardi —
  /// ilova saqlangan sessiya bilan ochilganda login ekrani umuman
  /// ko'rsatilmaydi va raqam hech qachon yozilmay qolardi.
  String? _login;

  String? _endedNotice;

  /// Ofis sessiyani yopgani haqidagi serverning matni (N15, 2026-11-26).
  ///
  /// Ofis parolni o'zgartirsa yoki «sessiyalarni yopish» ni bossa, har qanday
  /// `/eshop/**` so'rovi `401 ESHOP_SESSION_ENDED` oladi, refresh ham rad
  /// etiladi. Shunda [clear] shu matn bilan chaqiriladi va login ekrani uni
  /// ko'rsatadi — mijoz nega chiqib ketganini biladi.
  ///
  /// Faqat xotirada: ilova qayta ochilsa matn yo'qoladi (bu ixtiyoriy ishora).
  /// [signIn] va matnsiz [clear] (ochiq chiqish) uni o'chiradi.
  String? get endedNotice => _endedNotice;

  /// `signIn`, `clear` va `restore` oshiradi. `_persist` har yozuvdan oldin
  /// o'zi boshlangan avlodni tekshiradi va o'zgargan bo'lsa to'xtaydi.
  ///
  /// Bu aynan `signIn` ning ikki bosqichli yozuvini (refresh token, keyin
  /// tenant) himoya qiladi: orada `clear` o'tib ketsa, tenant yetim bo'lib
  /// diskka tushmaydi. `rotate` bitta yozuvni darrov chiqaradi (oldidan `await`
  /// yo'q), shuning uchun uni bu hisoblagich himoya qilmaydi; uning himoyasi
  /// `isLoggedIn` va `expectedRefreshToken` tekshiruvlari. `restore` ham
  /// o'qishlardan keyin avlodni tekshiradi.
  int _generation = 0;

  int _epoch = 0;

  /// Sessiya shaxsi. `signIn`, haqiqiy `clear` va haqiqiy `restore` oshiradi;
  /// **`rotate` oshirmaydi** — token aylanishi o'sha sessiyaning davomi.
  ///
  /// So'rov yuborishdan oldin eslab qolinadi; `401` da o'zgargan bo'lsa so'rov
  /// endi yo'q sessiyaga tegishli va qayta yuborilmaydi (aks holda u joriy,
  /// boshqa mijozning tokeni bilan ketardi). Token o'zgargan-u epoch o'zgarmagan
  /// bo'lsagina to'g'ridan-to'g'ri qayta urinish mumkin.
  int get epoch => _epoch;

  bool get _hasSession =>
      _refreshToken != null ||
      _accessToken != null ||
      _tenant != null ||
      _customerId != null ||
      _customerName != null ||
      _login != null;

  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  String? get tenant => _tenant;
  int? get customerId => _customerId;
  String? get customerName => _customerName;

  /// Kirishda ishlatilgan telefon raqami, kanonlashgan holda.
  String? get login => _login;

  bool get isLoggedIn => (_refreshToken ?? '').isNotEmpty;

  /// Ilova ishga tushganda chaqiriladi. **Hech qachon tashlamaydi**: o'qish
  /// xatosi bu yerda ilovani ochilmay qoldirmasligi kerak.
  ///
  /// Refresh token va tenant bir butun: ikkalasi ham bo'lmasa hech narsa
  /// tiklanmaydi. Access token va mijoz kimligi saqlanmaydi, shuning uchun har
  /// doim tozalanadi.
  ///
  /// O'qish xatosi shu ishga tushish uchun "chiqib ketgan" deb olinadi, lekin
  /// diskdagi hech narsa **o'chirilmaydi**: iOS da birinchi qulfdan chiqishdan
  /// oldingi fon ishga tushirish vaqtinchalik xato beradi va yaroqli refresh
  /// tokenni o'chirish mijozni bekorga chiqarib yuborardi. Yozuvlar haqiqatan
  /// buzuq bo'lsa (Android auto-backup), keyingi [signIn] ularni ustidan yozadi.
  Future<void> restore() async {
    final before = _snapshot();
    final hadSession = _hasSession;
    final generation = ++_generation;

    String? refresh;
    String? tenant;
    try {
      refresh = await _store.read(_kRefresh);
      tenant = await _store.read(_kTenant);
      _login = await _store.read(_kLogin);
    } catch (e) {
      _logStoreFailure('restore', e);
      refresh = null;
      tenant = null;
    }

    // O'qish davomida `signIn`/`clear` o'tib ketgan bo'lsa, ularning natijasini
    // eskirgan diskdan o'qilgan qiymat bilan bosib ketmaymiz.
    if (generation != _generation) return;

    final complete = (refresh ?? '').isNotEmpty && (tenant ?? '').isNotEmpty;
    _accessToken = null;
    _customerId = null;
    _customerName = null;
    _refreshToken = complete ? refresh : null;
    _tenant = complete ? tenant : null;

    // Yangi sessiya tiklandi yoki mavjudi tugadi — ikkalasi ham yangi epoch.
    if (complete || hadSession) _epoch++;
    _notifyIfChanged(before);
  }

  /// Yangi login (parol yoki SMS) javobini saqlaydi. Oldingi sessiyadan
  /// hech narsa o'tib qolmaydi.
  ///
  /// Yaroqsiz token ([TokenResponse.isUsable] `false`) yoki bo'sh [tenant] uchun
  /// [ArgumentError] tashlaydi va hech narsani o'zgartirmaydi. Chaqiruvchi avval
  /// `isUsable` ni tekshiradi; bu dasturchi xatosiga qarshi to'siq.
  Future<void> signIn(
    TokenResponse token, {
    required String tenant,
    String? login,
  }) async {
    _requireUsable(token);
    if (tenant.trim().isEmpty) {
      // Bo'sh tenant yozilardi, lekin keyingi `restore` juftlikni tashlab
      // yuborardi — tasodifiy logout ko'rinishida.
      throw ArgumentError('tenant bo\'sh bo\'lmasligi kerak', 'tenant');
    }
    final before = _snapshot();
    final generation = ++_generation;
    _epoch++;

    _endedNotice = null;
    _accessToken = token.accessToken;
    _refreshToken = token.refreshToken;
    _tenant = tenant;
    _customerId = token.customerId;
    _customerName = token.customerName;
    if (login != null && login.isNotEmpty) _login = login;

    _notifyIfChanged(before);
    await _persist(generation, [
      (_kRefresh, token.refreshToken),
      (_kTenant, tenant),
      if (_login != null) (_kLogin, _login!),
    ]);
  }

  /// Refresh javobini saqlaydi: faqat tokenlar almashadi. Tenant va mijoz
  /// kimligi sessiyaning o'zida qoladi — javobdagi mijoz maydonlari e'tiborsiz.
  ///
  /// [expectedRefreshToken] — so'rov **aynan qaysi refresh token bilan**
  /// yuborilgan bo'lsa, shu. Sessiyaning joriy refresh tokeni unga teng
  /// bo'lmasa javob eskirgan sessiyaga tegishli: jimgina tashlab yuboriladi.
  /// Aks holda A mijozning havoda turgan refresh javobi (A chiqdi, B kirdi)
  /// B ning tokenlarini A ning tokenlari bilan almashtirib yuborardi.
  ///
  /// Yaroqsiz token uchun [ArgumentError] tashlaydi (qarang [signIn]). Sessiya
  /// allaqachon tugagan bo'lsa ham jimgina hech narsa qilmaydi: chiqib ketgan
  /// sessiya tirilmaydi.
  ///
  /// `true` — almashtirish bajarildi; `false` — javob tashlab yuborildi.
  /// Chaqiruvchi `false` ni muvaffaqiyat deb hisoblamasligi kerak: aks holda
  /// asl so'rov qayta yuboriladi va `Authorization` ni sessiyaning **hozirgi**
  /// (boshqa mijozning) tokenidan oladi. Diskka yozuv yiqilsa ham almashtirish
  /// xotirada bajarilgan, shuning uchun `true`.
  Future<bool> rotate(TokenResponse token, {required String expectedRefreshToken}) async {
    _requireUsable(token);
    if (!isLoggedIn) return false;
    if (_refreshToken != expectedRefreshToken) return false;

    final generation = _generation;
    _accessToken = token.accessToken;
    _refreshToken = token.refreshToken;

    await _persist(generation, [(_kRefresh, token.refreshToken)]);
    return true;
  }

  /// Sessiyani tugatadi va diskdagi kalitlarni o'chiradi.
  ///
  /// [expectedRefreshToken] berilsa va joriy refresh tokenga teng bo'lmasa —
  /// **umuman hech narsa qilmaydi** (o'chirish ham, xabar ham yo'q): so'rov
  /// boshqa sessiyaga tegishli edi. Misol: A chiqdi (serverda tokeni bekor
  /// qilindi), B kirdi, A ning havodagi refreshi `401` qaytardi — bu B ni
  /// chiqarib yubormasligi kerak. Berilmasa (foydalanuvchining ochiq chiqishi)
  /// har doim tozalaydi.
  ///
  /// [endedNotice] — login ekranida ko'rsatiladigan sabab (qarang
  /// [endedNotice] getter'i). Berilmasa eski matn ham o'chadi.
  Future<void> clear({String? expectedRefreshToken, String? endedNotice}) async {
    if (expectedRefreshToken != null && expectedRefreshToken != _refreshToken) {
      return;
    }

    final before = _snapshot();
    if (_hasSession) _epoch++;
    _generation++;

    // Tinglovchilardan oldin: login ekrani birinchi chizilishidayoq ko'rsin.
    _endedNotice = endedNotice;
    _accessToken = null;
    _refreshToken = null;
    _tenant = null;
    _customerId = null;
    _customerName = null;
    _login = null;

    _notifyIfChanged(before);
    await _deleteStored();
  }

  void _requireUsable(TokenResponse token) {
    if (!token.isUsable) {
      // Xabarda token qiymati yo'q: log yoki crash hisobotiga tushib qolmasin.
      throw ArgumentError('token yaroqsiz: access va refresh token bo\'sh bo\'lmasligi kerak', 'token');
    }
  }

  /// Tinglovchilar kuzatadigan holat.
  (bool, String?, int?, String?) _snapshot() => (isLoggedIn, _tenant, _customerId, _customerName);

  void _notifyIfChanged((bool, String?, int?, String?) before) {
    if (_snapshot() != before) notifyListeners();
  }

  /// Yozuvlarni tartib bilan bajaradi. Xato tashlamaydi: xotiradagi sessiya
  /// ishlashda davom etadi. Avlod o'zgargan bo'lsa (shu orada logout/login)
  /// qolgan yozuvlar tashlab yuboriladi.
  Future<void> _persist(int generation, List<(String, String)> entries) async {
    try {
      for (final (key, value) in entries) {
        if (generation != _generation) return;
        await _store.write(key, value);
      }
    } catch (e) {
      _logStoreFailure('write', e);
    }
  }

  /// Ikkala kalitni ham o'chirishga urinadi; biri yiqilsa ikkinchisi o'tkazib
  /// yuborilmaydi va xato tashlanmaydi.
  Future<void> _deleteStored() async {
    for (final key in const [_kRefresh, _kTenant, _kLogin]) {
      try {
        await _store.delete(key);
      } catch (e) {
        _logStoreFailure('delete', e);
      }
    }
  }

  // Faqat xato turi: xabar matnida maxfiy narsa bo'lmasligi kafolatlanmagan.
  void _logStoreFailure(String op, Object e) =>
      debugPrint('Session: secure storage $op xatosi (${e.runtimeType})');
}
