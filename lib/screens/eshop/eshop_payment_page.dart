import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../api/payments_api.dart';
import '../../core/api_exception.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/mysettings.dart';
import '../../core/parsing.dart';
import '../../models/add_card_intent.dart';
import '../../models/payment_intent.dart';
import '../../models/payment_provider.dart';
import '../../models/saved_card.dart';
import 'eshop_payment_result_dialog.dart';
import 'eshop_theme.dart';
import '../../core/currency.dart';

/// Online to'lov ekrani: **bitta ekran, ikki rejim** — buyurtmani to'lash
/// (`POST /eshop/orders/{id}/payment`, §2) va qarzni to'lash
/// (`POST /eshop/debt/payment`, §3).
///
/// Ikkala rejim bitta fayl bo'lib turibdi, chunki ularning farqi
/// `ESHOP_API_PAYMENTS.md` §3.3 jadvalidagi **beshta qatordan** iborat
/// (summani kim hisoblaydi, `currencyId` yuboriladimi, qaysi bayroq bo'yicha
/// tugma ko'rsatiladi, qaysi status endpointi chaqiriladi, maxsus xato).
/// Qolgan hamma narsa — provayder tanlash, bank sahifasi, qaytish, polling,
/// saqlangan kartalar — bir xil. Ikkita ekran bo'lsa, bu qiyin qism ikki
/// nusxada yozilar va biri tuzatilganda ikkinchisi orqada qolardi.
///
/// ## Bank sahifasi — oddiy WebView TAQIQLANADI
///
/// [PaymentIntent.checkoutUrl] faqat **tizim brauzerida** ochiladi (Android:
/// Chrome Custom Tabs, iOS: `SFSafariViewController`) — `url_launcher` ning
/// [LaunchMode.externalApplication] rejimi. Oddiy in-app `WebView`
/// **taqiqlangan** (§0, §8.5.1, §19): unda 3-D Secure uchun bank ilovasiga
/// o'tish va Apple Pay ishlamaydi, ya'ni to'lovning bir qismi jimgina
/// yiqiladi. Shuning uchun bu faylda `WebView` yo'q va qo'shilmaydi.
///
/// ## Qaytgandan keyingi status — uchta qoida
///
/// Bank sahifasidan qaytgan foydalanuvchining holatiga **ishonilmaydi**:
/// return link'dagi `status` ham ishonchli emas (§4 p.5 — «Link'dagi `status`
/// ga ishonmaydi», bu §19 ning qattiq qoidasi). Yagona manba — status
/// endpointi, va u §5.4 jadvalidagi uchta qoida bilan so'raladi:
///
/// 1. **Har 3 soniyada** ([_pollInterval]) — §5.4, «Bank sahifasidan
///    qaytgach» qatori.
/// 2. **Ko'pi bilan 60 soniya** ([_pollCeiling]) — o'sha qator. Shift
///    tugagach poll **to'xtaydi** va foydalanuvchiga qo'lda «Tekshirish»
///    tugmasi qoladi; legacy appning `getall` ni cheksiz so'rashi
///    takrorlanmaydi (§21.2).
/// 3. **Hech qachon fon rejimida** — §5.4 ning «Never in the background»
///    qatori, hujjatda ikki joyda qaytarilgan. Shuning uchun poll faqat
///    [AppLifecycleState.resumed] da boshlanadi va fonga o'tishda darhol
///    to'xtaydi.
///
/// Shift tugagach nima bo'lishini hujjat aytmaydi («Ochiq bo'shliqlar →
/// Ekran darajasida»), shuning uchun qaror shu yerda: holat `PENDING` bo'lib
/// qoladi, matn «Tekshirilmoqda» bo'ladi va **hech qachon** «to'landi» deb
/// ko'rsatilmaydi.
///
/// ## Karta ma'lumotlari — bu ekranda umuman yo'q
///
/// Ekran **karta raqamini ham, amal muddatini ham, CVV ni ham so'ramaydi va
/// ko'rsatmaydi** (§8.5.6.5, §19). Saqlangan kartalar ro'yxatida faqat
/// serverdan kelgan [SavedCard.maskedPan] va [SavedCard.expiryDisplay]
/// chiziladi — karta ma'lumoti ilovada hech qachon bo'lmaydi, shuning uchun
/// uni saqlash yoki loglash ham mumkin emas. Legacy `pay_by_bank_card.dart`
/// va «Mening kartalarim» ekranlari aynan shu sababdan ko'chirilmagan (§10).
///
/// **§8.5.6 — appda terilgan karta (V865, `cardApi`) bu ekranda ataylab
/// qurilmagan.** U backendda qurilgan, lekin **deploy qilinmagan**, bank
/// bilan sinalmagan va owner tasdiqlamagan (§7). Unutilgani uchun emas, balki
/// yo'li ochilmagani uchun yo'q: [PaymentProvider.takesCardInApp] bayrog'i
/// modelda turibdi va deploy tasdiqlangach yo'lni aynan o'sha ochadi.
///
/// ## Navigatsiya
///
/// Ekran [Navigator] bilan ishlamaydi: muvaffaqiyatdan keyin [onPaid]
/// chaqiriladi va keyingi qadamni chaqiruvchi hal qiladi (buyurtmani yoki
/// `GET /eshop/debt` ni qayta o'qish — §3.3).
class EshopPaymentPage extends StatefulWidget {
  /// Buyurtmani to'lash (§2). [amount] va [currencyId] faqat **ko'rsatish**
  /// va gateway chegaralarini tekshirish uchun: so'rovda summa yuborilmaydi,
  /// uni server buyurtmadan o'zi hisoblaydi (§2.2).
  const EshopPaymentPage.forOrder({
    super.key,
    required int this.orderId,
    required this.amount,
    required this.currencyId,
    this.api,
    this.onPaid,
    this.launcher,
  });

  /// Qarzni (hisobni) to'lash (§3). Bu yerda [amount] va [currencyId]
  /// **so'rovga** ketadi: qaysi valyutadagi qarz to'lanayotgani serverga
  /// har doim aytiladi (Q60).
  ///
  /// [amount] — faqat **boshlang'ich** qiymat: `GET /eshop/debt` dagi shu
  /// valyutadagi qarz taklif qilinadi, lekin mijoz uni ekranda o'zgartira
  /// oladi (§9.4.1 — qisman to'lov va oldindan to'lov ruxsat etilgan).
  const EshopPaymentPage.forDebt({
    super.key,
    required this.amount,
    required this.currencyId,
    this.api,
    this.onPaid,
    this.launcher,
  }) : orderId = null;

  /// `null` — qarz to'lovi. Rejimni aynan shu maydon belgilaydi.
  final int? orderId;

  final double amount;
  final String currencyId;

  /// Testlar o'z klientini beradi; `null` bo'lsa [Eshop.instance] ustida
  /// quriladi (sessiya butun ilovada bitta bo'lishi shart).
  final PaymentsApi? api;

  /// To'lov o'tgach bir marta chaqiriladi.
  final void Function(BuildContext context, PaymentIntent intent)? onPaid;

  /// Bank sahifasini ochadigan funksiya; `null` bo'lsa `url_launcher`.
  ///
  /// Testlar uchun ajratilgan: `url_launcher` platforma kanaliga boradi va
  /// widget testida uni faqat kanal mock'i bilan ushlab bo'lardi — bu esa
  /// «qaysi URL ochildi» degan savolga javob bermaydi. Mahsulot kodida bu
  /// parametr **hech qachon berilmaydi**.
  final Future<bool> Function(Uri uri)? launcher;

  /// Buyurtma rejimimi (`false` — qarz rejimi).
  bool get isOrderPayment => orderId != null;

  @override
  State<EshopPaymentPage> createState() => _EshopPaymentPageState();
}

/// Ro'yxatdagi bitta gateway va uning holati.
class _ProviderOption {
  const _ProviderOption(this.provider, this.unavailableReason);

  final PaymentProvider provider;

  /// `null` — tanlash mumkin. Aks holda — **nega mumkin emasligi**.
  ///
  /// Chegaraga tushmagan gateway ro'yxatdan jimgina olib tashlanmaydi: mijoz
  /// «Ipak Yo'li qani?» degan savol bilan qolardi. Sabab ko'rsatilsa, u
  /// summani o'zgartirib qayta urinishi mumkin (§1, Q65).
  final String? unavailableReason;

  bool get payable => unavailableReason == null;

  String get label => provider.name ?? provider.provider;
}

class _EshopPaymentPageState extends State<EshopPaymentPage>
    with WidgetsBindingObserver {
  /// §5.4, «Bank sahifasidan qaytgach» qatori: **3 soniya**.
  static const Duration _pollInterval = Duration(seconds: 3);

  /// §5.4, o'sha qator: **60 soniya** shift. Keyin poll to'xtaydi va
  /// «Yangilash» (bu yerda «Tekshirish») tugmasi qoladi.
  static const Duration _pollCeiling = Duration(seconds: 60);

  PaymentsApi? _api;

  bool _loading = true;

  /// `providers()` yiqildi — ekran ochilmaydi.
  ApiException? _loadError;

  /// `503` — kompaniyada online karta gateway'i **sozlanmagan** (§2.6, §3.4).
  /// Bu xato emas, holat: qayta urinish tugmasi emas, tushuntirish kerak.
  bool _notConfigured = false;

  List<PaymentProvider> _providers = const [];
  List<SavedCard> _savedCards = const [];

  /// Saqlangan kartalar ro'yxati yiqildi. Bu **butun ekranni to'xtatmaydi**:
  /// bank sahifasi orqali to'lov baribir ishlaydi.
  ApiException? _cardsError;

  PaymentProvider? _selected;

  /// Tanlangan saqlangan karta; `null` — bank sahifasi orqali.
  int? _selectedCardId;

  bool _paying = false;
  bool _deleting = false;

  /// Karta biriktirish so'rovi ketdi (`POST /eshop/saved-cards`).
  bool _addingCard = false;

  /// Karta qo'shib bo'lmadi — foydalanuvchiga ko'rsatiladigan matn.
  ///
  /// [_failure] dan **ajratilgan**: o'sha yerga yozilsa xato «To'lov
  /// boshlanmadi» sarlavhasi bilan chiqib, «Qayta urinish» tugmasi to'lovni
  /// boshlab yuborardi — mijoz esa karta qo'shmoqchi edi.
  String? _cardAddFailure;

  /// Karta biriktirish sahifasi ochildi: resume'da ro'yxat qayta o'qiladi.
  bool _awaitingCardReturn = false;

  /// Karta biriktirish havolasining muddati (§6: 24 soat).
  DateTime? _cardAddExpiresAt;

  /// Ekranda turgan summa.
  ///
  /// Qarz rejimida mijoz uni tahrirlaydi (§9.4.1), buyurtmada esa qiymat
  /// o'zgarmaydi va so'rovga umuman ketmaydi — jamini server hisoblaydi
  /// (§2.2). `null` — maydonga raqam bo'lmagan matn yozilgan: bunda to'lov
  /// tugmasi o'chadi, chunki serverga yuboradigan summa yo'q.
  double? _amount;

  /// Qarz rejimidagi summa maydoni; buyurtmada `null`.
  TextEditingController? _amountField;

  /// To'lov so'rovining javobi (`checkoutUrl` shu yerda).
  PaymentIntent? _created;

  /// Status endpointining oxirgi javobi.
  PaymentIntent? _statusIntent;

  /// So'rov yiqildi — foydalanuvchiga ko'rsatiladigan matn.
  String? _failure;

  /// Status so'rovining xatosi (polling davom etaveradi).
  String? _checkFailure;

  /// Bank sahifasi ochildi va natija hali yakuniy emas: resume'da poll
  /// boshlanadi.
  bool _awaitingReturn = false;

  Timer? _pollTimer;
  Duration _pollElapsed = Duration.zero;
  bool _checking = false;

  /// 60 soniyalik shift tugadi, holat esa hali `PENDING`.
  bool _pollExhausted = false;

  /// [EshopPaymentPage.onPaid] bir martadan ko'p chaqirilmaydi.
  bool _notified = false;

  /// Yakuniy natija dialogi shu urinishda ko'rsatildimi.
  ///
  /// Yakuniy holat ikki yo'ldan kelishi mumkin — to'lov javobining o'zidan
  /// va status polling'idan — dialog esa **bir marta** chiqadi.
  bool _resultShown = false;

  /// Server `ONLINE_PAYMENT_ORDER_ALREADY_PAID` dedi (§21.16).
  ///
  /// Buyurtma uchun pul to'rt provayderning birortasi orqali allaqachon
  /// o'tgan. Bu holat [_failure] ga yozilsa ham **xato emas**: tugma
  /// yashiriladi va «Qayta urinish» taklif qilinmaydi — u har safar aynan
  /// shu javobni qaytarardi.
  bool _alreadyPaid = false;

  /// Joriy «To'lash» bosilishining `clientRequestId` i (§0).
  String? _requestId;

  /// [_requestId] qaysi tanlovga bog'langani: provayder, karta va summa.
  ///
  /// **Qayta urinishda o'sha UUID ketadi** — server o'sha to'lovni qaytaradi
  /// va ikkinchi to'lov yaratmaydi (§0). Tanlov o'zgarsa yoki to'lov yakuniy
  /// holatga yetsa ([_resetRequestId]) barmoq izi tozalanadi va keyingi
  /// bosish **yangi** UUID oladi: «Yangi UUID faqat muvaffaqiyatsizlikdan
  /// keyin, noldan boshlaganda».
  String? _requestFingerprint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _amount = widget.amount;
    if (!widget.isOrderPayment) {
      // Oldindan to'lovda summa taklif qilinmaydi (qarz yo'q): maydon
      // **bo'sh** ochiladi va mijoz o'zi yozmaguncha tugma yonmaydi.
      // `0` yozib qo'yish mijozga «nol to'layapman» degan taassurot berardi.
      _amountField = TextEditingController(
        text: widget.amount > 0 ? _amountText(widget.amount) : '',
      );
    }
    _prepare();
  }

  @override
  void dispose() {
    _stopPolling();
    _amountField?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Maydonning boshlang'ich matni.
  ///
  /// Guruh ajratgichi **qo'yilmaydi**: maydonni tahrirlashda `1 250 000`
  /// kursorni sakratib, o'chirishni chalkashtirardi, va qaytib o'qishda
  /// ajratgichni yana olib tashlash kerak bo'lardi. Ko'rsatish formati
  /// (`_withCurrency`) faqat o'qiladigan joylarda qoladi.
  static String _amountText(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';

  Future<void> _prepare() async {
    var api = widget.api;
    if (api == null) {
      // `await` dan oldin o'qiladi: async orasida `context` ga tegilmaydi.
      final settings = context.read<MySettings>();
      final eshop = await Eshop.instance(
        languageCode: () => settings.locale.languageCode,
      );
      api = PaymentsApi(eshop.client);
    }
    if (!mounted) return;
    _api = api;
    await _load();
  }

  // ------------------------------------------------------------- yuklash

  Future<void> _load() async {
    final api = _api;
    if (api == null) return;

    setState(() {
      _loading = true;
      _loadError = null;
      _notConfigured = false;
    });

    List<PaymentProvider> providers;
    try {
      providers = await api.providers();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        // `503` butun chaqiruv bo'yicha = gateway umuman sozlanmagan.
        // §11 («Ziddiyatlar») bo'yicha kod ikki joyda bo'lishi mumkin —
        // `businessRule` / `errorCode` da yoki `detail` ning boshida —
        // lekin bu yerda statusning o'zi yetarli: boshqa `503` yo'q.
        _notConfigured = e.status == 503;
        _loadError = e.status == 503 ? null : e;
      });
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = ApiException.serverFault('payment-providers: $e');
      });
      return;
    }

    if (!mounted) return;
    setState(() {
      _providers = providers;
      _loading = false;
    });
    _selectDefault();

    // Saqlangan kartalar faqat `savedCards: true` qator bo'lsa so'raladi
    // (§6): aks holda bu mijozda ro'yxat umuman ko'rinmaydi va so'rov ham
    // keraksiz.
    //
    // **Karta qo'shish ataylab yo'q.** Spec bo'yicha saqlangan kartalar —
    // **v1.1**, v1 emas (§6 "v1 hajmi"). Ya'ni ro'yxat faqat kamayadi:
    // mijoz bank sahifasida bir marta saqlab qo'ygan kartalarini ko'radi va
    // o'chira oladi, yangisini esa shu yerdan qo'sha olmaydi. Buning uchun
    // `POST /eshop/saved-cards` va uning `addCardUrl` oqimi kerak bo'ladi —
    // v1.1 da qo'shiladi, unutilgani uchun emas.
    if (_options.any((o) => o.provider.supportsSavedCards)) {
      await _loadSavedCards();
    }
  }

  Future<void> _loadSavedCards() async {
    final api = _api;
    if (api == null) return;
    try {
      final cards = await api.savedCards();
      if (!mounted) return;
      setState(() {
        _savedCards = cards;
        _cardsError = null;
        // O'chirilgan karta tanlovda qolib ketmasligi kerak.
        if (!cards.any((c) => c.id == _selectedCardId)) _selectedCardId = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _savedCards = const [];
        _selectedCardId = null;
        _cardsError = e;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savedCards = const [];
        _selectedCardId = null;
        _cardsError = ApiException.serverFault('saved-cards: $e');
      });
    }
  }

  /// Bitta to'lanadigan gateway bo'lsa — avtomatik tanlanadi; bir nechtasi
  /// bo'lsa tanlovni mijoz qiladi.
  void _selectDefault() {
    final payable = _options.where((o) => o.payable).toList();
    if (payable.length != 1) return;
    setState(() => _selected = payable.single.provider);
  }

  // ------------------------------------------------------------- ro'yxat

  /// Ekranda ko'rsatiladigan gateway'lar.
  ///
  /// Yagona chetlatish — **rejim bayrog'i**: buyurtmada `orderPayment`,
  /// qarzda `accountPayment`. Bunday qator bu to'lovga umuman tegishli emas,
  /// sababini aytish ham ma'nosiz. Summa chegaraga tushmasa qator
  /// **sabab bilan** ko'rsatiladi (§1).
  ///
  /// ## Valyuta bo'yicha chetlatilmaydi (§8.5.2, §9.4.1)
  ///
  /// Gateway o'z valyutasida yechadi va u to'lanayotgan hujjat valyutasidan
  /// farq qilishi **odatiy hol**: «An order or debt in a different currency
  /// is always converted by the server at the ERP rate of the day and the
  /// answer shows both amounts» (§8.5.2). §9.4.1 buni to'g'ridan-to'g'ri
  /// aytadi: «IYB charges only UZS. Pay a USD debt with `currencyId: "USD"`
  /// and the server computes the sum».
  ///
  /// Shuning uchun bu yerda valyuta solishtirilmaydi. Avval solishtirilardi
  /// va jonli `men` da oqibati shu bo'lgan: qarz USD, yagona gateway
  /// (IPAK_YULI) esa UZS — qator yashirinib, ekran «Online to'lov mavjud
  /// emas» deb turgan, holbuki server to'lovni qabul qilardi.
  /// Konvertatsiya javobda keladi va [_confirmConversion] uni bank sahifasi
  /// ochilishidan oldin ko'rsatadi.
  List<_ProviderOption> get _options {
    final out = <_ProviderOption>[];
    for (final p in _providers) {
      final allowed = widget.isOrderPayment ? p.orderPayment : p.accountPayment;
      if (!allowed) continue;
      out.add(_ProviderOption(p, _amountReason(p)));
    }
    return out;
  }

  /// Summa gateway chegarasiga tushmasa — sababi.
  ///
  /// Qarzda bu tekshiruv **majburiy** (§3.3: «app oldindan tekshiradi»),
  /// buyurtmada esa summani server hisoblaydi — shunda ham chegara shu yerda
  /// ko'rsatiladi, chunki aks holda mijoz tugmani bosib `409` ga urilardi.
  /// Serverning tekshiruvi baribir oxirgi so'z bo'lib qoladi.
  String? _amountReason(PaymentProvider p) {
    // Maydon bo'sh yoki raqam bo'lmagan matn turibdi (shu jumladan oldindan
    // to'lovning boshlang'ich holati): chegara haqida gapirish ma'nosiz —
    // mijoz hali hech narsa yozmagan. To'lov tugmasi [_amountReady] bo'yicha
    // allaqachon o'chgan.
    final amount = _amount;
    if (amount == null || amount <= 0) return null;

    // Chegaralar **gateway valyutasida** (§8.5.2). U to'lanayotgan hujjat
    // valyutasidan farq qilsa, raqamlarni solishtirib bo'lmaydi: 0,06 USD
    // ni 1 000 UZS bilan taqqoslash «Minimal summa: 1 000 UZS» degan yolg'on
    // xabar berardi. Ilovada kurs hisobi esa taqiqlangan (§19, Q90.11),
    // ya'ni to'g'ri taqqoslashning iloji yo'q — qaror serverga qoladi
    // (`409 ONLINE_PAYMENT_AMOUNT_OUT_OF_RANGE`, uning `extra` sida
    // chegaralar ham keladi).
    //
    // `currencyId` kelmagan qatorda esa taqqoslash avvalgidek qoladi:
    // valyuta noma'lum bo'lsa ham chegara shu to'lovga tegishli deb
    // hisoblanadi — bu eng ehtiyotkor taxmin.
    final gatewayCurrency = p.currencyId;
    if (gatewayCurrency != null && gatewayCurrency != widget.currencyId) {
      return null;
    }

    final currency = gatewayCurrency ?? widget.currencyId;
    final min = p.minAmount;
    if (min != null && amount < min) {
      return trp(context, 'payment_min_amount', {
        'amount': _withCurrency(min, currency),
      });
    }
    final max = p.maxAmount;
    if (max != null && amount > max) {
      return trp(context, 'payment_max_amount', {
        'amount': _withCurrency(max, currency),
      });
    }
    return null;
  }

  /// Serverga yuboradigan summa bormi.
  ///
  /// Qarzda `amount > 0` majburiy (§9.4.1), buyurtmada esa summa so'rovga
  /// umuman ketmaydi — shunda ham noldan katta bo'lishi kerak, chunki aks
  /// holda chegara tekshiruvi ma'nosiz bo'lardi.
  bool get _amountReady => (_amount ?? 0) > 0;

  /// Tanlangan gateway hozirgi summa bilan to'lovga yaroqlimi.
  ///
  /// Tanlov qilingandan **keyin** summa o'zgarishi mumkin (qarz rejimi),
  /// shuning uchun sabab har bir kadrda qayta hisoblanadi: aks holda mijoz
  /// chegaradan chiqqan summa bilan `409` ga urilardi.
  bool get _selectedPayable {
    final provider = _selected;
    return provider != null && _amountReason(provider) == null;
  }

  /// Maydonga yozilgan matnni o'qiydi.
  ///
  /// Vergul ham qabul qilinadi: ru / uz raqam klaviaturasi vergul beradi
  /// (savat va mahsulot ekranlaridagi qoidaning o'zi).
  void _readAmount(String text) {
    final parsed = double.tryParse(text.trim().replaceAll(',', '.'));
    setState(() => _amount = parsed);
    // Boshlang'ich summa chegaradan tashqarida bo'lsa yuklanishda hech narsa
    // tanlanmagan bo'ladi ([_selectDefault] faqat to'lanadigan qatorlarni
    // sanaydi). Summa tuzatilgach yagona gateway o'zi tanlanadi — aks holda
    // mijoz sababni tuzatib ham tugmasi o'chiq turganini ko'rardi.
    if (_selected == null) _selectDefault();
  }

  /// Tanlangan gateway saqlangan kartani oladimi (§6: faqat IPAK_YULI).
  ///
  /// Ro'yxatning **bo'shligi** bo'limni yashirmaydi: «Karta qo'shish» aynan
  /// shu bo'limda turadi va kartasi yo'q mijoz uchun ham ko'rinishi kerak —
  /// aks holda birinchi kartani biriktirish yo'li umuman yopilardi (§6 p.1).
  bool get _cardsVisible => _selected?.supportsSavedCards ?? false;

  // -------------------------------------------------------------- to'lov

  Future<void> _pay() async {
    final api = _api;
    final provider = _selected;
    if (api == null || provider == null || _paying) return;
    // Tugma bu holatlarda o'chgan bo'ladi; tekshiruv shunday bo'lsa ham
    // turadi, chunki tasdiq dialoglari orasida summa o'zgarishi mumkin.
    if (!_amountReady || !_selectedPayable) return;
    final amount = _amount!;

    final cardId = _cardsVisible ? _selectedCardId : null;
    if (cardId != null) {
      // «Tap'siz karta hech qachon yechilmaydi» (§2.5, §6, §19): saqlangan
      // kartadan to'lash bank sahifasiz va SMS'siz darhol pul yechadi,
      // shuning uchun aniq tasdiq majburiy.
      final card = _savedCards.firstWhere((c) => c.id == cardId);
      final confirmed = await _confirmCardCharge(card, amount);
      if (!confirmed || !mounted) return;
    }

    setState(() {
      _paying = true;
      _failure = null;
      _alreadyPaid = false;
      _checkFailure = null;
      _created = null;
      _statusIntent = null;
      _pollExhausted = false;
      _awaitingReturn = false;
      _notified = false;
      _resultShown = false;
    });
    _stopPolling();

    try {
      final requestId = _clientRequestId(provider, cardId, amount);
      final intent = widget.isOrderPayment
          ? await api.payOrder(
              orderId: widget.orderId!,
              provider: provider.provider,
              savedCardId: cardId,
              clientRequestId: requestId,
              // Bitta provayderning bir nechta qatori bo'lishi mumkin —
              // o'shanda aynan tanlangan qator yuboriladi (§1, §2.2).
              gatewayId: provider.gatewayId,
            )
          : await api.payDebt(
              provider: provider.provider,
              amount: amount,
              // Qaysi qarz to'lanayotgani **har doim** yuboriladi (Q60):
              // yuborilmasa javob server sozlamasiga bog'liq bo'lib qoladi.
              currencyId: widget.currencyId,
              savedCardId: cardId,
              clientRequestId: requestId,
              gatewayId: provider.gatewayId,
            );
      if (!mounted) return;
      setState(() {
        _paying = false;
        _created = intent;
      });
      await _afterIntent(intent);
    } on ApiException catch (e) {
      if (!mounted) return;
      // Foydalanuvchiga faqat serverning `message` i: u allaqachon tarjima
      // qilingan, `detail` esa ingliz texnik matni (§0).
      setState(() {
        _paying = false;
        _failure = e.message;
        // Buyurtma allaqachon onlayn to'langan (§21.16): pul o'tgan,
        // shuning uchun bu xato emas — qayta urinish ham, «To'lash» tugmasi
        // ham ma'nosiz. Chaqiruvchi ekran yopilganda buyurtmani qayta
        // o'qiydi va tugmani butunlay yashiradi.
        _alreadyPaid = e.businessRule == 'ONLINE_PAYMENT_ORDER_ALREADY_PAID';
      });
      // Karta aktiv emas (`SAVED_CARD_NOT_ACTIVE`) — ro'yxat eskirgan,
      // qayta o'qiladi (§2.6).
      if (e.businessRule == 'SAVED_CARD_NOT_ACTIVE') await _loadSavedCards();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _paying = false;
        _failure = tr(context, 'payment_start_failed');
      });
    }
  }

  /// Shu bosish uchun `clientRequestId`.
  ///
  /// Tanlov o'zgarmagan bo'lsa (xuddi o'sha provayder, karta va summa) —
  /// **o'sha** qiymat: yo'lda yo'qolgan javob ikkinchi to'lov yaratmaydi
  /// (§0). Aks holda yangisi.
  String _clientRequestId(PaymentProvider provider, int? cardId, double amount) {
    // Summa ham barmoq izida: qarz rejimida u tahrirlanadi va boshqa summa —
    // **boshqa** to'lov. O'sha UUID bilan ketsa server birinchi to'lovni
    // qaytarib, mijoz o'zi yozgan summadan boshqasini to'lagan bo'lardi.
    final fingerprint = '${provider.provider}|${provider.gatewayId}|$cardId|'
        '${widget.orderId}|$amount|${widget.currencyId}';
    final existing = _requestId;
    if (existing != null && _requestFingerprint == fingerprint) return existing;
    final fresh = const Uuid().v4();
    _requestId = fresh;
    _requestFingerprint = fingerprint;
    return fresh;
  }

  /// Yakuniy natijadan keyin keyingi to'lov **noldan** boshlanadi (§0).
  void _resetRequestId() {
    _requestId = null;
    _requestFingerprint = null;
  }

  /// To'lov javobidan keyingi ikki yo'l.
  ///
  /// 1. `checkoutUrl` bor — bank sahifasi tizim brauzerida ochiladi va
  ///    natija faqat status endpointidan bilinadi.
  /// 2. `checkoutUrl` yo'q — saqlangan karta oqimi: status **darhol
  ///    yakuniy** (`COMPLETED` yoki `CANCELLED` + `failureMessage`, §2.5).
  Future<void> _afterIntent(PaymentIntent intent) async {
    // **Yakuniy holat har doim birinchi tekshiriladi** — `checkoutUrl` bor
    // bo'lsa ham.
    //
    // Ikki yo'l bilan shu yerga keladi: saqlangan kartadan to'lash (link
    // umuman yo'q, §2.5) va **takroriy `clientRequestId`** — server o'sha
    // to'lovni qaytaradi, u esa allaqachon `COMPLETED` yoki `CANCELLED`
    // bo'lishi mumkin, javobda linki bilan birga (§21.13, Q172 p.2:
    // «check `status` first»). To'langan to'lov uchun mijozni bank
    // sahifasiga yuborish eng yomon yo'l: u yerda uni yo xato, yo ikkinchi
    // to'lov kutib turardi.
    if (intent.isPaid || intent.isFailed) {
      _resetRequestId();
      await _announceResult(intent);
      return;
    }

    final url = intent.checkoutUrl;
    if (url == null) {
      // Na link, na yakuniy status: ochadigan narsa yo'q, lekin «to'landi»
      // deb ham bo'lmaydi. Qo'lda tekshirish holatiga tushamiz.
      setState(() {
        _awaitingReturn = true;
        _pollExhausted = true;
      });
      // Bu eng chalkash holat: mijoz «To'lash» ni bosdi va ekranda ochilgan
      // hech narsa yo'q. Ko'k dialog nima bo'lganini aytadi, orqasida esa
      // «Tekshirish» tugmasi bilan bloki qoladi — dialog tushuntiradi,
      // blok harakat qiladi.
      await _announceUnknown();
      return;
    }

    final uri = Uri.tryParse(url);
    if (uri == null) {
      setState(() => _failure = tr(context, 'payment_bad_url'));
      return;
    }

    // Gateway boshqa valyutada yechsa — ikkala summa **bank sahifasi
    // ochilishidan oldin** ko'rsatiladi (§9.4.1): mijoz AED yechilishini
    // bank sahifasida ko'rib hayron bo'lmasligi kerak.
    final agreed = await _confirmConversion(intent);
    if (!agreed || !mounted) {
      // Bekor qilindi: to'lov serverda ochiq qoladi, lekin [_requestId]
      // **tozalanmaydi** — qayta bosilsa server o'sha to'lovni qaytaradi va
      // ikkinchisini yaratmaydi (§0).
      return;
    }

    setState(() => _awaitingReturn = true);
    final opened = await _launch(uri);
    if (!mounted) return;
    if (!opened) {
      setState(() => _failure = tr(context, 'payment_bank_not_opened'));
    }
  }

  /// «N AED to'laysiz = M USD» tasdig'i (§9.4.1).
  ///
  /// Server **ikkala summani ham o'zi beradi** va ilovada hech qanday kurs
  /// hisobi yo'q (§19, Q90.11): bu yerda faqat javobdagi raqamlar chiziladi.
  /// [PaymentIntent.settlesCurrencyId] kelmasa konvertatsiya yo'q va dialog
  /// ham ko'rsatilmaydi — o'sha holda `amount` ning o'zi yetarli.
  ///
  /// **[PaymentIntent.fxRate] ataylab ko'rsatilmaydi** (owner qarori,
  /// 2026-10-30): dialogda faqat ikkala summa turadi. Kurs qatori mijozni
  /// o'zi hisoblab ko'rishga undardi, holbuki yakuniy raqamni har doim
  /// server beradi. Maydon modelda o'qiladi, lekin bu yerga qo'shilmaydi —
  /// unutilgani uchun emas.
  Future<bool> _confirmConversion(PaymentIntent intent) async {
    final settles = intent.settlesAmount;
    final settlesCurrency = intent.settlesCurrencyId;
    if (settles == null || settlesCurrency == null) return true;

    final charged = intent.amount ?? _amount ?? widget.amount;
    final chargedCurrency = intent.currencyId ?? widget.currencyId;

    final answer = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'payment_confirm_title')),
        content: Text(
          trp(dialogContext, 'payment_fx_body', {
            'charged': _withCurrency(charged, chargedCurrency),
            'settles': _withCurrency(settles, settlesCurrency),
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr(dialogContext, 'gl_cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr(dialogContext, 'gl_continue')),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  /// Bank sahifasini **tizim brauzerida** ochadi.
  ///
  /// [LaunchMode.externalApplication] — Android'da Chrome Custom Tabs, iOS'da
  /// `SFSafariViewController` (§0, §8.5.1). Ilova ichidagi oddiy `WebView`
  /// **taqiqlangan**: 3-D Secure bank ilovalari va Apple Pay unda ishlamaydi.
  ///
  /// `deepLink` (provayder ilovasini ochish) ataylab ishlatilmaydi: u qarz
  /// to'lovi javobida hujjatda umuman ko'rsatilmagan («Ochiq bo'shliqlar»),
  /// IYB da esa `checkoutUrl` bilan bir xil. Bank sahifasi hamma holatni
  /// qoplaydi, ilova mavjudligini tekshirish esa qo'shimcha platforma
  /// so'rovini talab qiladi.
  Future<bool> _launch(Uri uri) async {
    final injected = widget.launcher;
    try {
      if (injected != null) return await injected(uri);
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _confirmCardCharge(SavedCard card, double amount) async {
    final answer = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'payment_confirm_title')),
        content: Text(
          trp(dialogContext, 'payment_confirm_charge', {
            'card': _cardTitle(dialogContext, card),
            // Tasdiqda **aynan yechiladigan** summa turadi: qarz rejimida u
            // tahrirlangan bo'lishi mumkin.
            'amount': _withCurrency(amount, widget.currencyId),
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr(dialogContext, 'gl_cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr(dialogContext, 'dash_do_pay')),
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  // ------------------------------------------------------------- polling

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      // Karta biriktirish sahifasidan qaytish: ro'yxat **qayta o'qiladi**
      // (§6 p.5). Qaytish manzilidagi `?savedCardId=…&status=ACTIVE` ga
      // ishonilmaydi — to'lovdagi qoidaning o'zi (§6 p.4, §19). Bank
      // serverni alohida xabardor qilgani uchun mijoz brauzerni yopib
      // yuborgan bo'lsa ham karta ro'yxatda paydo bo'ladi.
      if (_awaitingCardReturn) {
        setState(() => _awaitingCardReturn = false);
        unawaited(_loadSavedCards());
      }
      // Bank sahifasidan qaytish: §4 p.4 va §8.5.4 p.4 — holat aynan shu
      // paytda so'raladi. Return link'dagi `status` ga ishonilmaydi (§4 p.5).
      if (_awaitingReturn) _startPolling();
      return;
    }
    // **Hech qachon fon rejimida poll qilinmaydi** (§5.4): ilova fonga
    // o'tishi bilan taymer o'chadi.
    _stopPolling();
  }

  void _startPolling() {
    if (!_canCheckStatus) return;
    final current = _current;
    if (current != null && (current.isPaid || current.isFailed)) return;

    _pollTimer?.cancel();
    _pollElapsed = Duration.zero;
    setState(() => _pollExhausted = false);

    // Qaytishning o'zi birinchi so'rov: 3 soniya kutib turish foydalanuvchiga
    // sababsiz «kutilmoqda» ko'rsatardi.
    unawaited(_checkStatus());
    _pollTimer = Timer.periodic(_pollInterval, (_) {
      _pollElapsed += _pollInterval;
      unawaited(_checkStatus());
      // 60 soniyalik shift (§5.4): oxirgi so'rov aynan 60-soniyada ketadi va
      // taymer o'sha yerda to'xtaydi — undan keyin avtomatik so'rov yo'q.
      if (_pollElapsed >= _pollCeiling) {
        _stopPolling();
        if (mounted) setState(() => _pollExhausted = true);
      }
    });
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  /// Status endpointini chaqirib bo'ladimi.
  ///
  /// Buyurtmada `orderId` har doim bor. Qarzda esa status `paymentId` bilan
  /// so'raladi (§5.2) va u Payme / Click javobida `null` bo'lishi mumkin
  /// («Ochiq bo'shliqlar») — bunday to'lovning holatini bu ekran bilib
  /// bo'lmaydi va buni yashirmaymiz.
  bool get _canCheckStatus =>
      widget.isOrderPayment || (_created?.paymentId != null);

  Future<void> _checkStatus() async {
    final api = _api;
    if (api == null || _checking || !_canCheckStatus) return;
    _checking = true;
    try {
      final expected = _created?.paymentId;
      final latest = widget.isOrderPayment
          ? await api.orderPaymentStatus(widget.orderId!)
          : await api.debtPaymentStatus(paymentId: expected!);
      if (!mounted) return;
      // **Qarz statusi so'rovda `paymentId` yubormaydi** (§5.2): endpointda
      // umuman parametr yo'q va u har doim hisobning **eng yangi** to'lovini
      // qaytaradi. Ya'ni javob boshqa to'lovniki bo'lishi mumkin —
      // `PaymentsApi.debtPaymentStatus` ning `paymentId` parametri aynan shu
      // solishtirish uchun turibdi.
      //
      // Mos kelmasa (shu jumladan javobda `paymentId` umuman bo'lmasa)
      // natija **qabul qilinmaydi** va poll davom etadi: boshqa to'lovning
      // `COMPLETED` i bu yerda soxta «to'landi» bo'lib chiqardi, kutishda
      // qolish esa eng yomoni mijozni qarz ekranidan tekshirishga yuboradi.
      if (!widget.isOrderPayment && latest.paymentId != expected) return;
      setState(() {
        _statusIntent = latest;
        _checkFailure = null;
      });
      if (latest.isPaid || latest.isFailed) {
        // Yakuniy status — poll darhol to'xtaydi (§5.4).
        _stopPolling();
        setState(() {
          _awaitingReturn = false;
          _pollExhausted = false;
        });
        _resetRequestId();
        await _announceResult(latest);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      // Bitta yiqilgan so'rov polling'ni to'xtatmaydi: keyingi urinish
      // 3 soniyadan keyin.
      setState(() => _checkFailure = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _checkFailure = tr(context, 'payment_check_failed'));
    } finally {
      _checking = false;
    }
  }

  /// Qo'lda «Tekshirish»: shift tugagandan keyin **bitta** so'rov yuboradi,
  /// avtomatik takrorlashni qayta boshlamaydi (§5.4 — «foydalanuvchiga
  /// Yangilash tugmasi qoldiriladi»).
  Future<void> _checkOnce() async {
    await _checkStatus();
  }

  void _notifyPaid(PaymentIntent intent) {
    if (_notified) return;
    _notified = true;
    widget.onPaid?.call(context, intent);
  }

  /// Yakuniy natijani bir marta dialogda ko'rsatadi va to'langan bo'lsa
  /// **dialog yopilgandan keyin** [_notifyPaid] ni chaqiradi.
  ///
  /// Tartib muhim: `onPaid` ni dashboard ham, buyurtma ekrani ham «ekranni
  /// yop» deb bajaradi, shuning uchun avval xabar bersak natija bloki
  /// chizilmay qolardi — mijoz to'lov o'tganini ko'rmasdi.
  Future<void> _announceResult(PaymentIntent intent) async {
    if (_resultShown || !mounted) return;
    _resultShown = true;

    final paid = intent.isPaid;
    // Chek linkini **faqat IYB** to'ldiradi (Q63); boshqalarda tugma yo'q.
    final receipt = paid ? intent.fiscalUrl : null;

    await showPaymentResultDialog(
      context,
      kind: paid ? PaymentResultKind.paid : PaymentResultKind.failed,
      title: tr(
        context,
        paid ? 'payment_accepted_title' : 'payment_not_completed_title',
      ),
      body: paid
          ? trp(context, 'payment_accepted_body', {
              'amount': _withCurrency(
                intent.amount ?? _amount ?? widget.amount,
                intent.currencyId ?? widget.currencyId,
              ),
              'provider': _providerLabel(intent),
            })
          // Serverning o'z matni aniq sababni aytadi («Insufficient funds»).
          : intent.failureMessage ??
              tr(context, 'payment_bank_not_completed'),
      actionLabel: receipt == null ? null : tr(context, 'payment_receipt'),
      onAction: receipt == null ? null : () => _openReceipt(receipt),
    );

    if (!mounted || !paid) return;
    _notifyPaid(intent);
  }

  /// «Natija hali noma'lum» — ko'k dialog.
  ///
  /// **Hech qachon yashil emas** (§19): bank javob bermagan to'lovni
  /// «to'landi» deb ko'rsatish mumkin emas. [_resultShown] ataylab
  /// belgilanmaydi — keyin status kelsa, o'sha paytda yashil yoki qizil
  /// dialog chiqishi kerak.
  Future<void> _announceUnknown() async {
    if (!mounted) return;
    await showPaymentResultDialog(
      context,
      kind: PaymentResultKind.pending,
      title: tr(context, 'payment_checking_title'),
      body: tr(context, 'payment_checking_body'),
    );
  }

  /// Ekranda ko'rsatiladigan holat: status javobi bo'lsa — u, aks holda
  /// to'lov javobi.
  PaymentIntent? get _current => _statusIntent ?? _created;

  // ------------------------------------------------------ saqlangan karta

  /// Karta biriktirishni boshlaydi (§6).
  ///
  /// Oqim to'lovning o'zi bilan bir xil: server linkni beradi, link **tizim
  /// brauzerida** ochiladi, mijoz kartani bankning o'z sahifasida kiritadi va
  /// natija qaytish manzilidan emas, `GET /eshop/saved-cards` dan o'qiladi.
  ///
  /// **Karta ma'lumoti bu yerda ham so'ralmaydi:** ekranda PAN, muddat yoki
  /// CVV maydoni yo'q va qo'shilmaydi (§8.5.6.5, §19).
  ///
  /// `label` yuborilmaydi: ekranda uni so'raydigan maydon yo'q, bo'sh nom
  /// esa serverda «nom berildi, u ham bo'sh» bo'lib qolardi. Kerak bo'lsa
  /// kartaning nomi keyin bank qatoridan (`cardNetwork`) ko'rinadi.
  Future<void> _addCard() async {
    final api = _api;
    if (api == null || _addingCard) return;

    setState(() {
      _addingCard = true;
      _cardAddFailure = null;
      _awaitingCardReturn = false;
    });

    AddCardIntent intent;
    try {
      intent = await api.addSavedCard();
    } on ApiException catch (e) {
      if (!mounted) return;
      // Foydalanuvchiga faqat serverning `message` i: `409 SAVED_CARD_LIMIT`
      // («eng ko'pi 5 ta») va `503 ONLINE_PAYMENT_NOT_CONFIGURED` ham shu
      // yo'ldan o'tadi va allaqachon tarjima qilingan (§0, §6).
      //
      // `503` butun ekranni «sozlanmagan» holatiga **o'tkazmaydi**: bank
      // sahifasi orqali to'lash baribir ishlaydi, faqat karta saqlash yo'q.
      setState(() {
        _addingCard = false;
        _cardAddFailure = e.message;
      });
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _addingCard = false;
        _cardAddFailure = tr(context, 'payment_add_card_failed');
      });
      return;
    }

    if (!mounted) return;
    final url = intent.addCardUrl;
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null) {
      // Link yo'q — ochadigan narsa yo'q. Karta serverda `PENDING` bo'lib
      // yaratilgan bo'lishi mumkin, lekin u aktiv bo'lmaguncha ro'yxatda
      // ko'rinmaydi, shuning uchun mijozga shunchaki qo'shilmadi deyiladi.
      setState(() {
        _addingCard = false;
        _cardAddFailure = tr(context, 'payment_add_card_failed');
      });
      return;
    }

    setState(() {
      _addingCard = false;
      _awaitingCardReturn = true;
      _cardAddExpiresAt = intent.expiresAt;
    });
    final opened = await _launch(uri);
    if (!mounted) return;
    if (!opened) {
      setState(() {
        _awaitingCardReturn = false;
        _cardAddExpiresAt = null;
        _cardAddFailure = tr(context, 'payment_bank_not_opened');
      });
    }
  }

  /// Havola muddati matni; muddat kelmagan bo'lsa `null` — o'ylab
  /// topilmaydi.
  ///
  /// Shu kun ichidagi muddat faqat soat bilan ko'rsatiladi («15:10»):
  /// to'lov havolasi odatda 60 daqiqa yashaydi va unga sana qo'shish
  /// matnni bekorga uzaytirardi. Karta biriktirish havolasi esa 24 soat
  /// (§6), ya'ni ertaga o'tib ketishi mumkin — o'shanda sana ham kerak,
  /// aks holda «15:10» qaysi kunniki ekani noma'lum bo'lib qolardi.
  ///
  /// Taqqoslash **Toshkent devor-soati** freymida: `expiresAt` serverdan
  /// shu freymda keladi (`lib/core/parsing.dart`), qurilmaning o'z zonasi
  /// bilan solishtirilsa sana chegarasida xato chiqardi.
  String? _expiresLine(DateTime? at) {
    if (at == null) return null;
    final now = nowTashkent();
    final sameDay =
        at.year == now.year && at.month == now.month && at.day == now.day;
    return trp(context, 'payment_link_expires', {
      'time': (sameDay ? _timeOnly : _dayAndTime).format(at),
    });
  }

  /// «Bank sahifasi ochildi» blokining matni.
  ///
  /// Muddat va «ochiq to'lov» xabari status javobidan emas, **to'lov
  /// yaratish** javobidan ([_created]) olinadi: status javobida
  /// `expiresAt` ham, `existingTransactionId` ham umuman bo'lmaydi.
  String _bankOpenedBody() {
    final created = _created;
    // Server to'lovni **qayta ishlatgan**: `checkoutUrl` — o'sha tirik
    // link, yangi to'lov yaratilmagan (§21.13, Q172). Mijoz buni bilmasa,
    // bank sahifasida eski summani ko'rib ikkilanardi. Qarz javobida bu
    // maydon umuman yo'q, ya'ni matn faqat buyurtmada chiqadi.
    final text = created?.existingTransactionId != null
        ? tr(context, 'payment_bank_opened_reused')
        : tr(context, 'payment_bank_opened_body');
    final expires = _expiresLine(created?.expiresAt);
    return expires == null ? text : '$text $expires';
  }

  /// «Karta biriktirish sahifasi ochildi» blokining matni.
  String _addCardOpenedBody() {
    final text = tr(context, 'payment_add_card_opened_body');
    final expires = _expiresLine(_cardAddExpiresAt);
    return expires == null ? text : '$text $expires';
  }

  /// Chekni tashqi brauzerda ochadi (`fiscalUrl`, faqat IYB — Q63).
  Future<void> _openReceipt(String url) async {
    final uri = Uri.tryParse(url);
    final opened = uri == null ? false : await _launch(uri);
    if (opened || !mounted) return;
    // Chek to'lovning o'zini o'zgartirmaydi, shuning uchun natija bloki
    // qizilga aylanmaydi: xabar o'tkinchi bo'ladi.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(context, 'payment_receipt_not_opened'))),
    );
  }

  Future<void> _deleteCard(SavedCard card) async {
    final api = _api;
    if (api == null || _deleting) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'payment_delete_card')),
        content: Text(
          trp(dialogContext, 'payment_delete_card_confirm', {
            'card': _cardTitle(dialogContext, card),
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr(dialogContext, 'gl_cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr(dialogContext, 'gl_delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      await api.deleteSavedCard(card.id);
      if (!mounted) return;
      setState(() {
        _savedCards = [
          for (final c in _savedCards)
            if (c.id != card.id) c,
        ];
        if (_selectedCardId == card.id) _selectedCardId = null;
        _deleting = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _failure = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _failure = tr(context, 'payment_delete_card_failed');
      });
    }
  }

  /// Ro'yxatdagi nom: tarmoq + maska. **Karta raqamining o'zi ilovada yo'q**
  /// — bu serverning `maskedPan` i (§8.5.6.5 p.3).
  String _cardTitle(BuildContext context, SavedCard card) {
    final tail = _panTail(card.maskedPan);
    final network = card.cardNetwork ?? card.label ?? tr(context, 'gl_pay_card');
    return tail == null ? network : '$network •••• $tail';
  }

  static String? _panTail(String? maskedPan) {
    if (maskedPan == null || maskedPan.length < 4) return null;
    final tail = maskedPan.substring(maskedPan.length - 4);
    return RegExp(r'^\d{4}$').hasMatch(tail) ? tail : null;
  }

  // --------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return _scaffold(child: const EshopLoader());
    }

    if (_notConfigured) {
      return _scaffold(
        child: _FullScreenNotice(
          icon: Icons.credit_card_off_outlined,
          title: tr(context, 'payment_not_configured_title'),
          message: tr(context, 'payment_not_configured_text'),
        ),
      );
    }

    final loadError = _loadError;
    if (loadError != null) {
      return _scaffold(
        child: _FullScreenNotice(
          icon: Icons.cloud_off_outlined,
          title: tr(context, 'payment_methods_load_failed'),
          message: loadError.message,
          onRetry: _load,
        ),
      );
    }

    final options = _options;
    if (options.isEmpty) {
      return _scaffold(
        child: _FullScreenNotice(
          icon: Icons.credit_card_off_outlined,
          title: tr(context, 'payment_unavailable_title'),
          message: tr(context, 'payment_unavailable_text'),
        ),
      );
    }

    return _scaffold(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _amountHeader(),
                const SizedBox(height: 12),
                _resultSection(),
                _providersSection(options),
                if (_cardsVisible) ...[
                  const SizedBox(height: 12),
                  _savedCardsSection(),
                ],
                if (_cardsError != null) ...[
                  const SizedBox(height: 12),
                  _Notice(
                    icon: Icons.info_outline,
                    color: Colors.orange,
                    title: tr(context, 'payment_cards_load_failed'),
                    // Server matni `{message}` orqali o'zgarishsiz o'tadi.
                    body: trp(context, 'payment_cards_load_failed_body', {
                      'message': _cardsError!.message,
                    }),
                    action: _loadSavedCards,
                    actionLabel: tr(context, 'gl_retry'),
                  ),
                ],
                if (_cardAddFailure != null) ...[
                  const SizedBox(height: 12),
                  _Notice(
                    icon: Icons.credit_card_off_outlined,
                    color: Colors.orange,
                    title: tr(context, 'payment_add_card_failed_title'),
                    // Serverning o'z matni: `SAVED_CARD_LIMIT` da u
                    // chegarani ham aytadi («eng ko'pi 5 ta»).
                    body: _cardAddFailure!,
                    action: _addingCard ? null : _addCard,
                    actionLabel: tr(context, 'gl_retry'),
                  ),
                ],
                if (_awaitingCardReturn) ...[
                  const SizedBox(height: 12),
                  _Notice(
                    icon: Icons.open_in_new,
                    color: Colors.blue,
                    title: tr(context, 'payment_add_card_opened_title'),
                    body: _addCardOpenedBody(),
                  ),
                ],
              ],
            ),
          ),
          // Buyurtma allaqachon to'langan bo'lsa panel umuman chizilmaydi:
          // o'chirilgan tugma mijozni «nega bosilmayapti» deb o'ylashga
          // majburlardi, holbuki bu yerda qiladigan ish qolmagan (§21.16).
          if (!_alreadyPaid) _payBar(),
        ],
      ),
    );
  }

  Widget _scaffold({required Widget child}) => EshopScaffold(
        appBar: eshopAppBar(
          context,
          title: widget.isOrderPayment
              ? tr(context, 'payment_title_order')
              : tr(context, 'payment_title_debt'),
          centerTitle: true,
        ),
        // `bottom: false` — pastki chekkani [EshopBottomBar] o'zi hisobga
        // oladi, shunda uning oq yuzasi ekran chetigacha yetadi.
        body: SafeArea(top: false, bottom: false, child: child),
      );

  /// Summa: buyurtmada o'qish uchun, qarzda tahrirlanadigan maydon.
  ///
  /// Qarzda qiymat **taklif** bo'lib turadi (`GET /eshop/debt` dagi shu
  /// valyutadagi qarz), lekin qisman to'lov va oldindan to'lov ruxsat
  /// etilgan (§9.4.1, Q62). Maydonning ko'rinishi eski ilovadagi summa
  /// maydonining o'zi: oqimning ichida turgan oddiy maydon, `enter_summ`
  /// hint'i va kasr qabul qiladigan raqam klaviaturasi.
  ///
  /// Buyurtmada maydon **yo'q**: jamini server buyurtmadan o'zi hisoblaydi va
  /// so'rovda summa umuman yuborilmaydi (§2.2), ya'ni tahrirlash mumkin
  /// bo'lsa mijoz o'zgartirgan raqam hech qayerga bormasdi.
  Widget _amountHeader() {
    final field = _amountField;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, 'summ_for_payment'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Colors.grey.shade700,
                ),
          ),
          const SizedBox(height: 2),
          if (field == null)
            Text(
              _withCurrency(widget.amount, widget.currencyId),
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            )
          else
            TextField(
              key: const ValueKey('payment-amount'),
              controller: field,
              enabled: !_paying && !_awaitingReturn,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              // Vergul ham o'tadi: ru / uz klaviaturasi aynan shuni beradi.
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              // Eski ekrandagidek ixcham maydon: sarlavha o'lchamidagi
              // ko'rsatuvchi matn sig'may, blokni cho'zib yuborardi
              // (karta ekranidagi qoidaning o'zi).
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
              decoration: eshopInputDecoration(
                context,
                hintText: tr(context, 'enter_summ'),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                // Valyuta o'ylab topilmaydi: kod bo'sh bo'lsa qator ham
                // chizilmaydi (`_withCurrency` qoidasi).
                // `Center` shart: Material `suffixIcon` ga eng kam 48 dp
                // balandlik beradi, `Text` esa cho'zilib satrni tepaga
                // chizadi — kod summadan yuqorida osilib qolardi.
                suffixIcon: currencyLabel(widget.currencyId).isEmpty
                    ? null
                    : Center(
                        widthFactor: 1,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 16),
                          child: Text(
                            currencyLabel(widget.currencyId),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ),
              ),
              onChanged: _readAmount,
            ),
        ],
      ),
    );
  }

  Widget _providersSection(List<_ProviderOption> options) => GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassCardTitle(
              icon: Icons.account_balance_outlined,
              title: tr(context, 'gl_payment_method'),
            ),
            const SizedBox(height: 4),
            for (final option in options) _providerTile(option),
          ],
        ),
      );

  Widget _providerTile(_ProviderOption option) {
    final selected = identical(_selected, option.provider);
    final reason = option.unavailableReason;
    return Opacity(
      opacity: option.payable ? 1 : 0.6,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          selected
              ? Icons.radio_button_checked
              : Icons.radio_button_unchecked,
          color: option.payable
              ? Theme.of(context).primaryColor
              : Colors.grey.shade500,
        ),
        title: Text(option.label),
        subtitle: reason == null
            ? null
            : Text(
                reason,
                style: TextStyle(color: Colors.orange.shade900),
              ),
        enabled: option.payable && !_paying,
        onTap: option.payable
            ? () => setState(() {
                  _selected = option.provider;
                  if (!option.provider.supportsSavedCards) {
                    _selectedCardId = null;
                  }
                })
            : null,
      ),
    );
  }

  Widget _savedCardsSection() => GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassCardTitle(
              icon: Icons.credit_card_outlined,
              title: tr(context, 'payment_saved_cards'),
            ),
            Text(
              // Hech qanday karta ma'lumoti ilovada yo'q: ro'yxat bankning
              // tokenlari ustida ishlaydi (§6, §8.5.6.5).
              tr(context, 'payment_card_not_stored'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.grey.shade700,
                  ),
            ),
            const SizedBox(height: 4),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                _selectedCardId == null
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: Theme.of(context).primaryColor,
              ),
              title: Text(tr(context, 'payment_via_bank_page')),
              onTap:
                  _paying ? null : () => setState(() => _selectedCardId = null),
            ),
            for (final card in _savedCards)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  _selectedCardId == card.id
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: Theme.of(context).primaryColor,
                ),
                title: Text(_cardTitle(context, card)),
                subtitle: card.expiryDisplay == null
                    ? null
                    : Text(card.expiryDisplay!),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: tr(context, 'payment_delete_card'),
                  onPressed: _deleting ? null : () => _deleteCard(card),
                ),
                onTap: _paying || !card.isActive
                    ? null
                    : () => setState(() => _selectedCardId = card.id),
              ),
            // «Karta qo'shish» — ro'yxatning **oxirgi qatori**, eski
            // ilovadagidek: o'sha yerda u kartalar qatorining oxirida turgan
            // (`dubai_uz_payment.dart`), ro'yxat bo'sh bo'lsa esa yolg'iz
            // o'zi qolgan. Shu sababli bo'lim bo'sh ro'yxatda ham chiziladi
            // ([_cardsVisible]).
            ListTile(
              key: const ValueKey('payment-add-card'),
              contentPadding: EdgeInsets.zero,
              leading: _addingCard
                  ? const SizedBox(
                      height: 24,
                      width: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      Icons.add_circle_outline,
                      color: Theme.of(context).primaryColor,
                    ),
              title: Text(tr(context, 'add_card')),
              onTap: _addingCard || _paying ? null : _addCard,
            ),
          ],
        ),
      );

  /// To'lovdan keyingi holat: muvaffaqiyat, xato yoki «kutilmoqda».
  Widget _resultSection() {
    final failure = _failure;
    final current = _current;

    if (current != null && current.isPaid) {
      final amount = current.amount ?? _amount ?? widget.amount;
      final currency = current.currencyId ?? widget.currencyId;
      // Chek linkini **faqat IYB** to'ldiradi (Q63): Payme, Click va
      // N-Genius da `null` bo'ladi va tugma ham chizilmaydi.
      final receipt = current.fiscalUrl;
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: _Notice(
          icon: Icons.check_circle_outline,
          color: Colors.green,
          title: tr(context, 'payment_accepted_title'),
          body: trp(context, 'payment_accepted_body', {
            'amount': _withCurrency(amount, currency),
            'provider': _providerLabel(current),
          }),
          action: receipt == null ? null : () => _openReceipt(receipt),
          actionLabel: receipt == null ? null : tr(context, 'payment_receipt'),
        ),
      );
    }

    if (current != null && current.isFailed) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: _Notice(
          icon: Icons.error_outline,
          color: Colors.red,
          title: tr(context, 'payment_not_completed_title'),
          // Serverning o'z matni: `failureMessage` («Insufficient funds»)
          // to'lovning aniq sababi, bo'lmasa umumiy matn.
          body: current.failureMessage ??
              tr(context, 'payment_bank_not_completed'),
        ),
      );
    }

    if (failure != null) {
      // «Allaqachon to'langan» — qizil emas, yashil: pul o'tgan, mijozdan
      // hech narsa talab qilinmaydi. Qayta urinish tugmasi ham yo'q.
      if (_alreadyPaid) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: _Notice(
            icon: Icons.check_circle_outline,
            color: Colors.green,
            title: tr(context, 'payment_order_already_paid_title'),
            // Serverning o'z matni («Buyurtma allaqachon to'langan»).
            body: failure,
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: _Notice(
          icon: Icons.error_outline,
          color: Colors.red,
          title: tr(context, 'payment_not_started_title'),
          body: failure,
          action: _paying ? null : _pay,
          actionLabel: tr(context, 'gl_retry'),
        ),
      );
    }

    if (!_awaitingReturn) return const SizedBox.shrink();

    if (!_canCheckStatus) {
      // Qarz to'lovida `paymentId` kelmadi — holatni so'rash yo'li yo'q.
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: _Notice(
          icon: Icons.hourglass_empty,
          color: Colors.blue,
          title: tr(context, 'payment_started_title'),
          body: tr(context, 'payment_started_debt_body'),
        ),
      );
    }

    if (_pollExhausted) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: _Notice(
          icon: Icons.hourglass_bottom,
          color: Colors.blue,
          // **Hech qachon soxta «to'landi» yozilmaydi** (§19): bank hali
          // javob bermagan bo'lsa, holat shundayligicha aytiladi.
          title: tr(context, 'payment_checking_title'),
          body: _checkFailure ?? tr(context, 'payment_checking_body'),
          action: _checkOnce,
          actionLabel: tr(context, 'payment_check'),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: _Notice(
        icon: Icons.open_in_new,
        color: Colors.blue,
        title: tr(context, 'payment_bank_opened_title'),
        body: _checkFailure ?? _bankOpenedBody(),
      ),
    );
  }

  /// Javobdagi **qisqa kod** (`iyb`, `payme`) tanlangan gateway'ning uzun
  /// shakliga to'g'ridan-to'g'ri teng emas (§11), shuning uchun ekranda
  /// tanlangan qatorning nomi ko'rsatiladi; u yo'q bo'lsa — javobdagi kod.
  String _providerLabel(PaymentIntent intent) =>
      _selected?.name ??
      _selected?.provider ??
      intent.provider ??
      tr(context, 'payment_online');

  Widget _payBar() {
    final current = _current;
    final done = current != null && current.isPaid;
    // Summa chegaradan chiqqan yoki raqam emas — tugma o'chadi: `409` ga
    // urilish uchun bosishga ruxsat bermaymiz, sababi esa provayder
    // qatorida yozilib turadi (§1, Q65).
    final canPay = _selectedPayable &&
        _amountReady &&
        !_paying &&
        !done &&
        !_awaitingReturn;
    final primary = Theme.of(context).primaryColor;
    return EshopBottomBar(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: SizedBox(
        width: double.infinity,
        // O'lcham va shakl checkout ekranidagi asosiy tugmaning o'zi:
        // balandlik 45, radius 30. Eski ilovada ham to'lov tugmasi shunday
        // yumaloq va baland edi.
        height: 45,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: primary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(30),
            ),
          ),
          onPressed: canPay ? _pay : null,
          child: _paying
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  tr(context, 'dash_do_pay'),
                  style: const TextStyle(color: Colors.white),
                ),
        ),
      ),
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
  final Future<void> Function()? action;
  final String? actionLabel;

  @override
  Widget build(BuildContext context) {
    // Holat rangi yuzaga ham o'tadi: to'lov natijasi (o'tdi / o'tmadi /
    // kutilmoqda) bir qarashda ajralib turishi kerak.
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
              child: TextButton(
                onPressed: action == null ? null : () => action!(),
                child: Text(actionLabel!),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FullScreenNotice extends StatelessWidget {
  const _FullScreenNotice({
    required this.icon,
    required this.title,
    required this.message,
    this.onRetry,
  });

  final IconData icon;
  final String title;
  final String message;
  final Future<void> Function()? onRetry;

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
              Icon(icon, size: 56, color: Colors.grey.shade500),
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
              if (onRetry != null) ...[
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: () => onRetry!(),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(tr(context, 'gl_retry')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Havola muddati: shu kun ichida faqat soat, boshqa kunda sana bilan.
/// Format `eshop_notifications_page.dart` dagi vaqt tamg'asining o'zi.
final DateFormat _timeOnly = DateFormat('HH:mm');
final DateFormat _dayAndTime = DateFormat('dd.MM.yyyy HH:mm');

final NumberFormat _wholeMoney = NumberFormat.decimalPattern('ru');
final NumberFormat _fractionalMoney = NumberFormat('#,##0.00', 'ru');

/// Butun summa kasrsiz, kasrli summa ikki xona bilan — checkout va katalog
/// ekranlaridagi formatning o'zi.
String _formatMoney(double value) => value == value.roundToDouble()
    ? _wholeMoney.format(value)
    : _fractionalMoney.format(value);

/// Valyuta kodi bo'sh bo'lsa **qo'shilmaydi**: `UZS` o'ylab topilmaydi.
///
/// Summa boshqa valyutaga **hech qachon o'girilmaydi** (§19, Q90.11): server
/// ikkala summani ham o'zi beradi.
String _withCurrency(double value, String currencyId) {
  final amount = _formatMoney(value);
  final code = currencyLabel(currencyId);
  return code.isEmpty ? amount : '$amount $code';
}
