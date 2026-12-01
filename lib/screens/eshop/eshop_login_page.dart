import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:provider/provider.dart';

import '../../api/auth_api.dart';
import '../../core/api_config.dart';
import '../../core/api_exception.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import 'eshop_qr_login_page.dart';
import '../../core/mysettings.dart';
import '../../models/company_info.dart';
import '../../services/utils.dart';

/// Yangi `/eshop` backendining kirish ekrani (§2, `ESHOP_API_AUTH.md`).
///
/// Eski `login_page.dart` dagi vaqtinchalik «Yangi backend (/eshop)» kalitining
/// o'rnini bosadi: o'sha probe'dagi chaqiruvlar shu yerda haqiqiy ekranga
/// aylangan. Tashqi ko'rinish ataylab eskisidan olingan (fon rasmi, logotip,
/// oq ramkali maydonlar, pastdagi versiya satri) — mijozlar aynan shu ekranni
/// taniydi; ichki mantiq esa butunlay yangi.
///
/// ## Bu ekranda ataylab QURILMAGAN narsalar
///
/// - **SMS bilan kirish.** Ilovada SMS oqimi umuman yo'q va bu fazada
///   qurilmaydi. Shuning uchun `loginMethods` faqat `SMS` bo'lgan kompaniyaga
///   bo'sh (ishlamaydigan) forma ko'rsatilmaydi — buni ochiq aytamiz.
///   `CompanyInfo.showsPasswordForm` tanilmagan usullarda ochiq tomonga
///   yiqiladi, ya'ni bu holat faqat server aniq `['SMS']` deganda chiqadi.
/// - **Ro'yxatdan o'tish / parolni tiklash.** Bunday endpointlar yo'q (§2).
/// - **Dubai (`+971`).** `tenantForPhone` unga `null` qaytaradi, chunki
///   `ApiConfig.tenantDubai` hali bo'sh (N1, Q138): raqam «qo'llab-quvvatlanmaydi»
///   deb rad etiladi va serverga so'rov **ketmaydi**.
class EshopLoginPage extends StatefulWidget {
  const EshopLoginPage({
    super.key,
    this.auth,
    this.onLoggedIn,
    this.qrLoginBuilder,
    this.sessionEndedNotice,
  });

  /// Testlar o'z klientini beradi; `null` bo'lsa [Eshop.instance] ustida
  /// quriladi.
  final AuthApi? auth;

  /// Kirish muvaffaqiyatli tugaganda chaqiriladi. `null` bo'lsa hech narsa
  /// bo'lmaydi: bu ekran undan keyin qaysi ekran ochilishini bilmaydi,
  /// navigatsiya chaqiruvchida turadi (katalog ekranidagi `onProductTap` kabi).
  final void Function(BuildContext context)? onLoggedIn;

  /// Skanerlash ekranini qurish — testda haqiqiy kamera ochilmasligi uchun.
  final Widget Function(BuildContext context)? qrLoginBuilder;

  /// Ofis sessiyani yopgani haqidagi serverning matni (`Session.endedNotice`,
  /// N15). Forma ustida chiqadi; mijoz yangi urinish qilib xato olsa
  /// yo'qoladi — ikki xabar bir-biriga gap qo'shmasin.
  final String? sessionEndedNotice;

  @override
  State<EshopLoginPage> createState() => _EshopLoginPageState();
}

class _EshopLoginPageState extends State<EshopLoginPage> {
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _password = TextEditingController();

  AuthApi? _auth;

  /// Push ro'yxati uchun kerak. Testlar faqat [AuthApi] beradi, shuning uchun
  /// bu `null` bo'lishi mumkin — unda push ro'yxati o'tkazib yuboriladi
  /// (u kirishning sharti emas).
  Eshop? _eshop;

  CompanyInfo? _company;
  ApiException? _companyError;
  bool _companyLoading = true;

  ApiException? _loginError;
  bool _submitting = false;

  /// Oxirgi muvaffaqiyatsiz urinishdagi parol emas — faqat «qayta urinish»
  /// tugmasi bosilsa yana `_submit()` chaqiriladi, maydonlar joyida turadi.
  /// Parol hech qayerda nusxalanmaydi va hech qayerga yozilmaydi.
  bool get _retryable {
    final e = _loginError;
    if (e == null) return false;
    // 401 (parol xato), 403 (e-shop o'chirilgan), 426 (versiya) va 429
    // (limit) — qayta yuborish yordam bermaydigan holatlar.
    if (e.status == 401 ||
        e.isEshopDisabled ||
        e.isAppVersionUnsupported ||
        e.isUnknownTenant) {
      return false;
    }
    return !e.isRateLimited;
  }

  /// Ilova eskirgan (`426`): na forma, na «qayta urinish» — mijoz ilovani
  /// yangilamaguncha hech narsa o'zgarmaydi. Kompaniya chaqiruvidan kelgan
  /// `426` ham shu holatni yoqadi: u «bezak» emas, login chaqiruvi ham xuddi
  /// shu darvozaga urilardi.
  bool get _updateRequired =>
      (_companyError?.isAppVersionUnsupported ?? false) ||
      (_loginError?.isAppVersionUnsupported ?? false);

  /// Noma'lum tenant (`400 ESHOP_UNKNOWN_TENANT`, N17): ilovadagi kompaniya
  /// kodi serverda yo'q. `426` kabi berk ko'cha — na forma, na qayta urinish,
  /// chunki kirish ham xuddi shu kod bilan ketadi. Serverning matni ko'rsatiladi.
  ApiException? get _unknownTenant {
    final company = _companyError;
    if (company != null && company.isUnknownTenant) return company;
    final login = _loginError;
    if (login != null && login.isUnknownTenant) return login;
    return null;
  }

  /// Kompaniya chaqiruvi `403 ESHOP_DISABLED` bilan yiqildi: do'kon yopiq,
  /// "kompaniya yuklanmadi" emas.
  bool get _companyShopDisabled => _companyError?.isEshopDisabled ?? false;

  @override
  void initState() {
    super.initState();
    final injected = widget.auth;
    if (injected != null) {
      _auth = injected;
      unawaited(_loadCompany());
    } else {
      unawaited(_bootstrap());
    }
  }

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  /// `await` dan oldin `context` o'qiladi: async orasida unga tegilmaydi.
  Future<void> _bootstrap() async {
    final settings = context.read<MySettings>();
    final eshop = await Eshop.instance(
      languageCode: () => settings.locale.languageCode,
    );
    if (!mounted) return;
    setState(() {
      _eshop = eshop;
      _auth = eshop.auth;
    });
    await _loadCompany();
  }

  /// `GET /eshop/auth/company` — kompaniya nomi va `loginMethods`.
  ///
  /// Xato kirishni **to'xtatmaydi**: bu chaqiruv bezak, mijozga esa baribir
  /// kirish kerak. Shuning uchun yiqilsa forma ko'rsatilaveradi (`CompanyInfo`
  /// ning o'zi ham ochiq tomonga yiqiladi) va yonida jimgina «qayta urinish»
  /// turadi. Yagona istisno — `426`, u yuqorida.
  Future<void> _loadCompany() async {
    final api = _auth;
    if (api == null) return;
    setState(() {
      _companyLoading = true;
      _companyError = null;
    });
    try {
      final company = await api.company(tenant: ApiConfig.tenantUz);
      if (!mounted) return;
      setState(() {
        _company = company;
        _companyLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _companyError = e;
        _companyLoading = false;
      });
    }
  }

  /// Telefon + parol bilan kirish.
  ///
  /// Tekshiruv serverga chiqishdan oldin: server urinishlar limitini telefon
  /// bo'yicha hisoblaydi, shuning uchun aniq yaroqsiz raqam bilan so'rov
  /// yuborilmaydi (u ham limitdan bitta urinish yeb qo'yardi).
  Future<void> _submit() async {
    final api = _auth;
    if (api == null || _submitting) return;

    final phone = _phone.text.trim();
    final password = _password.text.trim();

    if (phone.isEmpty || password.isEmpty) {
      _showError(tr(context, 'login_enter_phone_password'));
      return;
    }

    final tenant = tenantForPhone(normalizePhone(phone));
    if (tenant == null) {
      _showError(tr(context, 'login_phone_invalid'));
      return;
    }

    setState(() {
      _submitting = true;
      _loginError = null;
    });
    // Sozlamalar `await` dan **oldin** olinadi va telefon ham o'sha zahoti
    // saqlanadi.
    //
    // Sabab: `api.login` sessiyani o'rnatishi bilan `Session` tinglovchilarga
    // xabar beradi, `Wrapper` esa login ekranini darhol `EshopShell` ga
    // almashtiradi. Ya'ni `await` qaytganda bu sahifa allaqachon
    // **unmount** bo'lgan: `mounted` tekshiruvidan keyin yozilgan har
    // qanday kod bajarilmaydi va `context` ham yaroqsiz.
    //
    // Shuning uchun `context` dan foydalanish `await` dan oldinga
    // ko'chirildi va saqlash `mounted` tekshiruvidan oldin turadi.
    final settings = context.read<MySettings>();
    try {
      await api.login(phone: phone, password: password, tenant: tenant);
      // Kirgan mijozning telefoni: u sessiyada ham, token javobida ham
      // yo'q, lekin ekranlar unga qarab qaror qiladi
      // (`MySettings.isVipAccount`). Kanonlashgan holda — mijoz uni
      // bo'shliq yoki qavs bilan kiritgan bo'lishi mumkin.
      //
      // `mounted` dan **oldin**: sahifa yo'qolgan bo'lsa ham yoziladi.
      settings.eshopPhone = normalizePhone(phone);
      await settings.save();
      if (!mounted) return;
      setState(() => _submitting = false);
      // Push ro'yxati kirishdan **keyin** (§13): chaqiruv tokenli sessiyani
      // talab qiladi. Kutilmaydi va xatosi yutiladi — push ro'yxatga
      // tushmagani mijozni ilovaga kiritmay qo'ymasligi kerak.
      unawaited(_registerPush());
      widget.onLoggedIn?.call(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loginError = e;
        _submitting = false;
      });
    }
  }

  /// Qurilmani push uchun ro'yxatdan o'tkazadi (§13).
  ///
  /// Butunlay `try` ichida: `Utils.getToken()` `FirebaseMessaging` ga boradi
  /// va Firebase ishga tushmagan bo'lsa tashlaydi. Bu yerda yutilmasa,
  /// kutilmagan future xatosi bo'lib chiqardi — holbuki kirish allaqachon
  /// muvaffaqiyatli.
  Future<void> _registerPush() async {
    // Web versiyada push yo'q (Firebase ishga tushirilmaydi), server esa
    // `deviceType` sifatida faqat `android`/`ios` ni qabul qiladi.
    if (kIsWeb) return;
    final eshop = _eshop;
    if (eshop == null) return;
    try {
      final token = await Utils.getToken();
      if (token.isEmpty) return;
      final deviceId = await Utils().getDeviceId() ?? '';
      if (deviceId.isEmpty) return;
      await eshop.registerPush(
        token: token,
        deviceId: deviceId,
        deviceType: Platform.isIOS ? 'ios' : 'android',
      );
    } catch (e) {
      // Parol bu yerga umuman yetib kelmaydi; `e` faqat FCM/qurilma xatosi.
      debugPrint('eshop push ro\'yxati o\'tmadi: $e');
    }
  }

  /// Serverga bormaydigan (lokal tekshiruv) xato: forma ustida snackbar.
  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red.shade700),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<MySettings>(context);
    return Container(
      decoration: const BoxDecoration(
        image: DecorationImage(
          image: AssetImage('assets/images/splashscreen.jpg'),
          fit: BoxFit.fill,
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(child: SingleChildScrollView(child: _body(settings))),
              Text(
                // To'liq versiya — serverga ketadigan `X-App-Version` bilan
                // bir xil (legacy `intVersion.0.0` "41.0.0" chiqarardi).
                'Version: ${MySettings.version}',
                style: TextStyle(color: Colors.grey.shade400, fontSize: 12),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(MySettings settings) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 24, 32, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: InkWell(
              key: const ValueKey('eshop-login-lang'),
              onTap: () => _selectLang(settings),
              child: Row(
                // `min` bo'lmasa Row butun kenglikni oladi va belgi chapga
                // suriladi (legacy'da o'ng yuqori burchakda).
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.language, color: Colors.white),
                  const SizedBox(width: 5),
                  Text(
                    settings.getLangText(context),
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Padding(
            padding: EdgeInsets.fromLTRB(0, 72, 0, 0),
            child: Image(
              image: AssetImage('assets/images/djolis_logo.png'),
              height: 124,
              width: 200,
            ),
          ),
          const SizedBox(height: 30),
          _companyLine(),
          _content(),
        ],
      ),
    );
  }

  /// Kompaniya nomi (yoki jimgina qayta urinish).
  Widget _companyLine() {
    if (_updateRequired || _unknownTenant != null || _companyShopDisabled) {
      return const SizedBox.shrink();
    }

    if (_companyLoading) {
      return const Padding(
        padding: EdgeInsets.only(bottom: 12),
        child: SizedBox(
          height: 20,
          child: SpinKitCircle(color: Colors.white, size: 18),
        ),
      );
    }

    if (_companyError != null) {
      // Server matni bu yerda ko'rsatilmaydi: kompaniya nomi yo'qligi
      // mijozning muammosi emas, u shunchaki kirishi kerak.
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              tr(context, 'login_company_failed'),
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
            TextButton(
              key: const ValueKey('eshop-login-company-retry'),
              onPressed: _loadCompany,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                tr(context, 'gl_retry'),
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ],
        ),
      );
    }

    // Kompaniya nomi ko'rsatilmaydi: logotipning o'zi yetarli. Chaqiruv
    // esa qoladi — u `loginMethods` ni va ilova versiyasi tekshiruvini
    // ham olib keladi, shuning uchun xato holati va "Qayta urinish"
    // yuqorida saqlangan.
    return const SizedBox.shrink();
  }

  /// Forma yoki uning o'rniga chiqadigan holat.
  Widget _content() {
    if (_updateRequired) {
      return _Notice(
        icon: Icons.system_update,
        title: tr(context, 'login_update_app'),
        message: (_loginError ?? _companyError)!.message,
      );
    }

    final unknownTenant = _unknownTenant;
    if (unknownTenant != null) {
      return _Notice(
        icon: Icons.domain_disabled_outlined,
        title: tr(context, 'login_unknown_tenant'),
        message: unknownTenant.message,
      );
    }

    // Kompaniya hali o'qilmoqda: forma chizilmaydi, chunki javob uni umuman
    // ko'rsatish kerakmi-yo'qmi degan savolga javob beradi. Yiqilsa
    // (`_companyError`) forma baribir chiqadi.
    if (_companyLoading) {
      return const Padding(
        padding: EdgeInsets.only(top: 40),
        child: SpinKitCircle(color: Colors.white, size: 36),
      );
    }

    final company = _company;
    if (_companyShopDisabled || (company != null && company.isShopOff)) {
      return _Notice(
        icon: Icons.storefront_outlined,
        title: tr(context, 'login_shop_closed'),
        message: tr(context, 'login_shop_closed_text'),
      );
    }

    if (company != null && !company.showsPasswordForm) {
      // Faqat SMS: ilovada bunday oqim yo'q, shuning uchun o'lik forma
      // o'rniga ochiq gap. **Lekin QR tugmasi qoladi** (§4.1.2): bunday
      // mijoz ham xodim ko'rsatgan kod bilan kira oladi, ya'ni uni
      // butunlay yo'lsiz qoldirish noto'g'ri bo'lardi.
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ..._sessionEnded(),
          _Notice(
            icon: Icons.sms_outlined,
            title: tr(context, 'login_password_disabled'),
            message: tr(context, 'login_password_disabled_text'),
          ),
          ..._qrLogin(),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ..._sessionEnded(),
        _form(),
        ..._qrLogin(),
      ],
    );
  }

  /// «Kirish muddati tugadi» xabari (N15): ofis parolni o'zgartirgan yoki
  /// sessiyalarni yopgan. Matn serverniki — u so'rov tilida keladi.
  List<Widget> _sessionEnded() {
    final notice = widget.sessionEndedNotice;
    if (notice == null || _loginError != null) return const [];
    return [
      Container(
        key: const ValueKey('login-session-ended'),
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 20),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.lock_reset_rounded, color: Colors.white, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                notice,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  /// «QR orqali kirish» tugmasi (§4.1.2).
  ///
  /// Do'kon yopiq bo'lsa bu yergacha yetib kelinmaydi — yuqoridagi shox
  /// uni allaqachon to'xtatadi. Qolgan hamma holatda tugma bor:
  /// `loginMethods` nimani sanashidan qat'i nazar, QR har doim ishlaydi.
  ///
  /// **Bayroq yo'q.** Avval `kQrLoginEnabled` bor edi — backend deploy
  /// qilmaguncha tugmani yashirish uchun. 2026-11-11 da endpoint jonli
  /// serverda tekshirildi va ishlayotgani ma'lum bo'ldi, shuning uchun
  /// bayroq olib tashlandi: u faqat har yoqishda yangi build talab
  /// qilardi. Server kutilmaganda o'chsa, ekran `404` ni «hali yoqilmagan»
  /// deb ko'rsatadi — himoya o'sha yerda.
  List<Widget> _qrLogin() {
    return [
      const SizedBox(height: 20),
      SizedBox(
        width: double.infinity,
        height: 50,
        child: OutlinedButton.icon(
          key: const Key('login-qr'),
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.white.withValues(alpha: 0.2),
            foregroundColor: Colors.white,
            side: const BorderSide(color: Colors.white),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: _submitting ? null : _openQrLogin,
          icon: const Icon(Icons.qr_code_scanner_rounded),
          label: Text(
            tr(context, 'qr_login_button'),
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
      ),
    ];
  }

  Future<void> _openQrLogin() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (ctx) =>
            widget.qrLoginBuilder?.call(ctx) ?? const EshopQrLoginPage(),
      ),
    );
    if (ok != true || !mounted) return;
    // Sessiya allaqachon o'rnatilgan — paroldagi yo'lning o'zi.
    widget.onLoggedIn?.call(context);
  }

  Widget _form() {
    return Column(
      children: [
        _field(
          key: const ValueKey('eshop-login-phone'),
          controller: _phone,
          label: tr(context, 'new_account_phone'),
          keyboardType: TextInputType.phone,
        ),
        const SizedBox(height: 20),
        _field(
          key: const ValueKey('eshop-login-password'),
          controller: _password,
          label: tr(context, 'new_account_password'),
          obscure: true,
          keyboardType: const TextInputType.numberWithOptions(
            signed: false,
            decimal: false,
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton(
            key: const ValueKey('eshop-login-submit'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.2),
              // Yuklanayotganda tugma o'chiriladi, lekin ko'rinishi o'sha.
              disabledBackgroundColor: Colors.white.withValues(alpha: 0.2),
              shape: RoundedRectangleBorder(
                side: const BorderSide(color: Colors.white),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SpinKitCircle(color: Colors.white, size: 25)
                : Text(
                    tr(context, 'new_account_send_sms'),
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
          ),
        ),
        if (_loginError != null) ...[
          const SizedBox(height: 16),
          _errorBanner(_loginError!),
        ],
      ],
    );
  }

  /// Login xatosi: matn **har doim serverniki** ([ApiException.message]),
  /// u allaqachon mijoz tilida keladi va bu yerda qayta yozilmaydi.
  Widget _errorBanner(ApiException error) {
    return Container(
      key: const ValueKey('eshop-login-error'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white),
      ),
      child: Column(
        children: [
          Text(
            error.message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
          if (error.isRateLimited) ...[
            const SizedBox(height: 6),
            Text(
              tr(context, 'login_try_later'),
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade300, fontSize: 12),
            ),
          ],
          if (_retryable) ...[
            const SizedBox(height: 6),
            TextButton(
              key: const ValueKey('eshop-login-retry'),
              onPressed: _submit,
              child: Text(
                tr(context, 'gl_retry'),
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Maydonlar shakli legacy `login_page.dart` dan: oq matn va kursor, oq
  /// ramka (radius 10), yarim shaffof oq fon.
  Widget _field({
    required Key key,
    required TextEditingController controller,
    required String label,
    required TextInputType keyboardType,
    bool obscure = false,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return TextField(
      key: key,
      controller: controller,
      obscureText: obscure,
      cursorColor: Colors.white,
      style: const TextStyle(color: Colors.white),
      keyboardType: keyboardType,
      textInputAction: TextInputAction.done,
      decoration: InputDecoration(
        fillColor: dark ? null : Colors.white.withValues(alpha: 0.1),
        isDense: true,
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white),
        contentPadding: const EdgeInsets.fromLTRB(20, 20, 20, 15),
        focusColor: Colors.white,
        focusedBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: Colors.white),
          borderRadius: BorderRadius.circular(10),
        ),
        border: OutlineInputBorder(
          borderSide: const BorderSide(color: Colors.white),
          borderRadius: BorderRadius.circular(10),
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: Colors.white),
          borderRadius: BorderRadius.circular(10),
        ),
      ),
    );
  }

  /// Til tanlash — eski ekrandagidek; til nomlari har tilda o'z yozuvida
  /// turadi (`uzbek`, `russian`, `english` kalitlarining qiymati hamma
  /// tarjimada bir xil).
  void _selectLang(MySettings settings) {
    void pick(int language, Locale locale) {
      settings.language = language;
      settings.locale = locale;
      settings.saveAndNotify();
      Navigator.pop(context);
    }

    final options = <({String flag, String name, int language, Locale locale})>[
      (
        flag: '🇺🇿',
        name: tr(context, 'uzbek'),
        language: 0,
        locale: const Locale('uz', 'UZ'),
      ),
      (
        flag: '🇷🇺',
        name: tr(context, 'russian'),
        language: 1,
        locale: const Locale('ru', 'RU'),
      ),
      (
        flag: '🇺🇸',
        name: tr(context, 'english'),
        language: 2,
        locale: const Locale('en', 'US'),
      ),
    ];

    if (Theme.of(context).platform == TargetPlatform.iOS) {
      showCupertinoModalPopup<void>(
        context: context,
        builder: (_) => CupertinoActionSheet(
          actions: [
            for (final o in options)
              CupertinoActionSheetAction(
                isDefaultAction: true,
                onPressed: () => pick(o.language, o.locale),
                child: Text(o.name),
              ),
          ],
          cancelButton: CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(context),
            child: Text(tr(context, 'gl_cancel')),
          ),
        ),
      );
    } else {
      showModalBottomSheet<void>(
        context: context,
        builder: (_) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final o in options)
                ListTile(
                  leading: Text(
                    o.flag,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  title: Text(o.name),
                  onTap: () => pick(o.language, o.locale),
                ),
            ],
          ),
        ),
      );
    }
  }
}

/// Forma o'rniga chiqadigan holat (yopiq do'kon, eskirgan ilova, SMS-only).
///
/// «Qayta urinish» tugmasi ataylab yo'q: uchala holatda ham qayta so'rov
/// yuborish hech narsani o'zgartirmaydi.
class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        children: [
          Icon(icon, size: 56, color: Colors.white),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade200, fontSize: 14),
          ),
        ],
      ),
    );
  }
}
