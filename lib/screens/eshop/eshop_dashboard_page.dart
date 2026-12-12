import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../api/cards_api.dart';
import '../../api/cash_payment_qr_api.dart';
import '../../api/consignment_api.dart';
import '../../api/dashboard_api.dart';
import '../../api/online_payments_api.dart';
import '../../api/orders_api.dart';
import '../../api/payments_api.dart';
import '../../core/api_exception.dart';
import '../../core/cashback_rate_store.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/mysettings.dart';
import '../../core/promotions_store.dart';
import '../../core/sales_hold_store.dart';
import '../../models/cash_payment_qr.dart';
import '../../models/consignment.dart';
import '../../models/cashback.dart';
import '../../models/credit_limit.dart';
import '../../models/debt_amount.dart';
import '../../models/payment_provider.dart';
import '../../models/timeline_entry.dart';
import 'eshop_card_book_page.dart';
import 'eshop_card_payment_page.dart';
import 'eshop_cash_qr_page.dart';
import 'eshop_consignment_page.dart';
import 'eshop_free_label.dart';
import 'eshop_payment_page.dart';
import 'eshop_sales_hold_banner.dart';
import 'eshop_theme.dart';
import '../../core/currency.dart';

/// Yangi `/eshop` backendining dashboard ekrani (§6, `ESHOP_API_DASHBOARD.md`).
///
/// ## Yagona endpoint yo'q
///
/// Hujjatda bitta "dashboard" chaqiruvi **yo'q** (§6): ekran to'rtta mustaqil
/// so'rovdan yig'iladi — `GET /eshop/debt`, `GET /eshop/credit-limit`,
/// `GET /eshop/cashback`, `GET /eshop/cashback/campaigns` va
/// `GET /eshop/timeline`. Ular **parallel** yuboriladi (`Future.wait` emas,
/// har biri o'zi; pastga qarang).
///
/// ## Plitka xatosi — qaror va sababi
///
/// Hujjat bu haqda **hech narsa aytmaydi** ("Ochiq bo'shliqlar → Ekran
/// darajasida"), shuning uchun qaror shu yerda yozib qo'yiladi:
///
/// **Bitta chaqiruvning yiqilishi butun ekranni bo'shatmaydi.** Har plitka o'z
/// holatini ([_Slot]) yuritadi: yuklangani chiziladi, yiqilgani esa **o'zining
/// kichik xato holatiga** tushadi va **faqat o'sha chaqiruvni** qayta
/// yuboradigan "Qayta urinish" tugmasini ko'rsatadi.
///
/// Nega shunday: chaqiruvlar bir-biriga bog'liq emas va ularning mazmuni ham
/// har xil. `timeline` yiqilgani uchun mijozga qarzini ko'rsatmaslik — bor
/// ma'lumotni yashirish bo'lardi; teskarisiga, hammasini bitta
/// `Future.wait` ga bog'lab birinchi xatoda butun ekranni xato holatiga
/// o'tkazish esa eng ishonchsiz endpointni butun dashboardning shartiga
/// aylantirardi. Umumiy "Qayta urinish" ham to'g'ri kelmaydi: u ishlagan
/// to'rtta chaqiruvni ham sababsiz qaytadan yuborardi.
///
/// ## Polling yo'q
///
/// Legacy dashboard `get-dash` ni **5 soniyada** qayta so'rardi; §21.9 buni
/// **taqiqlaydi** va `ESHOP_API_DASHBOARD.md` §6 ni takrorlaydi: yangilash
/// faqat **ekran ochilganda** va **pull-to-refresh** da bo'ladi (buyurtma va
/// to'lovdan keyin ham, lekin ular boshqa ekranlar). Shuning uchun bu faylda
/// `Timer`, `Stream.periodic` yoki `AnimatedBuilder` bilan takrorlanadigan
/// so'rov **yo'q** va qo'shilmaydi ham.
///
/// ## Omborsiz mijoz
///
/// Bu endpointlarning hech biri `409 ESHOP_NO_ROUTE_WAREHOUSE` qaytarmaydi
/// (Q126) — ombor biriktirilmagan mijoz ham **butun dashboard'ni** ko'radi.
/// Katalogdagi to'liq ekranli "ombor yo'q" holati bu yerga **ko'chirilmaydi**:
/// u bu ekranda hech qachon ishlamaydi va faqat o'lik shox bo'lib qolardi.
///
/// ## Bu ekranda ataylab QURILMAGAN narsalar
///
/// Quyidagilar "unutib qoldirilgan" emas — ular **yo'q**, va qaytarib
/// qo'yilmaydi:
///
/// - **Foyda bloki** (`foyda_utgan`, `foyda_shu`, `foyda_cashback_*`):
///   endpointi **yo'q** va rejada ham yo'q — clinic margin dashboard
///   end-customer 5-fazadan keyinga qoldirilgan, sanasiz (**N3, Q140,
///   Q90.2**). Raqamni `cashback/history` dan "chamalab" chiqarish ham
///   mumkin emas: foyda qismi u yerda yo'q.
/// - **Sverka akti / hisob-fakturalar / to'lovlar ro'yxati qatorlari**: bular
///   §11 da va bu blokdan **tashqarida** — **v1.1**. Shu sababli ularning
///   joyiga bo'sh qator ham qo'yilmagan.
/// - **To'lov tugmalari** (`POST /eshop/debt/payment`, karta to'lovlari, §9.4,
///   §8.5.6): keyingi bosqich. Legacy dashboard'dagi "To'lash" dialoglari
///   shuning uchun ko'chirilmagan.
/// - **Valyuta konvertatsiyasi**: legacy app `curRate` bilan summalarni o'zi
///   so'mga o'girib, 500 so'mgacha yaxlitlardi. **Q90.11 bo'yicha bu
///   yakuniy taqiqlangan** — server ikkala summani ham o'zi qaytaradi.
///   Shuning uchun bu faylda hech bir summa boshqa valyutaga o'girilmaydi va
///   valyutalar qo'shilmaydi: har qator o'z `currencyId` si bilan chiziladi.
class EshopDashboardPage extends StatefulWidget {
  const EshopDashboardPage({
    super.key,
    this.api,
    this.ordersApi,
    this.paymentsApi,
    this.cardsApi,
    this.onlinePaymentsApi,
    this.cashQrApi,
    this.consignmentApi,
    this.salesHold,
    this.promotions,
    this.onOpenPromotions,
    this.cashbackRate,
  });

  /// Kunlik kurs (`/eshop/cashback/rate`): faqat so'mda kelgan to'lov (Ipak
  /// Yo'li, Payme, …) lentada buyurtma valyutasiga (dollarga) o'girib
  /// ko'rsatiladi, ostida asl so'm summasi (egasining qarori, 2026-12-12).
  /// Server lentada dollar summasini bermaydi; kurs yo'q bo'lsa faqat so'm.
  final CashbackRateStore? cashbackRate;

  /// Testlar o'z klientini beradi; `null` bo'lsa [Eshop.instance] ustida
  /// quriladi.
  final DashboardApi? api;

  /// Kredit limiti `GET /eshop/credit-limit` dan keladi va u
  /// [OrdersApi.creditLimit] da turadi (checkout bilan bitta endpoint).
  /// `DashboardApi` da uning nusxasi **yo'q** va yaratilmaydi ham: bir
  /// endpointning ikkita qobig'i ikkita xil javob o'qishiga olib kelardi.
  ///
  /// `null` bo'lsa [api] bilan bir xil klient ustida quriladi.
  final OrdersApi? ordersApi;

  /// Faqat **qaysi to'lov ekrani ochilishini** hal qilish uchun:
  /// `payment-providers` dan `cardApi` bayrog'i o'qiladi (§8.5.2).
  final PaymentsApi? paymentsApi;

  /// Karta to'lovi ekraniga uzatiladi (§8.5.6 / §8.5.7). `null` bo'lsa
  /// o'sha ekran ularni [Eshop.instance] ustida o'zi quradi.
  final CardsApi? cardsApi;
  final OnlinePaymentsApi? onlinePaymentsApi;

  /// «QR orqali naqd to'lash» (§9.6) — naqd to'lovni QR bilan tasdiqlash. Faqat
  /// `config.enabled` kelganda qator chiziladi; `null` bo'lsa
  /// [Eshop.instance] ustida quriladi.
  final CashPaymentQrApi? cashQrApi;

  /// Konsignatsiya (§23) — kelayotgan yetkazmani tasdiqlash. Bo'lim faqat
  /// `config.enabled` kelganda chiziladi.
  final ConsignmentApi? consignmentApi;

  /// «Blok» holati (2026-12-03): blokda logotip ostida banner chiziladi.
  /// `null` — banner yo'q.
  final SalesHoldStore? salesHold;

  /// «Мои акции» bo'limi — «To'lov» va «Ma'lumotlar» orasida. Server
  /// aksiyalarni bilsa va ro'yxat bo'sh bo'lmasa, hamda [onOpenPromotions]
  /// berilgan bo'lsa chiziladi.
  final PromotionsStore? promotions;
  final void Function(BuildContext)? onOpenPromotions;

  @override
  State<EshopDashboardPage> createState() => _EshopDashboardPageState();
}

/// Bitta plitkaning holati: qiymat, xato va "yuklanmoqda".
///
/// Uchalasi birga saqlanadi, chunki yangilashda eski qiymat ekranda qolishi
/// kerak: xato kelganda ham [value] tashlanmaydi.
class _Slot<T> {
  const _Slot({this.value, this.error, this.loading = false});

  final T? value;
  final ApiException? error;
  final bool loading;

  /// Birinchi muvaffaqiyatli javob kelganmi.
  bool get hasValue => value != null;

  /// Hech narsa yuklanmagan va xato ham yo'q — birinchi yuklanish.
  bool get isFirstLoad => value == null && error == null;

  _Slot<T> loadingAgain() => _Slot<T>(value: value, loading: true);

  _Slot<T> withValue(T next) => _Slot<T>(value: next);

  /// Xato kelganda eski qiymat saqlanadi: eskirgan raqam bo'sh plitkadan
  /// foydaliroq, lekin xato baribir ko'rsatiladi.
  _Slot<T> withError(ApiException e) => _Slot<T>(value: value, error: e);
}

class _EshopDashboardPageState extends State<EshopDashboardPage> {
  DashboardApi? _api;
  OrdersApi? _ordersApi;

  /// Ilovada terilgan kartani oladigan gateway (§8.5.6), topilsa.
  ///
  /// Bayroqning o'zi emas, **qatorning o'zi** saqlanadi: karta ekraniga
  /// gateway valyutasi ham kerak — to'lov o'sha valyutada yechiladi
  /// (IYB da so'm), qarz esa boshqa valyutada bo'lishi mumkin.
  ///
  /// Javob kelmaguncha `null` — bank sahifasi oqimi ochiladi.
  PaymentProvider? _cardGateway;

  /// «QR orqali naqd to'lash» sozlamasi (§9.6). `null` — hali o'qilmagan; o'qilmaguncha
  /// qator chizilmaydi.
  CashQrConfig? _cashQr;

  /// Konsignatsiya sozlamasi (§23). `null` — hali o'qilmagan.
  ConsignmentConfig? _consignment;

  /// Sozlamani o'qigan klient — tasdiqlangach belgini yangilash uchun
  /// o'shaning o'zi qayta ishlatiladi.
  ConsignmentApi? _consignmentApi;

  bool get _cardApi => _cardGateway != null;

  _Slot<List<DebtAmount>> _debt = const _Slot();
  _Slot<CreditLimit> _creditLimit = const _Slot();
  _Slot<List<CashbackWallet>> _cashback = const _Slot();
  _Slot<List<CashbackCampaign>> _campaigns = const _Slot();
  _Slot<TimelineFeed> _timeline = const _Slot();

  @override
  void initState() {
    super.initState();
    _watchPromotions(null, widget.promotions);
    widget.cashbackRate?.addListener(_rateChanged);
    unawaited(widget.cashbackRate?.refresh());
    final injected = widget.api;
    final injectedOrders = widget.ordersApi;
    if (injected != null && injectedOrders != null) {
      _api = injected;
      _ordersApi = injectedOrders;
      // Ekran ochilganda majburiy yangilash (§6). Bu **yagona** avtomatik
      // yuklash: undan keyin so'rov faqat foydalanuvchi tortganda ketadi.
      _loadAll();
      unawaited(_loadCardApi(widget.paymentsApi));
      unawaited(_loadCashQr(widget.cashQrApi));
      unawaited(_loadConsignment(widget.consignmentApi));
    } else {
      _bootstrap();
    }
  }

  @override
  void didUpdateWidget(covariant EshopDashboardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Aksiyalar store'i savat bilan birga keyinroq quriladi.
    if (oldWidget.promotions != widget.promotions) {
      _watchPromotions(oldWidget.promotions, widget.promotions);
    }
    if (oldWidget.cashbackRate != widget.cashbackRate) {
      oldWidget.cashbackRate?.removeListener(_rateChanged);
      widget.cashbackRate?.addListener(_rateChanged);
      unawaited(widget.cashbackRate?.refresh());
    }
  }

  void _rateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.promotions?.removeListener(_promotionsChanged);
    widget.cashbackRate?.removeListener(_rateChanged);
    super.dispose();
  }

  void _watchPromotions(PromotionsStore? old, PromotionsStore? next) {
    old?.removeListener(_promotionsChanged);
    if (next == null) return;
    next.addListener(_promotionsChanged);
    unawaited(next.load());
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
      _api = widget.api ?? DashboardApi(eshop.client);
      _ordersApi = widget.ordersApi ?? OrdersApi(eshop.client);
    });
    unawaited(_loadCardApi(widget.paymentsApi ?? PaymentsApi(eshop.client)));
    unawaited(
        _loadCashQr(widget.cashQrApi ?? CashPaymentQrApi(eshop.client)));
    unawaited(
        _loadConsignment(widget.consignmentApi ?? ConsignmentApi(eshop.client)));
    await _loadAll();
  }

  /// To'lov qatori qaysi ekranni ochishini hal qiladi.
  ///
  /// Boshqa plitkalardan **ajratilgan** va ularni kutib turmaydi: bu
  /// qo'shimcha so'rov, ya'ni u sekin bo'lsa ham dashboard o'z vaqtida
  /// chiziladi.
  ///
  /// Xato ko'rsatilmaydi: bayroq noma'lum bo'lsa bank sahifasi oqimi
  /// ochiladi. U allaqachon ishlayotgan yo'l, shuning uchun xavfsiz tomon
  /// aynan shu — mijoz hech bo'lmasa to'lay oladi.
  Future<void> _loadCardApi(PaymentsApi? payments) async {
    if (payments == null) return;
    try {
      final providers = await payments.providers();
      if (!mounted) return;
      PaymentProvider? gateway;
      for (final p in providers) {
        if (p.takesCardInApp) {
          gateway = p;
          break;
        }
      }
      setState(() => _cardGateway = gateway);
    } catch (_) {
      // Jimgina: bank sahifasi oqimi qoladi.
    }
  }

  /// «QR orqali naqd to'lash» yoqilganmi (§9.6).
  ///
  /// Alohida va kutilmasdan: bu ham qo'shimcha chaqiruv. Xato ko'rsatilmaydi
  /// — `CashPaymentQrApi.config` har qanday xatoni «o'chiq» deb qaytaradi,
  /// ya'ni deploygacha (`404`) Main tab avvalgidek chiziladi.
  Future<void> _loadCashQr(CashPaymentQrApi? api) async {
    if (api == null) return;
    final config = await api.config();
    if (!mounted) return;
    setState(() => _cashQr = config);
  }

  /// Konsignatsiya bo'limi yoqilganmi (§23).
  ///
  /// `_loadCashQr` kabi alohida va kutilmasdan: xato ko'rsatilmaydi, chunki
  /// `ConsignmentApi.config` har qanday xatoni «o'chiq» deb qaytaradi.
  Future<void> _loadConsignment(ConsignmentApi? api) async {
    if (api == null) return;
    _consignmentApi = api;
    final config = await api.config();
    if (!mounted) return;
    setState(() => _consignment = config);
  }

  /// Hamma plitkani **parallel** yuklaydi.
  ///
  /// Har chaqiruv o'z xatosini o'zi ushlaydi, shuning uchun biri yiqilsa
  /// qolganlari to'xtamaydi va o'z javobini ekranga chiqaradi. `Future.wait`
  /// faqat pull-to-refresh spinnerini to'g'ri vaqtda yopish uchun kutiladi —
  /// unga xato chiqmaydi.
  Future<void> _loadAll() => Future.wait<void>([
        // Pastga tortish blok holatini ham yangilaydi: ofis uni web'da
        // istalgan payt oladi va push kelmaydi.
        if (widget.salesHold != null) widget.salesHold!.refresh(),
        if (widget.promotions != null) widget.promotions!.load(force: true),
        if (widget.cashbackRate != null) widget.cashbackRate!.refresh(),
        _loadDebt(),
        _loadCreditLimit(),
        _loadCashback(),
        _loadCampaigns(),
        _loadTimeline(),
      ]);

  /// Bitta plitkaning yuklanishi: holatni o'rnatish, chaqirish, natijani
  /// yozish. Faqat [ApiException] ushlanadi — boshqa istisno koddagi xato
  /// bo'ladi va jimgina yutilmasligi kerak.
  Future<void> _load<T>(
    _Slot<T> Function() read,
    void Function(_Slot<T>) write,
    Future<T> Function() call,
  ) async {
    if (!mounted) return;
    setState(() => write(read().loadingAgain()));
    try {
      final value = await call();
      if (!mounted) return;
      setState(() => write(read().withValue(value)));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => write(read().withError(e)));
    }
  }

  Future<void> _loadDebt() => _load<List<DebtAmount>>(
        () => _debt,
        (s) => _debt = s,
        () => _api!.debt(),
      );

  Future<void> _loadCreditLimit() => _load<CreditLimit>(
        () => _creditLimit,
        (s) => _creditLimit = s,
        () => _ordersApi!.creditLimit(),
      );

  /// **Hamma** hamyon o'qiladi, birinchisi emas: kompaniya keshbek valyutasini
  /// almashtirgan bo'lsa eski valyutadagi hamyon ham qator bo'lib keladi va
  /// hujjat hammasini ko'rsatishni talab qiladi (§3).
  Future<void> _loadCashback() => _load<List<CashbackWallet>>(
        () => _cashback,
        (s) => _cashback = s,
        () => _api!.cashbackWallets(),
      );

  Future<void> _loadCampaigns() => _load<List<CashbackCampaign>>(
        () => _campaigns,
        (s) => _campaigns = s,
        () => _api!.cashbackCampaigns(),
      );

  Future<void> _loadTimeline() => _load<TimelineFeed>(
        () => _timeline,
        (s) => _timeline = s,
        () => _api!.timeline(),
      );

  /// Ekran birinchi marta ochilyapti: hali hech bir plitka javob ham, xato ham
  /// olmagan. Shundagina to'liq ekranli spinner chiziladi — keyin hech qachon,
  /// chunki yangilash paytida ekrandagi raqamlarni spinner bilan almashtirish
  /// mijozdan bor ma'lumotni olib qo'yardi.
  bool get _firstLoad =>
      _debt.isFirstLoad &&
      _creditLimit.isFirstLoad &&
      _cashback.isFirstLoad &&
      _campaigns.isFirstLoad &&
      _timeline.isFirstLoad;

  @override
  Widget build(BuildContext context) {
    return EshopScaffold(
      // Sarlavhasiz: eski "Asosiy" ekranda `AppBar` yo'q edi, tepada logotip
      // turardi. Status bar ostiga tushmaslik uchun `SafeArea`.
      body: SafeArea(
        bottom: false,
        // Klient hali qurilmagan (Eshop.instance kutilyapti) — foydalanuvchi
        // uchun bu ham yuklanish.
        child: _api == null || _firstLoad ? const EshopLoader() : _content(),
      ),
    );
  }

  Widget _content() {
    final payable = _payableDebts();
    final prepayment = payable.isEmpty ? _prepaymentCurrency() : null;
    // Demo akkauntda «Karta bilan to'lov» bo'limi butunlay chizilmaydi
    // (Q127): `MySettings.hidesCardPayment` ga qarang.
    // `watch`: telefon ilova ochilgandan keyin kelishi mumkin
    // (`EshopShell._ensurePhone`) — o'shanda bo'lim o'zi yo'qolsin.
    final hideCard = context.watch<MySettings>().hidesCardPayment;
    // «QR orqali naqd to'lash» (§9.6) — qarzga bog'liq emas: mijoz qarzi bo'lmasa ham
    // agentga pul berib, uni tasdiqlashi mumkin.
    //
    // Demo akkaunt bu yerda tekshirilmaydi: qator quyidagi `hideCard`
    // shoxining **ichida** turadi, ya'ni u bilan birga yo'qoladi. Egasining
    // qarori (2026-11-09): VIP mijozda hamma to'lov qismi yashirin —
    // «QR orqali naqd to'lash» ham, garchi u karta emas, naqd bo'lsa ham.
    final showCashQr = _cashQr?.enabled ?? false;
    // Konsignatsiya (§23) — to'lov emas, shuning uchun demo akkauntda ham
    // yashirilmaydi: unda pul ham, qarz ham yo'q, faqat «tovar yetib keldi»
    // tasdig'i.
    final consignment = _consignment;
    final showConsignment = consignment?.enabled ?? false;
    return RefreshIndicator(
      // Pastga tortish — **hammasini** qayta o'qiydi, yiqilgan plitkalarni
      // ham. Bu va `initState` dagi chaqiruv — yagona yuklash nuqtalari.
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
        children: [
          // Eski ekran tartibi: logotip → uchta kartali qator → "To'lov" →
          // "Ma'lumotlar" (`dashboard_page.dart` @ `4c5b034^`).
          Center(
            child: Image.asset('assets/images/djolis_logo.png', width: 95),
          ),
          const SizedBox(height: 15),
          // «Yangi buyurtmalar to'xtatilgan» (2026-12-03) — eski ekranda
          // bunday element yo'q edi; egasining qarori: hujjat aytganidek
          // asosiy ekranda, eng ko'rinadigan joyda. Qarz to'lash qatori
          // o'zgarmaydi — blokdan chiqishning odatiy yo'li aynan shu.
          SalesHoldBanner(store: widget.salesHold),
          // Kampaniya banneri eski ekranda yangiliklar karuseli turgan joyda.
          _campaignBanner(),
          // Tartib eski dashboarddagidek: **keshbek → qarz → kredit limiti**
          // (`dashboard_page.dart:180`, `:223`, `:333`), bitta gorizontal
          // qatorda teng kenglikdagi uchta karta.
          //
          // Faqat ma'lumoti qolgan kartalar bor: foyda bloki (N3, Q140) va
          // sverka qatorlari (v1.1) orasida emas, umuman yo'q.
          _statRow(),
          // Yiqilgan chaqiruvning xatosi kartaning o'rnida emas, qator ostida:
          // kartaning uchdan bir kengligiga sarlavha, matn va tugma sig'maydi.
          // Boshqa kartalar bundan o'zgarmaydi.
          ..._statErrors(),
          _creditLimitWarning(),
          // Musbat qarz bor: har valyutaga bitta qator, summasi oldindan
          // to'ldirilgan holda.
          //
          // Musbat qarz **yo'q** bo'lsa ham bitta qator qoladi: §9.4.1
          // qisman to'lovni ham, **oldindan to'lovni** ham ruxsat etadi va
          // server `amount > 0` bo'lgan har qanday summani qabul qiladi.
          // Avval bu qator butunlay yashirilardi, ya'ni qarzini to'lab
          // bo'lgan mijoz uchun to'lov yo'li umuman yo'qolardi.
          if (hideCard)
            // Demo akkaunt: sarlavha ham, qator ham yo'q.
            const SizedBox.shrink()
          else ...[
            if (payable.isNotEmpty || prepayment != null || showCashQr)
              _sectionHeading(tr(context, 'dash_pay')),
            if (payable.isNotEmpty)
              ...[
                for (final row in payable)
                  _paymentRow(row, showCurrency: payable.length > 1),
              ]
            else if (prepayment != null)
              // Summa nol bilan uzatiladi: to'lov ekrani maydonni **bo'sh**
              // ochadi va mijoz o'zi yozmaguncha tugma yonmaydi.
              _paymentRow(
                DebtAmount(currencyId: prepayment, amount: 0),
                showCurrency: false,
              ),
            if (showCashQr) _cashQrRow(),
          ],
          if (_showPromotions) ...[
            _sectionHeading(tr(context, 'my_discounts')),
            _promotionsRow(),
          ],
          if (showConsignment) ...[
            _sectionHeading(tr(context, 'cons_section')),
            _consignmentRow(consignment!),
          ],
          _sectionHeading(tr(context, 'dash_info')),
          _timelineSection(),
        ],
      ),
    );
  }

  /// Bo'lim sarlavhasi — eski `dash_pay` / `dash_info`: 14, qalin, to'q ko'k.
  Widget _sectionHeading(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 4),
      child: Text(
        text,
        textAlign: TextAlign.left,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          color: Color.fromRGBO(26, 58, 93, 1),
          fontSize: 14,
        ),
      ),
    );
  }

  // --- Kampaniya banneri -------------------------------------------------

  /// `GET /eshop/cashback/campaigns` bo'sh bo'lsa **hech narsa** chizilmaydi
  /// (§4): bo'sh banner "bugun aksiya yo'q" degan yangi xabar bo'lardi, hujjat
  /// esa buni talab qilmaydi.
  ///
  /// Ro'yxat serverda **eng katta foiz birinchi** bo'lib tartiblangan va
  /// qayta tartiblanmaydi — banner uchun birinchi qator olinadi.
  ///
  /// Kampaniya xatosi **banner o'rnida ko'rsatilmaydi**: aksiya bor-yo'qligi
  /// noma'lum bo'lsa, "yuklanmadi" qutisi ekranning eng tepasini egallab,
  /// qarz va keshbekni pastga surib yuborardi. Xato jim o'tkazib yuborilmaydi
  /// ham — u pastdagi plitkalar bilan bir xil "qayta urinish" oladi.
  Widget _campaignBanner() {
    final error = _campaigns.error;
    if (error != null && !_campaigns.hasValue) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _TileError(
          key: const Key('dashboard-campaigns-error'),
          title: tr(context, 'dash_campaigns_failed'),
          message: error.message,
          retryKey: const Key('dashboard-campaigns-retry'),
          onRetry: _loadCampaigns,
        ),
      );
    }

    final campaigns = _campaigns.value;
    if (campaigns == null || campaigns.isEmpty) return const SizedBox.shrink();
    final top = campaigns.first;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassCard(
        key: const Key('dashboard-campaign-banner'),
        padding: const EdgeInsets.all(14),
        // Eski dizaynda aksiya bloki sariq yuzada edi — shisha kartada ham
        // shu ma'no saqlanadi.
        tint: Colors.amber,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassCardTitle(
              icon: Icons.card_giftcard_outlined,
              // Nomi bo'lmasa o'ylab topilmaydi — umumiy sarlavha.
              title: top.name ?? tr(context, 'dash_campaign_default'),
              color: Colors.amber.shade900,
            ),
            // Foiz faqat kelganda. Kampaniya foizi narxga **ilovada
            // qo'shilmaydi** (§9.3) — bu shunchaki e'lon matni.
            if (top.extraPercent != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  trp(context, 'dash_campaign_today', {
                    'percent': _percent(top.extraPercent!),
                  }),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.amber.shade900,
                      ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // --- Uchta karta qatori ------------------------------------------------

  /// Keshbek, qarz va kredit limiti kartalari: bitta qator, teng kenglik,
  /// teng balandlik. Ma'lumoti yo'q karta (hali yuklanmagan, yiqilgan yoki
  /// `hasLimit: false`) qatorga kirmaydi.
  Widget _statRow() {
    final cards = [_cashbackCard(), _debtCard(), _creditLimitCard()]
        .whereType<Widget>()
        .toList();
    if (cards.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: cards[i]),
            ],
          ],
        ),
      ),
    );
  }

  /// Qiymati hali yo'q va xato kelgan kartalarning kichik xato bloklari.
  List<Widget> _statErrors() {
    Widget padded(Widget child) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: child,
        );

    final cashbackError = _cashback.error;
    final debtError = _debt.error;
    final limitError = _creditLimit.error;
    return [
      if (cashbackError != null && !_cashback.hasValue)
        padded(_TileError(
          key: const Key('dashboard-cashback-error'),
          title: tr(context, 'dash_cashback_failed'),
          message: cashbackError.message,
          retryKey: const Key('dashboard-cashback-retry'),
          onRetry: _loadCashback,
        )),
      if (debtError != null && !_debt.hasValue)
        padded(_TileError(
          key: const Key('dashboard-debt-error'),
          title: tr(context, 'dash_debt_failed'),
          message: debtError.message,
          retryKey: const Key('dashboard-debt-retry'),
          onRetry: _loadDebt,
        )),
      if (limitError != null && !_creditLimit.hasValue)
        padded(_TileError(
          key: const Key('dashboard-credit-limit-error'),
          title: tr(context, 'dash_limit_failed'),
          message: limitError.message,
          retryKey: const Key('dashboard-credit-limit-retry'),
          onRetry: _loadCreditLimit,
        )),
    ];
  }

  // --- Qarz --------------------------------------------------------------

  /// Qarz kartasi: **har valyutaga bitta blok** (§1, Q66).
  ///
  /// Mijozda bir nechta valyutada qarz bo'lishi mumkin, shuning uchun ro'yxat
  /// bitta raqamga siqilmaydi va valyutalar **qo'shilmaydi** (kurs yo'q,
  /// Q90.11). Bitta valyutada karta eski ekrandagidek: yorliq, raqam, birlik.
  ///
  /// `amount == 0` qatorlar yashiriladi ("Ochiq bo'shliqlar"): "0 USD" kartasi
  /// mijozga hech narsa aytmaydi. Ishora ma'noli — musbat = qarzdor, manfiy =
  /// oldindan to'lov. Oldindan to'lov asosiy ekranda **ko'rsatilmaydi**
  /// (egasining qarori, 2026-12-12): faqat shu bo'lsa — «qarz yo'q».
  Widget? _debtCard() {
    final debts = _debt.value;
    if (debts == null) return null;
    final rows = debts.where((d) => d.amount > 0).toList();

    return _StatCard(
      key: const Key('dashboard-debt'),
      stale: _debt.error != null,
      blocks: rows.isEmpty
          ? [
              _StatBlock(
                label: tr(context, 'dash_debt'),
                message: tr(context, 'dash_no_debt'),
                labelColor: _grayNumber,
                unitColor: _grayText,
                valueColor: _grayNumber,
              ),
            ]
          : [for (final row in rows) _debtBlock(row)],
    );
  }

  _StatBlock _debtBlock(DebtAmount row) {
    // Ishora matn bilan aytiladi, summa esa modul sifatida chiziladi: "−190
    // USD" ni mijoz "qarzim minus" deb o'qishi noaniq edi.
    final prepaid = row.amount < 0;
    return _StatBlock(
      label: tr(context, prepaid ? 'dash_prepaid' : 'dash_owed'),
      value: _money(row.amount.abs(), null),
      unit: currencyLabel(row.currencyId),
      labelColor: prepaid ? _greenNumber : _redNumber,
      valueColor: prepaid ? _greenNumber : _redNumber,
      unitColor: prepaid ? _greenText : _redText,
    );
  }

  // --- To'lov ------------------------------------------------------------

  /// To'lanadigan (musbat) qarzlar — har valyutaga bittadan.
  List<DebtAmount> _payableDebts() =>
      (_debt.value ?? const <DebtAmount>[]).where((d) => d.amount > 0).toList();

  /// Musbat qarz bo'lmaganda oldindan to'lov qaysi valyutada ketadi.
  ///
  /// `payDebt` `currencyId` siz serverga **umuman ketmaydi** (`ArgumentError`,
  /// Q60: valyutasiz summa boshqa qarzga tushib ketardi), shuning uchun
  /// valyutani aniqlab bo'lmasa qator ham chizilmaydi — ishlamaydigan tugma
  /// ko'rsatishdan ko'ra yo'qligi ma'qul.
  ///
  /// Manba tartibi: avval qarz ro'yxatining o'zi (summasi manfiy bo'lsa ham,
  /// bu mijoz haqiqatan ishlaydigan hisob valyutasi), keyin kredit limiti.
  String? _prepaymentCurrency() {
    final debts = _debt.value;
    if (debts != null && debts.isNotEmpty) {
      final currency = debts.first.currencyId;
      if (currency.isNotEmpty) return currency;
    }
    final limit = _creditLimit.value?.currencyId;
    return (limit != null && limit.isNotEmpty) ? limit : null;
  }

  /// "Karta bilan to'lov" qatori — eski `IYB` qatori: oq kvadratda karta
  /// belgisi, nom va "Uzcard, Humo", o'ngda aylana ichida chevron.
  ///
  /// Yangi yo'l o'ylab topilmagan: bosilganda eski "qarzni to'lash" tugmasi
  /// ochgan [EshopPaymentPage.forDebt] ochiladi. Bir nechta valyutada qarz
  /// bo'lsa, qatorlar ajralishi uchun kichik yozuvga valyuta kodi qo'shiladi.
  Widget _paymentRow(DebtAmount row, {required bool showCurrency}) {
    final primary = Theme.of(context).primaryColor;
    return GlassCard(
      key: Key('dashboard-pay-${row.currencyId}'),
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      borderRadius: 24,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
      onTap: () => _openDebtPayment(row),
      child: Row(
        children: [
          const GlassSlot(
            padding: EdgeInsets.all(12),
            borderRadius: 14,
            borderColor: Colors.white,
            child: Icon(Icons.credit_card_rounded, color: Colors.black, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr(context, 'card_payment'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: primary,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  showCurrency && currencyLabel(row.currencyId).isNotEmpty
                      ? 'Uzcard, Humo · ${currencyLabel(row.currencyId)}'
                      : 'Uzcard, Humo',
                  style: const TextStyle(fontSize: 13, color: Colors.black),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.6),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.arrow_forward_ios_rounded,
              color: primary,
              size: 16,
            ),
          ),
        ],
      ),
    );
  }

  bool get _showPromotions {
    final store = widget.promotions;
    return widget.onOpenPromotions != null &&
        store != null &&
        store.availability == PromotionsAvailability.available &&
        store.items.isNotEmpty;
  }

  /// «Мои акции» qatori — karta to'lovi qatori bilan bir xil ko'rinishda:
  /// sovg'a belgisi, nom, ostida aksiyalar nomlari, o'ngda chevron. Soni
  /// belgida ko'rsatiladi.
  Widget _promotionsRow() {
    final primary = Theme.of(context).primaryColor;
    final items = widget.promotions!.items;
    return GlassCard(
      key: const Key('dashboard-promotions'),
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      borderRadius: 24,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
      onTap: () => widget.onOpenPromotions!(context),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              const GlassSlot(
                padding: EdgeInsets.all(12),
                borderRadius: 14,
                borderColor: Colors.white,
                child: Icon(Icons.card_giftcard_rounded,
                    color: Colors.black, size: 28),
              ),
              Positioned(
                right: -6,
                top: -6,
                child: Container(
                  key: const Key('dashboard-promotions-count'),
                  constraints:
                      const BoxConstraints(minWidth: 22, minHeight: 22),
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: EshopFreeLabel.color,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Text(
                    '${items.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr(context, 'my_discounts'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: primary,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  items.map((p) => p.name).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: Colors.black),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.6),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.arrow_forward_ios_rounded,
              color: primary,
              size: 16,
            ),
          ),
        ],
      ),
    );
  }

  /// «QR orqali naqd to'lash» qatori (§9.6) — karta qatori bilan bir xil ko'rinishda,
  /// lekin QR belgisi bilan: bu online to'lov emas, naqd pulning tasdig'i.
  Widget _cashQrRow() {
    final primary = Theme.of(context).primaryColor;
    return GlassCard(
      key: const Key('dashboard-cash-qr'),
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      borderRadius: 24,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
      onTap: _openCashQr,
      child: Row(
        children: [
          const GlassSlot(
            padding: EdgeInsets.all(12),
            borderRadius: 14,
            borderColor: Colors.white,
            child: Icon(Icons.qr_code_2_rounded, color: Colors.black, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr(context, 'cashqr_button'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: primary,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr(context, 'cashqr_button_hint'),
                  style: const TextStyle(fontSize: 13, color: Colors.black),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.6),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.arrow_forward_ios_rounded,
              color: primary,
              size: 16,
            ),
          ),
        ],
      ),
    );
  }

  void _openCashQr() {
    final config = _cashQr;
    if (config == null || !config.enabled) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EshopCashQrPage(
          config: config,
          api: widget.cashQrApi,
          // To'lov tushdi: qarz, keshbek va tarix o'zgargan.
          onPaid: (_) => _loadAll(),
        ),
      ),
    );
  }

  /// Konsignatsiya qatori (§23): kutayotgan yetkazmalar soni bilan.
  ///
  /// Soni nol bo'lsa ham qator qoladi — mijoz tarixni ko'ra olishi kerak.
  Widget _consignmentRow(ConsignmentConfig config) {
    final primary = Theme.of(context).primaryColor;
    final waiting = config.openCount;
    return GlassCard(
      key: const Key('dashboard-consignment'),
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      borderRadius: 24,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
      onTap: () => _openConsignment(config),
      child: Row(
        children: [
          const GlassSlot(
            padding: EdgeInsets.all(12),
            borderRadius: 14,
            borderColor: Colors.white,
            child: Icon(Icons.inventory_2_outlined,
                color: Colors.black, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr(context, 'cons_section'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: primary,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr(context, 'cons_section_hint'),
                  style: const TextStyle(fontSize: 13, color: Colors.black),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (waiting > 0)
            Container(
              key: const Key('dashboard-consignment-badge'),
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.orange.shade800,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '$waiting',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.6),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.arrow_forward_ios_rounded,
                  color: primary, size: 16),
            ),
        ],
      ),
    );
  }

  void _openConsignment(ConsignmentConfig config) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EshopConsignmentPage(
          config: config,
          api: widget.consignmentApi,
          // Tasdiqlangach kutayotganlar soni o'zgaradi.
          onChanged: () => unawaited(_loadConsignment(_consignmentApi)),
        ),
      ),
    );
  }

  /// Qarz to'lovi ekranini ochadi.
  ///
  /// `cardApi: true` bo'lsa — **ilovada terilgan karta** oqimi (§8.5.6):
  /// karta tanlanadi, summa kiritiladi va SMS kod shu yerda tasdiqlanadi.
  /// Eski ilovaning tartibi aynan shu edi.
  ///
  /// Aks holda — bank sahifasi oqimi (§8.5.3). U **yo'qolmaydi** va bu
  /// ataylab: karta kitobi faqat UzCard / Humo ni oladi, Visa / Mastercard
  /// esa faqat bank sahifasida to'lanadi. Bayroq noma'lum bo'lsa ham shu
  /// yo'l ochiladi.
  void _openDebtPayment(DebtAmount row) {
    // To'lovdan keyin qarz va keshbek o'zgargan bo'lishi mumkin.
    void done(BuildContext ctx) {
      Navigator.of(ctx).pop();
      _loadAll();
    }

    // Karta oqimida summa **gateway valyutasida** kiritiladi (IYB da
    // so'm), qarz esa boshqa valyutada bo'lishi mumkin. Shunday holatda
    // oldindan to'ldirish mumkin emas: ilovada kurs hisobi yo'q, qarzning
    // USD raqamini so'm maydoniga qo'yish esa aynan o'sha xato bo'lardi —
    // mijoz uni so'm deb o'qib, yuz barobar katta to'lov boshlardi.
    final gatewayCurrency = _cardGateway?.currencyId ?? row.currencyId;
    final sameCurrency = gatewayCurrency == row.currencyId;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _cardApi
            ? EshopCardPaymentPage.forDebt(
                amount: sameCurrency ? row.amount : 0,
                currencyId: gatewayCurrency,
                cardsApi: widget.cardsApi,
                paymentsApi: widget.onlinePaymentsApi,
                onPaid: (ctx, _) => done(ctx),
                onAddCard: (ctx) => Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    builder: (_) => EshopCardBookPage(api: widget.cardsApi),
                  ),
                ),
              )
            : EshopPaymentPage.forDebt(
                amount: row.amount,
                currencyId: row.currencyId,
                onPaid: (ctx, _) => done(ctx),
              ),
      ),
    );
  }

  // --- Kredit limiti -----------------------------------------------------

  /// Kredit limiti kartasi.
  ///
  /// `hasLimit: false` → karta **butunlay yashiriladi** (§2): bunday mijozda
  /// `creditLimit` va `availableLimit` `null` bo'lib keladi va "0" ko'rsatish
  /// "limitingiz tugadi" degan yolg'on bo'lardi.
  ///
  /// Summalar **har doim USD** (Q68) va u katalog valyutasidan farq qilishi
  /// mumkin, shuning uchun birlik har doim `currencyId` dan olinadi. Eski
  /// ekrandagidek kartada limitning o'zi turadi; qolgan summa ("Mavjud")
  /// kartaga sig'maydi, lekin limit tugagan holat pastda matn bilan aytiladi
  /// ([_creditLimitWarning]).
  Widget? _creditLimitCard() {
    final limit = _creditLimit.value;
    if (limit == null || !limit.hasLimit) return null;

    return _StatCard(
      key: const Key('dashboard-credit-limit'),
      stale: _creditLimit.error != null,
      blocks: [
        _StatBlock(
          label: tr(context, 'credit_limit'),
          value: _money(limit.creditLimit, null),
          unit: currencyLabel(limit.currencyId),
          labelColor: _purpleText,
          valueColor: _purpleNumber,
          unitColor: _purpleText,
        ),
      ],
    );
  }

  Widget _creditLimitWarning() {
    final limit = _creditLimit.value;
    if (limit == null || !limit.hasLimit || !limit.shouldWarn) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        // `enforced` da server yangi buyurtmani rad etadi (Q132);
        // `enforced: false` da raqamlar faqat ma'lumot (Q67).
        tr(
          context,
          limit.blocksCheckout ? 'dash_limit_exhausted' : 'dash_limit_near',
        ),
        key: const Key('dashboard-credit-limit-warning'),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Colors.red.shade700,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }

  // --- Keshbek -----------------------------------------------------------

  /// Keshbek kartasi: har hamyonga bitta blok (§3).
  ///
  /// "Sarflash mumkin" sifatida **`available`** ko'rsatiladi, `balance` emas
  /// — bu hujjatning aniq talabi. `available` ilovada `balance − held` qilib
  /// **qayta hisoblanmaydi**: ikkala maydon ham serverdan keladi va biri
  /// yetishmasa hisoblangan raqam yolg'on bo'lardi. Yetishmasa `—` chiziladi,
  /// `0` emas: yo'q maydon haqiqiy nol deb o'qilmasin.
  ///
  /// `available` **manfiy bo'lishi mumkin** va bu to'g'ri holat (qaytarim
  /// keshbekni qaytarib oladi, Q70) — shundayligicha chiziladi.
  Widget? _cashbackCard() {
    final wallets = _cashback.value;
    if (wallets == null) return null;

    return _StatCard(
      key: const Key('dashboard-cashback'),
      stale: _cashback.error != null,
      blocks: wallets.isEmpty
          ? [
              _StatBlock(
                label: tr(context, 'cashback'),
                message: tr(context, 'dash_no_cashback_wallet'),
                labelColor: _greenText,
                unitColor: _greenText,
                valueColor: _greenNumber,
              ),
            ]
          : [
              for (final wallet in wallets)
                _StatBlock(
                  label: tr(context, 'cashback'),
                  value: _money(wallet.available, null),
                  unit: currencyLabel(wallet.currencyId),
                  labelColor: _greenText,
                  valueColor: _greenNumber,
                  unitColor: _greenText,
                ),
            ],
    );
  }

  // --- Timeline ----------------------------------------------------------

  /// "Ma'lumotlar" tasmasi (§9) — eski `malumot` ro'yxati.
  ///
  /// Oyna **serverniki**: necha kun va har tur uchun necha qator — kompaniya
  /// sozlamasi (Q24). Parametr ham, paging ham yo'q, shuning uchun bu yerda
  /// "Ko'proq ko'rsatish" tugmasi **qurilmaydi** — u yuboradigan so'rov
  /// mavjud emas.
  Widget _timelineSection() {
    final error = _timeline.error;
    if (error != null && !_timeline.hasValue) {
      return _TileError(
        key: const Key('dashboard-timeline-error'),
        title: tr(context, 'dash_timeline_failed'),
        message: error.message,
        retryKey: const Key('dashboard-timeline-retry'),
        onRetry: _loadTimeline,
      );
    }

    final feed = _timeline.value;
    if (feed == null) return const SizedBox.shrink();

    return Column(
      key: const Key('dashboard-timeline'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (feed.items.isEmpty)
          // Eski bo'sh holat: past shisha karta, o'rtada matn.
          GlassCard(
            padding: EdgeInsets.zero,
            margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: SizedBox(
              width: double.infinity,
              height: 100,
              child: Center(
                child: Text(
                  tr(context, 'list_empty'),
                  style: const TextStyle(fontSize: 16, color: Colors.black),
                ),
              ),
            ),
          )
        else
          // Server `time` bo'yicha, eng yangisi birinchi qaytaradi va ro'yxat
          // **qayta tartiblanmaydi** (§9).
          for (final entry in feed.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _TimelineRow(
                entry: entry,
                rate: widget.cashbackRate?.value,
              ),
            ),
      ],
    );
  }
}

/// Tasmaning bitta qatori: sana, tur yorlig'i, raqam va summa.
///
/// ## Yo'q maydon — normal holat, xato emas
///
/// Qator turiga **tegishli bo'lmagan maydonlar JSON'da umuman yo'q** va
/// `null` qilib yuborilmaydi (§10.4): `CASH` qatorida `invoiceIds` yo'q,
/// `SALES_ORDER` qatorida `direction` va `cashPlaceName` yo'q, va hokazo.
/// Shuning uchun bu yerda **hech bir maydon majburiy emas** — har biri
/// `null` bo'lsa shunchaki chizilmaydi. Hech qaysi yo'q maydon "ma'lumot
/// yetishmayapti" deb ko'rsatilmaydi, `0` yoki `—` bilan ham to'ldirilmaydi,
/// va qatorning o'zi baribir chiziladi.
///
/// Qator **bosilmaydi va chop etilmaydi**: tap harakatlari print endpointlari
/// (§11.5) bilan birga bu blokdan tashqarida. Shu sababli
/// [TimelineEntry.invoiceIds] bu yerda umuman o'qilmaydi — uni o'qigan odam
/// esda tutsin: `null` ("bu buyurtma emas") va bo'sh massiv ("buyurtma, lekin
/// hali faktura qilinmagan") **bir xil emas**, ularni `isEmpty` bilan bitta
/// shartga qo'shib yuborish jim bug bo'ladi.
class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.entry, this.rate});

  final TimelineEntry entry;

  /// Kunlik kurs: so'mdagi to'lovni dollarga o'girish uchun.
  final CashbackRate? rate;

  /// To'lov (`CASH`) faqat keshbek valyutasida (so'mda) kelsa — shu summa
  /// buyurtma valyutasida (dollarda), kunlik kurs bilan, 2 xonagacha.
  /// Boshqa hollarda `null`: summalar o'z holicha chiziladi.
  DebtAmount? _converted() {
    final totals = entry.totals;
    final r = rate;
    final from = r?.cashbackCurrencyId;
    final to = r?.orderCurrencyId;
    final value = r?.rate?.toDouble();
    if (entry.docType != 'CASH' ||
        totals.isEmpty ||
        from == null ||
        to == null ||
        from == to ||
        value == null ||
        value <= 0 ||
        totals.any((t) => t.currencyId != from)) {
      return null;
    }
    final sum = totals.fold<double>(0, (a, t) => a + t.amount);
    return DebtAmount(
      currencyId: to,
      amount: (sum / value * 100).round() / 100,
    );
  }

  /// Legacy `doc_type` → yangi `type` (§9). Noma'lum tur **xom holda**
  /// chiziladi: server yangi qiymat qo'shsa tasma yiqilmaydi va qator
  /// boshqa turga o'xshatib qo'yilmaydi.
  static const Map<String, String> _typeLabelKeys = {
    'SALES_ORDER': 'order',
    'MIXED_INVOICE': 'dash_type_invoice',
    'CASH': 'dash_pay',
    'CASH_COLLECTION_REQUEST': 'dash_type_cash_collection',
  };

  IconData get _icon => switch (entry.docType) {
        'SALES_ORDER' => Icons.shopping_bag_outlined,
        'MIXED_INVOICE' => Icons.receipt_long_outlined,
        // Ikonka `cashPlaceName` bo'yicha tanlanmaydi: nomlarni ofis kiritadi
        // va ularni hardcode qilish taqiqlangan (Q73).
        'CASH' => Icons.payments_outlined,
        'CASH_COLLECTION_REQUEST' => Icons.local_shipping_outlined,
        _ => Icons.description_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: Colors.grey.shade700);
    final converted = _converted();
    final labelKey = _typeLabelKeys[entry.docType];
    final label = labelKey != null
        ? tr(context, labelKey)
        : (entry.docType.isEmpty
            ? tr(context, 'akt_sverka_whinv')
            : entry.docType);

    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(_icon, size: 20, color: Colors.grey.shade700),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      label,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(width: 8),
                    // `number` yo'q bo'lishi mumkin — shunda raqamsiz qator.
                    if (entry.number != null)
                      Flexible(
                        child: Text(
                          entry.number!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: muted,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(_formatDate(entry.date), style: muted),
                // Faqat `CASH` qatorlarida: boshqa turlarda bu maydonlarning
                // **kaliti ham yo'q**, shuning uchun shart `null` tekshiruvi.
                if (entry.cashPlaceName != null)
                  Text(entry.cashPlaceName!, style: muted),
                if (entry.direction != null)
                  Text(_directionLabel(context, entry.direction!), style: muted),
                // Faqat buyurtma va fakturada; `CONSIGNMENT` aynan shu yerda
                // ko'rinadi (Q137).
                if (entry.source != null) Text(entry.source!, style: muted),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // `totals[]` **bo'sh bo'lishi mumkin** — summasiz qator UI ni
              // buzmaydi: shunchaki summa chizilmaydi. Aralash valyutali
              // hujjatda esa hamma qator chiqadi va ular **qo'shilmaydi**
              // (konvertatsiya taqiqlangan, Q90.11).
              // So'mdagi to'lov: avval dollar, ostida kulrang asl so'm.
              if (converted != null) ...[
                Text(
                  _money(converted.amount, converted.currencyId),
                  key: const Key('timeline-converted'),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: converted.amount < 0 ? Colors.red.shade700 : null,
                      ),
                ),
                for (final total in entry.totals)
                  Text(_money(total.amount, total.currencyId), style: muted),
              ] else
              for (final total in entry.totals)
                Text(
                  _money(total.amount, total.currencyId),
                  key: total.amount < 0
                      ? const Key('timeline-negative')
                      : null,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        // Manfiy summa — mijozga **qaytarilgan** pul: ko'p
                        // valyutali kvitansiyadagi qaytim yoki qaytarma
                        // (§10.4, 2026-11-09). Belgi **summaning o'zida**
                        // keladi; `direction` dan olinmaydi, aks holda
                        // qaytarma «--» bo'lib chizilardi.
                        color: total.amount < 0 ? Colors.red.shade700 : null,
                      ),
                ),
              if (entry.status.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(_statusLabel(context, entry.status), style: muted),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// Eski `dashboard_page.dart` dagi karta ranglari (Tailwind 500–800 qatori):
// yorliq / raqam / birlik.
const Color _greenText = Color(0xFF059669);
const Color _greenNumber = Color(0xFF047857);
const Color _redText = Color(0xFFDC2626);
const Color _redNumber = Color(0xFFB91C1C);
const Color _grayText = Color(0xFF4B5563);
const Color _grayNumber = Color(0xFF374151);
const Color _purpleText = Color(0xFF6B21A8);
const Color _purpleNumber = Color(0xFF7C3AED);

/// Kartaning bitta bloki: yorliq tepada, raqam katta, birlik pastda.
///
/// [message] berilsa raqam va birlik o'rniga shu matn chiqadi (bo'sh holat).
class _StatBlock {
  const _StatBlock({
    required this.label,
    this.value,
    this.unit,
    this.message,
    required this.labelColor,
    required this.valueColor,
    required this.unitColor,
  });

  final String label;
  final String? value;
  final String? unit;
  final String? message;
  final Color labelColor;
  final Color valueColor;
  final Color unitColor;
}

/// Eski Asosiy ekrandagi kvadratga yaqin shisha karta.
///
/// O'lchamlar eski ekrandan: ichki bo'shliq 16, mazmun balandligi kamida 80,
/// yorliq 12 (w600), raqam 15 (qalin), birlik 11. Uzun raqam va yorliq
/// kartadan chiqib ketmasligi uchun kichrayadi, qatorga bo'linmaydi.
class _StatCard extends StatelessWidget {
  const _StatCard({super.key, required this.blocks, this.stale = false});

  final List<_StatBlock> blocks;

  /// Oxirgi yangilash yiqilgan, lekin eski qiymat ekranda qolgan.
  final bool stale;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 80),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < blocks.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                _block(blocks[i], showStale: stale && i == 0),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _block(_StatBlock b, {required bool showStale}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  b.label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: b.labelColor,
                  ),
                ),
              ),
            ),
            if (showStale) ...[
              const SizedBox(width: 4),
              Icon(Icons.sync_problem_outlined,
                  size: 12, color: Colors.orange.shade800),
            ],
          ],
        ),
        const SizedBox(height: 8),
        if (b.message != null)
          Text(
            b.message!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: Colors.grey.shade700,
            ),
          )
        else ...[
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              b.value ?? '—',
              maxLines: 1,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: b.valueColor,
              ),
            ),
          ),
          if (b.unit != null && b.unit!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              b.unit!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: b.unitColor,
              ),
            ),
          ],
        ],
      ],
    );
  }
}

/// Bitta plitkaning xato holati.
///
/// Ataylab **kichik**: u faqat o'z plitkasining joyini egallaydi va qolgan
/// dashboard ishlayveradi. "Qayta urinish" ham faqat o'sha bitta chaqiruvni
/// yuboradi.
class _TileError extends StatelessWidget {
  const _TileError({
    super.key,
    required this.title,
    required this.message,
    required this.retryKey,
    required this.onRetry,
  });

  final String title;
  final String message;
  final Key retryKey;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      // Eski dizaynda xato bloki to'q sariq yuzada edi va shuning uchun
      // boshqa kartalardan ajralib turardi.
      tint: Colors.orange,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GlassCardTitle(
                  icon: Icons.cloud_off_outlined,
                  title: title,
                  color: Colors.orange.shade900,
                ),
                const SizedBox(height: 2),
                Text(
                  // Server matni allaqachon tarjima qilingan — qayta
                  // yozilmaydi.
                  message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.orange.shade900,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            key: retryKey,
            onPressed: onRetry,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: Colors.orange.shade900,
            ),
            child: Text(tr(context, 'gl_retry')),
          ),
        ],
      ),
    );
  }
}

/// `CASH` qatorining yo'nalishi. Noma'lum qiymat xom holda chiqadi.
String _directionLabel(BuildContext context, String direction) =>
    switch (direction) {
      'INFLOW' => tr(context, 'dash_direction_inflow'),
      'OUTFLOW' => tr(context, 'dash_direction_outflow'),
      _ => direction,
    };

/// Tasmadagi status yorlig'i.
///
/// Buyurtma statuslari §8.2 da; `CASH_COLLECTION_REQUEST` ning
/// (`NEW` / `ACCEPTED` / `DONE` / `CANCELLED`) lokalizatsiyasi hujjatda
/// **yo'q** (ochiq bo'shliq), shuning uchun ular ham shu jadvaldan olinadi va
/// noma'lum qiymat **xom holda** chiziladi: hujjat faktura va to'lov uchun
/// faqat `POSTED` ni sanaydi, bekor qilingani tasmaga tushadimi — yozilmagan.
String _statusLabel(BuildContext context, String status) =>
    switch (status) {
      'DRAFT' => tr(context, 'dash_status_draft'),
      'NEW' => tr(context, 'new'),
      'ACCEPTED' => tr(context, 'accepted'),
      'PROCESSING' => tr(context, 'dash_status_processing'),
      'SHIPPED' => tr(context, 'sent'),
      'DELIVERED' => tr(context, 'dash_status_delivered'),
      'COMPLETED' => tr(context, 'dash_status_completed'),
      'DONE' => tr(context, 'dash_status_done'),
      'CANCELLED' => tr(context, 'cancelled'),
      'POSTED' => tr(context, 'dash_status_posted'),
      _ => status,
    };

final DateFormat _dayFormat = DateFormat('dd.MM.yyyy');

/// Sana — faqat kun. Qiymat UTC-bayroqli devor-soat (`core/parsing.dart`):
/// `toLocal()` chaqirilmaydi, maydonlar bo'yicha formatlanadi.
String _formatDate(DateTime? value) =>
    value == null ? '—' : _dayFormat.format(value);

final NumberFormat _wholeMoney = NumberFormat.decimalPattern('ru');
final NumberFormat _fractionalMoney = NumberFormat('#,##0.00', 'ru');

/// Katalog, savat va buyurtmalardagi bilan bir xil format: butun summa kasrsiz,
/// kasrli summa ikki xona bilan. Valyuta kodi bo'lmasa **o'ylab topilmaydi**.
String _money(double? value, String? currencyId) {
  if (value == null) return '—';
  final amount = value == value.roundToDouble()
      ? _wholeMoney.format(value)
      : _fractionalMoney.format(value);
  final code = currencyLabel(currencyId);
  return code.isEmpty ? amount : '$amount $code';
}

/// Foiz: butun son kasrsiz, kasr esa keraksiz nollarsiz.
String _percent(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  var text = value.toStringAsFixed(2);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  return text;
}
