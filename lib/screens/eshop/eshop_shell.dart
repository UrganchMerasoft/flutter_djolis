import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api/auth_api.dart';
import '../../api/dashboard_api.dart';
import '../../api/promotions_api.dart';
import '../../core/api_config.dart';
import '../../api/catalog_api.dart';
import '../../core/cart_store.dart';
import '../../core/cashback_rate_store.dart';
import '../../core/l10n.dart';
import '../../core/catalog_store.dart';
import '../../core/eshop_runtime.dart';
import '../../core/mysettings.dart';
import '../../core/promotion_cart_controller.dart';
import '../../core/promotions_store.dart';
import '../../core/sales_hold_store.dart';
import '../../core/session.dart';
import 'eshop_cart_page.dart';
import 'eshop_catalog_page.dart';
import 'eshop_chat_page.dart';
import 'eshop_checkout_page.dart';
import 'eshop_card_book_page.dart';
import 'eshop_clients_page.dart';
import 'eshop_dashboard_page.dart';
import 'eshop_notifications_page.dart';
import 'eshop_orders_page.dart';
import 'eshop_profile_page.dart';
import 'eshop_promotion_page.dart';
import 'eshop_promotions_page.dart';
import 'eshop_product_page.dart';

/// Yangi `/eshop` ekranlarini bir joyga bog'laydigan qobiq.
///
/// Nega kerak: to'rtala ekran ham savatga tegadi, va ularning har biri o'z
/// [CartStore] ini qursa, bittasidagi o'zgarish ikkinchisiga ko'rinmaydi —
/// masalan mahsulot sahifasida qo'shilgan qator savat ikonkasidagi sanoqni
/// yangilamaydi, va ikkita nusxa bir xil kalitga yozib, bir-birining
/// qatorlarini bosib ketishi mumkin. Shuning uchun saqlagich shu yerda bir
/// marta quriladi va hammasiga uzatiladi.
///
/// Navigatsiya ham shu yerda: ekranlar bir-birini import qilmaydi
/// (`onProductTap`, `onCheckout`, `onOrderPlaced`), shunda ularning har biri
/// alohida sinaladi.
///
/// ## Tuzilish eski ilovadan
///
/// Pastki tab paneli, uning uslubi va bo'limlar tartibi eski `home.dart`
/// dan olingan: oq `0.4` fon, `elevation: 2`, tanlangan ikonka oq,
/// tanlanmagani qora, yorliqlar qalin 12px.
///
/// Bo'limlar ham o'sha joyida: **Asosiy, Katalog, Savat, Profil**.
/// Eski ilovada ular orasida beshinchi — "Chat" bo'limi bor edi, lekin u
/// eski backendning imkoniyati edi va `/eshop` da mavjud emas, shuning
/// uchun qolgan to'rttasi o'z tartibida qoldirildi.
///
/// Bildirishnomalar — eski ilovadagidek `AppBar` dagi qo'ng'iroq; buyurtmalar
/// va mijozlar esa profil ichida (eski `profile_page.dart` shunday edi).
/// Bir vaqtlar bularning hammasi bitta "..." menyusiga yig'ilgan edi — bu
/// ilovaning navigatsiyasini tanib bo'lmas qilib qo'ygan, shuning uchun
/// qaytarildi.
class EshopShell extends StatefulWidget {
  const EshopShell({
    super.key,
    this.cartStore,
    this.catalogStore,
    this.salesHoldStore,
  });

  /// Testlar o'z savatini beradi; `null` bo'lsa [SharedPreferences] ustida
  /// quriladi va saqlangani o'qiladi.
  final CartStore? cartStore;

  /// Katalog saqlagichi — faqat uzatiladi, bu yerda ishlatilmaydi. `null`
  /// bo'lsa katalog ekrani uni o'zi quradi.
  final CatalogStore? catalogStore;

  /// «Blok» holati (2026-12-03). `null` bo'lsa shu yerda quriladi; testlar
  /// o'zinikini beradi.
  final SalesHoldStore? salesHoldStore;

  @override
  State<EshopShell> createState() => _EshopShellState();
}

/// Pastki paneldagi bo'limlar — tartibi eski `home.dart` dagidek.
enum _Tab { dashboard, catalog, cart, chat, profile }

class _EshopShellState extends State<EshopShell> with WidgetsBindingObserver {
  CartStore? _cart;
  bool _ownsCart = false;

  /// Katalog saqlagichi ham shu yerda: uni **ikki bo'lim** o'qiydi —
  /// katalogning o'zi va savat (keshbek foizi uchun). Har biri o'zinikini
  /// qursa, katalog ikki marta yuklanardi.
  CatalogStore? _catalog;
  bool _ownsCatalog = false;

  /// Keshbek kursi va bugungi kampaniya nomi (§22.17): mahsulot sahifasi,
  /// savat va checkout uchun bitta nusxa. Katalog bilan birga quriladi;
  /// `null` bo'lsa ekranlar keshbekni faqat foiz bilan ko'rsatadi.
  CashbackRateStore? _cashbackRate;

  /// Aksiyalar keshi va savatdagi aksiya hisobi: katalog bilan bir joyda
  /// quriladi, savat sahifasiga beriladi. Hisob savat sahifasi ochilganda
  /// (`activate`) boshlanadi — bu yerda so'rov ketmaydi.
  PromotionsStore? _promotionsStore;
  PromotionCartController? _promotions;
  Eshop? _eshop;

  /// Mijoz blokdami — asosiy ekran, savat va checkout shuni o'qiydi. Profil
  /// ilova ochilganda va fondan qaytganda qayta o'qiladi: ofis blokni web'da
  /// istalgan payt qo'yadi yoki oladi, push esa kelmaydi.
  SalesHoldStore? _salesHold;
  bool _ownsSalesHold = false;

  /// Eski ilova "Asosiy" bo'limida ochilardi (`_tabIndex = 0`).
  _Tab _tab = _Tab.dashboard;

  /// Qaysi bo'lim bir marta ochilgan bo'lsa, o'shanisi tirik qoladi.
  ///
  /// Hammasini birdan qurib qo'yish mumkin emas edi: shunda ilova
  /// ochilishida dashboard beshta so'rov, katalog, savat va profil o'z
  /// so'rovlarini bir vaqtda yuborardi. Ochilgandan keyin esa ekran tirik
  /// qoladi, shunda bo'limlar orasida yurganda ro'yxat boshidan
  /// yuklanmaydi va skroll joyida turadi.
  final Set<_Tab> _opened = {_Tab.dashboard};

  @override
  void initState() {
    super.initState();
    final injected = widget.cartStore;
    if (injected != null) {
      _cart = injected;
      _cart!.addListener(_onCartChanged);
    } else {
      _bootstrap();
    }

    final catalog = widget.catalogStore;
    if (catalog != null) {
      _catalog = catalog;
    } else {
      _bootstrapCatalog();
    }

    final hold = widget.salesHoldStore;
    if (hold != null) {
      _salesHold = hold;
      unawaited(hold.refresh());
    } else {
      _bootstrapSalesHold();
    }
    WidgetsBinding.instance.addObserver(this);

    _ensurePhone();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_salesHold?.refresh());
    }
  }

  Future<void> _bootstrapSalesHold() async {
    if (!mounted) return;
    final settings = Provider.of<MySettings>(context, listen: false);
    final eshop = await Eshop.instance(
      languageCode: () => settings.locale.languageCode,
    );
    if (!mounted) return;
    final store = SalesHoldStore(
      loadProfile: DashboardApi(eshop.client).profile,
      // Tenant sessiyadan olinadi (`ApiClient`).
      loadCompany: AuthApi(eshop.client).company,
    );
    setState(() {
      _salesHold = store;
      _ownsSalesHold = true;
    });
    unawaited(store.refresh());
  }

  /// Kirgan mijozning telefonini bir marta to'ldiradi.
  ///
  /// Telefon odatda kirishda saqlanadi, lekin **allaqachon kirgan** mijozda
  /// (shu versiyadan oldingi sessiya) u bo'sh bo'ladi — qayta kirmaguncha
  /// `MySettings.hidesCardPayment` ishlamay qolardi. Shuning uchun ilova
  /// ochilganda bir marta `GET /eshop/profile` dan olinadi.
  ///
  /// Server telefonni mamlakat kodi bilan, faqat raqamlar holida beradi
  /// (`998901234567`, §7) — `normalizePhone` kanonga keltiradi.
  ///
  /// Jimgina: bu faqat ekrandagi qoida uchun, yiqilsa ilova odatdagidek
  /// ishlayveradi. `saveAndNotify` shart — ekranlar sozlamani kuzatadi va
  /// javob kelgach o'zi qayta chiziladi.
  Future<void> _ensurePhone() async {
    if (!mounted) return;
    final settings = Provider.of<MySettings>(context, listen: false);
    if (settings.eshopPhone.isNotEmpty) return;

    // Birinchi manba — sessiyaning o'zi: kirishda ishlatilgan login u
    // bilan birga saqlanadi va ilova qayta ochilganda tiklanadi. Login
    // ekrani ko'rsatilmasa ham (saqlangan sessiya) raqam shu yerdan
    // keladi.
    //
    // `Session` provider'siz ham ishlaydi: ba'zi testlar shellni yolg'iz
    // chizadi va bu qidiruv butun ekranni yiqitmasligi kerak.
    String? fromSession;
    try {
      fromSession = Provider.of<Session>(context, listen: false).login;
    } catch (_) {
      fromSession = null;
    }
    if (fromSession != null && fromSession.isNotEmpty) {
      settings.eshopPhone = normalizePhone(fromSession);
      await settings.saveAndNotify();
      return;
    }

    try {
      final eshop = await Eshop.instance(
        languageCode: () => settings.locale.languageCode,
      );
      final profile = await DashboardApi(eshop.client).profile();
      final phone = profile.phone;
      if (!mounted || phone == null || phone.isEmpty) return;
      if (settings.eshopPhone.isNotEmpty) return;
      settings.eshopPhone = normalizePhone(phone);
      await settings.saveAndNotify();
    } catch (_) {
      // Jimgina.
    }
  }

  /// Katalog saqlagichini quradi. Yuklashni saqlagichning o'zi emas, uni
  /// ko'rsatadigan ekran boshlaydi — bu yerda faqat quriladi, shunda
  /// "Asosiy" bo'limida turgan mijoz uchun katalog so'rovi yuborilmaydi.
  Future<void> _bootstrapCatalog() async {
    if (!mounted) return;
    final settings = Provider.of<MySettings>(context, listen: false);
    final eshop = await Eshop.instance(
      languageCode: () => settings.locale.languageCode,
    );
    if (!mounted) {
      return;
    }
    final dashboard = DashboardApi(eshop.client);
    setState(() {
      _catalog = CatalogStore(CatalogApi(eshop.client));
      _ownsCatalog = true;
      _cashbackRate = CashbackRateStore(
        dashboard.cashbackRate,
        loadCampaignName: () async {
          final campaigns = await dashboard.cashbackCampaigns();
          return campaigns.isEmpty ? null : campaigns.first.name;
        },
      );
    });
    _eshop = eshop;
    _ensurePromotions();
  }

  /// Savat va API tayyor bo'lgach aksiya saqlagichi va hisobchisini quradi.
  void _ensurePromotions() {
    final cart = _cart;
    final eshop = _eshop;
    if (_promotions != null || cart == null || eshop == null || !mounted) {
      return;
    }
    final api = PromotionsApi(eshop.client);
    final store = PromotionsStore(api);
    setState(() {
      _promotionsStore = store;
      _promotions = PromotionCartController(
        cart: cart,
        api: api,
        promotions: store,
      );
    });
  }

  Future<void> _bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final store = CartStore(prefs);
    // Saqlangani o'qilmasa, birinchi qo'shish bo'sh savatni yozib mijozning
    // avvalgi qatorlarini o'chirib yuborardi.
    await store.load();
    if (!mounted) {
      store.dispose();
      return;
    }
    store.addListener(_onCartChanged);
    setState(() {
      _cart = store;
      _ownsCart = true;
    });
    _ensurePromotions();
  }

  void _onCartChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsSalesHold) _salesHold?.dispose();
    _cart?.removeListener(_onCartChanged);
    if (_ownsCart) _cart?.dispose();
    _promotions?.dispose();
    if (_ownsCatalog) _catalog?.dispose();
    _cashbackRate?.dispose();
    super.dispose();
  }

  void _openProduct(BuildContext context, int productId, String title) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EshopProductPage(
          productId: productId,
          title: title,
          cartStore: _cart,
          cashbackRate: _cashbackRate,
        ),
      ),
    );
  }

  // Savat va checkout ekranlari o'z `Scaffold` va `AppBar` ini beradi,
  // katalog esa bermaydi (u tab qobig'i ichiga joylashish uchun yozilgan).
  // Shuning uchun faqat katalog o'raladi: ikkalasini ham o'rasak, sarlavha
  // ikki marta chiqadi.

  /// Profil ichidan va qo'ng'iroqdan ochiladigan sahifalar. Hammasi o'z
  /// `Scaffold` ini beradi, shuning uchun bu yerda o'ralmaydi.
  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  /// «Мои акции» ro'yxati (Main tabidagi bo'limdan).
  void _openPromotions(BuildContext context) {
    final store = _promotionsStore;
    if (store == null) return;
    _push(
      context,
      EshopPromotionsPage(store: store, onOpen: _openPromotion),
    );
  }

  /// Aksiya kartochkasi. Savat va hisobchi tayyor bo'lmasa (ular birga
  /// quriladi) hech narsa ochilmaydi.
  void _openPromotion(BuildContext context, int id) {
    final store = _promotionsStore;
    final cart = _cart;
    final controller = _promotions;
    if (store == null || cart == null || controller == null) return;
    _push(
      context,
      EshopPromotionPage(
        promotionId: id,
        store: store,
        cart: cart,
        controller: controller,
        onCheckout: _openCheckout,
        salesHold: _salesHold,
        catalogStore: _catalog,
      ),
    );
  }

  void _openCheckout(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EshopCheckoutPage(
          cartStore: _cart,
          salesHold: _salesHold,
          promotions: _promotions,
          promotionsStore: _promotionsStore,
          catalogStore: _catalog,
          cashbackRate: _cashbackRate,
          // Buyurtma berilgandan keyin savat bo'sh — checkout va savat
          // ekranlari yopilib, katalogga qaytiladi. Buyurtmani bekor qilish
          // yoki tahrirlash yo'li ataylab yo'q: serverda bunday endpoint
          // mavjud emas (Q53, Q54).
          onOrderPlaced: (ctx, order) =>
              Navigator.of(ctx).popUntil((route) => route.isFirst),
        ),
      ),
    );
  }

  /// Har bir bo'lim o'z `EshopScaffold` va `AppBar` ini o'zi beradi —
  /// alohida ochilganda ham to'liq ekran bo'lishi kerak. Shuning uchun
  /// qobiq faqat pastki panelni qo'shadi.
  Widget _page(_Tab tab) {
    switch (tab) {
      case _Tab.dashboard:
        return EshopDashboardPage(
          salesHold: _salesHold,
          promotions: _promotionsStore,
          onOpenPromotions: _promotionsStore == null ? null : _openPromotions,
          cashbackRate: _cashbackRate,
        );
      case _Tab.catalog:
        // Katalog o'z `EshopScaffold` ini o'zi beradi: yuqori panelda
        // sarlavha emas, qidiruv maydoni turadi (eski ilovadagidek).
        return EshopCatalogPage(
          store: _catalog,
          onProductTap: (ctx, product) =>
              _openProduct(ctx, product.id, product.name),
          onOpenNotifications: (ctx) =>
              _push(ctx, const EshopNotificationsPage()),
        );
      case _Tab.cart:
        return EshopCartPage(
          store: _cart,
          onCheckout: _openCheckout,
          salesHold: _salesHold,
          // Savat keshbek foizini katalogdan o'qiydi — qator bilan birga
          // saqlamaydi, chunki foizga bugungi kampaniya ulushi kiradi.
          catalogStore: _catalog,
          promotions: _promotions,
          promotionsStore: _promotionsStore,
          cashbackRate: _cashbackRate,
          isActive: _tab == _Tab.cart,
        );
      case _Tab.chat:
        return const EshopChatPage();
      case _Tab.profile:
        // Chiqishdan keyin ochilgan marshrutlarni yopish **shart**. Sessiya
        // tozalangani bilan `Wrapper` faqat pastda login ekraniga o'tadi;
        // tepada ochilgan sahifa esa turganicha qolib, mijozga "chiqish
        // ishlamadi" bo'lib ko'rinardi.
        return EshopProfilePage(
          onLoggedOut: (ctx) =>
              Navigator.of(ctx).popUntil((route) => route.isFirst),
          onOpenOrders: (ctx) => _push(ctx, const EshopOrdersPage()),
          onOpenClients: (ctx) => _push(ctx, const EshopClientsPage()),
          // Qator **faqat** `cardApi: true` bo'lganda chiziladi — buni
          // profil ekranining o'zi hal qiladi (§8.5.7, Q159).
          onOpenCards: (ctx) => _push(ctx, const EshopCardBookPage()),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      // Pastki panel yarim shaffof (oq 0.4), ya'ni uning ortida ham devor
      // qog'ozi bo'lishi kerak. Bo'limlar o'z fonini o'zi chizadi.
      decoration: const BoxDecoration(
        image: DecorationImage(
          image: AssetImage('assets/images/back_wallpaper.png'),
          fit: BoxFit.fill,
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: IndexedStack(
          index: _Tab.values.indexOf(_tab),
          children: [
            for (final tab in _Tab.values)
              // Ko'rinmayotgan bo'limning animatsiyasi (masalan yuklanish
              // spinneri) ishlab turmasin: `IndexedStack` bolalarni tirik
              // qoldiradi, `Offstage` esa tikerlarni to'xtatmaydi.
              TickerMode(
                enabled: tab == _tab,
                child: _opened.contains(tab)
                    ? _page(tab)
                    : const SizedBox.shrink(),
              ),
          ],
        ),
        bottomNavigationBar: _bottomBar(),
      ),
    );
  }

  /// Uslub eski `home.dart` dagi `getBottomNavigationBar` dan: oq `0.4`
  /// fon, `elevation: 2`, `fixed`, tanlangan ikonka oq va tanlanmagani
  /// qora, yorliqlar qalin 12px.
  Widget _bottomBar() {
    final count = _cart?.lineCount ?? 0;
    return BottomNavigationBar(
      key: const Key('shell-tabs'),
      backgroundColor: Colors.white.withValues(alpha: 0.4),
      elevation: 2,
      type: BottomNavigationBarType.fixed,
      currentIndex: _Tab.values.indexOf(_tab),
      selectedItemColor: Colors.white,
      unselectedItemColor: Colors.black,
      selectedLabelStyle: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.bold,
      ),
      unselectedLabelStyle: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.bold,
      ),
      onTap: (index) {
        final next = _Tab.values[index];
        if (next == _tab) return;
        setState(() {
          _tab = next;
          _opened.add(next);
        });
      },
      items: [
        _item(_Tab.dashboard, 'assets/icons/akt_sverka.png',
            tr(context, 'home_dash')),
        _item(_Tab.catalog, 'assets/icons/home_icon.png',
            tr(context, 'home_catalog')),
        _item(
          _Tab.cart,
          'assets/icons/shopping_bag.png',
          tr(context, 'home_card'),
          badgeCount: count,
        ),
        _item(_Tab.chat, 'assets/icons/chat_icon.png', tr(context, 'home_akt')),
        _item(_Tab.profile, 'assets/icons/profile.png',
            tr(context, 'home_profile')),
      ],
    );
  }

  BottomNavigationBarItem _item(
    _Tab tab,
    String asset,
    String label, {
    int badgeCount = 0,
  }) {
    final selected = _tab == tab;
    Widget icon = Image.asset(
      asset,
      height: 24,
      color: selected ? Colors.white : Colors.black,
    );
    if (badgeCount > 0) {
      icon = Badge(
        smallSize: 1,
        largeSize: 10,
        backgroundColor: Theme.of(context).primaryColor,
        label: Text('$badgeCount'),
        textStyle: const TextStyle(fontWeight: FontWeight.w500),
        child: icon,
      );
    }
    return BottomNavigationBarItem(
      icon: Column(children: [const SizedBox(height: 10), icon]),
      label: label,
    );
  }
}
