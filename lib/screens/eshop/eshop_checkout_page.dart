import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../api/catalog_api.dart';
import '../../api/dashboard_api.dart';
import '../../api/orders_api.dart';
import '../../core/api_exception.dart';
import '../../core/cart_store.dart';
import '../../core/cashback_calc.dart';
import '../../core/cashback_rate_store.dart';
import '../../core/catalog_store.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/mysettings.dart';
import '../../core/parsing.dart';
import '../../core/promotion_cart_controller.dart';
import '../../core/promotions_store.dart';
import '../../core/sales_hold_store.dart';
import '../../models/cart_line.dart';
import '../../models/cashback.dart';
import '../../models/catalog_snapshot.dart';
import '../../models/credit_limit.dart';
import '../../models/customer_location.dart';
import '../../models/eshop_order.dart';
import '../../models/product.dart';
import '../../models/promotion_evaluation.dart';
import 'eshop_cashback_text.dart';
import 'eshop_free_label.dart';
import 'eshop_gift_picker.dart';
import 'eshop_sales_hold_banner.dart';
import 'eshop_theme.dart';
import '../../core/currency.dart';

/// Yangi `/eshop` backendining checkout ekrani: `POST /eshop/orders` (§11).
///
/// Bu ekran **haqiqiy buyurtma yaratadi**, shuning uchun uchta qoida boshqa
/// hammasidan ustun turadi:
///
/// 1. **Narx hech qachon yuborilmaydi** va yakuniy summa savatdan emas,
///    buyurtma javobidan olinadi (§7, §8.1). Ekrandagi savat summasi faqat
///    ko'rsatish uchun.
/// 2. **`clientRequestId` bitta bosishga bog'langan**: retry'da o'sha qiymat
///    ketadi (javob yo'lda yo'qolsa ikkinchi buyurtma yaratilmaydi), har
///    qanday tahrirdan keyin esa yangisi olinadi — server id'ni abadiy eslaydi
///    (Q120). Buni [CartStore.beginOrder] barmoq izi orqali bajaradi.
/// 3. **`409` lar `businessRule` bo'yicha ajratiladi**, `errorCode` bo'yicha
///    emas: jonli serverda `errorCode` umumiy `DOC_BUSINESS_VIOLATION`.
///
/// Buyurtmani **bekor qilish ham, tahrirlash ham yo'q** (Q53, Q54): serverda
/// endpoint yo'q, shuning uchun bu ekran muvaffaqiyatdan keyin faqat
/// tasdiqlashni ko'rsatadi va [onOrderPlaced] ni chaqiradi.
class EshopCheckoutPage extends StatefulWidget {
  const EshopCheckoutPage({
    super.key,
    this.cartStore,
    this.api,
    this.catalogStore,
    this.dashboardApi,
    this.onOrderPlaced,
    this.salesHold,
    this.promotions,
    this.promotionsStore,
    this.cashbackRate,
  });

  /// Savat. `null` bo'lsa [SharedPreferences] ustida quriladi va yuklanadi;
  /// bunda uni shu ekran tashlab ketadi.
  final CartStore? cartStore;

  /// `null` bo'lsa [Eshop.instance] klienti ustida quriladi.
  final OrdersApi? api;

  /// Eskirgan qatorlarni aniqlash uchun katalog (Q118). `null` bo'lsa
  /// [Eshop.instance] klienti ustida quriladi.
  final CatalogStore? catalogStore;

  /// Keshbek hamyoni uchun (`CASHBACK` metodi yonidagi qoldiq). `null` bo'lsa
  /// [Eshop.instance] klienti ustida quriladi.
  final DashboardApi? dashboardApi;

  /// Buyurtma o'tgandan keyin chaqiriladi (tasdiq dialogi yopilgandan so'ng).
  /// Navigatsiyani chaqiruvchi hal qiladi — ekranning o'zi Navigator bilan
  /// ishlamaydi.
  final void Function(BuildContext context, EshopOrder order)? onOrderPlaced;

  /// «Blok» holati (2026-12-03). Blokda tepada banner chiqadi va yuborish
  /// tugmasi o'chadi; `409 CUSTOMER_ON_SALES_HOLD` dan keyin holat darhol
  /// yoqiladi va profil qayta o'qiladi. `null` bo'lsa faqat `409` ga qaraladi.
  final SalesHoldStore? salesHold;

  /// Savatdagi aksiya hisobi (savat ekranidagi o'sha hisobchi). `null` yoki
  /// eski server (`unsupported`) bo'lsa ekran avvalgidek.
  final PromotionCartController? promotions;

  /// Sovg'a tanlash oynasi va buyurtmadan keyin ro'yxatni yangilash uchun.
  final PromotionsStore? promotionsStore;

  /// Keshbek kursi (§22.17): checkout ochilganda **majburan** qayta
  /// so'raladi — buyurtma ofisning kun davomidagi oxirgi kursini oladi.
  /// `null` bo'lsa [dashboardApi] ustida shu ekran o'zi quradi.
  final CashbackRateStore? cashbackRate;

  @override
  State<EshopCheckoutPage> createState() => _EshopCheckoutPageState();
}

/// `paymentMethod` qiymatlari (§11); yorliqlari [_methodLabel] da.
///
/// Serverda to'rttasi ham har qanday kompaniyada mavjud (Q50), lekin bu
/// ekranda **`CARD` ko'rsatilmaydi**.
///
/// Eski ilovada ham shunday edi: `send_ord_page.dart` da karta bloki
/// `visible: clientPhone.startsWith("+971")` ostida turardi, ya'ni faqat
/// Dubay mijozlariga. O'zbekistonda (`men`) buyurtma ekranida karta usuli
/// hech qachon bo'lmagan — karta bilan to'lov asosiy ("Main") tabdagi
/// «Karta bilan to'lov» qatoridan qilinadi.
///
/// Buning amaliy sababi ham bor: buyurtma vaqtida server gateway'ni
/// tekshirmaydi, ya'ni `CARD` bilan buyurtma **yaratiladi**, lekin
/// to'lanmagan bo'lib qoladi va mijozni baribir to'lov ekraniga olib
/// borish kerak bo'lardi (§8.4, Q50).
const List<String> _paymentMethods = [
  'CASH_ON_DELIVERY',
  'CASHBACK',
  'CREDIT',
];

/// Metodning ekrandagi yorlig'i. Qiymatlar API enum'i — ular tarjima
/// qilinmaydi, faqat yorlig'i qilinadi.
///
/// Kalitlar **eski ilovaning o'sha kalitlari**: shu ekranning matni to'rt
/// tilda allaqachon tarjima qilingan va mijoz uni shu so'zlar bilan taniydi
/// (`in_debt` — "Qarzga", `gl_pay_credit` — "Qarzga (kredit)" emas).
String _methodLabel(BuildContext context, String value) => switch (value) {
      'CASH_ON_DELIVERY' => tr(context, 'pay_on_delivery'),
      'CARD' => tr(context, 'gl_pay_card'),
      'CASHBACK' => tr(context, 'pay_by_cashback'),
      'CREDIT' => tr(context, 'in_debt'),
      _ => value,
    };

/// Savat qatorining yangi katalogga nisbatan holati (Q118).
enum _LineIssue {
  /// Mahsulot katalogda yo'q — o'chirilgan yoki mijoz route'idan chiqib
  /// ketgan (`404`, Q112).
  missing,

  /// `unitPrice == null` — "mavjud emas" (§3, §6.3).
  noPrice,

  /// Serverning `409 ESHOP_NO_PRICE` javobi aynan shu qatorni ko'rsatdi.
  serverNoPrice,

  /// `409 ESHOP_UNIT_NOT_ALLOWED` shu qatorni ko'rsatdi: birlik endi
  /// ruxsat etilmagan (N22).
  unitNotAllowed,

  /// `409 ESHOP_QTY_NOT_WHOLE_UNIT` shu qatorni ko'rsatdi: paketda kasr
  /// miqdor (N22).
  qtyNotWhole,
}

class _BlockedLine {
  const _BlockedLine(this.line, this.issue);

  final CartLine line;
  final _LineIssue issue;

  String reason(BuildContext context) => switch (issue) {
        _LineIssue.missing => tr(context, 'checkout_issue_missing'),
        _LineIssue.noPrice => tr(context, 'checkout_issue_no_price'),
        _LineIssue.serverNoPrice =>
          tr(context, 'checkout_issue_server_no_price'),
        _LineIssue.unitNotAllowed =>
          tr(context, 'checkout_issue_unit_not_allowed'),
        _LineIssue.qtyNotWhole => tr(context, 'checkout_issue_qty_not_whole'),
      };
}

/// Narxi o'zgargan qator: savatdagi snapshot va katalogdagi yangi narx.
///
/// Savat **jimgina qayta narxlanmaydi**: mijoz ikkisini ham ko'rishi kerak.
/// Narxning o'zi serverga yuborilmaydi, demak bu faqat ogohlantirish.
class _PriceChange {
  const _PriceChange(this.line, this.newPrice);

  final CartLine line;
  final double newPrice;
}

class _EshopCheckoutPageState extends State<EshopCheckoutPage> {
  /// §11: `notes` va `paymentNotes` ≤ 1000 belgi.
  static const int _maxNotes = 1000;

  final TextEditingController _notes = TextEditingController();
  final TextEditingController _paymentNotes = TextEditingController();

  /// `ESHOP_DELIVERY_DATE_REQUIRED` kelganda sana maydoniga qaytish uchun.
  final GlobalKey _deliveryDateKey = GlobalKey();

  CartStore? _cart;
  OrdersApi? _api;
  CatalogStore? _catalog;
  DashboardApi? _dashboard;
  bool _ownsCart = false;
  bool _ownsCatalog = false;

  List<CustomerLocation> _locations = const [];
  CreditLimit? _credit;

  /// Keshbek hamyoni — `CASHBACK` qatori yonidagi qoldiq uchun. Yuklanmagan
  /// yoki yiqilgan bo'lsa `null` va qoldiq **umuman ko'rsatilmaydi** (nol
  /// emas: "sarflash mumkin: 0" o'ylab topilgan raqam bo'lardi).
  CashbackWallet? _wallet;

  int? _locationId;

  /// Tanlangan to'lov usuli. **Boshida `null`** — eski ilovadagi kabi mijoz
  /// uni o'zi tanlaydi (`selectPay = 0`): avtomatik tanlangan metod mijoz
  /// ko'rmagan holda buyurtmaga tushib ketardi.
  String? _method;
  DateTime? _deliveryDate;
  DateTime? _creditUntilDate;

  bool _loading = true;
  bool _sending = false;

  /// `locations()` yoki `creditLimit()` yiqildi — checkout ko'rsatilmaydi.
  /// Taxmin qilib davom etish mumkin emas: manzilsiz buyurtma `400`, limitsiz
  /// esa ogohlantirish yo'qoladi.
  ApiException? _loadError;

  /// So'rov yiqilgandan keyingi matn; retry o'sha `clientRequestId` ni
  /// qayta yuboradi.
  String? _failure;

  /// [_failure] ostida «Qayta yuborish» chiqadimi. `409 CUSTOMER_ON_SALES_HOLD`
  /// da chiqmaydi: hujjat avtomatik ham, darhol ham qayta urinishni
  /// taqiqlaydi — blokni faqat ofis oladi.
  bool _failureRetryable = true;

  /// Server `409 CUSTOMER_ON_SALES_HOLD` qaytardi. [EshopCheckoutPage.salesHold]
  /// ulanmagan bo'lsa banner va tugma shunga qaraydi.
  bool _heldByServer = false;

  /// Yangi buyurtma hozir berib bo'lmaydi.
  bool get _onHold {
    final hold = widget.salesHold;
    return hold == null ? _heldByServer : hold.onHold;
  }

  /// Sana maydoni ostida ko'rsatiladigan xato.
  String? _dateError;
  String? _locationError;

  /// To'lov usullari ro'yxati ostidagi xato: usul tanlanmagan yoki keshbek
  /// yetmaydi.
  String? _methodError;

  /// `409 ESHOP_NO_PRICE` ko'rsatgan `productId` lar.
  Set<int> _serverNoPrice = const {};

  /// `409 ESHOP_UNIT_NOT_ALLOWED` / `ESHOP_QTY_NOT_WHOLE_UNIT` ko'rsatgan
  /// savat qatorlari — kalit savatniki: `(productId, uomId)` (N22).
  Map<(int, int), _LineIssue> _serverUnitIssues = const {};

  /// Katalog indeksining keshi: `build` har kadrda 3000 mahsulotdan map
  /// qurmasligi uchun snapshot almashganda bir marta qayta hisoblanadi.
  CatalogSnapshot? _indexedFrom;
  Map<int, Product> _index = const {};

  /// Keshbek kursi; [EshopCheckoutPage.cashbackRate] yoki shu ekran qurgani.
  CashbackRateStore? _rate;
  bool _ownsRate = false;

  @override
  void initState() {
    super.initState();
    widget.salesHold?.addListener(_onChanged);
    // Hisob checkout ochiq turganda ham yangi bo'lishi kerak: jami, keshbek
    // tekshiruvi va sovg'a ogohlantirishi shunga qaraydi.
    widget.promotions?.addListener(_onChanged);
    widget.promotions?.activate();
    _prepare();
  }

  Future<void> _prepare() async {
    var cart = widget.cartStore;
    var api = widget.api;
    var catalog = widget.catalogStore;
    var dashboard = widget.dashboardApi;

    if (cart == null || api == null || catalog == null || dashboard == null) {
      // `await` dan oldin o'qiladi: async orasida `context` ga tegilmaydi.
      final settings = context.read<MySettings>();
      final eshop = await Eshop.instance(
        languageCode: () => settings.locale.languageCode,
      );
      api ??= OrdersApi(eshop.client);
      dashboard ??= DashboardApi(eshop.client);
      if (catalog == null) {
        catalog = CatalogStore(CatalogApi(eshop.client));
        _ownsCatalog = true;
      }
      if (cart == null) {
        final prefs = await SharedPreferences.getInstance();
        cart = CartStore(prefs);
        await cart.load();
        _ownsCart = true;
      }
    }

    if (!mounted) return;
    _cart = cart;
    _api = api;
    _catalog = catalog;
    _dashboard = dashboard;
    cart.addListener(_onChanged);
    catalog.addListener(_onChanged);
    var rate = widget.cashbackRate;
    if (rate == null) {
      final source = dashboard;
      rate = CashbackRateStore(
        source.cashbackRate,
        loadCampaignName: () async {
          final campaigns = await source.cashbackCampaigns();
          return campaigns.isEmpty ? null : campaigns.first.name;
        },
      );
      _ownsRate = true;
    }
    _rate = rate..addListener(_onChanged);
    // Kurs kutilmaydi: kelguncha keshbek foiz bilan turadi (§22.17).
    unawaited(rate.refresh(force: true));
    await _loadAll();
  }

  /// Ochilishda uchalasi **parallel**: ikkita so'rov va katalogni majburiy
  /// qayta o'qish. Uchalasi tugamaguncha spinner turadi.
  Future<void> _loadAll() async {
    final api = _api;
    final catalog = _catalog;
    if (api == null || catalog == null) return;

    setState(() {
      _loading = true;
      _loadError = null;
    });

    // Hamyon **parallel** yuklanadi va kutilmaydi: u faqat `CASHBACK` qatori
    // yonidagi qoldiq uchun, ya'ni yiqilishi checkoutni ochtirmay qo'ymasligi
    // kerak. Xatosi ham ko'rsatilmaydi — qoldiq shunchaki chizilmaydi.
    unawaited(_loadWallet());

    try {
      final results = await Future.wait<Object?>([
        api.locations(),
        api.creditLimit(),
        // [CatalogStore] xatoni o'zida saqlaydi va tashlamaydi, shuning uchun
        // u bu `try` ni ishga solmaydi — natijasi `catalog.hasCatalog` dan
        // o'qiladi.
        catalog.load(force: true).then<Object?>((_) => null),
      ]);
      if (!mounted) return;
      final locations = results[0] as List<CustomerLocation>;
      setState(() {
        _locations = locations;
        _credit = results[1] as CreditLimit;
        // Bitta manzil — avtomatik ishlatiladi, picker ko'rsatilmaydi (Q49).
        // Bir nechta bo'lsa serverning `isDefault` manzili oldindan tanlanadi
        // (N21), mijoz boshqasini tanlay oladi. Eski server bayroq bermaydi —
        // unda avvalgidek tanlov mijozning o'zida.
        _locationId = locations.length == 1
            ? locations.single.id
            : locations.where((l) => l.isDefault).firstOrNull?.id;
        _locationError = null;
        _loading = false;
      });
    } on ApiException catch (e) {
      _failLoad(e);
    } catch (e) {
      // `SessionExpired` va kutilmagan istisnolar ham shu yerda: checkout
      // yarim holatda ochilib qolmasligi kerak.
      _failLoad(ApiException.serverFault('checkout yuklash: $e'));
    }
  }

  /// `GET /eshop/cashback` — `CASHBACK` qatori yonidagi "sarflash mumkin"
  /// qoldig'i uchun.
  ///
  /// Bo'sh massiv xato emas: [DashboardApi.cashback] bunda
  /// [CashbackWallet.none] qaytaradi va uning [CashbackWallet.hasAvailable]
  /// `false` — qoldiq ko'rsatilmaydi. Har qanday xato ham shu holatga olib
  /// keladi, chunki bu ekran uchun ikkisining farqi yo'q: raqam bo'lmasa
  /// chizilmaydi.
  /// Kredit holatini qayta o'qiydi — `409 CREDIT_CLOSED_FOR_PERIOD` dan
  /// keyin (§21.17).
  ///
  /// Jimgina: bu faqat «Qarzga» qatorini kulrangga aylantirish uchun.
  /// Mijozga aytiladigan gap serverning `message` ida allaqachon bor.
  Future<void> _reloadCredit() async {
    final api = _api;
    if (api == null) return;
    try {
      final credit = await api.creditLimit();
      if (!mounted) return;
      setState(() => _credit = credit);
    } catch (_) {
      // Jimgina: eski holat qoladi, qaror baribir serverda.
    }
  }

  Future<void> _loadWallet() async {
    final dashboard = _dashboard;
    if (dashboard == null) return;
    try {
      final wallet = await dashboard.cashback();
      if (!mounted) return;
      setState(() {
        _wallet = wallet;
        // Qoldiq yo'qolsa usul ham ro'yxatdan chiqadi — tanlovni u bilan
        // birga bekor qilamiz, aks holda ko'rinmaydigan usul bilan buyurtma
        // yuborilardi.
        if (_method == 'CASHBACK' && !_cashbackOfferable) _method = null;
      });
    } catch (_) {
      // Jimgina: checkoutning asosiy ishi buyurtma berish.
    }
  }

  void _failLoad(ApiException e) {
    if (!mounted) return;
    setState(() {
      _loadError = e;
      _loading = false;
    });
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {
      // Aksiya hisobi keshbek tanlangandan keyin kelib, aksiyani ko'rsatsa,
      // tanlov bekor qilinadi va sababi aytiladi: yopiq usul tanlangan
      // holda qolmasin.
      if (_method == 'CASHBACK' && _cashbackBlockedByPromotion) {
        _method = null;
        _methodError = tr(context, 'cashback_not_for_promo');
      }
    });
  }

  @override
  void dispose() {
    widget.salesHold?.removeListener(_onChanged);
    widget.promotions?.removeListener(_onChanged);
    widget.promotions?.deactivate();
    _cart?.removeListener(_onChanged);
    _catalog?.removeListener(_onChanged);
    _rate?.removeListener(_onChanged);
    if (_ownsRate) _rate?.dispose();
    if (_ownsCart) _cart?.dispose();
    if (_ownsCatalog) _catalog?.dispose();
    _notes.dispose();
    _paymentNotes.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- katalog

  Map<int, Product> _catalogIndex(CatalogSnapshot snapshot) {
    if (_indexedFrom == snapshot) return _index;
    _indexedFrom = snapshot;
    _index = {for (final p in snapshot.items) p.id: p};
    return _index;
  }

  /// Savatni **yangi** katalog snapshot'iga solishtiradi (Q118, N19).
  ///
  /// Backendda savatni oldindan tekshirish (validate / quote) endpointi
  /// **yo'q**, savat butunlay ilovada yashaydi — demak o'zgargan savatni
  /// topishning yagona yo'li checkout ochilganda katalogni qayta o'qib,
  /// qatorlarni shu nusxaga solishtirish. Topilmagan yoki narxsiz qator
  /// serverda baribir `409 ESHOP_NO_PRICE` beradi, shuning uchun ularni shu
  /// yerda to'xtatish arzonroq.
  List<_BlockedLine> _blockedLines(Map<int, Product> index) {
    // `truncated: true` — katalog 3000 mahsulotdan oshgan va `/all` **to'liq
    // emas** (Q113). Bunday nusxada "topilmadi" degani "sotuvdan chiqdi"
    // degani emas: mahsulot shunchaki kesilgan qismda qolgan bo'lishi mumkin.
    // Shu holatda "topilmadi" bo'yicha to'smaymiz — noto'g'ri to'siq mijozga
    // haqiqiy buyurtmani berdirmay qo'yadi, o'tkazib yuborilgan tekshiruv esa
    // eng yomoni serverning `409` iga olib keladi, uni allaqachon qayta
    // ishlaymiz. Narxi yo'q qator har holda to'xtatiladi.
    final partialCatalog = _catalog?.snapshot?.truncated ?? false;

    final blocked = <_BlockedLine>[];
    for (final line in _cart!.lines) {
      final product = index[line.productId];
      // Narx belgisi faqat pullik qatorga: narxsiz tovar ham sovg'a bo'la
      // oladi. [_serverNoPrice] esa `productId` bo'yicha, ya'ni o'sha
      // tovarning sovg'a qatoriga ham tushib qolardi.
      final paid = !line.isGift;
      if (product == null) {
        // Sovg'a qatori to'smaydi: uni kontroller o'chirilsa qayta qo'shadi
        // va mijoz buyurtma bera olmay qolardi. Sovg'ani server hal qiladi.
        if (!partialCatalog && paid) {
          blocked.add(_BlockedLine(line, _LineIssue.missing));
        }
      } else if (paid && product.unitPrice == null) {
        blocked.add(_BlockedLine(line, _LineIssue.noPrice));
      } else if (paid && _serverNoPrice.contains(line.productId)) {
        blocked.add(_BlockedLine(line, _LineIssue.serverNoPrice));
      } else if (_serverUnitIssues[(line.productId, line.uomId)]
          case final issue?) {
        blocked.add(_BlockedLine(line, issue));
      }
    }
    return blocked;
  }

  /// Narxi o'zgargan (lekin baribir buyurtma qilinadigan) qatorlar.
  List<_PriceChange> _priceChanges(Map<int, Product> index) {
    final changes = <_PriceChange>[];
    for (final line in _cart!.lines) {
      // Sovg'a bepul: uning narxi o'zgargani mijozga hech narsa demaydi.
      if (line.isGift) continue;
      final price = index[line.productId]?.unitPrice;
      if (price == null || price == line.unitPrice) continue;
      changes.add(_PriceChange(line, price));
    }
    return changes;
  }

  // ----------------------------------------------------------------- amallar

  Future<void> _removeLine(CartLine line) async {
    await _cart!.remove(
      line.productId,
      line.uomId,
      promoRole: line.promoRole,
      promoId: line.promoId,
    );
    if (!mounted) return;
    setState(() {
      // Qator savatdan ketdi — serverning u haqidagi belgisi ham keraksiz.
      _serverNoPrice = {..._serverNoPrice}..remove(line.productId);
      _serverUnitIssues = {..._serverUnitIssues}
        ..remove((line.productId, line.uomId));
    });
  }

  DateTime get _today => DateUtils.dateOnly(DateTime.now());

  Future<void> _pickDate({
    required DateTime? current,
    required ValueChanged<DateTime> onPicked,
  }) async {
    final today = _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? today,
      // Bugundan oldin tanlanmaydi: server `400 DOC_VALIDATION_FAILED`
      // beradi (§11). Lead time, gorizont va ish kuni qoidasi **yo'q**
      // (Q56), shuning uchun picker aynan bugundan boshlanadi va oxirgi
      // sana faqat UI chegarasi — serverda yuqori chegara yo'q.
      firstDate: today,
      lastDate: DateTime(today.year + 2, today.month, today.day),
    );
    if (picked == null || !mounted) return;
    onPicked(DateUtils.dateOnly(picked));
  }

  /// Buyurtma tanasiga ketadigan `customerLocationId`.
  ///
  /// Ro'yxat bo'sh bo'lsa `null` qaytadi va maydon tanaga **umuman
  /// qo'shilmaydi** (§12.2, Q49) — `null` yuborish "manzil tanlanmadi" bo'lib
  /// qolardi.
  int? get _effectiveLocationId => _locations.isEmpty ? null : _locationId;

  /// Hamyonda savat summasini qoplashga yetarli keshbek bormi.
  ///
  /// Backend bu tekshiruvga ruxsat berdi (2026-10-24 javobi, 3-band), lekin
  /// `available` **keshbek valyutasida**, savat esa buyurtma valyutasida.
  /// Kurs ilovaga berilmaydi (Q119, N19), shuning uchun solishtirish faqat
  /// valyutalar **bir xil** bo'lganda qilinadi; boshqa holatda qaror
  /// serverniki — u `409 ESHOP_CASHBACK_NOT_ENOUGH` bilan o'z raqamlarini
  /// qaytaradi. O'z kursimizni o'ylab topib "yetmaydi" deyish pul qoidasini
  /// ilovada yozish bo'lardi.
  ///
  /// Aksiya hisobi bor serverda solishtiriladigan summa — aksiyadan keyingi
  /// `totalAmount`, va faqat u **joriy** savatniki bo'lsa ([_freshPromotion]).
  /// Boshqa holatda (hisob kelmagan, yiqilgan, eskirgan) tekshiruv yo'q:
  /// yalpi summa aksiyadan katta bo'lishi mumkin va mijoz bekorga to'xtardi —
  /// server `409 ESHOP_CASHBACK_NOT_ENOUGH` bilan o'zi aytadi (javoblar §9).
  /// Eski serverda (`unsupported`) — avvalgidek savat summasi bilan.
  bool get _cashbackTooLow {
    final wallet = _wallet;
    final cart = _cart;
    if (wallet == null || cart == null) return false;
    if (!wallet.hasAvailable) return false;
    var amount = cart.total;
    var currency = cart.currencyId;
    final promo = widget.promotions;
    if (promo != null && promo.status != PromotionCartStatus.unsupported) {
      final fresh = _freshPromotion;
      if (fresh == null) return false;
      amount = fresh.totalAmount!;
      currency = fresh.currencyId;
    }
    if (currency == null || wallet.currencyId != currency) return false;
    return wallet.available! < amount;
  }

  /// Joriy savatning server hisobi — savat ekranidagi qoida: faqat
  /// `isFresh` va `totalAmount` bor bo'lsa. Yiqilgan yoki rad etilgan holat
  /// oxirgi natijani saqlab turadi, u esa boshqa savatniki bo'lishi mumkin.
  PromotionEvaluation? get _freshPromotion {
    final promo = widget.promotions;
    if (promo == null || !promo.isFresh) return null;
    final result = promo.result;
    return result?.totalAmount == null ? null : result;
  }

  /// `evaluate` yiqildi (javoblar §9): summa «≈» bilan, aksiya buyurtmada
  /// hisoblanadi.
  bool get _promotionApproximate =>
      _freshPromotion == null &&
      widget.promotions?.status == PromotionCartStatus.failed;

  bool _validate() {
    String? locationError;
    String? dateError;
    String? methodError;

    if (_method == null) {
      methodError = tr(context, 'inv_type');
    }
    if (_locations.isNotEmpty && _locationId == null) {
      locationError = tr(context, 'checkout_choose_address');
    }
    if (_method == 'CASH_ON_DELIVERY' && _deliveryDate == null) {
      dateError = tr(context, 'enter_delivery_date');
    }
    if (_method == 'CREDIT' && _creditUntilDate == null) {
      dateError = tr(context, 'checkout_choose_credit_date');
    }
    // Eski ilovadagi qoida: keshbek yetmasa buyurtma yuborilmaydi.
    if (_method == 'CASHBACK' && _cashbackTooLow) {
      methodError = tr(context, 'lack_of_cashback');
    }
    // Aksiyali savat keshbek bilan yuborilmaydi — tanlov aksiya hisobi
    // kelishidan oldin qilingan bo'lishi mumkin.
    if (_method == 'CASHBACK' && _cashbackBlockedByPromotion) {
      methodError = tr(context, 'cashback_not_for_promo');
    }

    setState(() {
      _locationError = locationError;
      _dateError = dateError;
      _methodError = methodError;
    });
    return locationError == null && dateError == null && methodError == null;
  }

  Future<void> _submit() async {
    final cart = _cart!;
    final api = _api!;
    if (!_validate()) return;
    if (!await _confirmGiftChoice()) return;
    if (!mounted) return;
    final method = _method!;

    final locationId = _effectiveLocationId;
    final notes = _trimOrNull(_notes.text);
    final paymentNotes = _trimOrNull(_paymentNotes.text);
    // Sana faqat o'z metodida yuboriladi: `CREDIT` da `deliveryDate` ning
    // ma'nosi yo'q, `creditUntilDate` esa boshqa metodlarda e'tiborsiz
    // qoldiriladi (§11).
    final deliveryDate =
        method == 'CASH_ON_DELIVERY' ? _isoDate(_deliveryDate) : null;
    final creditUntilDate =
        method == 'CREDIT' ? _isoDate(_creditUntilDate) : null;

    // Barmoq izi serverga ketadigan **hamma narsadan** quriladi va
    // `clientRequestId` shunga bog'lanadi:
    // - bitta bosishning retry'ida barmoq izi o'zgarmaydi, demak [beginOrder]
    //   o'sha UUID ni qaytaradi va yo'qolgan javob ikkinchi buyurtma
    //   yaratmaydi (§11, §19);
    // - savat yoki forma tahrir qilinsa barmoq izi boshqa bo'ladi va yangi
    //   UUID olinadi — server id'ni **abadiy** eslaydi (Q120) va eski id
    //   bilan kelgan yangi kontentni jimgina e'tiborsiz qoldirardi.
    final fingerprint = CartStore.fingerprintOf(
      lines: cart.lines,
      locationId: locationId,
      deliveryDate: deliveryDate,
      notes: notes,
      paymentMethod: method,
      creditUntilDate: creditUntilDate,
      paymentNotes: paymentNotes,
      promotionId: cart.promotionId,
    );
    final clientRequestId = cart.beginOrder(fingerprint: fingerprint);

    setState(() {
      _sending = true;
      _failure = null;
      _failureRetryable = true;
    });

    try {
      final order = await api.create(
        clientRequestId: clientRequestId,
        // Qatorda **faqat** `productId`, `qty`, `uomId` (baza birligi
        // bo'lmaganda) va sovg'ada `promoRole`/`promoId`. Narx yuborilmaydi
        // (§8.1).
        items: [for (final line in cart.lines) line.toOrderItem()],
        paymentMethod: method,
        customerLocationId: locationId,
        deliveryDate: deliveryDate,
        notes: notes,
        creditUntilDate: creditUntilDate,
        paymentNotes: paymentNotes,
        // Faqat aksiya kartochkasidan boshlangan savatda (§9.5).
        promotionId: cart.promotionId,
      );
      // Bu yergacha yetgan javob `201` yoki `200 Idempotent-Replayed` —
      // ikkisi ham muvaffaqiyat (§11), shuning uchun statusga qarab
      // shoxlanmaymiz.
      await cart.completeOrder();
      // Buyurtma aksiyani ishlatdi — ro'yxatdagi `timesLeft` endi boshqa.
      if (order.promotions.isNotEmpty) {
        unawaited(widget.promotionsStore?.load(force: true));
      }
      if (!mounted) return;
      setState(() => _sending = false);
      await _showSuccess(order);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      await _handleFailure(e);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _failure = tr(context, 'checkout_send_failed');
      });
    }
  }

  /// Mijoz tanlashi kerak bo'lgan sovg'a qolganmi (javoblar §5). `true` —
  /// yuborish davom etadi.
  ///
  /// Ogohlantirish, to'siq emas: «Без подарка» bilan buyurtma ketadi (sovg'a
  /// yo'qoladi, aksiya limiti baribir sanaladi). «Выбрать» tanlash oynasini
  /// ochadi va yuborish to'xtaydi — savat o'zgaradi, mijoz uni ko'rib qayta
  /// bosadi. Faqat joriy savatning hisobiga qaraladi (`isFresh`).
  Future<bool> _confirmGiftChoice() async {
    final promo = widget.promotions;
    final result = promo != null && promo.isFresh ? promo.result : null;
    final due = result?.gifts.where((g) => g.needsChoice).firstOrNull;
    if (due == null) return true;

    final withoutGift = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'promo_no_gift')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr(dialogContext, 'promo_choose')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr(dialogContext, 'promo_without_gift')),
          ),
        ],
      ),
    );
    if (withoutGift == true) return true;
    final store = widget.promotionsStore;
    final cart = _cart;
    if (withoutGift == false && store != null && cart != null && mounted) {
      // Picker'ning o'sha chaqiruvi savat ekranidagidek: miqdor = savatdagi
      // shu aksiya sovg'alari + `qtyDue`.
      await showGiftPicker(context, due: due, promotions: store, cart: cart);
    }
    return false;
  }

  /// `409 ESHOP_PROMOTION_ENDED` / `ESHOP_PROMOTION_NOT_FOR_CUSTOMER`:
  /// aksiya endi yo'q (Review Focus 5).
  ///
  /// `promotionId` va shu aksiyaning sovg'a qatorlari olib tashlanadi, pullik
  /// qatorlar qoladi. Buyurtma yaratilmagan, shuning uchun saqlangan UUID
  /// tashlanadi — keyingi yuborish **yangi** `clientRequestId` oladi (savat
  /// o'zgargani uchun barmoq izi ham baribir boshqa). «Qayta yuborish»
  /// taklif qilinmaydi: savat o'zgardi, mijoz uni ko'rib o'zi yuboradi.
  Future<void> _dropEndedPromotion(ApiException e) async {
    final cart = _cart!;
    final id = parseIntField(e.extra['promotionId']) ?? cart.promotionId;
    setState(() {
      _failure = e.message;
      _failureRetryable = false;
    });
    if (id != null) await cart.dropPromotion(id);
    await cart.discardPendingOrder();
    if (id != null) widget.promotionsStore?.forget(id);
  }

  Future<void> _handleFailure(ApiException e) async {
    if (e.isPromotionGone) return _dropEndedPromotion(e);
    // **`businessRule`, `errorCode` emas**: jonli serverda `errorCode` umumiy
    // `DOC_BUSINESS_VIOLATION` bo'lib keladi va aniq sabab faqat shu yerda.
    switch (e.businessRule) {
      case 'CUSTOMER_ON_SALES_HOLD':
        // Ofis yangi sotuvni to'xtatgan (2026-12-03). Savat **qoladi**,
        // avtomatik qayta urinish yo'q. Rad etilgan urinish buyurtma
        // yaratmagan, shuning uchun saqlangan UUID tashlanadi: blok olingach
        // o'sha savat yangi `clientRequestId` bilan ketadi (§8.1).
        //
        // Matn ilovaniki: server xabari xodimlar ilovasi bilan umumiy va
        // ofis tilida («mijoz blokda… realizatsiya»).
        setState(() {
          _heldByServer = true;
          _failure = tr(context, 'checkout_err_sales_hold');
          _failureRetryable = false;
        });
        unawaited(_cart?.discardPendingOrder());
        // 409 — haqiqat: banner darhol chiqadi, profil fonda qayta o'qiladi.
        unawaited(widget.salesHold?.markOnHold());
      case 'ESHOP_NO_PRICE':
        setState(() {
          _serverNoPrice = _noPriceIds(e);
          _failure = tr(context, 'checkout_err_no_price');
        });
      case 'ESHOP_UNIT_NOT_ALLOWED':
        setState(() {
          _serverUnitIssues = _unitIssueLines(e, _LineIssue.unitNotAllowed);
          _failure = tr(context, 'checkout_err_unit_not_allowed');
        });
      case 'ESHOP_QTY_NOT_WHOLE_UNIT':
        setState(() {
          _serverUnitIssues = _unitIssueLines(e, _LineIssue.qtyNotWhole);
          _failure = tr(context, 'checkout_err_qty_not_whole');
        });
      case 'ESHOP_CASHBACK_NOT_ENOUGH':
        // Raqamlar **keshbek valyutasida** keladi (2026-10-24 javobi,
        // 3-band) — o'girilmaydi, kursni biz bilmaymiz. Server bermasa eski
        // umumiy matn qoladi.
        setState(() {
          final currency = parseNonBlank(e.extra['currencyId']) ?? '';
          final balance = parseMoney(e.extra['cashbackBalance']);
          final total = parseMoney(e.extra['orderTotal']);
          _methodError = (balance == null || total == null)
              ? tr(context, 'lack_of_cashback')
              : trp(context, 'checkout_err_cashback_not_enough', {
                  'balance': _withCurrency(balance, currency),
                  'total': _withCurrency(total, currency),
                });
          _failure = _methodError;
        });
      case 'CASHBACK_CURRENCY_NOT_CONFIGURED':
        // Kompaniyada keshbek o'chiq (2026-10-24 javobi, 1-band). Usul
        // umuman ko'rinmasligi kerak edi, demak hamyon yoki katalog
        // eskirgan: tanlovni bekor qilamiz va hamyonni qayta so'raymiz.
        setState(() {
          _method = null;
          _methodError = tr(context, 'checkout_err_cashback_off');
          _failure = _methodError;
        });
        unawaited(_loadWallet());
      case 'CREDIT_CLOSED_FOR_PERIOD':
        // Oyning cheklov kunidan o'tib ketilgan (§21.17, Q180). Ekran yarim
        // tunni ochiq holda o'tkazgan bo'lishi mumkin, ya'ni bayroq hali
        // "ochiq" turgan bo'lsa ham shu javob keladi — shuning uchun bu
        // yerda tanlov bekor qilinadi va limit qayta o'qiladi, qator
        // o'zi kulrangga aylanadi.
        setState(() {
          _method = null;
          _methodError = e.message;
          _failure = e.message;
        });
        unawaited(_reloadCredit());
      case 'CREDIT_LIMIT_EXCEEDED':
        // Savat **saqlanadi**: mijoz metodni yoki savatni o'zgartirib qayta
        // urinishi kerak (§11).
        setState(() => _failure = e.message);
        await _showCreditLimitDialog(e);
      case 'ESHOP_DELIVERY_DATE_REQUIRED':
        // Serverning o'z matni maydon ostiga qo'yiladi: mijoz allaqachon sana
        // tanlagan bo'lishi mumkin (lokal tekshiruv o'tgan), shunda "sanani
        // tanlang" deb yozish ziddiyat bo'lardi.
        setState(() {
          _dateError = e.message;
          _failure = e.message;
        });
        final box = _deliveryDateKey.currentContext;
        if (box != null) await Scrollable.ensureVisible(box, alignment: 0.1);
      default:
        // Qolgan hammasi — serverning o'z matni: u allaqachon tarjima
        // qilingan, ilova uni qayta yozmaydi.
        setState(() => _failure = e.message);
    }
  }

  /// `409 ESHOP_UNIT_NOT_ALLOWED` / `ESHOP_QTY_NOT_WHOLE_UNIT` ko'rsatgan
  /// savat qatorlari (N22, 2026-11-26).
  ///
  /// Server rad etilgan qatorlarni ikki shaklda beradi:
  /// 1. `lines[]` — `{ line, productId, uomId, qty }`, `line` — yuborilgan
  ///    `items` dagi 1-asosli o'rin. `items` aynan `cart.lines` tartibida
  ///    quriladi, shuning uchun avval shu o'rin olinadi (o'sha joydagi
  ///    `productId` mos kelsa). Mos kelmasa — `productId` + `uomId` bo'yicha;
  ///    baza birligida `uomId` yuborilmagani uchun u javobda ham yo'q.
  /// 2. Faqat `productIds` — shu mahsulotning savatdagi hamma qatori.
  ///
  /// **Deploydan oldingi** server ikkalasini ham bermaydi: bo'sh xarita
  /// qaytadi, hech qaysi qator bloklanmaydi va umumiy matn qoladi (avvalgidek).
  Map<(int, int), _LineIssue> _unitIssueLines(
    ApiException e,
    _LineIssue issue,
  ) {
    final cartLines = _cart!.lines;
    final marked = <(int, int), _LineIssue>{};
    void mark(CartLine line) => marked[(line.productId, line.uomId)] = issue;

    final lines = e.extra['lines'];
    if (lines is List) {
      for (final raw in lines) {
        if (raw is! Map) continue;
        final productId = parseIntField(raw['productId']);
        if (productId == null) continue;
        final index = (parseIntField(raw['line']) ?? 0) - 1;
        if (index >= 0 &&
            index < cartLines.length &&
            cartLines[index].productId == productId) {
          mark(cartLines[index]);
          continue;
        }
        final uomId = parseIntField(raw['uomId']);
        for (final line in cartLines) {
          if (line.productId != productId) continue;
          if (uomId == null ? line.base : line.uomId == uomId) mark(line);
        }
      }
      if (marked.isNotEmpty) return marked;
    }

    final ids = e.extra['productIds'];
    if (ids is List) {
      final products = {for (final raw in ids) parseIntField(raw)};
      for (final line in cartLines) {
        if (products.contains(line.productId)) mark(line);
      }
    }
    return marked;
  }

  /// `409 ESHOP_NO_PRICE` ko'rsatgan mahsulotlar (Q131).
  ///
  /// Uch bosqich, chunki server ikki xil javob berishi mumkin:
  /// 1. `extra['productIds']` — 2026-10-22 da qo'shilgan to'g'ri maydon. Hali
  ///    **deploy qilinmagan**, shuning uchun u yagona manba bo'la olmaydi.
  /// 2. Bo'lmasa — `detail` ning **oxirgi** `[...]` ro'yxati
  ///    (`These products have no sell price in UZS: [1002, 1003]`).
  /// 3. `message` dan **qidirilmaydi**: id'lar u yerda hech qachon bo'lmagan,
  ///    u umumiy tarjima qilingan matn. Avval shu yerdan qidirardik va
  ///    natijada birorta qator belgilanmasdi (§8.1 hujjatda xato edi).
  ///
  /// Topilgani savatdagi id'lar bilan kesishtiriladi: matndan kelgan son
  /// (sana, summa) tasodifiy qatorni bloklab qo'ymasligi uchun.
  Set<int> _noPriceIds(ApiException e) {
    final inCart = {for (final line in _cart!.lines) line.productId};

    final structured = e.extra['productIds'];
    if (structured is List) {
      final ids = <int>{};
      for (final raw in structured) {
        final id = parseIntField(raw);
        if (id != null && inCart.contains(id)) ids.add(id);
      }
      if (ids.isNotEmpty) return ids;
    }

    final detail = e.detail ?? '';
    final lists = RegExp(r'\[([^\[\]]*)\]').allMatches(detail).toList();
    if (lists.isEmpty) return const {};
    final found = <int>{};
    for (final match in RegExp(r'\d+').allMatches(lists.last.group(1)!)) {
      final id = int.tryParse(match.group(0)!);
      if (id != null && inCart.contains(id)) found.add(id);
    }
    return found;
  }

  Future<void> _showCreditLimitDialog(ApiException e) async {
    // Raqamlar `extra` da keladi va **USD** da (Q68): valyuta kodi ham
    // javobdan olinadi, o'ylab topilmaydi.
    final currency = parseNonBlank(e.extra['currencyId']) ?? '';
    final rows = <(String, double?)>[
      (
        tr(context, 'checkout_credit_limit'),
        parseMoney(e.extra['creditLimit'])
      ),
      (tr(context, 'checkout_debt'), parseMoney(e.extra['currentDebt'])),
      (tr(context, 'checkout_open_orders'), parseMoney(e.extra['openOrders'])),
      (tr(context, 'checkout_this_order'), parseMoney(e.extra['thisOrder'])),
      (
        tr(context, 'checkout_available_limit'),
        parseMoney(e.extra['availableLimit']),
      ),
    ];

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'checkout_credit_exceeded_title')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(e.message),
            const SizedBox(height: 12),
            for (final row in rows)
              if (row.$2 != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(row.$1),
                      Text(
                        _withCurrency(row.$2!, currency),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr(dialogContext, 'gl_close')),
          ),
        ],
      ),
    );
  }

  Future<void> _showSuccess(EshopOrder order) async {
    // Raqamlar **javobdan**: savatning o'z summasi bu yerda ishlatilmaydi
    // (§7). Savat esa allaqachon tozalangan.
    final number = order.orderNumber ?? '#${order.id}';
    final total = order.totalAmount;
    // Server buyurtmada sovg'ani qo'shgan / qisqartirgan bo'lsa — uning
    // matnlari o'zgarishsiz, faqat shu yerda (bir marta). Bo'sh matn
    // chizilmaydi.
    final changes = [
      for (final a in order.promotionAdjustments)
        if (a.text.isNotEmpty) a.text,
    ];

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'checkout_accepted_title')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trp(
                dialogContext, 'checkout_order_number', {'number': number})),
            if (total != null) ...[
              const SizedBox(height: 8),
              Text(trp(dialogContext, 'checkout_order_amount', {
                'amount': _withCurrency(total, order.currencyId ?? ''),
              })),
            ],
            // Keshbek **shu yerda** ko'rsatiladi: buyurtma javobida u
            // serverning o'z qoidasi bo'yicha hisoblanib muzlatilgan (§11),
            // ya'ni bu raqam ilovaniki emas. Savatda esa bunday raqam yo'q.
            if (order.cashbackAmount != null) ...[
              const SizedBox(height: 8),
              Text(trp(dialogContext, 'orders_line_cashback', {
                'value': _withCurrency(
                  order.cashbackAmount!,
                  order.cashbackCurrencyId ?? order.currencyId ?? '',
                ),
              })),
            ],
            if (changes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                tr(dialogContext, 'promo_order_changes'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              for (final text in changes)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(text),
                ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr(dialogContext, 'gl_close')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    widget.onOrderPlaced?.call(context, order);
  }

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final cart = _cart;
    final catalog = _catalog;
    if (_loading || cart == null || catalog == null) {
      return _scaffold(child: const EshopLoader());
    }

    final loadError = _loadError;
    if (loadError != null) {
      return _scaffold(
        child: _FullScreenError(
          title: tr(context, 'checkout_open_failed'),
          message: loadError.message,
          onRetry: _loadAll,
        ),
      );
    }

    final snapshot = catalog.snapshot;
    if (snapshot == null) {
      // Katalogsiz eskirgan qatorni aniqlab bo'lmaydi (Q118), ya'ni savat
      // tekshirilmagan holda ketardi. Taxmin qilmaymiz — qayta urinish.
      return _scaffold(
        child: _FullScreenError(
          title: tr(context, 'catalog_load_failed'),
          message: catalog.error?.message ??
              tr(context, 'checkout_catalog_required'),
          onRetry: _loadAll,
        ),
      );
    }

    if (cart.isEmpty) {
      return _scaffold(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: GlassCard(
              padding: const EdgeInsets.all(24),
              child: Text(
                tr(context, 'checkout_cart_empty'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      );
    }

    final index = _catalogIndex(snapshot);
    final blocked = _blockedLines(index);
    final changes = _priceChanges(index);

    return _scaffold(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                // Blok banneri eng tepada: mijoz formani to'ldirib o'tirmasin.
                SalesHoldBanner(
                  store: widget.salesHold,
                  forceVisible: widget.salesHold == null && _heldByServer,
                ),
                if (catalog.error != null) ...[
                  _Notice(
                    icon: Icons.info_outline,
                    color: Colors.orange,
                    title: tr(context, 'checkout_catalog_not_refreshed'),
                    // Server matni `{message}` orqali o'zgarishsiz o'tadi.
                    body: trp(context, 'checkout_catalog_not_refreshed_body', {
                      'message': catalog.error!.message,
                    }),
                  ),
                  const SizedBox(height: 12),
                ],
                if (blocked.isNotEmpty) ...[
                  _BlockedBlock(lines: blocked, onRemove: _removeLine),
                  const SizedBox(height: 12),
                ],
                _creditBlock(),
                _addressSection(),
                _paymentSection(),
                _YellowNote(tr(context, 'cashback_warning')),
                const SizedBox(height: 20),
                _notesSection(),
                const SizedBox(height: 12),
                _cartSection(changes),
                if (_failure != null) ...[
                  const SizedBox(height: 12),
                  _Notice(
                    icon: Icons.error_outline,
                    color: Colors.red,
                    title: tr(context, 'checkout_failed_title'),
                    body: _failure!,
                    // Retry **o'sha** `clientRequestId` ni qayta yuboradi:
                    // forma o'zgarmagani uchun barmoq izi ham o'zgarmaydi
                    // (§19).
                    action: _sending ? null : _submit,
                    actionLabel: _failureRetryable
                        ? tr(context, 'checkout_resend')
                        : null,
                  ),
                ],
              ],
            ),
          ),
          // `enforced && exceeded` — server har qanday buyurtmani rad etadi
          // (Q132), shuning uchun tugma ochiq qolmaydi: aks holda mijoz
          // formani to'ldirib, so'ng `409` ga urilardi.
          //
          // Blokda (2026-12-03) ham shunday: server har buyurtmani rad etadi.
          _submitBar(blocked.isEmpty &&
              !(_credit?.blocksCheckout ?? false) &&
              !_onHold),
        ],
      ),
    );
  }

  Widget _scaffold({required Widget child}) => EshopScaffold(
        appBar: eshopAppBar(
          context,
          // Eski ekrandagi sarlavha va uning kaliti; orqaga strelkasi yo'q —
          // qaytish pastki paneldagi "Orqaga" tugmasi orqali.
          title: tr(context, 'verify_ord'),
          centerTitle: true,
          automaticallyImplyLeading: false,
        ),
        // `bottom: false` — pastki chekkani [EshopBottomBar] o'zi hisobga
        // oladi, shunda uning oq yuzasi ekran chetigacha yetadi.
        body: SafeArea(top: false, bottom: false, child: child),
      );

  Widget _creditBlock() {
    final credit = _credit;
    // Limit sozlanmagan mijozda blok butunlay yashiriladi (§9).
    if (credit == null || !credit.hasLimit || !credit.shouldWarn) {
      return const SizedBox.shrink();
    }

    final available = credit.availableLimit;
    // Savat summasini USD ga o'girib "shuncha oshdingiz" deb aytmaymiz: kurs
    // endpointi yo'q (Q119, N19) va katalog boshqa valyutada bo'lishi mumkin.
    // Shuning uchun bu faqat ogohlantirish va u buyurtmani **bloklamaydi** —
    // qarorni server beradi (`409 CREDIT_LIMIT_EXCEEDED`).
    //
    // Matn **butun gaplardan** yig'iladi (har biri o'z kaliti), gap ichidagi
    // bo'laklar ulanmaydi — so'z tartibini tarjimon hal qiladi.
    final body = <String>[
      if (available != null)
        trp(context, 'checkout_credit_available', {
          'amount': _withCurrency(available, credit.currencyId),
        }),
      tr(context, 'checkout_credit_currency_note'),
    ];

    // `enforced` majburiy bo'lsa (Q132) bu ogohlantirish emas, to'siq:
    // server barcha yangi buyurtmalarni rad etadi. Mijozga nima qilishi
    // kerakligini aytamiz, "yuborib ko'ring" demaymiz.
    final blocks = credit.blocksCheckout;
    body.add(blocks
        ? tr(context, 'checkout_credit_blocked')
        : tr(context, 'checkout_credit_may_try'));

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _Notice(
        icon: Icons.account_balance_wallet_outlined,
        color: blocks ? Colors.red : Colors.orange,
        title: blocks
            ? tr(context, 'checkout_credit_limit_full')
            : tr(context, 'checkout_credit_limit'),
        body: body.join(' '),
      ),
    );
  }

  Widget _addressSection() {
    // Ro'yxat bo'sh — maydon **umuman yo'q** va tanaga `customerLocationId`
    // qo'shilmaydi (§12.2, Q49).
    if (_locations.isEmpty) return const SizedBox.shrink();

    if (_locations.length == 1) {
      // Bitta manzil avtomatik ishlatiladi: tanlash kerak emas, faqat
      // ko'rsatiladi (Q49).
      return _Section(
        icon: Icons.location_on_outlined,
        title: tr(context, 'checkout_address_title'),
        child: Text(_locations.single.displayName),
      );
    }

    return _Section(
      icon: Icons.location_on_outlined,
      title: tr(context, 'checkout_address_title'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<int>(
            initialValue: _locationId,
            isExpanded: true,
            decoration: eshopInputDecoration(
              context,
              hintText: tr(context, 'checkout_choose_address_hint'),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
            items: [
              for (final location in _locations)
                DropdownMenuItem(
                  value: location.id,
                  // Yorliq `displayName` dan: zahira zanjiri modelda
                  // (`address` -> `landmark` -> `code` -> `#id`).
                  child: Text(location.displayName,
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _sending
                ? null
                : (value) => setState(() {
                      _locationId = value;
                      _locationError = null;
                    }),
          ),
          if (_locationError != null) _fieldError(_locationError!),
        ],
      ),
    );
  }

  /// Kompaniyada cashback yoqilganmi (Q133).
  ///
  /// Signal katalogda: cashback o'chiq bo'lsa mahsulot elementlarida
  /// `cashbackPercent` kaliti **umuman bo'lmaydi** (§6.3), va bu aynan
  /// `CASHBACK_CURRENCY_NOT_CONFIGURED` ni beradigan o'sha sozlama. Shuning
  /// uchun alohida so'rov kerak emas — allaqachon yuklangan katalogga qaraymiz.
  ///
  /// Katalog kelmagan bo'lsa yashirmaymiz: metodni noto'g'ri olib tashlagandan
  /// ko'ra, serverga qo'yib yuborib xatosini ko'rsatgan yaxshiroq.
  bool get _cashbackEnabled {
    final items = _catalog?.snapshot?.items;
    if (items == null || items.isEmpty) return true;
    return items.any((p) => p.cashbackPercent != null);
  }

  /// `CASHBACK` usuli taklif qilinadimi.
  ///
  /// Ikki shart ham kerak (2026-10-24 javobi, 3-band): kompaniyada keshbek
  /// yoqilgan **va** hamyonda sarflanadigan qoldiq bor. Backend buni aniq
  /// yozdi: "Do not offer it blind" — qoldiqsiz usul mijozni faqat `409` ga
  /// olib boradi.
  ///
  /// Hamyon hali yuklanmagan bo'lsa ham yashiriladi: u parallel keladi va
  /// kelganda usul o'zi paydo bo'ladi. Teskarisi — ko'rsatib turib keyin
  /// olib qo'yish — mijoz tanlab ulgurgan paytda yomonroq.
  ///
  /// Bo'sh `[]` bu yerda "keshbek o'chiq" degani **emas**: u keshbek yoniq
  /// mijozda ham, hali hech narsa yig'masa, normal javob. O'chiq-yoniqni
  /// faqat katalog aytadi ([_cashbackEnabled]).
  bool get _cashbackOfferable =>
      _cashbackEnabled && (_wallet?.hasAvailable ?? false);

  /// Savatda aksiya ishlayapti — keshbek bilan to'lab bo'lmaydi
  /// (egasining qoidasi, 2026-12-12): aksiya va keshbek ikkalasi birga
  /// berilmaydi.
  ///
  /// Aksiya deb uch holat olinadi:
  /// - savat «Заказать по акции» orqali yig'ilgan (`promotionId`);
  /// - savatda aksiya qatori bor (sovg'a, `promoRole`/`promoId`);
  /// - serverning **joriy** hisobida qo'llangan aksiya bor (`applied`) —
  ///   oddiy savat ham aksiya shartiga tushishi mumkin.
  ///
  /// Aksiya mahsuloti savatda turib, shartga yetmagan bo'lsa imtiyoz yo'q,
  /// ya'ni keshbek ochiq. `evaluate` kelmagan / eskirgan bo'lsa faqat savat
  /// belgilariga qaraladi — taxmin qilib yopilmaydi.
  bool get _cashbackBlockedByPromotion {
    final cart = _cart;
    if (cart != null) {
      if (cart.promotionId != null) return true;
      if (cart.lines.any((l) => l.promoRole != null || l.promoId != null)) {
        return true;
      }
    }
    return _freshPromotion?.applied.isNotEmpty ?? false;
  }

  List<String> get _visibleMethods => [
        for (final m in _paymentMethods)
          if (m != 'CASHBACK' || _cashbackOfferable) m,
      ];

  /// To'lov usullari — eski ilovaning panel ko'rinishi.
  ///
  /// Har bir usul alohida yumaloq panel: sanasi bor ikkitasi (yetkazib
  /// berishda to'lash va qarzga) tanlanganda ochiladi, qolgan ikkitasi oddiy
  /// qator. `RadioListTile` ishlatilmaydi — eski ekranda tanlov belgisi
  /// panelning o'ng chetidagi doira edi va maydonlar shu panel **ichida**
  /// ochilardi.
  ///
  /// Ochilish `ExpansionTile` bilan emas, `_method` bilan boshqariladi:
  /// `ExpansionTile` ochiqligini o'zida saqlaydi, ya'ni boshqa usul
  /// tanlanganda eskisi ochiq qolib ketardi.
  Widget _paymentSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final method in _visibleMethods)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _methodTile(method),
          ),
        if (_methodError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _fieldError(_methodError!),
          ),
      ],
    );
  }

  /// Bugun qarzga buyurtma berish yopiqmi (§21.17, Q180).
  ///
  /// Maydon yo'q bo'lsa ochiq deb olinadi — deploygacha eski serverda u
  /// umuman kelmaydi va o'shanda qoida ham yo'q.
  bool get _creditClosed => !(_credit?.creditOrderingOpen ?? true);

  /// Yopiq «Qarzga» qatorining ostidagi izoh: qachon qayta ochilishi.
  ///
  /// Sana kelmasa faqat "yopiq" deyiladi — kun o'ylab topilmaydi.
  String _creditClosedNote() {
    final reopens = _credit?.creditReopensOn;
    if (reopens == null) return tr(context, 'credit_closed_short');
    return trp(context, 'credit_closed_until', {
      'date': _dayFormat.format(reopens),
    });
  }

  Widget _methodTile(String method) {
    final selected = _method == method;
    final body = _methodBody(method);
    final promoBlocked = method == 'CASHBACK' && _cashbackBlockedByPromotion;
    // Yopiq keshbek qatorida qoldiq o'rnida sabab turadi: ikkalasi bir
    // qatorga sig'maydi, sabab esa muhimroq.
    final balance =
        method == 'CASHBACK' && !promoBlocked ? _walletBalance() : null;
    // Server yopgan usul bosilmaydi: mijoz sana va izohni to'ldirib,
    // «Yuborish» dan keyin `409` ga urilmasin.
    final creditClosed = method == 'CREDIT' && _creditClosed;
    final closed = creditClosed || promoBlocked;

    return GlassSlot(
      borderRadius: 20,
      opacity: 0.5,
      borderColor: Colors.white,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: _sending || closed ? null : () => _selectMethod(method),
            child: Container(
              // Balandlik kamida 60: yopiq keshbekning sababi ikki qatorga
              // tushsa, panel o'sadi va matn kesilmaydi.
              constraints: const BoxConstraints(minHeight: 60),
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                _methodLabel(context, method),
                                style: TextStyle(
                                  fontWeight: FontWeight.w500,
                                  fontSize: 16,
                                  color: closed ? Colors.grey.shade600 : null,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            // Yopiq usulda sabab o'sha qatorda: mijoz nega
                            // bosilmayotganini qidirib yurmasin.
                            if (creditClosed)
                              Flexible(
                                child: Text(
                                  '  ${_creditClosedNote()}',
                                  key: const Key('checkout-credit-closed'),
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.grey.shade600,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            // Hamyon qoldig'i — eski ekrandagi kabi usul nomidan
                            // keyin qavs ichida. Server qoldiqni bermasa qavs
                            // **umuman chizilmaydi**: nol o'ylab topilmaydi.
                            if (balance != null)
                              Flexible(
                                child: Text(
                                  '  ( $balance )',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.grey.shade800,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                        ),
                        // Keshbek sababi uzun: nom bilan bir qatorga
                        // sig'maydi, shuning uchun ostida alohida qator.
                        if (promoBlocked)
                          Text(
                            tr(context, 'cashback_promo_short'),
                            key: const Key('checkout-cashback-promo'),
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    selected ? Icons.check_circle : Icons.circle_outlined,
                    size: 23,
                  ),
                ],
              ),
            ),
          ),
          if (selected && body != null) ...[
            Divider(color: Colors.grey.shade300, thickness: 1, height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 15, 10, 15),
              child: body,
            ),
          ],
        ],
      ),
    );
  }

  /// Usul tanlanganda ochiladigan maydonlar. `CARD` va `CASHBACK` da yo'q.
  Widget? _methodBody(String method) {
    if (method == 'CASH_ON_DELIVERY') {
      return _dateField(
        key: _deliveryDateKey,
        value: _deliveryDate,
        onPick: () => _pickDate(
          current: _deliveryDate,
          onPicked: (date) => setState(() {
            _deliveryDate = date;
            _dateError = null;
          }),
        ),
      );
    }

    if (method == 'CREDIT') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // "25-sanaga qadar" qoidasi serverda **yo'q** va ilovada ham
          // majburlanmaydi (Q51, N8): yagona shart — bugun yoki keyin.
          _dateField(
            value: _creditUntilDate,
            onPick: () => _pickDate(
              current: _creditUntilDate,
              onPicked: (date) => setState(() {
                _creditUntilDate = date;
                _dateError = null;
              }),
            ),
          ),
          const SizedBox(height: 12),
          // Eski ekrandagi `dolgNotes` — qarz haqidagi izoh. Server uni
          // `paymentNotes` deb oladi (§11).
          TextField(
            controller: _paymentNotes,
            maxLength: _maxNotes,
            buildCounter: _noCounter,
            maxLines: 2,
            minLines: 1,
            enabled: !_sending,
            decoration: eshopInputDecoration(
              context,
              labelText: tr(context, 'gl_payment_notes'),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
        ],
      );
    }

    return null;
  }

  void _selectMethod(String method) {
    // Qatorning o'zi bosilmaydi, lekin tanlov boshqa yo'ldan ham kelishi
    // mumkin (javob kech kelib usul allaqachon tanlangan bo'lsa).
    if (method == 'CREDIT' && _creditClosed) return;
    if (method == 'CASHBACK' && _cashbackBlockedByPromotion) return;
    setState(() {
      // Tanlangan usul qayta bosilsa bekor qilinadi — eski ekranda ochiluvchi
      // panel yopilganda `selectPay` nolga qaytardi.
      _method = _method == method ? null : method;
      // Usul almashganda sana maydoni ham almashadi: eski maydonning xatosi
      // yangisining ostida qolib ketmasin.
      _dateError = null;
      _methodError = null;
      // `CREDIT` dan chiqilganda qarz izohi ham ketadi: ko'rinmaydigan
      // maydonning matni buyurtmaga tushib qolmasin.
      if (_method != 'CREDIT') _paymentNotes.clear();
      // Yetmaydigan keshbek eski ilovada **tanlagan zahoti** aytilardi.
      if (_method == 'CASHBACK' && _cashbackTooLow) {
        _methodError = tr(context, 'lack_of_cashback');
      }
    });
  }

  /// `CASHBACK` qatori yonidagi "sarflash mumkin" qoldig'i, valyutasi bilan.
  /// Server qoldiqni bermasa `null` — qavs chizilmaydi.
  String? _walletBalance() {
    final wallet = _wallet;
    final available = wallet?.available;
    if (available == null) return null;
    return _withCurrency(available, wallet?.currencyId ?? '');
  }

  Widget _dateField({
    Key? key,
    required DateTime? value,
    required VoidCallback onPick,
  }) {
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: _sending ? null : onPick,
          borderRadius: BorderRadius.circular(10),
          child: InputDecorator(
            // Eski ekranda bu `readOnly` TextFormField edi: yumaloq ramka,
            // o'ng chekkada kalendar ikonkasi.
            decoration: eshopInputDecoration(
              context,
              labelText: tr(context, 'enter_date'),
              suffixIcon: const Icon(Icons.calendar_month),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
            isEmpty: value == null,
            child: Text(value == null ? '' : _dayFormat.format(value)),
          ),
        ),
        if (_dateError != null) _fieldError(_dateError!),
      ],
    );
  }

  /// Buyurtma izohi — eski ekrandagi kabi oq sarlavha, maydon va sariq
  /// eslatma.
  Widget _notesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(context, 'comment'),
          style: const TextStyle(
            fontWeight: FontWeight.w500,
            color: Colors.white,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _notes,
          // §11: ≤ 1000 belgi — `maxLength` kiritishni shu yerda to'xtatadi,
          // server `400` bermasin. Hisoblagichi esa chizilmaydi: eski ekranda
          // u yo'q edi va devor qog'ozi ustida osilib qolardi.
          maxLength: _maxNotes,
          buildCounter: _noCounter,
          maxLines: 3,
          minLines: 1,
          enabled: !_sending,
          decoration: eshopInputDecoration(
            context,
            labelText: tr(context, 'akt_sverka_notes'),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
        ),
        const SizedBox(height: 4),
        _YellowNote(tr(context, 'notes_warning')),
      ],
    );
  }

  Widget _cartSection(List<_PriceChange> changes) {
    final cart = _cart!;
    final newPrices = {for (final c in changes) c.line: c.newPrice};
    final currency = cart.currencyId ?? '';
    // Jami savat ekranidagi qoida bilan (Task 9): server summasi faqat joriy
    // savatniki bo'lsa; hisob yiqilsa yalpi summa «≈» bilan.
    final fresh = _freshPromotion;
    final freshCurrency = fresh?.currencyId ?? currency;
    final approximate = _promotionApproximate;
    final smallGrey = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Colors.grey.shade700,
        );

    return _Section(
      icon: Icons.shopping_cart_outlined,
      title: trp(context, 'checkout_cart_title', {'count': cart.lineCount}),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in cart.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _CartRow(
                line: line,
                currencyId: line.currencyId ?? currency,
                newPrice: newPrices[line],
              ),
            ),
          const Divider(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(fresh != null
                  ? tr(context, 'promo_to_pay')
                  : tr(context, 'checkout_cart_total')),
              Text(
                fresh != null
                    ? _withCurrency(fresh.totalAmount!, freshCurrency)
                    : '${approximate ? '≈ ' : ''}'
                        '${_withCurrency(cart.total, currency)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          if (fresh != null && (fresh.discountAmount ?? 0) > 0)
            _promoRow(tr(context, 'promo_discount'),
                _withCurrency(fresh.discountAmount!, freshCurrency), null),
          if (fresh != null && fresh.benefit > 0)
            _promoRow(
                tr(context, 'promo_benefit'),
                _withCurrency(fresh.benefit, freshCurrency),
                Colors.green.shade800),
          if (approximate) ...[
            const SizedBox(height: 4),
            Text(tr(context, 'promo_calc_at_checkout'), style: smallGrey),
          ],
          const SizedBox(height: 4),
          // Yakuniy summa buyurtma javobidan olinadi (§7) — bu raqam faqat
          // ko'rsatish uchun.
          Text(tr(context, 'checkout_final_total_hint'), style: smallGrey),
        ],
      ),
    );
  }

  /// Aksiya summasi qatori (chegirma, foyda): yorliq va server raqami.
  Widget _promoRow(String label, String amount, Color? color) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: color ?? Colors.grey.shade700,
        );
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text(amount, style: style?.copyWith(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  /// Savat keshbegi (§22.17): bugungi katalog foizi, kurs ma'lum bo'lsa
  /// summasi bilan. Sovg'a qatorlari kirmaydi; aksiya chegirmasi bo'lsa
  /// summa o'ylab topilmaydi, faqat foiz (aksiyalar Q5, [CashbackPreview]).
  CashbackPreview _cashbackPreview() {
    final cart = _cart;
    final snapshot = _catalog?.snapshot;
    if (cart == null || snapshot == null) return CashbackPreview.none;
    final index = _catalogIndex(snapshot);
    final discount = widget.promotions?.result?.discountAmount ?? 0;
    return CashbackPreview.build(
      lines: cart.lines,
      productOf: (id) => index[id],
      rate: _rate?.value,
      allowAmounts: !(discount > 0),
    );
  }

  /// Pastki paneldagi keshbek (§22.17 2-qism): savatdagidek jami, kampaniya
  /// ulushi uning ichida («shundan Juma bonusi: …»). `CASHBACK` usuli
  /// tanlansa summa o'rniga «keshbek berilmaydi»: bu usulda butun buyurtma
  /// keshbek bilan to'lanadi, keshbek bilan to'langan qism esa keshbek
  /// bermaydi. Kurs noma'lum bo'lsa foiz; keshbek yo'q bo'lsa qator yo'q.
  List<Widget> _cashbackSummary(TextStyle labelStyle) {
    if (!_cashbackEnabled) return const [];
    final preview = _cashbackPreview();
    if (preview.isEmpty) return const [];

    Widget row(String value) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('${tr(context, 'cashback')}:', style: labelStyle),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                value,
                key: const ValueKey('checkout-cashback'),
                style: labelStyle,
                textAlign: TextAlign.end,
              ),
            ),
          ],
        );

    if (_method == 'CASHBACK') {
      return [
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            tr(context, 'checkout_no_cashback_on_cashback'),
            key: const ValueKey('checkout-cashback-none'),
            style: labelStyle.copyWith(fontSize: 13),
          ),
        ),
      ];
    }

    final total = preview.total;
    if (total != null) {
      final bonus = preview.bonus;
      return [
        const SizedBox(height: 10),
        row(formatCashback(total, preview.currencyId)),
        if (bonus != null)
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              cashbackBonusText(context, bonus, preview.currencyId, _rate),
              key: const ValueKey('checkout-cashback-bonus'),
              style: labelStyle.copyWith(
                  fontSize: 13, fontWeight: FontWeight.w400),
            ),
          ),
      ];
    }
    final percent = preview.uniformPercent;
    if (percent == null) return const [];
    return [
      const SizedBox(height: 10),
      row('${formatCashbackPercent(percent)}%'),
    ];
  }

  /// Eski ekrandagi pastki panel: summa, keshbek va ikki tugma.
  Widget _submitBar(bool canSubmit) {
    final cart = _cart!;
    final fresh = _freshPromotion;
    final primary = Theme.of(context).primaryColor;
    final labelStyle = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w500,
      color: primary,
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    fresh != null
                        ? '${tr(context, 'promo_to_pay')}:'
                        : '${tr(context, 'cart_total_label')}:',
                    style: labelStyle,
                  ),
                  Text(
                    fresh != null
                        ? _withCurrency(fresh.totalAmount!,
                            fresh.currencyId ?? cart.currencyId ?? '')
                        : '${_promotionApproximate ? '≈ ' : ''}'
                            '${_withCurrency(cart.total, cart.currencyId ?? '')}',
                    style: labelStyle,
                  ),
                ],
              ),
              ..._cashbackSummary(labelStyle),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: SizedBox(
                      height: 45,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(30),
                            side: BorderSide(color: primary),
                          ),
                        ),
                        onPressed:
                            _sending ? null : () => Navigator.of(context).pop(),
                        child: Text(
                          tr(context, 'gl_back'),
                          style: TextStyle(color: primary),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 6,
                    child: SizedBox(
                      height: 45,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(30),
                          ),
                        ),
                        // Eskirgan qator turgan savat yuborilmaydi: server
                        // baribir `409 ESHOP_NO_PRICE` berardi. Tugma so'rov
                        // davomida ham bloklanadi, lekin to'g'rilik
                        // `clientRequestId` ga tayanadi (§8.1).
                        onPressed: (_sending || !canSubmit) ? null : _submit,
                        child: _sending
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                tr(context, 'gl_send'),
                                style: const TextStyle(color: Colors.white),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fieldError(String message) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          message,
          style: TextStyle(color: Colors.red.shade700, fontSize: 12),
        ),
      );
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.child,
    this.icon,
  });

  final String title;
  final Widget child;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    // Eski buyurtma ekranidagi panel: oq `0.5`, oq ramka, radius 20 — to'lov
    // usullari qatori bilan bir xil, shunda ekran ikki xil kartadan
    // yasalgandek ko'rinmaydi.
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassSlot(
        borderRadius: 20,
        opacity: 0.5,
        borderColor: Colors.white,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassCardTitle(icon: icon, title: title),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}

/// Eski ekrandagi sariq eslatma chizig'i.
class _YellowNote extends StatelessWidget {
  const _YellowNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.yellow.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: Colors.white),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Buyurtma qilinmaydigan qatorlar bloki — ekranning **eng tepasida** va
/// buyurtma tugmasini bloklab turadi.
class _BlockedBlock extends StatelessWidget {
  const _BlockedBlock({required this.lines, required this.onRemove});

  final List<_BlockedLine> lines;
  final Future<void> Function(CartLine line) onRemove;

  @override
  Widget build(BuildContext context) {
    // Eng shoshilinch blok: u turganda buyurtma umuman yuborilmaydi, shuning
    // uchun eski ekrandagidek qizil yuza bilan ajralib turadi.
    return GlassCard(
      tint: Colors.red,
      stretch: true,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GlassCardTitle(
            icon: Icons.remove_shopping_cart_outlined,
            title: tr(context, 'checkout_blocked_title'),
            color: Colors.red.shade900,
          ),
          const SizedBox(height: 4),
          Text(
            tr(context, 'checkout_blocked_hint'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Colors.red.shade900,
                ),
          ),
          const SizedBox(height: 8),
          for (final blocked in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          blocked.line.name.isEmpty
                              ? '#${blocked.line.productId}'
                              : blocked.line.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          blocked.reason(context),
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: Colors.red.shade900,
                                  ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => onRemove(blocked.line),
                    child: Text(tr(context, 'gl_delete')),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CartRow extends StatelessWidget {
  const _CartRow({
    required this.line,
    required this.currencyId,
    required this.newPrice,
  });

  final CartLine line;
  final String currencyId;

  /// Katalogdagi yangi narx; `null` — o'zgarmagan.
  final double? newPrice;

  @override
  Widget build(BuildContext context) {
    final fresh = newPrice;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(line.name.isEmpty ? '#${line.productId}' : line.name),
              Text(
                '${_qtyFormat.format(line.qty)} ${line.uomName}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey.shade700,
                    ),
              ),
              if (fresh != null)
                // Savat **jimgina qayta narxlanmaydi**: ikki narx yonma-yon
                // ko'rsatiladi. Narx serverga yuborilmaydi, demak buyurtma
                // baribir serverning yangi narxi bilan hisoblanadi (§7).
                Text(
                  trp(context, 'checkout_price_changed', {
                    'old': _withCurrency(line.unitPrice, currencyId),
                    'new': _withCurrency(fresh, currencyId),
                  }),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.orange.shade900,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        // Qator faqat o'qiladi (javoblar §8): miqdor va o'chirish «Итог» da.
        // Sovg'a savat ekranidagidek «Bepul» belgisi bilan.
        if (line.isGift)
          const EshopFreeLabel()
        else
          Text(_withCurrency(line.amount, currencyId)),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    this.action,
    this.actionLabel,
  });

  final IconData icon;
  final MaterialColor color;
  final String title;
  final String body;
  final VoidCallback? action;
  final String? actionLabel;

  @override
  Widget build(BuildContext context) {
    // Holat rangi yuzaga ham o'tadi: faqat ikonka rangi qolsa, ogohlantirish
    // oddiy kartadan farq qilmay qolardi.
    return GlassCard(
      tint: color,
      stretch: true,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GlassCardTitle(icon: icon, title: title, color: color.shade900),
          const SizedBox(height: 4),
          Text(
            body,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: color.shade900,
                ),
          ),
          if (actionLabel != null) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: action, child: Text(actionLabel!)),
            ),
          ],
        ],
      ),
    );
  }
}

class _FullScreenError extends StatelessWidget {
  const _FullScreenError({
    required this.title,
    required this.message,
    required this.onRetry,
  });

  final String title;
  final String message;
  final Future<void> Function() onRetry;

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
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                // Server matni allaqachon tarjima qilingan — qayta yozilmaydi.
                message,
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

final NumberFormat _wholeMoney = NumberFormat.decimalPattern('ru');
final NumberFormat _fractionalMoney = NumberFormat('#,##0.00', 'ru');
final NumberFormat _qtyFormat = NumberFormat('#,##0.###', 'ru');
final DateFormat _dayFormat = DateFormat('dd.MM.yyyy');

/// Butun narx kasrsiz, kasrli narx ikki xona bilan — katalog ekranidagi
/// formatning o'zi.
String _formatMoney(double value) => value == value.roundToDouble()
    ? _wholeMoney.format(value)
    : _fractionalMoney.format(value);

/// Valyuta kodi bo'sh bo'lsa **qo'shilmaydi**: `UZS` yoki `USD` o'ylab
/// topilmaydi (katalog va kredit limiti har xil valyutada bo'lishi mumkin).
String _withCurrency(double value, String currencyId) {
  final amount = _formatMoney(value);
  final code = currencyLabel(currencyId);
  return code.isEmpty ? amount : '$amount $code';
}

/// `TextField.buildCounter` uchun: hisoblagich chizilmaydi, lekin
/// `maxLength` kiritishni cheklashda davom etadi.
Widget? _noCounter(
  BuildContext context, {
  required int currentLength,
  required bool isFocused,
  required int? maxLength,
}) =>
    null;

/// Serverga ketadigan `LocalDate`: `YYYY-MM-DD`, zona konvertatsiyasi yo'q.
String? _isoDate(DateTime? date) {
  if (date == null) return null;
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// Bo'sh izoh tanaga **qo'shilmaydi**: `""` serverda "izoh berildi" bo'lib
/// qolardi va barmoq izini ham bekorga o'zgartirardi.
String? _trimOrNull(String raw) {
  final trimmed = raw.trim();
  return trimmed.isEmpty ? null : trimmed;
}
