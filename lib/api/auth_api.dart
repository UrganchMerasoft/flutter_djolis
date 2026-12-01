import '../core/api_client.dart';
import '../core/api_config.dart';
import '../core/api_exception.dart';
import '../models/company_info.dart';
import '../models/token_response.dart';

/// `/eshop/auth/**` endpointlari.
///
/// Yupqa qobiq: qayta urinish, xatolarni xaritalash va headerlar [ApiClient]
/// da. Bu yerda faqat endpoint yo'llari, tana shakli va sessiya bilan
/// bog'lanish. Auth endpointlariga `Authorization` qo'yilmaydi — `ApiClient`
/// buni `/eshop/auth/` yo'lidan o'zi aniqlaydi.
class AuthApi {
  AuthApi(this._client);

  final ApiClient _client;

  /// Kompaniya kontaktlari va `loginMethods`. Tokensiz ishlaydi.
  ///
  /// Login ekrani buni **sessiyadan oldin** chaqiradi, shuning uchun
  /// `Session.tenant` hali `null`. [tenant] berilmasa `X-Tenant-ID` standart
  /// `men` bo'ladi — bu faqat `+998` mijozlari uchun to'g'ri. Telefon prefiksi
  /// ma'lum bo'lsa (`tenantForPhone`) uni shu yerga uzating.
  Future<CompanyInfo> company({String? tenant}) async {
    final json = await _client.getObject('/eshop/auth/company', tenant: tenant);
    return CompanyInfo.fromJson(json);
  }

  /// Telefon + parol bilan kirish.
  ///
  /// Telefon doim `+998XXXXXXXXX` ko'rinishida yuboriladi: server rate-limit
  /// kalitini yozilishiga qarab hisoblaydi.
  ///
  /// [tenant] so'rovning o'zi bilan ketadi (sessiya hali yo'q yoki eskisi
  /// qolgan bo'lishi mumkin), muvaffaqiyatli bo'lsa sessiyaga ham yoziladi.
  /// Parol faqat shu so'rov tanasida turadi: hech qayerda saqlanmaydi.
  ///
  /// Hech narsa qaytarmaydi: tokenlar ekranga berilmaydi, `customerId` va
  /// `customerName` esa [ApiClient.session] da. Yaroqsiz telefon yoki bo'sh tenant
  /// uchun [ArgumentError] — so'rov ketmaydi (server urinishlar limiti
  /// telefon bo'yicha, yaroqsiz so'rov ham bittasini yoqadi).
  Future<void> login({
    required String phone,
    required String password,
    required String tenant,
  }) async {
    // Bo'sh tenant uchun alohida tekshiruv kerak emas: `ApiClient` uni so'rov
    // ketishidan oldin rad etadi (aks holda server token berib qo'yardi-yu,
    // `signIn` keyin rad etib, tokenni yetim qoldirardi).
    final login = normalizePhone(phone);
    if (login.isEmpty) {
      throw ArgumentError('telefon yaroqsiz', 'phone');
    }

    final json = await _client.postObject(
      '/eshop/auth/login',
      tenant: tenant,
      body: {'login': login, 'password': password},
    );
    // Login (kanonlashgan telefon) sessiya bilan birga saqlanadi: token
    // javobida u yo'q, ekranlar esa unga qarab qaror qiladi. Bu yerda —
    // ekran emas, API qatlamida — saqlangani ataylab: ilova saqlangan
    // sessiya bilan ochilganda login ekrani umuman chizilmaydi.
    await _establishSession(json, tenant, login: login);
  }

  /// QR bilan kirish: `POST /eshop/auth/qr-login` (§4.1.2).
  ///
  /// Xodim o'z ilovasida bir martalik kod ko'rsatadi, mijoz uni login
  /// sahifasida skanerlaydi. Parol ham, SMS ham kerak emas.
  ///
  /// [scanned] — **skanerlangan matn o'zgarishsiz** (`INWENSLOGIN:men:…`):
  /// hujjat aynan shuni kutadi. [tenant] kodning o'zidan olinadi
  /// ([QrLoginCode]), telefondan emas — bu oqimda telefon yo'q.
  ///
  /// Javob paroldagi bilan bir xil: sessiya o'rnatiladi va ilova odatdagi
  /// yo'l bilan davom etadi (refresh, logout, saqlash — hammasi
  /// o'zgarishsiz).
  ///
  /// **Telefon saqlanmaydi:** bu oqimda u umuman yo'q. Demo akkaunt qoidasi
  /// (`MySettings.hidesCardPayment`) shundan keyin ham ishlaydi, chunki
  /// `EshopShell` telefonni `GET /eshop/profile` dan bir marta o'qiydi.
  ///
  /// **Kod saqlanmaydi.** U bir martalik va 120 soniyalik; chiqib
  /// ketilgandan keyin mijoz yangisini so'raydi.
  ///
  /// Chaqiruvchi ushlashi kerak bo'lgan xatolar:
  /// - `401 ESHOP_QR_LOGIN_INVALID` — **har qanday yaroqsiz kod** uchun
  ///   bitta javob (muddati o'tgan, ishlatilgan, bekor qilingan, boshqa
  ///   kompaniyaniki, mijoz bloklangan). Server sababni ataylab aytmaydi,
  ///   shuning uchun **o'sha matn bilan qayta urinib bo'lmaydi**;
  /// - `400` — matn bo'sh yoki 300 belgidan uzun;
  /// - `403` / `426` / `429` — boshqa chaqiruvlardagidek.
  ///
  /// Throws [ArgumentError] agar [scanned] bo'sh bo'lsa — bunday so'rov
  /// serverga bormaydi.
  Future<void> qrLogin({
    required String scanned,
    required String tenant,
  }) async {
    final token = scanned.trim();
    if (token.isEmpty) {
      throw ArgumentError('kod bo\'sh', 'scanned');
    }
    final json = await _client.postObject(
      '/eshop/auth/qr-login',
      tenant: tenant,
      body: {'token': token},
    );
    await _establishSession(json, tenant);
  }

  /// Token javobini (login, keyinroq SMS tasdiqlash) sessiyaga aylantiradi.
  ///
  /// 200, lekin token yo'q bo'lsa, [Session.signIn] [ArgumentError] tashlardi va
  /// mavjud sessiyaga tegmay qolsa ham chaqiruvchiga xom xato chiqardi:
  /// shuning uchun bu yerda umumiy server xatosi. Bu sessiya siyosati va u
  /// `ApiClient` da emas, shu yerda turadi.
  Future<void> _establishSession(
    Map<String, dynamic> json,
    String tenant, {
    String? login,
  }) async {
    final token = TokenResponse.fromJson(json);
    if (!token.isUsable) {
      throw ApiException.serverFault('Javobda token yo\'q');
    }
    await _client.session.signIn(token, tenant: tenant, login: login);
  }

  /// Chiqish: lokal sessiya **darhol** tozalanadi, serverdagi token esa
  /// "yuborib-qo'yish" tartibida bekor qilinadi.
  ///
  /// Server so'rovi 25 sekundgacha cho'zilishi mumkin, zaif tarmoqda chiqish
  /// osilib qolmasligi kerak. Serverga yetmasa ham foydalanuvchi chiqib
  /// bo'lgan; refresh token serverda o'z muddatida tugaydi. Sessiya bo'sh
  /// bo'lsa serverga hech narsa yuborilmaydi.
  ///
  /// `clear()` tenantni ham o'chiradi, shuning uchun tenant oldindan eslab
  /// olinadi va so'rovga aniq beriladi: aks holda so'rov standart `men` bilan
  /// ketib, boshqa kompaniya tokenini bekor qila olmasdi. `clear()` tashlasa
  /// ham so'rov ketadi (xato esa chaqiruvchiga qaytadi).
  Future<void> logout() async {
    final session = _client.session;
    final refresh = session.refreshToken;
    final tenant = session.tenant;

    try {
      await session.clear();
    } finally {
      if (refresh != null && refresh.isNotEmpty) {
        _client
            .postJson(
              '/eshop/auth/logout',
              tenant: tenant,
              body: {'refreshToken': refresh},
            )
            // Natija kutilmaydi va xatosi yutiladi (`ApiClient` o'zi log qiladi).
            .then<void>((_) {}, onError: (Object _) {});
      }
    }
  }
}
