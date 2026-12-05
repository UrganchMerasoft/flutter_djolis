import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../api/dashboard_api.dart';
import '../../api/payments_api.dart';
import '../../core/api_exception.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/api_config.dart';
import '../../core/mysettings.dart';
import '../../core/promotions_store.dart';
import '../../models/customer_profile.dart';
import '../../services/utils.dart';
import 'eshop_theme.dart';

/// Yangi `/eshop` backendining profil ekrani (§7, `ESHOP_API_DASHBOARD.md`).
///
/// Bitta chaqiruv: `GET /eshop/profile` ([DashboardApi.profile]). Ekran
/// ochilganda va pull-to-refresh'da o'qiladi — boshqa yuklash nuqtasi yo'q
/// (§21.9 polling'ni taqiqlaydi).
///
/// ## Tuzoq: `profile.creditLimit` ko'rsatilmaydi
///
/// Javobdagi `creditLimit` — **xom, korrektirovkalarsiz** raqam, u
/// `GET /eshop/credit-limit` (`OrdersApi.creditLimit`) dagi haqiqiy limitdan
/// farq qiladi (§7, §10.2). Ikkalasini ham ko'rsatsak mijoz bitta ilovada
/// ikki xil "kredit limiti" ko'rardi, shuning uchun bu ekranda u **umuman
/// chizilmaydi** va shu sababli bu yerda `OrdersApi` ham kerak emas: limitni
/// dashboard ko'rsatadi.
///
/// Javobdagi `debts[]` ham bu yerda chizilmaydi: qarz plitkasi dashboard'da
/// (§6) va uni ikkinchi ekranda takrorlash ikkita "qarz" raqamini bir-biri
/// bilan ziddiyatga tushirardi (ular har xil vaqtda yangilanadi).
///
/// ## Ko'rinish — eski ekranniki
///
/// Tuzilishi eski `profile_page.dart` dagidek: tepada avatar, har maydon
/// o'z shisha kartasida, so'ng har biri alohida kartadagi menyu qatorlari
/// (ikonka, yorliq, chevron; «Buyurtmalar» ko'k) va tagida keng «Hisobni
/// o'chirish» tugmasi. Chiqish tugmasi — `AppBar` ning o'ng burchagida.
///
/// ## Bu ekranda ataylab QURILMAGAN narsalar
///
/// Eski `profile_page.dart` da bo'lgan quyidagi bo'limlar **unutilgan emas**,
/// ular qaytarib qo'yilmaydi (o'lik qator chizilmaydi):
///
/// - **Bank kartalari menyusi** — karta ma'lumoti boshqa hech qachon ilovaga
///   kelmaydi (§9.5); to'lov Payme/Click sahifasida bo'ladi.
/// - **«Mijozlardan buyurtmalar» menyusi** — bekor qilingan (Q136).
/// - **«Ilovani ulashish»** — ekrani yo'q.
/// - **`payInfo`** (to'lov eslatmasi kartasi) — serverda bunday maydon ham,
///   uni saqlaydigan endpoint ham yo'q (N4), shuning uchun eski
///   «to'lov ma'lumoti» kartasi va dialogi ko'chirilmagan.
/// - **«F.I.SH»** — [CustomerProfile] da bunday maydon yo'q.
/// - **«Savdo vakili» telefoni** — eski kartada `baseName + basePhone` edi;
///   server endi faqat ombor nomini beradi (N11), telefon yo'q.
class EshopProfilePage extends StatefulWidget {
  const EshopProfilePage({
    super.key,
    this.api,
    this.paymentsApi,
    this.onLoggedOut,
    this.onOpenOrders,
    this.onOpenClients,
    this.onOpenCards,
    this.promotions,
    this.onOpenPromotions,
  });

  /// Testlar o'z klientini beradi; `null` bo'lsa [Eshop.instance] ustida
  /// quriladi.
  final DashboardApi? api;

  /// Faqat **karta kitobi qatorini ko'rsatish-ko'rsatmaslik** uchun:
  /// `GET /eshop/payment-providers` dan `cardApi` bayrog'i o'qiladi.
  ///
  /// Testlar uchun ajratilgan; `null` bo'lsa [Eshop.instance] ustida
  /// quriladi.
  final PaymentsApi? paymentsApi;

  /// Buyurtmalar va mijozlar bo'limlari — eski ilovada ular aynan profil
  /// ichida edi (`profile_page.dart`, `OrdersPage` va `ClientsPage` ga
  /// `Navigator.push`), tab panelida emas.
  ///
  /// Navigatsiya bu yerda emas, chaqiruvchida: profil ekrani boshqa
  /// ekranlarni import qilmaydi, shunda u alohida sinaladi. `null` bo'lsa
  /// qator umuman chizilmaydi.
  final void Function(BuildContext)? onOpenOrders;
  final void Function(BuildContext)? onOpenClients;

  /// «Bank kartalarim» — karta kitobi (§8.5.7), eski ilovadagidek profil
  /// ichida.
  ///
  /// Qator **ikkala shart** bajarilgandagina chiziladi: chaqiruvchi bu
  /// funksiyani bergan bo'lsa **va** `payment-providers` da `cardApi: true`
  /// qatori bo'lsa. Ikkinchi shart majburiy, chunki `/eshop/cards`
  /// endpointlari gateway'ni **tekshirmaydi** (Q159): bayroqsiz mijozda ham
  /// `200` qaytaradi, ya'ni server bu ekranni to'xtatmaydi — tekshiruv
  /// butunlay ilova zimmasida.
  final void Function(BuildContext)? onOpenCards;

  /// «Мои акции» — eski `profile_page.dart` dagi `my_discounts` qatori.
  ///
  /// Qator faqat server aksiyalarni bilganda (`available`) va chaqiruvchi
  /// [onOpenPromotions] bergan bo'lsa chiziladi; profil ochilganda ro'yxat
  /// yuklanadi.
  final PromotionsStore? promotions;
  final void Function(BuildContext)? onOpenPromotions;

  /// Chiqish tugaganda chaqiriladi — navigatsiya shu yerda emas, chaqiruvchida
  /// turadi: profil ekrani undan keyin qaysi ekran ochilishini bilmaydi.
  final void Function(BuildContext)? onLoggedOut;

  @override
  State<EshopProfilePage> createState() => _EshopProfilePageState();
}

class _EshopProfilePageState extends State<EshopProfilePage> {
  DashboardApi? _api;
  PaymentsApi? _payments;
  CustomerProfile? _profile;
  ApiException? _error;
  bool _loading = false;

  /// Gateway ilovada terilgan kartani oladimi (§8.5.6). Javob kelmaguncha
  /// `false` — karta kitobi qatori chizilmaydi.
  bool _cardApi = false;

  /// Hali na javob, na xato bor — faqat shunda to'liq ekranli spinner
  /// chiziladi. Pull-to-refresh paytida ekrandagi ma'lumot joyida qoladi.
  bool get _firstLoad => _profile == null && _error == null;

  @override
  void initState() {
    super.initState();
    widget.promotions?.addListener(_promotionsChanged);
    final promotions = widget.promotions;
    if (promotions != null) unawaited(promotions.load());
    final injected = widget.api;
    if (injected != null) {
      _api = injected;
      _payments = widget.paymentsApi;
      _load();
      unawaited(_loadCardApi());
    } else {
      _bootstrap();
    }
  }

  @override
  void dispose() {
    widget.promotions?.removeListener(_promotionsChanged);
    super.dispose();
  }

  void _promotionsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _bootstrap() async {
    // `await` dan oldin o'qiladi: async orasida `context` ga tegilmaydi.
    final settings = context.read<MySettings>();
    final eshop = await Eshop.instance(
      languageCode: () => settings.locale.languageCode,
    );
    if (!mounted) return;
    setState(() {
      _api = DashboardApi(eshop.client);
      _payments = PaymentsApi(eshop.client);
    });
    unawaited(_loadCardApi());
    await _load();
  }

  /// Karta kitobi qatori ko'rinishi kerakmi — `cardApi` bayrog'i bo'yicha.
  ///
  /// Profilning asosiy chaqiruvidan **ajratilgan** va uni kutib turmaydi:
  /// bu qo'shimcha so'rov, ya'ni u sekin bo'lsa ham profil o'z vaqtida
  /// chiziladi. Qator javob kelgach qo'shiladi.
  ///
  /// Xato **ko'rsatilmaydi va qayta urinilmaydi**: bayroq noma'lum bo'lsa
  /// qator chizilmaydi (xavfsiz tomon). Aks holda mijoz ishlamaydigan
  /// ekranni ochardi — `/eshop/cards` o'zi `200` qaytaraveradi, to'lov esa
  /// `503` beradi.
  Future<void> _loadCardApi() async {
    final payments = _payments;
    if (payments == null) return;
    // Demo akkauntda qator baribir chizilmaydi — so'rov ham yubormaymiz.
    if (!mounted || context.read<MySettings>().hidesCardPayment) return;
    try {
      final providers = await payments.providers();
      if (!mounted) return;
      setState(() => _cardApi = providers.any((p) => p.takesCardInApp));
    } catch (_) {
      // Jimgina: qator chizilmaydi.
    }
  }

  /// `GET /eshop/profile`.
  ///
  /// Faqat [ApiException] ushlanadi — boshqa istisno koddagi xato bo'ladi va
  /// jimgina yutilmasligi kerak.
  ///
  /// Bu endpointning hujjatda sanab o'tilgan **o'ziga xos biznes xatosi yo'q**
  /// (§7), shuning uchun bu yerda shox ham yo'q. Keyinchalik qo'shilsa,
  /// tekshiriladigan maydon **`businessRule`** bo'ladi, `errorCode` emas:
  /// jonli serverda u hamma biznes xatosida umumiy `DOC_BUSINESS_VIOLATION`
  /// bo'lib keladi (§0, Q92).
  Future<void> _load() async {
    final api = _api;
    if (api == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await api.profile();
      if (!mounted) return;
      // Telefon odatda kirishda saqlanadi, lekin shu versiyadan **oldin**
      // kirgan mijozda u bo'sh: o'shalar qayta kirmaguncha demo qoidasi
      // (`hidesCardPayment`) ishlamay qolardi. Profil baribir yuklanadi,
      // shuning uchun bo'shliq shu yerda to'ldiriladi.
      //
      // Server raqamni mamlakat kodi bilan, faqat raqamlar holida beradi
      // (`998901234567`, §customers) — `normalizePhone` uni kanonga
      // keltiradi. Kirishda saqlangan qiymat **qayta yozilmaydi**.
      final settings = context.read<MySettings>();
      final phone = profile.phone;
      if (settings.eshopPhone.isEmpty && phone != null && phone.isNotEmpty) {
        settings.eshopPhone = normalizePhone(phone);
        // `saveAndNotify`, `save` emas: boshqa ekranlar sozlamani
        // kuzatadi va qoida darhol kuchga kirishi kerak.
        unawaited(settings.saveAndNotify());
      }
      setState(() {
        _profile = profile;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return EshopScaffold(
      appBar: eshopAppBar(
        context,
        title: tr(context, 'home_profile'),
        centerTitle: true,
        // Eski `home.dart` da chiqish tugmasi shu yerda, profil tabining
        // `AppBar` ida turardi (`Icons.logout_outlined`), menyu ichida emas.
        actions: [
          IconButton(
            key: const Key('profile-logout'),
            tooltip: tr(context, 'profile_exit'),
            icon: const Icon(Icons.logout_outlined),
            onPressed: _confirmLogout,
          ),
        ],
      ),
      // Klient hali qurilmagan (`Eshop.instance` kutilyapti) — foydalanuvchi
      // uchun bu ham yuklanish.
      body: _api == null || (_loading && _firstLoad)
          ? const EshopLoader()
          : _body(),
    );
  }

  Widget _body() {
    final profile = _profile;
    if (profile == null) {
      return _FullScreenError(
        error: _error ?? ApiException.serverFault('profil o\'qilmadi'),
        onRetry: _load,
      );
    }
    final fields = _fieldCards(profile);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        // Eski ekran: chap/o'ng 12, tepa 4, pastda 80.
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 80),
        children: [
          const _Avatar(),
          const SizedBox(height: 16),
          // Hamma maydon `null` bo'lishi ham mumkin (javobda faqat `id`
          // kafolatlangan) — shunda bo'sh karta o'rniga qisqa izoh turadi.
          if (fields.isEmpty)
            GlassCard(
              padding: _cardPadding,
              child: Text(
                tr(context, 'no_data_found'),
                key: const Key('profile-empty'),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.grey.shade700,
                    ),
              ),
            )
          else
            for (var i = 0; i < fields.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              fields[i],
            ],
          const SizedBox(height: 24),
          ..._menuRows(),
          const SizedBox(height: 16),
          // Eski ekran: ro'yxat tagida keng `OutlinedButton`.
          OutlinedButton(
            key: const Key('profile-delete-account'),
            onPressed: _showDeleteAccountInfo,
            child: Text(tr(context, 'profile_delete_account')),
          ),
        ],
      ),
    );
  }

  /// Ikki do'kon banneri: bosilsa o'sha do'konning QR kodi ochiladi.
  ///
  /// Havola emas, QR — eski ilovadagidek: ulashish **boshqa telefonga**
  /// ko'rsatish uchun, ya'ni mijoz ekranni hamkasbiga tutadi.
  Future<void> _showShareSheet() async {
    // VIP akkauntda faqat shu qurilmaning do'koni ko'rsatiladi: iPhone'da
    // Google Play, Android'da App Store keraksiz (egasining qarori).
    // Qolgan mijozlarda ikkalasi ham turadi — ular ilovani boshqa
    // platformadagi hamkasbiga ulashishi mumkin.
    final vip = context.read<MySettings>().isVipAccount;
    final iOS = Theme.of(context).platform == TargetPlatform.iOS;
    final showGoogle = !(vip && iOS);
    final showApple = !(vip && !iOS);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(context, 'share_app'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 16),
              if (showGoogle)
                _StoreBanner(
                  key: const Key('profile-share-google'),
                  asset: 'assets/images/google_play.png',
                  onTap: () => _showQr(
                    sheet,
                    'Google Play',
                    'assets/images/qr_google_djolis.jpg',
                  ),
                ),
              if (showGoogle && showApple) const SizedBox(height: 12),
              if (showApple)
                _StoreBanner(
                  key: const Key('profile-share-apple'),
                  asset: 'assets/images/appStore.png',
                  onTap: () => _showQr(
                    sheet,
                    'App Store',
                    'assets/images/qr_djolis_appstore.jpg',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Do'kon QR kodi — eski ilovadagidek sarlavha va rasm.
  Future<void> _showQr(BuildContext sheet, String title, String asset) {
    return showDialog<void>(
      context: sheet,
      builder: (_) => AlertDialog(
        key: const Key('profile-share-qr'),
        title: Center(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
          ),
        ),
        content: Image.asset(asset, fit: BoxFit.contain),
      ),
    );
  }

  // --- Mijoz ma'lumotlari ------------------------------------------------

  /// Mijoz maydonlari — eski ekrandagidek **har biri o'z kartasida**
  /// (kichik yorliq tepada, qalin qiymat pastda).
  ///
  /// **Har karta o'z maydoni bo'lmasa chizilmaydi**: hujjat `phone`,
  /// `address`, `tin`, `priceType*` uchun "mavjudligi aniq emas" deb turibdi
  /// (ochiq bo'shliq), bo'sh yoki "—" karta esa mijozga hech narsa aytmaydi.
  /// Ko'rsatiladigan telefon: serverniki, bo'lmasa kirishda saqlangani.
  String? _phoneValue(CustomerProfile profile) {
    final fromServer = profile.phone;
    if (fromServer != null && fromServer.isNotEmpty) return fromServer;
    final stored = context.read<MySettings>().eshopPhone;
    return stored.isEmpty ? null : stored;
  }

  List<Widget> _fieldCards(CustomerProfile profile) {
    return <Widget>[
      if (profile.name != null)
        _FieldCard(
          key: const Key('profile-name'),
          label: tr(context, 'profile_store_name'),
          value: profile.name!,
        ),
      // Telefon: serverniki afzal, lekin `/eshop/profile` uni hamma
      // tenantda ham bermaydi (§7 «mavjudligi aniq emas»). Shunda
      // kirishda saqlangan raqam ko'rsatiladi — mijoz o'zi kiritgan,
      // ya'ni ishonchli.
      if (_phoneValue(profile) != null)
        _FieldCard(
          key: const Key('profile-phone'),
          label: tr(context, 'profile_phone'),
          value: _phoneValue(profile)!,
        ),
      if (profile.address != null)
        _FieldCard(
          key: const Key('profile-address'),
          label: tr(context, 'profile_address'),
          value: profile.address!,
        ),
      // Eski ekrandagi «Savdo vakili» kartasi (`baseName`): server endi uni
      // `warehouseName` sifatida beradi (N11). Yorliq eski ilovaniki.
      if (profile.warehouseName != null)
        _FieldCard(
          key: const Key('profile-warehouse'),
          label: tr(context, 'profile_base_name'),
          value: profile.warehouseName!,
        ),
      if (profile.tin != null)
        _FieldCard(
          key: const Key('profile-tin'),
          label: tr(context, 'profile_tin'),
          value: profile.tin!,
        ),
      // `priceTypeId` emas, **nomi** ko'rsatiladi: raqamli id mijoz uchun
      // ma'nosiz, shuning uchun nom bo'lmasa karta umuman chizilmaydi.
      if (profile.priceTypeName != null)
        _FieldCard(
          key: const Key('profile-price-type'),
          label: tr(context, 'profile_price_type'),
          value: profile.priceTypeName!,
        ),
      // Shartnoma uchligi **birga** tekshiriladi ([CustomerProfile.hasContract]):
      // mijozda aktiv shartnoma bo'lmasa uchalasi ham `null` bo'ladi, bittasiga
      // qarab qaror qilsak ekranda «Shartnoma № null, —» chiqib qolardi (§7).
      if (profile.hasContract) ...[
        _FieldCard(
          key: const Key('profile-contract'),
          label: tr(context, 'pay_page_contract'),
          value: trp(context, 'profile_contract_value', {
            'number': profile.contractNumber,
            'date': _formatDate(profile.contractDate!),
          }),
        ),
        _FieldCard(
          key: const Key('profile-contract-valid'),
          label: tr(context, 'profile_contract_valid'),
          value: _formatDate(profile.contractValidDate!),
        ),
      ],
    ];
  }

  // --- Menyu qatorlari ---------------------------------------------------

  /// Eski ekrandagi tartib: Til, Buyurtmalar, Mijozlar; qatorlar orasida 8.
  ///
  /// Buyurtmalar va mijozlar — eski `profile_page.dart` da shu yerda edi.
  /// Chaqiruvchi bermasa (masalan testda yoki profil alohida ochilganda)
  /// qator umuman chizilmaydi: bosilmaydigan qator ko'rsatishdan
  /// ko'rsatmaslik to'g'ri.
  List<Widget> _menuRows() {
    final settings = context.read<MySettings>();
    final openOrders = widget.onOpenOrders;
    final openClients = widget.onOpenClients;
    final openCards = widget.onOpenCards;
    final openPromotions = widget.onOpenPromotions;
    final rows = <Widget>[
      _MenuRow(
        key: const Key('profile-language'),
        icon: Icons.translate,
        label: tr(context, 'language'),
        onTap: () => _selectLanguage(settings),
      ),
      // «Мои акции» — eski ekranda tildan keyingi qator (`Icons.card_giftcard`).
      if (openPromotions != null &&
          widget.promotions?.availability == PromotionsAvailability.available)
        _MenuRow(
          key: const Key('profile-promotions'),
          icon: Icons.card_giftcard,
          label: tr(context, 'my_discounts'),
          // Eski ekranda sariq edi (`yellow.shade100`, chegara `yellow 0.3`).
          tint: Colors.yellow,
          onTap: () => openPromotions(context),
        ),
      if (openOrders != null)
        _MenuRow(
          key: const Key('profile-orders'),
          icon: Icons.reorder_sharp,
          label: tr(context, 'home_toggle_order'),
          // Eski ekranda bu qator ko'k edi (`blue.shade50`, chegara
          // `blue 0.3`) — ekranni tanib olinadigan qiladigan belgilardan biri.
          tint: Colors.blue,
          onTap: () => openOrders(context),
        ),
      if (openClients != null)
        _MenuRow(
          key: const Key('profile-clients'),
          icon: Icons.people_alt_outlined,
          label: tr(context, 'clients'),
          onTap: () => openClients(context),
        ),
      // «Ilovani ulashish» — eski `profile_page.dart` dagi blok.
      //
      // U yerda bu ochiluvchi karta edi, ichida ikkita do'kon banneri;
      // bannerga bosilsa QR rasmi chiqardi. Bu yerda qator bosilganda
      // o'sha ikki banner pastki varaqda ochiladi — qolgan menyu
      // qatorlari bilan bir xil ko'rinish, qadamlar soni esa o'sha.
      _MenuRow(
        key: const Key('profile-share'),
        icon: Icons.share,
        label: tr(context, 'share_app'),
        onTap: _showShareSheet,
      ),
      // «Bank kartalarim» — eski `profile_page.dart` dagi qatorning o'zi
      // (`Icons.credit_card_sharp`, `my_bank_cards`, o'ngda chevron).
      //
      // Demo akkauntda chizilmaydi (Q127): `MySettings.hidesCardPayment`.
      if (openCards != null &&
          _cardApi &&
          !context.watch<MySettings>().hidesCardPayment)
        _MenuRow(
          key: const Key('profile-cards'),
          icon: Icons.credit_card_sharp,
          label: tr(context, 'my_bank_cards'),
          onTap: () => openCards(context),
        ),
    ];
    return [
      for (var i = 0; i < rows.length; i++) ...[
        if (i > 0) const SizedBox(height: 8),
        rows[i],
      ],
    ];
  }

  /// Til tanlash — eski profil ekranidagi bilan **bir xil yozuv**:
  /// `settings.language` (indeks) va `settings.locale` birga o'zgaradi, so'ng
  /// `saveAndNotify()` (`profile_page.dart:899`). Ikkitasidan birini yozmasak
  /// ilovaning yarmi eski tilda qolardi: `language` indeksi menyularda,
  /// `locale` esa `Accept-Language` header'ida ishlatiladi.
  ///
  /// Ko'rinish ham eskisi: shaffof fon ustida oq yuqori-yumaloq panel,
  /// tanlangan til ko'k bilan ajratilgan, pastda «Bekor qilish».
  void _selectLanguage(MySettings settings) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) => Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.95),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 20,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  tr(context, 'language'),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 20),
                for (final lang in _languages)
                  _languageTile(sheetContext, settings, lang),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.grey.shade200,
                        foregroundColor: Colors.black87,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(15),
                        ),
                      ),
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: Text(
                        tr(context, 'gl_cancel'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 30),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _languageTile(
    BuildContext sheetContext,
    MySettings settings,
    _Language lang,
  ) {
    final selected = settings.language == lang.index;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      decoration: BoxDecoration(
        color:
            selected ? Colors.blue.withValues(alpha: 0.1) : Colors.transparent,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: selected
              ? Colors.blue.withValues(alpha: 0.3)
              : Colors.grey.withValues(alpha: 0.2),
          width: 1.5,
        ),
      ),
      child: ListTile(
        key: Key('profile-lang-${lang.code}'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        leading: Container(
          width: 45,
          height: 45,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Center(
            child: Text(lang.flag, style: const TextStyle(fontSize: 24)),
          ),
        ),
        title: Text(
          tr(context, lang.nameKey),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.blue.shade700 : Colors.black87,
          ),
        ),
        trailing: selected
            ? Icon(Icons.check_circle, color: Colors.blue.shade600, size: 24)
            : null,
        onTap: () {
          settings.language = lang.index;
          settings.locale = Locale(lang.code, lang.country);
          settings.saveAndNotify();
          Navigator.of(sheetContext).pop();
        },
      ),
    );
  }

  /// Chiqishdan oldin tasdiq so'raladi: tugma menyuning o'rtasida turadi va
  /// bexosdan bosilishi sessiyani yopib qo'yardi.
  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(context, 'profile_exit')),
        content: Text(tr(context, 'profile_logout_confirm')),
        actions: [
          TextButton(
            key: const Key('profile-logout-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr(context, 'gl_cancel')),
          ),
          TextButton(
            key: const Key('profile-logout-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              tr(context, 'profile_exit'),
              style: TextStyle(color: Colors.red.shade700),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;
    await _logout();
  }

  /// Sessiyani yopadi — `login_page.dart:312` dagi **aynan shu tartibda**.
  ///
  /// Tartib muhim: `auth.logout()` access va refresh tokenni bekor qiladi,
  /// shundan keyin push ro'yxatidan chiqish chaqiruvi `401` bilan qaytardi va
  /// qurilma serverda ro'yxatda qolib ketardi — mijoz chiqib ketgandan keyin
  /// ham push kelaverardi, bitta telefonda ikkinchi mijoz kirsa esa
  /// birinchisining buyurtmasi haqidagi xabarni ko'rardi (§13). Shuning uchun
  /// `unregisterPush` **har doim oldin** ketadi.
  ///
  /// Xato chiqishni to'xtatmaydi: `unregisterPush` va `AuthApi.logout`
  /// o'zlari xatoni yutadi, qolgan nosozlik (push tokenini o'qish, `Eshop`
  /// nusxasini qurish) esa shu yerda yutiladi. Aks holda mijoz tarmoq
  /// yiqilganida ilova ichida qamalib qolardi, sessiya esa baribir tozalangan
  /// bo'lardi.
  Future<void> _logout() async {
    final settings = context.read<MySettings>();
    try {
      final eshop = await Eshop.instance(
        languageCode: () => settings.locale.languageCode,
      );
      // Push ro'yxatidan chiqish — logout'dan OLDIN.
      //
      // Alohida `try`: `unregisterPush` o'z tarmoq xatosini yutadi, lekin
      // undan oldingi `Utils.getToken()` (FCM) yutmaydi. U yiqilsa
      // sessiyani yopmay ketsak, mijoz chiqa olmay qolardi — push ro'yxati
      // esa chiqishning sharti emas.
      try {
        await eshop.unregisterPush(await Utils.getToken());
      } catch (e) {
        debugPrint('eshop push tokeni o\'qilmadi: $e');
      }
      await eshop.auth.logout();
    } catch (e) {
      // Jimgina emas, logga: chiqishning o'zi baribir yakunlanadi.
      debugPrint('eshop chiqish: $e');
    }
    if (!mounted) return;
    widget.onLoggedOut?.call(context);
  }

  /// Hisobni o'chirish — **faqat ma'lumot dialogi**, ataylab shunday.
  ///
  /// `/eshop` da hisobni o'chiradigan endpoint **yo'q** (N10) va rejada ham
  /// yo'q, shuning uchun bu yerda "o'chirish" tugmasi bo'lishi mumkin emas:
  /// u yo hech narsa qilmasdi, yo mijozga o'chirildi deb yolg'on aytardi.
  /// Mijozga nima qilish kerakligi aytiladi — kompaniyaga murojaat. Kontaktlar
  /// eski profil ekranidan (`profile_page.dart:957`) ko'chirilgan.
  void _showDeleteAccountInfo() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('profile-delete-account-dialog'),
        title: Text(tr(context, 'profile_delete_account')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr(context, 'profile_delete_account_info')),
            const SizedBox(height: 12),
            Text(
              '+971 55 262 0505',
              style: Theme.of(dialogContext).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'djolis@djolis.com',
              style: Theme.of(dialogContext).textTheme.titleSmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('profile-delete-account-ok'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr(context, 'gl_understood')),
          ),
        ],
      ),
    );
  }
}

/// Eski profil ekranidagi ro'yxatning o'zi (`profile_page.dart:800`):
/// indekslar `MySettings.language` da saqlanadi, shuning uchun tartibi ham,
/// qiymatlari ham o'zgarmaydi — o'zgarsa, qurilmada saqlangan indeks boshqa
/// tilni ko'rsatib qolardi.
///
/// Nomlar o'z tilida yozilgan: bu ekran `AppLocalizations` ishlatmaydi
/// (qolgan `/eshop` ekranlari kabi), til nomini esa baribir o'z tilida
/// ko'rsatish to'g'ri — ruschani bilmaydigan mijoz ham "Русский" ni topadi.
class _Language {
  const _Language(
    this.index,
    this.code,
    this.country,
    this.flag,
    this.nameKey,
  );

  final int index;
  final String code;
  final String country;
  final String flag;

  /// Til nomi o'z yozuvida chiqadi (interfeys tilidan qat'i nazar), shuning
  /// uchun matn emas, tarjima kaliti.
  final String nameKey;
}

const List<_Language> _languages = [
  _Language(0, 'uz', 'UZ', '🇺🇿', 'uzbek'),
  _Language(1, 'ru', 'RU', '🇷🇺', 'russian'),
  _Language(2, 'en', 'US', '🇺🇸', 'english'),
  _Language(3, 'ar', 'AR', '🇦🇪', 'arabic'),
];

/// Eski ekrandagi avatar (`profile_page.dart`): 100x100 doira,
/// `primaryColor` fon, ingichka `grey.shade300` chiziq, ichida Djolis logotipi.
class _Avatar extends StatelessWidget {
  const _Avatar();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        key: const Key('profile-avatar'),
        width: 100,
        height: 100,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Theme.of(context).primaryColor,
          border: Border.all(color: Colors.grey.shade300, width: 2),
        ),
        child: const Padding(
          padding: EdgeInsets.all(8),
          child: Image(
            image: AssetImage('assets/images/djolis_logo.png'),
            fit: BoxFit.contain,
          ),
        ),
      ),
    );
  }
}

/// Eski ekrandagi ichki chekka: chap 16, tepa/past 12, o'ng 12.
const EdgeInsets _cardPadding = EdgeInsets.fromLTRB(16, 12, 12, 12);

/// Bitta maydon kartasi: kichik yorliq tepada, qalin qiymat pastda
/// (eski `bodySmall` / `bodyMedium` + `w800`).
class _FieldCard extends StatelessWidget {
  const _FieldCard({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return GlassCard(
      padding: _cardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(
            value,
            style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

/// Menyu qatori: chapda ikonka, o'rtada yorliq, o'ngda chevron — har biri
/// o'z shisha kartasida (eski ekran). [tint] berilsa karta shu rangda
/// bo'yaladi (eski «Buyurtmalar» ko'k edi).
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tint,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      tint: tint,
      // Eski chegara: rangli qatorda `rang 0.3`, oddiyda oq `0.3`.
      borderColor: tint?.withValues(alpha: 0.3),
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
      child: Row(
        children: [
          Icon(icon),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
    );
  }
}

class _FullScreenError extends StatelessWidget {
  const _FullScreenError({required this.error, required this.onRetry});

  final ApiException error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.cloud_off_outlined,
                size: 56, color: Colors.grey.shade500),
            const SizedBox(height: 16),
            Text(
              tr(context, 'profile_load_failed'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              // Server matni allaqachon tarjima qilingan — qayta yozilmaydi.
              error.message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.grey.shade700,
                  ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              key: const Key('profile-retry'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(tr(context, 'gl_retry')),
            ),
          ],
        ),
      ),
    );
  }
}

final DateFormat _dayFormat = DateFormat('dd.MM.yyyy');

/// Sana — faqat kun. Qiymat UTC-bayroqli devor-soat (`core/parsing.dart`):
/// `toLocal()` chaqirilmaydi, maydonlar bo'yicha formatlanadi.
String _formatDate(DateTime value) => _dayFormat.format(value);

/// Do'kon banneri — eski ekrandagidek 60 balandlikda, butun kenglikda.
class _StoreBanner extends StatelessWidget {
  const _StoreBanner({super.key, required this.asset, required this.onTap});

  final String asset;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: SizedBox(
        height: 60,
        width: double.infinity,
        child: Image.asset(asset, fit: BoxFit.contain),
      ),
    );
  }
}
