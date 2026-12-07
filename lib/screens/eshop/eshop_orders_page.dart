import 'dart:io';
import 'dart:typed_data';

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../api/cards_api.dart';
import '../../api/online_payments_api.dart';
import '../../api/orders_api.dart';
import '../../api/payments_api.dart';
import '../../core/api_exception.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/mysettings.dart';
import '../../models/eshop_order.dart';
import 'eshop_card_book_page.dart';
import 'eshop_card_payment_page.dart';
import 'eshop_free_label.dart';
import 'eshop_payment_page.dart';
import 'eshop_theme.dart';
import '../../core/currency.dart';

/// Yangi `/eshop` backendining buyurtmalar ekrani (§12, §13, §14).
///
/// ## Nega mijoz bu yerda buyurtmani bekor ham, tahrir ham qila olmaydi
///
/// Serverda bunday endpoint **yo'q** (Q53, Q54): bekor qilishni ofis bajaradi.
/// Shuning uchun bu ekranda "Bekor qilish" / "Tahrirlash" tugmasi yo'q va
/// qo'shilmaydi ham — tugma qo'yilsa, u mavjud bo'lmagan chaqiruvga ketardi.
/// Keyinchalik "unutib qoldirilgan funksiya" deb qo'shib qo'yilmasin.
///
/// ## Nega sana bo'yicha filtr va buyurtma raqami bo'yicha qidiruv yo'q
///
/// `GET /eshop/orders` da faqat `page`, `size` va takrorlanadigan `status`
/// bor (§13) — sana oralig'i ham, matnli qidiruv ham yo'q (Q124, N20).
/// Yuklangan bitta sahifa ustidan lokal filtr qurish mumkin edi, lekin u
/// qidiruvga **o'xshab**, eski buyurtmalarni jimgina o'tkazib yuborardi:
/// mijoz "SO-009012" ni yozib "topilmadi" degan javob olardi, holbuki
/// buyurtma serverda bor, shunchaki hali yuklanmagan. Shuning uchun qidiruv
/// maydoni umuman qo'yilmagan. Server qidiruv qo'shsagina qo'shiladi.
class EshopOrdersPage extends StatefulWidget {
  const EshopOrdersPage({
    super.key,
    this.api,
    this.paymentsApi,
    this.cardsApi,
    this.onlinePaymentsApi,
  });

  /// Testlar o'z klientini beradi; `null` bo'lsa [Eshop.instance] ustida
  /// quriladi.
  final OrdersApi? api;

  /// To'lov ekranini tanlash uchun (§8.5.2) va karta ekraniga uzatish
  /// uchun. Injeksiya yo'lida berilmasa karta oqimi **o'chiq** bo'ladi:
  /// shunda ekran qo'shimcha so'rov ham yubormaydi.
  final PaymentsApi? paymentsApi;
  final CardsApi? cardsApi;
  final OnlinePaymentsApi? onlinePaymentsApi;

  @override
  State<EshopOrdersPage> createState() => _EshopOrdersPageState();
}

class _EshopOrdersPageState extends State<EshopOrdersPage> {
  OrdersApi? _api;
  PaymentsApi? _payments;
  CardsApi? _cards;
  OnlinePaymentsApi? _online;

  @override
  void initState() {
    super.initState();
    final injected = widget.api;
    if (injected != null) {
      _api = injected;
      _payments = widget.paymentsApi;
      _cards = widget.cardsApi;
      _online = widget.onlinePaymentsApi;
    } else {
      _bootstrap();
    }
  }

  Future<void> _bootstrap() async {
    // `await` dan oldin o'qiladi: async orasida `context` ga tegilmaydi.
    final settings = context.read<MySettings>();
    final eshop = await Eshop.instance(
      languageCode: () => settings.locale.languageCode,
    );
    if (!mounted) return;
    setState(() {
      _api = OrdersApi(eshop.client);
      // Karta oqimi uchun — hammasi **bitta** klient ustida.
      _payments = widget.paymentsApi ?? PaymentsApi(eshop.client);
      _cards = widget.cardsApi ?? CardsApi(eshop.client);
      _online = widget.onlinePaymentsApi ?? OnlinePaymentsApi(eshop.client);
    });
  }

  @override
  Widget build(BuildContext context) {
    final api = _api;
    return DefaultTabController(
      length: 2,
      child: EshopScaffold(
        appBar: eshopAppBar(
          context,
          title: tr(context, 'home_toggle_order'),
          centerTitle: true,
          bottom: TabBar(
            tabs: [
              Tab(text: tr(context, 'active_order')),
              Tab(text: tr(context, 'archive_order')),
            ],
          ),
        ),
        // Klient hali qurilmagan (Eshop.instance kutilyapti) — foydalanuvchi
        // uchun bu ham yuklanish.
        body: api == null
            ? const _FirstLoad()
            : TabBarView(
                children: [
                  // Tab'lar bo'linishi Q52 bilan **yakuniy** hal qilingan:
                  // `DELIVERED` arxivda emas, Active'da qoladi (§21.3 dagi
                  // eski taklif bekor qilingan). Ro'yxatlar `orders_api.dart`
                  // da — bu yerda qayta yozilmaydi.
                  _OrdersTab(
                    key: const Key('orders-tab-active'),
                    api: api,
                    paymentsApi: _payments,
                    cardsApi: _cards,
                    onlinePaymentsApi: _online,
                    statuses: kActiveOrderStatuses,
                    emptyTitle: tr(context, 'orders_empty_active_title'),
                    emptyText: tr(context, 'orders_empty_active_text'),
                  ),
                  _OrdersTab(
                    key: const Key('orders-tab-archive'),
                    api: api,
                    paymentsApi: _payments,
                    cardsApi: _cards,
                    onlinePaymentsApi: _online,
                    statuses: kArchiveOrderStatuses,
                    emptyTitle: tr(context, 'orders_empty_archive_title'),
                    emptyText: tr(context, 'orders_empty_archive_text'),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Bitta tab: o'z sahifalanishi, o'z xatosi, o'z yangilanishi.
///
/// Har tab mustaqil yuklanadi — Arxiv birinchi marta ochilgandagina so'rov
/// yuboradi, ya'ni ekran ochilishi bitta so'rovga tushadi.
class _OrdersTab extends StatefulWidget {
  const _OrdersTab({
    super.key,
    required this.api,
    required this.statuses,
    required this.emptyTitle,
    required this.emptyText,
    this.paymentsApi,
    this.cardsApi,
    this.onlinePaymentsApi,
  });

  final OrdersApi api;
  final PaymentsApi? paymentsApi;
  final CardsApi? cardsApi;
  final OnlinePaymentsApi? onlinePaymentsApi;
  final List<String> statuses;
  final String emptyTitle;
  final String emptyText;

  @override
  State<_OrdersTab> createState() => _OrdersTabState();
}

class _OrdersTabState extends State<_OrdersTab>
    with AutomaticKeepAliveClientMixin {
  /// §13 ning default'i bilan bir xil.
  static const int _pageSize = 20;

  final List<EshopOrder> _orders = <EshopOrder>[];

  /// Keyingi so'raladigan sahifa raqami.
  int _nextPage = 0;

  /// Oxirgi sahifa to'liq keldimi. Javob `PageResponse` ning faqat
  /// elementlarini beradi (jami son ekranga chiqmaydi), shuning uchun
  /// "yana bor" to'liq sahifa bo'yicha aniqlanadi.
  bool _hasMore = true;

  bool _loading = false;

  /// Hech bo'lmasa bitta muvaffaqiyatli javob keldimi: xato butun ekranni
  /// egallaydimi yoki banner bo'lib chiqadimi — shunga bog'liq.
  bool _loadedOnce = false;

  ApiException? _error;

  /// Foydalanuvchi yopgan xato. Obyektning o'zi eslanadi, bayroq emas:
  /// keyingi yangilash yangi xato bersa, banner qaytib chiqishi kerak.
  ApiException? _dismissedError;

  /// Tab almashganda ro'yxat saqlanib qoladi: qayta kirishda yana so'rov
  /// yuborilmaydi va yuklangan sahifalar yo'qolmaydi.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    // Ekran ochilganda majburiy yangilash. Invoice sababli bo'lgan status
    // o'zgarishlari push ham, feed qatori ham bermaydi (N14, Q77) — ya'ni
    // bildirishnomani kutib turish mumkin emas: ro'yxat ochilishda o'zi
    // yangilanmasa, mijoz eskirgan statusni ko'rib qolardi.
    _reload();
  }

  Future<void> _reload() => _fetch(replace: true);

  Future<void> _fetch({required bool replace}) async {
    if (_loading) return;
    final page = replace ? 0 : _nextPage;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final batch = await widget.api.list(
        statuses: widget.statuses,
        page: page,
        size: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        if (replace) _orders.clear();
        // Server eng yangisini birinchi qaytaradi va boshqa sort parametri
        // yo'q (§13) — ro'yxat shu tartibda chiziladi, qayta saralanmaydi.
        _orders.addAll(batch);
        _nextPage = page + 1;
        _hasMore = batch.length == _pageSize;
        _loadedOnce = true;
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

  void _openDetail(EshopOrder order) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EshopOrderDetailPage(
          api: widget.api,
          orderId: order.id,
          orderNumber: order.orderNumber,
          paymentsApi: widget.paymentsApi,
          cardsApi: widget.cardsApi,
          onlinePaymentsApi: widget.onlinePaymentsApi,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final error = _error;

    if (!_loadedOnce) {
      if (error != null) {
        return _FullScreenError(error: error, onRetry: _reload);
      }
      return const _FirstLoad();
    }

    return Column(
      children: [
        // Ro'yxat turganda xato uni o'chirmaydi: eskirgan ma'lumot ham
        // bo'sh ekrandan foydaliroq.
        if (error != null && error != _dismissedError)
          _StaleBanner(
            message: error.message,
            onDismiss: () => setState(() => _dismissedError = error),
          ),
        Expanded(
          child: RefreshIndicator(
            // Pastga tortish — joriy tab'ni 0-sahifadan qayta o'qiydi.
            onRefresh: _reload,
            child: _orders.isEmpty
                ? _EmptyOrders(title: widget.emptyTitle, text: widget.emptyText)
                : _list(),
          ),
        ),
      ],
    );
  }

  Widget _list() {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: _orders.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _orders.length) return _loadMore();
        final order = _orders[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _OrderCard(order: order, onTap: () => _openDetail(order)),
        );
      },
    );
  }

  Widget _loadMore() {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: _loading
          ? const EshopLoader(size: 28)
          : Center(
              child: OutlinedButton.icon(
                key: const Key('orders-load-more'),
                onPressed: () => _fetch(replace: false),
                icon: const Icon(Icons.expand_more, size: 18),
                label: Text(tr(context, 'orders_load_more')),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Ro'yxatdagi bitta buyurtma.
class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, required this.onTap});

  final EshopOrder order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  order.orderNumber ??
                      trp(context, 'orders_number_fallback', {'id': order.id}),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              const SizedBox(width: 8),
              _StatusChip(status: order.status),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.event_outlined, size: 14, color: Colors.grey.shade600),
              const SizedBox(width: 4),
              // Faqat **sana**: `EshopOrderOutDTO` da `orderDate`
              // `LocalDate`, ya'ni vaqt belgisi yo'q. `createdAt` ham,
              // status tarixi ham yo'q (Q123, N20) — soat/daqiqa
              // qidirmang, server bermaydi.
              Text(
                _formatDate(order.orderDate),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey.shade700,
                    ),
              ),
              const SizedBox(width: 12),
              Icon(Icons.list_alt_outlined,
                  size: 14, color: Colors.grey.shade600),
              const SizedBox(width: 4),
              Text(
                trp(context, 'orders_lines_count',
                    {'count': order.items.length}),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey.shade700,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _money(order.totalAmount, order.currencyId),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).primaryColor,
                ),
          ),
        ],
      ),
    );
  }
}

/// Buyurtma detali (§14) — **alohida route**.
///
/// Nega kengayuvchi kartochka emas: detal `GET /eshop/orders/{id}` ga chiqadi
/// va o'z spinner'i, xatosi hamda print oqimi bor. Ro'yxat ichida ochilsa, bu
/// uchalasi ro'yxatning o'z holatlari bilan aralashib ketardi (masalan
/// pastga tortish ochiq kartochkani yopib, yuklanishni bekor qilardi), va
/// uzun detal kengayganda ro'yxat sakrab qolardi. Alohida sahifa bu
/// bog'liqlikni butunlay yo'qotadi va har ikkisi alohida sinaladi.
class EshopOrderDetailPage extends StatefulWidget {
  const EshopOrderDetailPage({
    super.key,
    required this.api,
    required this.orderId,
    this.orderNumber,
    this.paymentsApi,
    this.cardsApi,
    this.onlinePaymentsApi,
  });

  final OrdersApi api;
  final int orderId;

  /// Faqat **qaysi to'lov ekrani ochilishini** hal qilish uchun:
  /// `payment-providers` dan `cardApi` bayrog'i (§8.5.2).
  final PaymentsApi? paymentsApi;

  /// Karta to'lovi ekraniga uzatiladi; `null` bo'lsa u o'zi quradi.
  final CardsApi? cardsApi;
  final OnlinePaymentsApi? onlinePaymentsApi;

  /// Ro'yxatdan ma'lum bo'lgan raqam — sarlavha yuklanishni kutmasligi uchun.
  final String? orderNumber;

  @override
  State<EshopOrderDetailPage> createState() => _EshopOrderDetailPageState();
}

class _EshopOrderDetailPageState extends State<EshopOrderDetailPage> {
  EshopOrder? _order;
  ApiException? _error;
  bool _loading = true;

  /// Gateway ilovada terilgan kartani oladimi (§8.5.6). Javob kelmaguncha
  /// `false` — bank sahifasi oqimi ochiladi.
  bool _cardApi = false;

  /// Buyurtma onlayn to'langanmi (§8.5.3, Q176.3).
  ///
  /// `GET /eshop/orders/{id}/payment/status` dagi **eng oxirgi** to'lov
  /// `COMPLETED` bo'lsa «To'lash» chizilmaydi. Endpoint to'rt provayderning
  /// hammasini qamraydi, ya'ni Payme bilan to'langani ham shu yerda ko'rinadi.
  ///
  /// **Nega bu shart:** buyurtma statusi to'lovdan keyin ham `ACCEPTED` /
  /// `PROCESSING` bo'lib qoladi, ya'ni [EshopOrder.isPayable] ning o'zi
  /// «to'lanmagan» degani emas. §21.16 serverda bu teshikni yopadi, lekin
  /// **u hali deploy qilinmagan**: undan oldin Payme bilan to'langan
  /// buyurtmani karta bilan qayta to'lash pulni ikkinchi marta yechadi.
  bool _paidOnline = false;

  /// To'lov holati o'qilib bo'ldimi (muvaffaqiyatli yoki xato bilan).
  ///
  /// Javob kelmaguncha pastki panel **umuman chizilmaydi**: tugmani
  /// ko'rsatib keyin yashirish mijozga aynan o'sha bir lahzada bosish
  /// imkonini qoldirardi.
  bool _paidChecked = false;

  /// Hisob-fakturalar yuklanmoqda: tugma o'chadi va progress ko'rsatiladi.
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    _load();
    unawaited(_loadCardApi());
  }

  /// To'lash tugmasi qaysi ekranni ochishini hal qiladi.
  ///
  /// Buyurtmani yuklashdan **ajratilgan** va uni kutib turmaydi. Xato
  /// ko'rsatilmaydi: bayroq noma'lum bo'lsa bank sahifasi oqimi ochiladi —
  /// u allaqachon ishlayotgan yo'l.
  Future<void> _loadCardApi() async {
    final payments = widget.paymentsApi;
    if (payments == null) return;
    try {
      final providers = await payments.providers();
      if (!mounted) return;
      setState(() => _cardApi = providers.any((p) => p.takesCardInApp));
    } catch (_) {
      // Jimgina: bank sahifasi oqimi qoladi.
    }
  }

  /// To'lov holatini o'qiydi.
  ///
  /// Buyurtmani yuklash bilan **birga** ketadi, ketma-ket emas: ekran
  /// ikkinchi so'rovni kutib turmasligi kerak.
  Future<void> _loadPaidFlag() async {
    final payments = widget.paymentsApi;
    if (payments == null) return;
    try {
      final status = await payments.orderPaymentStatus(widget.orderId);
      if (!mounted) return;
      setState(() {
        _paidOnline = status.isPaid;
        _paidChecked = true;
      });
    } catch (_) {
      if (!mounted) return;
      // Holat noma'lum qoldi. Tugma **ko'rsatiladi**: aks holda bitta
      // yiqilgan so'rov mijozni to'lovdan butunlay mahrum qilardi, ikki
      // marta yechilishdan esa serverning o'zi (§21.16) va to'lov
      // ekranidagi `ONLINE_PAYMENT_ORDER_ALREADY_PAID` saqlaydi.
      setState(() => _paidChecked = true);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _paidOnline = false;
      _paidChecked = widget.paymentsApi == null;
    });
    unawaited(_loadPaidFlag());
    try {
      final order = await widget.api.byId(widget.orderId);
      if (!mounted) return;
      setState(() {
        _order = order;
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
    final order = _order;
    return EshopScaffold(
      appBar: eshopAppBar(
        context,
        title: widget.orderNumber ?? tr(context, 'order'),
        centerTitle: true,
      ),
      body: _body(order),
      // Print tugmasi faqat `canPrint` da, ya'ni `invoiceIds` bo'sh
      // bo'lmaganda chiziladi: hisob-faktura bo'lmasa yuklab oladigan hujjat
      // ham yo'q.
      //
      // Bu yerda "Bekor qilish" / "Tahrirlash" tugmasi **ataylab yo'q**:
      // serverda bunday endpoint mavjud emas (Q53, Q54).
      bottomNavigationBar:
          order == null || !_paidChecked ? null : _bottomBar(order),
    );
  }

  Widget _body(EshopOrder? order) {
    if (_loading) return const _FirstLoad();
    final error = _error;
    if (order == null) {
      final e = error ?? ApiException.serverFault('buyurtma o\'qilmadi');
      // `404` (buyurtma yo'q) va `403` (boshqa mijozniki) — qayta urinish
      // ularni hech qachon o'zgartirmaydi (§14). "Qayta urinish" tugmasi
      // mijozni bosaverib, har safar bir xil xatoga olib kelardi; shuning
      // uchun bu ikkisida orqaga qaytish taklif qilinadi.
      if (e.status == 404 || e.status == 403) {
        return _DeadEndError(
          title: e.status == 404
              ? tr(context, 'orders_not_found')
              : tr(context, 'orders_not_yours'),
          message: e.message,
        );
      }
      return _FullScreenError(error: e, onRetry: _load);
    }
    return _OrderDetailBody(order: order);
  }

  /// Pastki panel: to'lash va/yoki chop etish.
  ///
  /// To'lash faqat `isPayable` statuslarda, summa ma'lum bo'lganda va
  /// buyurtma hali onlayn to'lanmaganda ko'rinadi ([_paidOnline]). Chop
  /// etish faqat `canPrint` da. Ikkalasi ham yo'q bo'lsa panel umuman
  /// chizilmaydi.
  Widget? _bottomBar(EshopOrder order) {
    final total = order.totalAmount;
    final currency = order.currencyId;
    final canPay = order.isPayable &&
        total != null &&
        total > 0 &&
        currency != null &&
        !_paidOnline &&
        // Demo akkauntda to'lov yo'llari yopiq (Q127):
        // `MySettings.hidesCardPayment`.
        !context.watch<MySettings>().hidesCardPayment;
    if (!canPay && !order.canPrint) return null;

    final children = <Widget>[
      if (canPay)
        Expanded(
          child: SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              key: const Key('order-pay'),
              onPressed: () => _openPayment(order, total, currency),
              icon: const Icon(Icons.payment, size: 18),
              label: Text(tr(context, 'dash_do_pay')),
            ),
          ),
        ),
      if (canPay && order.canPrint) const SizedBox(width: 12),
      if (order.canPrint) Expanded(child: _printButton(order)),
    ];

    return EshopBottomBar(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(children: children),
    );
  }

  /// To'lov ekranini ochadi.
  ///
  /// `cardApi: true` bo'lsa — ilovada terilgan karta oqimi (§8.5.6): karta
  /// tanlanadi va SMS kod shu yerda tasdiqlanadi. Summa **kiritilmaydi**:
  /// buyurtma jamini server hisoblaydi.
  ///
  /// Aks holda bank sahifasi oqimi (§8.5.3) — u yo'qolmaydi, chunki
  /// Visa / Mastercard faqat o'sha yo'l bilan to'lanadi.
  ///
  /// Ekran **qanday yopilsa ham** buyurtma qayta o'qiladi: to'lov o'tgan,
  /// server «allaqachon to'langan» degan yoki mijoz shunchaki orqaga
  /// qaytgan — uchalasida ham holat o'zgargan bo'lishi mumkin, demak
  /// «To'lash» tugmasining ko'rinishi ham (§21.16).
  Future<void> _openPayment(
    EshopOrder order,
    double total,
    String currency,
  ) async {
    void done(BuildContext ctx) => Navigator.of(ctx).pop();

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _cardApi
            ? EshopCardPaymentPage.forOrder(
                orderId: order.id,
                amount: total,
                currencyId: currency,
                cardsApi: widget.cardsApi,
                paymentsApi: widget.onlinePaymentsApi,
                onPaid: (ctx, _) => done(ctx),
                onAddCard: (ctx) => Navigator.of(ctx).push(
                  MaterialPageRoute<void>(
                    builder: (_) => EshopCardBookPage(api: widget.cardsApi),
                  ),
                ),
              )
            : EshopPaymentPage.forOrder(
                orderId: order.id,
                amount: total,
                currencyId: currency,
                onPaid: (ctx, _) => done(ctx),
              ),
      ),
    );
    if (!mounted) return;
    await _load();
  }

  /// Chop etish tugmasi. Panelni [_bottomBar] quradi, chunki yonida
  /// to'lash tugmasi ham turishi mumkin.
  Widget _printButton(EshopOrder order) {
    return SizedBox(
      height: 48,
      child: ElevatedButton.icon(
        key: const Key('order-print'),
        onPressed: _printing ? null : () => _print(order),
        icon: _printing
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.print_outlined, size: 18),
        label: Text(
          _printing ? tr(context, 'gl_loading') : tr(context, 'orders_print'),
        ),
        style: ElevatedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  /// Buyurtmaning barcha hisob-fakturalarini yuklab, bitta share oynasida
  /// beradi.
  ///
  /// Nega hammasi birga: bitta buyurtmada bir nechta posted hisob-faktura
  /// bo'lishi mumkin (§12), va har biri uchun alohida share oynasi ochilsa,
  /// mijoz ketma-ket uch marta "Telegram" ni tanlashga majbur bo'lardi.
  ///
  /// Baytlar **avval** yuklanadi, vaqtinchalik papka esa shundan keyin
  /// so'raladi: so'rov yiqilsa fayl tizimiga umuman tegilmaydi.
  Future<void> _print(EshopOrder order) async {
    setState(() => _printing = true);
    final messenger = ScaffoldMessenger.of(context);
    // Xato matnlari `await` dan oldin olinadi: async orasida `context` ga
    // tegilmaydi, snackbar esa ekran yopilgandan keyin ham chiqishi kerak.
    final notFoundText = tr(context, 'orders_document_not_found');
    final notConfiguredText = tr(context, 'orders_print_not_configured');
    try {
      final downloaded = <int, Uint8List>{};
      for (final invoiceId in order.invoiceIds) {
        downloaded[invoiceId] = await widget.api.invoicePdf(invoiceId);
      }

      final files = <XFile>[];
      if (kIsWeb) {
        // Brauzerda fayl tizimi yo'q: PDF xotiradan to'g'ridan-to'g'ri
        // ulashiladi (iPhone Safari'da Web Share oynasi ochiladi).
        for (final entry in downloaded.entries) {
          files.add(XFile.fromData(
            entry.value,
            mimeType: 'application/pdf',
            name: 'eshop_invoice_${entry.key}.pdf',
          ));
        }
      } else {
        final dir = await getTemporaryDirectory();
        for (final entry in downloaded.entries) {
          final file = File('${dir.path}/eshop_invoice_${entry.key}.pdf');
          await file.writeAsBytes(entry.value);
          files.add(XFile(file.path));
        }
      }

      if (!mounted) return;
      // iPad/iOS 26 da `sharePositionOrigin` majburiy — `orders.dart` dagi
      // bilan bir xil yondashuv (lekin eski PHP havolasisiz).
      Rect origin = const Rect.fromLTWH(0, 0, 100, 100);
      final box = context.findRenderObject();
      if (box is RenderBox && box.size.width > 0 && box.size.height > 0) {
        origin = box.localToGlobal(Offset.zero) & box.size;
      }
      await SharePlus.instance.share(
        ShareParams(files: files, sharePositionOrigin: origin),
      );
    } on ApiException catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(_printErrorText(
            e,
            notFound: notFoundText,
            notConfigured: notConfiguredText,
          )),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }
}

/// Print xatosining matni.
///
/// `409` **`businessRule`** bo'yicha ajratiladi, `errorCode` bo'yicha emas:
/// jonli serverda `errorCode` umumiy `DOC_BUSINESS_VIOLATION` bo'lib keladi
/// va aniq sabab faqat `businessRule` da turadi.
String _printErrorText(
  ApiException e, {
  required String notFound,
  required String notConfigured,
}) {
  if (e.status == 404) return notFound;
  if (e.status == 409 && e.businessRule == 'TEMPLATE_MISSING') {
    return notConfigured;
  }
  // Server matni allaqachon tarjima qilingan — qayta yozilmaydi.
  return e.message;
}

class _OrderDetailBody extends StatelessWidget {
  const _OrderDetailBody({required this.order});

  final EshopOrder order;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        _header(context),
        const SizedBox(height: 12),
        _lines(context),
        if (order.promotions.isNotEmpty) ...[
          const SizedBox(height: 12),
          _promotions(context),
        ],
      ],
    );
  }

  /// Buyurtma olgan aksiyalar: nomi va (bo'lsa) foydasi.
  Widget _promotions(BuildContext context) {
    final muted = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: Colors.grey.shade700);
    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final promo in order.promotions)
            if (promo.name != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      promo.name!,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    if (promo.value > 0)
                      Text(
                        '${tr(context, 'promo_benefit')}: '
                        '${_money(promo.value, promo.currencyId ?? order.currencyId)}',
                        style: muted,
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  order.orderNumber ??
                      trp(context, 'orders_number_fallback', {'id': order.id}),
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              const SizedBox(width: 8),
              _StatusChip(status: order.status),
            ],
          ),
          const SizedBox(height: 12),
          // Sana — faqat kun. Buyurtmada vaqt belgisi ham, status tarixi ham
          // yo'q (Q123, N20).
          _InfoRow(
            label: tr(context, 'gl_date'),
            value: _formatDate(order.orderDate),
          ),
          if (order.paymentMethod != null)
            _InfoRow(
              label: tr(context, 'gl_payment_method'),
              value: _paymentLabel(context, order.paymentMethod!),
            ),
          // Faqat `CREDIT` da to'ldiriladi (§12) — shuning uchun alohida
          // shart kerak emas, `null` qator o'zi tushib qoladi.
          if (order.creditUntilDate != null)
            _InfoRow(
              label: tr(context, 'orders_credit_until_date'),
              value: _formatDate(order.creditUntilDate),
            ),
          if (order.deliveryDate != null)
            _InfoRow(
              label: tr(context, 'orders_delivery_date'),
              value: _formatDate(order.deliveryDate),
            ),
          if (order.customerLocationAddress != null)
            _InfoRow(
              label: tr(context, 'profile_address'),
              value: order.customerLocationAddress!,
            ),
          if (order.notes != null)
            _InfoRow(label: tr(context, 'orders_notes'), value: order.notes!),
          if (order.paymentNotes != null)
            _InfoRow(
              label: tr(context, 'gl_payment_notes'),
              value: order.paymentNotes!,
            ),
          // Cashback qatorlari faqat maydon kelganda chiziladi: cashback
          // o'chiq yoki v2 dan oldingi buyurtmalarda ular `null` (§12) va
          // "0" ko'rsatish yolg'on bo'lardi.
          if (order.cashbackAmount != null)
            _InfoRow(
              label: tr(context, 'akt_sverka_cashback'),
              value: _money(order.cashbackAmount, order.cashbackCurrencyId),
            ),
          if (order.cashbackHoldAmount != null)
            _InfoRow(
              label: tr(context, 'orders_cashback_hold'),
              value: _money(order.cashbackHoldAmount, order.cashbackCurrencyId),
            ),
          const Divider(height: 24),
          Row(
            children: [
              Text(
                tr(context, 'gl_total'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const Spacer(),
              Text(
                _money(order.totalAmount, order.currencyId),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).primaryColor,
                    ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _lines(BuildContext context) {
    if (order.items.isEmpty) {
      return _Section(
        child: Text(
          tr(context, 'orders_no_lines'),
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: Colors.grey.shade700),
        ),
      );
    }

    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GlassCardTitle(
            icon: Icons.list_alt_outlined,
            title: trp(
                context, 'orders_lines_title', {'count': order.items.length}),
          ),
          const SizedBox(height: 4),
          for (final item in order.items)
            _LineRow(item: item, currencyId: order.currencyId),
        ],
      ),
    );
  }
}

/// Buyurtmaning bitta qatori: `qty × unitPrice = amount`.
class _LineRow extends StatelessWidget {
  const _LineRow({required this.item, required this.currencyId});

  final EshopOrderItem item;

  /// Buyurtma sarlavhasining valyutasi — qatorda alohida valyuta yo'q.
  final String? currencyId;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: Colors.grey.shade700);

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            // Shartnoma `productName` ni kafolatlaydi (§12); model turi
            // nullable bo'lgani uchun zahira faqat ilovani yiqilishdan
            // saqlaydi, u normal holatda hech qachon ko'rinmaydi.
            item.productName ??
                trp(context, 'orders_product_fallback', {'id': item.productId}),
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
          ),
          if (item.productCode != null) Text(item.productCode!, style: muted),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  // Bepul qatorda narx yo'q: faqat miqdor va birlik.
                  // `qty` / `unitPrice` **qator birligida** keladi (§12):
                  // qayta hisoblash yo'q. `uomId` / `uomName` faqat ma'lumot
                  // nuqsonida `null` bo'ladi — bunda birlik nomi o'ylab
                  // topilmaydi, shunchaki yozilmaydi.
                  _lineText(context),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.grey.shade800,
                      ),
                ),
              ),
              const SizedBox(width: 8),
              if (item.free)
                const EshopFreeLabel()
              else
                Text(
                  _money(item.payable, currencyId),
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
            ],
          ),
          if (!item.free && (item.discountAmount ?? 0) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '${tr(context, 'promo_discount')}: '
                '${_money(item.discountAmount, currencyId)}',
                style: muted,
              ),
            ),
          // Qator cashback'i — buyurtma paytida muzlatilgan qiymat (§12).
          // Faqat kelgan maydon ko'rsatiladi; bepul qatorda yo'q.
          if (!item.free &&
              (item.cashbackAmount != null || item.cashbackPercent != null))
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(_cashbackText(context), style: muted),
            ),
        ],
      ),
    );
  }

  String _lineText(BuildContext context) {
    final qty = _qty(item.qty);
    final unit = item.uomName;
    if (item.free) return unit == null ? qty : '$qty $unit';
    final price = _money(item.unitPrice, currencyId);
    return unit == null ? '$qty × $price' : '$qty $unit × $price';
  }

  String _cashbackText(BuildContext context) {
    final parts = <String>[];
    if (item.cashbackPercent != null) {
      parts.add('${_qty(item.cashbackPercent)}%');
    }
    if (item.cashbackAmount != null) {
      parts.add(_money(item.cashbackAmount, currencyId));
    }
    return trp(context, 'orders_line_cashback', {'value': parts.join(' · ')});
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => GlassCard(child: child);
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.grey.shade600,
                  ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Status yorlig'i.
///
/// Noma'lum status (server yangi qiymat qo'shsa) **xom holda** chiziladi va
/// kulrang bo'ladi: uni "Qoralama" yoki boshqa biror holatga o'xshatib
/// qo'yish mijozni chalg'itardi.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final String status;

  /// Status -> tarjima kaliti. Qiymatlar API enum'i, ular tarjima qilinmaydi.
  static const Map<String, String> _labelKeys = {
    'DRAFT': 'orders_status_draft',
    'ACCEPTED': 'accepted',
    'PROCESSING': 'orders_status_processing',
    'SHIPPED': 'sent',
    'DELIVERED': 'orders_status_delivered',
    'COMPLETED': 'orders_status_completed',
    'CANCELLED': 'cancelled',
  };

  Color get _color => switch (status) {
        'DRAFT' => Colors.blueGrey,
        'ACCEPTED' => Colors.green,
        'PROCESSING' => Colors.blue,
        'SHIPPED' => Colors.indigo,
        'DELIVERED' => Colors.teal,
        'COMPLETED' => Colors.green.shade800,
        'CANCELLED' => Colors.red,
        _ => Colors.grey,
      };

  @override
  Widget build(BuildContext context) {
    final labelKey = _labelKeys[status];
    final label = labelKey != null
        ? tr(context, labelKey)
        : (status.isEmpty ? tr(context, 'orders_status_unknown') : status);
    final color = _color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 0.5),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _FirstLoad extends StatelessWidget {
  const _FirstLoad();

  @override
  Widget build(BuildContext context) => const EshopLoader();
}

/// Qayta urinish yordam bermaydigan xato: faqat orqaga qaytish qoladi.
class _DeadEndError extends StatelessWidget {
  const _DeadEndError({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: GlassCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.receipt_long_outlined,
                  size: 56, color: Colors.grey.shade500),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.grey.shade700,
                    ),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back, size: 18),
                label: Text(tr(context, 'gl_back')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hech narsa yuklanmagan — butun ekran xato.
class _FullScreenError extends StatelessWidget {
  const _FullScreenError({required this.error, required this.onRetry});

  final ApiException error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: GlassCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.cloud_off_outlined,
                  size: 56, color: Colors.grey.shade500),
              const SizedBox(height: 16),
              Text(
                tr(context, 'orders_load_failed'),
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
                onPressed: onRetry,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(tr(context, 'gl_retry')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ro'yxat turganda chiqadigan yopiladigan banner.
class _StaleBanner extends StatelessWidget {
  const _StaleBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      tint: Colors.orange,
      stretch: true,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 18, color: Colors.orange.shade800),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.orange.shade900,
                  ),
            ),
          ),
          IconButton(
            onPressed: onDismiss,
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close, size: 18, color: Colors.orange.shade800),
            tooltip: tr(context, 'gl_close'),
          ),
        ],
      ),
    );
  }
}

class _EmptyOrders extends StatelessWidget {
  const _EmptyOrders({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    // Pull-to-refresh ishlashi uchun bo'sh holat ham scrollable bo'lishi kerak.
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  GlassCard(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.receipt_long_outlined,
                            size: 56, color: Colors.grey.shade400),
                        const SizedBox(height: 16),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          text,
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(color: Colors.grey.shade700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// `paymentMethod` yorliqlari (§11). Noma'lum qiymat xom holda chiqadi.
String _paymentLabel(BuildContext context, String method) => switch (method) {
      'CASH_ON_DELIVERY' => tr(context, 'gl_pay_cod'),
      'CARD' => tr(context, 'gl_pay_card'),
      'CASHBACK' => tr(context, 'akt_sverka_cashback'),
      'CREDIT' => tr(context, 'gl_pay_credit'),
      _ => method,
    };

final DateFormat _dayFormat = DateFormat('dd.MM.yyyy');

/// Sana — faqat kun. Qiymat UTC-bayroqli devor-soat (`core/parsing.dart`):
/// `toLocal()` chaqirilmaydi, maydonlar bo'yicha formatlanadi.
String _formatDate(DateTime? value) =>
    value == null ? '—' : _dayFormat.format(value);

final NumberFormat _wholeMoney = NumberFormat.decimalPattern('ru');
final NumberFormat _fractionalMoney = NumberFormat('#,##0.00', 'ru');

/// Katalog va savatdagi bilan bir xil format: butun summa kasrsiz, kasrli
/// summa ikki xona bilan. Valyuta kodi bo'lmasa o'ylab topilmaydi.
String _money(double? value, String? currencyId) {
  if (value == null) return '—';
  final amount = value == value.roundToDouble()
      ? _wholeMoney.format(value)
      : _fractionalMoney.format(value);
  final code = currencyLabel(currencyId);
  return code.isEmpty ? amount : '$amount $code';
}

/// Miqdorni ko'rsatish: butun son kasrsiz, kasr esa keraksiz nollarsiz.
String _qty(double? value) {
  if (value == null) return '—';
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  var text = value.toStringAsFixed(3);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  return text;
}
