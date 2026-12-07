import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:no_screenshot/no_screenshot.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../api/cards_api.dart';
import '../../api/online_payments_api.dart';
import '../../core/api_exception.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/mysettings.dart';
import '../../models/customer_card.dart';
import '../../models/online_payment.dart';
import 'eshop_payment_result_dialog.dart';
import 'eshop_theme.dart';
import '../../core/currency.dart';

/// Ilovada terilgan karta bilan to'lov (§8.5.6) — eski
/// `pay_by_bank_card.dart` ekranining o'rni.
///
/// Tartibi eski ekrandagidek: yuqorida kartalar qatori, ostida summa
/// maydoni, pastda bitta katta tugma. «To'lash» bosilgach **o'sha ekranda**
/// SMS kod maydoni paydo bo'ladi va tugma «Tasdiqlash» ga aylanadi.
///
/// ## Bank sahifasi yo'q
///
/// Bu oqimda `checkoutUrl` ham, brauzer ham yo'q: karta serverimizga, u
/// yerdan bankka ketadi, bank esa **kartaga bog'langan telefonga** kod
/// yuboradi. Shuning uchun bu yerda [LaunchMode] ham, polling'ning bank
/// sahifasiga oid qismi ham yo'q.
///
/// ## Karta ma'lumoti
///
/// Ekran karta raqamini **so'ramaydi va ko'rsatmaydi**: tanlash karta
/// kitobidan (§8.5.7) bo'lади va serverga faqat `cardId` ketadi. Raqamni
/// terish o'sha kitob ekranida, bir marta. CVV umuman yo'q.
/// Skrinshot ekran ochiq turganda o'chiriladi (§8.5.6.5 p.4).
///
/// ## Kodni qayta yuborish yo'q
///
/// Bank API'sida «resend» yo'q (§8.5.6.2): kod kelmasa yoki muddat o'tsa,
/// to'lov **noldan** boshlanadi va **yangi** `clientRequestId` oladi.
/// Tasdiqlanmagan o'tkazma o'zi so'nadi, hech narsa yechilmaydi.
class EshopCardPaymentPage extends StatefulWidget {
  /// Buyurtmani to'lash: summa **yuborilmaydi**, uni server hisoblaydi.
  const EshopCardPaymentPage.forOrder({
    super.key,
    required int this.orderId,
    required this.amount,
    required this.currencyId,
    this.cardsApi,
    this.paymentsApi,
    this.onPaid,
    this.onAddCard,
    this.launcher,
  });

  /// Qarzni to'lash: summa ekranda kiritiladi va so'rovga ketadi.
  const EshopCardPaymentPage.forDebt({
    super.key,
    required this.amount,
    required this.currencyId,
    this.cardsApi,
    this.paymentsApi,
    this.onPaid,
    this.onAddCard,
    this.launcher,
  }) : orderId = null;

  /// `null` — qarz to'lovi.
  final int? orderId;

  /// Buyurtmada — jami (faqat ko'rsatish uchun); qarzda — **taklif**
  /// qilinadigan summa, mijoz uni o'zgartira oladi (§9.4.1).
  final double amount;
  final String currencyId;

  final CardsApi? cardsApi;
  final OnlinePaymentsApi? paymentsApi;

  /// To'lov o'tgach bir marta chaqiriladi.
  final void Function(BuildContext context, OnlinePayment payment)? onPaid;

  /// «Karta qo'shish» — karta kitobini ochadi.
  ///
  /// Navigatsiya bu yerda emas: ekran karta kitobini import qilmaydi.
  /// Funksiya qaytgach ro'yxat qayta o'qiladi.
  final Future<void> Function(BuildContext context)? onAddCard;

  /// Chek linkini ochish — testda almashtiriladi.
  ///
  /// Bu oqimda bank sahifasi yo'q, lekin **chek** (`fiscalUrl`) kelishi
  /// mumkin (Q63): u to'lov sahifasi emas, shuning uchun uni tashqi
  /// brauzerda ochish ekranning «brauzer yo'q» qoidasini buzmaydi.
  final Future<bool> Function(Uri uri)? launcher;

  bool get isOrderPayment => orderId != null;

  @override
  State<EshopCardPaymentPage> createState() => _EshopCardPaymentPageState();
}

class _EshopCardPaymentPageState extends State<EshopCardPaymentPage>
    with WidgetsBindingObserver {
  /// §8.5.6.3: `PENDING` to'lov uchun **5 soniyada bir**, …
  static const _pollInterval = Duration(seconds: 5);

  /// … **60 soniyagacha**, va hech qachon fon rejimida.
  static const _pollCeiling = Duration(seconds: 60);

  final _noScreenshot = NoScreenshot.instance;
  final _code = TextEditingController();

  CardsApi? _cards;
  OnlinePaymentsApi? _payments;

  bool _loading = true;
  ApiException? _loadError;
  List<CustomerCard> _list = const [];
  CustomerCard? _selected;

  TextEditingController? _amountField;
  double? _amount;

  bool _busy = false;

  /// Boshlangan to'lov; `isPending` bo'lsa kod maydoni ko'rinadi.
  OnlinePayment? _payment;

  /// Qolgan kod urinishlari (3 tadan).
  int? _attemptsLeft;

  /// Foydalanuvchiga ko'rsatiladigan xato.
  String? _failure;

  /// Shu urinishning idempotentlik kaliti.
  String? _requestId;

  Timer? _pollTimer;
  Duration _pollElapsed = Duration.zero;
  bool _polling = false;
  bool _notified = false;

  /// Yakuniy natija dialogi shu urinishda ko'rsatildimi.
  ///
  /// Bitta to'lov ikki yo'ldan yakuniy holatga kelishi mumkin — tasdiqlash
  /// javobidan va polling'dan — dialog esa **bir marta** chiqadi. Yangi
  /// urinish ([_pay]) bu belgini qaytadan ochadi.
  bool _resultShown = false;

  /// Server `ONLINE_PAYMENT_ORDER_ALREADY_PAID` dedi (§8.5.6 xatolar
  /// jadvali, §21.16).
  ///
  /// Buyurtma uchun pul to'rt provayderning birortasi orqali allaqachon
  /// o'tgan — bank sahifasida, Payme/Click da yoki shu ekranda. Qayta
  /// urinish har safar aynan shu javobni qaytaradi, shuning uchun tugma
  /// yashiriladi; chaqiruvchi ekran yopilganda buyurtmani qayta o'qiydi.
  bool _alreadyPaid = false;

  /// Bank pulni yechishdan bosh tortdi — `DECLINED` (§8.5.6.2, 2026-10-31).
  ///
  /// Qizil «to'lov amalga oshmadi» dan farqi shundaki, to'lov o'lmagan:
  /// mablag' yetmagan bo'lsa mijoz kartaga pul tashlab, o'sha to'lovni
  /// qayta tasdiqlaydi. Shuning uchun blok to'q sariq, tugma esa joyida
  /// qoladi. Urinish ham sarflanmaydi.
  bool _declined = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Brauzerda skrinshotni bloklab bo'lmaydi; plagin webda yo'q.
    if (!kIsWeb) _noScreenshot.screenshotOff();
    _amount = widget.amount;
    if (!widget.isOrderPayment) {
      _amountField = TextEditingController(
        text: widget.amount > 0 ? _amountText(widget.amount) : '',
      );
    }
    _prepare();
  }

  @override
  void dispose() {
    _stopPolling();
    if (!kIsWeb) _noScreenshot.screenshotOn();
    _code.dispose();
    _amountField?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  static String _amountText(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';

  Future<void> _prepare() async {
    var cards = widget.cardsApi;
    var payments = widget.paymentsApi;
    if (cards == null || payments == null) {
      final settings = context.read<MySettings>();
      final eshop = await Eshop.instance(
        languageCode: () => settings.locale.languageCode,
      );
      cards ??= CardsApi(eshop.client);
      payments ??= OnlinePaymentsApi(eshop.client);
    }
    if (!mounted) return;
    _cards = cards;
    _payments = payments;
    await _loadCards();
  }

  Future<void> _loadCards() async {
    final api = _cards;
    if (api == null) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final list = await api.cards();
      if (!mounted) return;
      setState(() {
        _list = list;
        _loading = false;
        // Default karta oldindan tanlanadi; muddati o'tgani tanlanmaydi.
        final keep = _selected;
        _selected = keep != null && list.any((c) => c.id == keep.id)
            ? list.firstWhere((c) => c.id == keep.id)
            : _firstPayable(list);
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = e;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = ApiException.serverFault('cards: $e');
      });
    }
  }

  static CustomerCard? _firstPayable(List<CustomerCard> list) {
    for (final card in list) {
      if (card.isPayable) return card;
    }
    return null;
  }

  // ---------------------------------------------------------------- to'lov

  bool get _amountReady => (_amount ?? 0) > 0;

  /// Kod kutilmoqda — ekran ikkinchi qadamda.
  bool get _awaitingCode => _payment?.isPending ?? false;

  void _readAmount(String text) {
    final parsed = double.tryParse(text.trim().replaceAll(',', '.'));
    setState(() => _amount = parsed);
  }

  /// Shu urinishning `clientRequestId` i.
  ///
  /// Yakuniy natijadan keyin tozalanadi: keyingi to'lov **yangi** UUID
  /// oladi, aks holda server o'sha to'lovni qaytarib, **yangi kod
  /// yubormasdi** (§8.5.6.1).
  String _clientRequestId() => _requestId ??= const Uuid().v4();

  Future<void> _pay() async {
    final api = _payments;
    final card = _selected;
    if (api == null || _busy) return;
    if (card == null) {
      _say(tr(context, 'choose_bank_card'));
      return;
    }
    if (!widget.isOrderPayment && !_amountReady) {
      _say(tr(context, 'enter_summ'));
      return;
    }

    // «Tap'siz karta hech qachon yechilmaydi» (§8.5.7, §19): saqlangan
    // kartadan to'lashdagi qoidaning o'zi.
    final confirmed = await _confirmCharge(card);
    if (!confirmed || !mounted) return;

    setState(() {
      _busy = true;
      _failure = null;
      _resultShown = false;
      _alreadyPaid = false;
      _declined = false;
    });

    try {
      final payment = await api.payWithCard(
        cardId: card.id,
        salesOrderId: widget.orderId,
        amount: widget.isOrderPayment ? null : _amount,
        // Bu yerda **gateway valyutasi** ketadi (IYB da `UZS`), qarzniki
        // emas: [EshopCardPaymentPage.currencyId] ni chaqiruvchi aynan
        // shunday to'ldiradi va maydon ham shu valyutada.
        //
        // §3.1 jadvali: `currencyId` summa **qaysi valyutada** o'qilishini
        // belgilaydi. Avval bu yerga qarz valyutasi ketardi va so'm deb
        // yozilgan 1000 bank tomonda 1000 USD bo'lib, to'lov yiqilardi.
        //
        // Tushirib qoldirilmaydi: Q60 «har doim yuboring» deydi, aks holda
        // natija server sozlamasiga bog'lanib qoladi.
        currencyId: widget.isOrderPayment ? null : widget.currencyId,
        clientRequestId: _clientRequestId(),
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _payment = payment;
        _attemptsLeft = payment.otpAttemptsLeft;
      });
      if (payment.isPaid) {
        await _finish(payment);
      } else if (!payment.isPending) {
        // Bank o'tkazmani yaratib, darhol rad etdi: sababi ko'rsatiladi va
        // keyingi urinish **yangi** kalit oladi.
        final reason =
            payment.failureMessage ?? tr(context, 'payment_bank_not_completed');
        setState(() {
          _failure = reason;
          _requestId = null;
        });
        await _announceFailure(reason);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = _errorText(e);
        _alreadyPaid = e.businessRule == 'ONLINE_PAYMENT_ORDER_ALREADY_PAID';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = tr(context, 'payment_start_failed');
      });
    }
  }

  Future<void> _confirmCode() async {
    final api = _payments;
    final payment = _payment;
    if (api == null || payment == null || _busy) return;
    final code = _code.text.trim();
    if (!RegExp(r'^\d{4,6}$').hasMatch(code)) {
      _say(tr(context, 'enter_sms_code'));
      return;
    }

    setState(() {
      _busy = true;
      _failure = null;
      _declined = false;
    });

    try {
      final result = await api.confirm(payment.id, code);
      if (!mounted) return;
      final latest = result.payment;
      setState(() {
        _busy = false;
        if (latest != null) _payment = latest;
        if (result.attemptsLeft != null) _attemptsLeft = result.attemptsLeft;
      });

      if (result.isApproved) {
        _code.clear();
        if (latest != null) await _finish(latest);
        return;
      }
      if (result.isWrongCode) {
        _code.clear();
        setState(() {
          // Bankning o'z matni emas, o'zimizniki: `202` uchun bizda
          // aniqroq va qolgan urinishlar soni bilan birga chiqadi.
          _failure = '${tr(context, 'card_wrong_code')} '
              '${_attemptsText(result.attemptsLeft ?? 0)}';
        });
        return;
      }
      if (result.isDeclined) {
        // Kod to'g'ri edi, pulni bank bermadi (§8.5.6.2, 2026-10-31).
        // To'lov `PENDING` bo'lib qoladi — shuning uchun na modal
        // chiqariladi, na `_requestId` tozalanadi, na maydon tozalanadi:
        // kartaga pul tashlangach o'sha kod bilan davom etish mumkin.
        final reason = result.bankMessage ??
            latest?.failureMessage ??
            tr(context, 'payment_bank_not_completed');
        setState(() {
          _declined = true;
          _failure = '$reason ${tr(context, 'card_declined_retry')}';
        });
        return;
      }
      // `FAILED` / `NOT_PENDING` — oqim tugadi, kod qayta yuborilmaydi.
      _code.clear();
      final reason = result.bankMessage ??
          latest?.failureMessage ??
          '${tr(context, 'payment_bank_not_completed')} '
              '${tr(context, 'card_restart_payment')}';
      setState(() {
        _failure = reason;
        _requestId = null;
      });
      await _announceFailure(reason);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        // `502` da hech narsa o'zgarmagan: **o'sha kod** bilan qayta bosса
        // bo'ladi, shuning uchun maydon tozalanmaydi.
        _failure = _errorText(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = tr(context, 'payment_check_failed');
      });
    }
  }

  String _attemptsText(int count) =>
      trp(context, 'card_attempts_left', {'count': '$count'});

  /// Serverning matni, kerak bo'lsa aniqroq maslahat bilan.
  String _errorText(ApiException e) {
    // `103` — kartada SMS-xabarnoma ulanmagan: mijoz buni bankda ulashi
    // kerak, aks holda kod hech qachon kelmaydi (§8.5.6.1).
    if (e.businessRule == 'ONLINE_PAYMENT_CARD_REJECTED' &&
        '${e.extra['bankCode']}' == '103') {
      return '${e.message} ${tr(context, 'card_sms_not_connected')}';
    }
    return e.message;
  }

  /// To'lov o'tdi: natija **dialogda** ko'rsatiladi va faqat dialog
  /// yopilgandan keyin chaqiruvchiga xabar beriladi.
  ///
  /// Tartib shu sababli muhim: [EshopCardPaymentPage.onPaid] ni dashboard
  /// ham, buyurtma ekrani ham «ekranni yop va qarzni qayta o'qi» deb
  /// bajaradi. Avval xabar bersak, ekran dialog chizilishidan oldin
  /// yopilib, mijoz to'lov o'tganini **umuman ko'rmay qolardi**.
  Future<void> _finish(OnlinePayment payment) async {
    _stopPolling();
    _requestId = null;
    if (_notified) return;
    _notified = true;
    _resultShown = true;

    final receipt = payment.fiscalUrl;
    await showPaymentResultDialog(
      context,
      kind: PaymentResultKind.paid,
      title: tr(context, 'payment_accepted_title'),
      body: _withCurrency(
        payment.amount ?? widget.amount,
        payment.currencyId ?? widget.currencyId,
      ),
      actionLabel: receipt == null ? null : tr(context, 'payment_receipt'),
      onAction: receipt == null ? null : () => _openReceipt(receipt),
    );

    if (!mounted) return;
    widget.onPaid?.call(context, payment);
  }

  /// Yakuniy rad etishni qizil dialogda aytadi.
  ///
  /// Faqat **to'lovning o'zi** o'lgan holatlarda chaqiriladi — ya'ni
  /// `_requestId` tozalanadigan, qaytadan boshlashni talab qiladigan
  /// yo'llarda. Tarmoq xatosi yoki noto'g'ri kod bunga kirmaydi: ularda
  /// urinish tirik va mijoz o'sha ekranda davom etadi, xabar esa kartaning
  /// ichida qoladi.
  Future<void> _announceFailure(String body) async {
    if (_resultShown || !mounted) return;
    _resultShown = true;
    await showPaymentResultDialog(
      context,
      kind: PaymentResultKind.failed,
      title: tr(context, 'payment_not_completed_title'),
      body: body,
    );
  }

  /// Chekni tashqi brauzerda ochadi (`fiscalUrl`, Q63).
  Future<void> _openReceipt(String url) async {
    final uri = Uri.tryParse(url);
    final opened = uri == null ? false : await _launch(uri);
    if (opened || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(context, 'payment_receipt_not_opened'))),
    );
  }

  Future<bool> _launch(Uri uri) async {
    final injected = widget.launcher;
    try {
      if (injected != null) return await injected(uri);
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _confirmCharge(CustomerCard card) async {
    final answer = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'payment_confirm_title')),
        content: Text(
          trp(dialogContext, 'payment_confirm_charge', {
            'card': card.maskedPan ?? tr(dialogContext, 'gl_pay_card'),
            'amount': _withCurrency(
              widget.isOrderPayment ? widget.amount : (_amount ?? 0),
              widget.currencyId,
            ),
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

  // -------------------------------------------------------------- polling

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      // Kod ekrani tashlab ketilgan bo'lishi mumkin: holat serverdan
      // o'qiladi (§8.5.6.3). **Hech qachon fon rejimida emas.**
      if (_payment?.isPending ?? false) _startPolling();
      return;
    }
    _stopPolling();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollElapsed = Duration.zero;
    unawaited(_refreshPayment());
    _pollTimer = Timer.periodic(_pollInterval, (_) {
      _pollElapsed += _pollInterval;
      unawaited(_refreshPayment());
      if (_pollElapsed >= _pollCeiling) _stopPolling();
    });
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _refreshPayment() async {
    final api = _payments;
    final payment = _payment;
    if (api == null || payment == null || _polling) return;
    _polling = true;
    try {
      final latest = await api.payment(payment.id);
      if (!mounted) return;
      setState(() => _payment = latest);
      if (latest.isPaid) {
        await _finish(latest);
      } else if (!latest.isPending) {
        _stopPolling();
        final reason = latest.failureMessage ??
            '${tr(context, 'payment_bank_not_completed')} '
                '${tr(context, 'card_restart_payment')}';
        setState(() {
          _requestId = null;
          _failure = reason;
        });
        await _announceFailure(reason);
      }
    } catch (_) {
      // Bitta yiqilgan so'rov pollingni to'xtatmaydi.
    } finally {
      _polling = false;
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final payment = _payment;
    final done = payment?.isPaid ?? false;

    return EshopScaffold(
      appBar: eshopAppBar(
        context,
        title: tr(context, 'card_payment'),
        centerTitle: true,
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: _loading
            ? const EshopLoader()
            : Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      children: [
                        if (done)
                          _notice(
                            Icons.check_circle_outline,
                            Colors.green,
                            tr(context, 'payment_accepted_title'),
                            _withCurrency(
                              payment!.amount ?? widget.amount,
                              payment.currencyId ?? widget.currencyId,
                            ),
                          )
                        else ...[
                          _cardStrip(),
                          const SizedBox(height: 12),
                          _hintRow(tr(context, 'select_card_and_enter_amount')),
                          const SizedBox(height: 12),
                          _amountSection(),
                          if (_awaitingCode) ...[
                            const SizedBox(height: 16),
                            _codeSection(),
                          ],
                        ],
                        if (_failure != null) ...[
                          const SizedBox(height: 12),
                          // «Allaqachon to'langan» qizil emas, yashil: pul
                          // o'tgan va mijozdan hech narsa talab qilinmaydi.
                          // Bank rad etgani esa to'q sariq — to'lov tirik,
                          // mijoz shu yerda davom etadi (§8.5.6.2).
                          if (_alreadyPaid)
                            _notice(
                              Icons.check_circle_outline,
                              Colors.green,
                              tr(context, 'payment_order_already_paid_title'),
                              _failure!,
                            )
                          else if (_declined)
                            _notice(
                              Icons.account_balance_outlined,
                              Colors.orange,
                              tr(context, 'payment_declined_title'),
                              _failure!,
                            )
                          else
                            _notice(
                              Icons.error_outline,
                              Colors.red,
                              tr(context, 'payment_not_completed_title'),
                              _failure!,
                            ),
                        ],
                        if (_loadError != null) ...[
                          const SizedBox(height: 12),
                          _notice(
                            Icons.info_outline,
                            Colors.orange,
                            tr(context, 'cards_load_failed'),
                            _loadError!.message,
                          ),
                        ],
                      ],
                    ),
                  ),
                  // To'langan yoki allaqachon to'langan buyurtmada panel
                  // chizilmaydi: qiladigan ish qolmagan (§21.16).
                  if (!done && !_alreadyPaid) _payBar(),
                ],
              ),
      ),
    );
  }

  /// Kartalar qatori — eski ekrandagidek gorizontal, oxirida «Karta
  /// qo'shish», ro'yxat bo'sh bo'lsa u butun qatorni egallaydi.
  Widget _cardStrip() {
    final add = widget.onAddCard;
    if (_list.isEmpty) {
      return SizedBox(
        height: 150,
        child: _addTile(add, full: true),
      );
    }
    return SizedBox(
      height: 150,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: _list.length + (add == null ? 0 : 1),
        itemBuilder: (context, index) {
          if (index == _list.length) {
            return Padding(
              padding: const EdgeInsets.only(right: 12),
              child: _addTile(add),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(right: 12),
            child: _cardTile(_list[index]),
          );
        },
      ),
    );
  }

  Widget _addTile(
    Future<void> Function(BuildContext)? onAddCard, {
    bool full = false,
  }) {
    if (onAddCard == null) return const SizedBox.shrink();
    return InkWell(
      key: const Key('card-pay-add'),
      onTap: _busy || _awaitingCode
          ? null
          : () async {
              await onAddCard(context);
              if (mounted) await _loadCards();
            },
      // Plitka **shisha yuzada** turadi: eski ekranda u oq Scaffold ustida
      // edi, bu yerda esa devor qog'ozi ustida to'g'ridan-to'g'ri qo'yilsa
      // to'q rangli ikonka va matn fonga singib ketadi.
      child: SizedBox(
        width: full ? double.infinity : 160,
        child: GlassSlot(
          borderRadius: 16,
          borderColor: Colors.grey.shade400,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add, size: 44, color: Theme.of(context).primaryColor),
              const SizedBox(height: 4),
              Text(
                tr(context, 'add_card'),
                style: TextStyle(
                  color: Theme.of(context).primaryColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cardTile(CustomerCard card) {
    final selected = _selected?.id == card.id;
    return InkWell(
      key: ValueKey('card-pay-${card.id}'),
      onTap: _busy || _awaitingCode || !card.isPayable
          ? null
          : () => setState(() => _selected = card),
      child: Opacity(
        opacity: card.isPayable ? 1 : 0.5,
        child: Container(
          width: 240,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).primaryColor,
            borderRadius: BorderRadius.circular(16),
            border: selected
                ? Border.all(color: Colors.green.shade600, width: 4)
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      card.label ?? tr(context, 'gl_pay_card'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (selected)
                    const Icon(Icons.check_circle,
                        color: Colors.white, size: 22),
                ],
              ),
              const Spacer(),
              Text(
                // **Faqat maska** — karta raqami ilovada yo'q.
                card.maskedPan ?? '',
                style: const TextStyle(color: Colors.white, fontSize: 17),
              ),
              const SizedBox(height: 6),
              Text(
                card.expired
                    ? tr(context, 'card_expired')
                    : (card.expiry ?? ''),
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Maydon oxiridagi valyuta kodi.
  ///
  /// [Center] shart: Material `suffixIcon` ga **eng kam 48 dp balandlik**
  /// beradi, `Text` esa shu qutiga cho'zilib, satrni tepaga chizadi — kod
  /// summadan yuqorida osilib qolardi. `widthFactor: 1` eni matn bo'yicha
  /// qoladi, balandligi esa markazlanadi.
  Widget _suffixLabel(String code) => Center(
        widthFactor: 1,
        child: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: Text(
            code,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      );

  Widget _amountSection() => GlassCard(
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
            if (_amountField == null)
              Text(
                _withCurrency(widget.amount, widget.currencyId),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              )
            else
              TextField(
                key: const ValueKey('card-pay-amount'),
                controller: _amountField,
                // Kod yuborilgandan keyin summa qotadi: u bank tomonda
                // allaqachon band qilingan.
                enabled: !_busy && !_awaitingCode,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                // Eski ekranda bu oddiy, `isDense` maydon edi — alohida
                // kattalashtirilmagan. Sarlavha o'lchamida ko'rsatuvchi
                // matn («Summani kiriting») maydonga sig'may, butun blokni
                // cho'zib yuboradi: terilgan summa `titleMedium` da ham
                // yaxshi o'qiladi.
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                decoration: eshopInputDecoration(
                  context,
                  hintText: tr(context, 'enter_summ'),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  suffixIcon: currencyLabel(widget.currencyId).isEmpty
                      ? null
                      : _suffixLabel(currencyLabel(widget.currencyId)),
                ),
                onChanged: _readAmount,
              ),
          ],
        ),
      );

  Widget _codeSection() => GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassCardTitle(
              icon: Icons.sms_outlined,
              title: tr(context, 'card_code_sent'),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('card-pay-code'),
              controller: _code,
              autofocus: true,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: eshopInputDecoration(
                context,
                labelText: tr(context, 'enter_sms_code'),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),
            const SizedBox(height: 8),
            _hintRow(tr(context, 'enter_6_digit_code'), onSurface: true),
            // §8.5.6.2: kod ekrani ochilganda `otpAttemptsLeft`, har xato
            // kodi ortidan esa `attemptsLeft` — **bitta raqam** (Q165).
            if (_attemptsLeft != null) ...[
              const SizedBox(height: 4),
              Text(
                _attemptsText(_attemptsLeft!),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey.shade700,
                    ),
              ),
            ],
          ],
        ),
      );

  /// Ogohlantirish qatori.
  ///
  /// [onSurface] `false` bo'lsa qator **devor qog'ozi ustida** turadi va
  /// shaffof oq yuzaga o'raladi: to'q sariq matn oltin fon ustida
  /// o'qilmaydi — eski ekranda u oq Scaffold ustida edi. Kartaning ichida
  /// (`true`) yuza allaqachon oq, shuning uchun qo'shimcha qatlam kerak
  /// emas.
  Widget _hintRow(String text, {bool onSurface = false}) {
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, color: Colors.orange, size: 20),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 12, color: Colors.orange.shade900),
          ),
        ),
      ],
    );
    if (onSurface) return row;
    return GlassSlot(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: row,
    );
  }

  Widget _notice(
    IconData icon,
    MaterialColor color,
    String title,
    String body,
  ) =>
      GlassCard(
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
          ],
        ),
      );

  Widget _payBar() {
    final canAct = !_busy &&
        _selected != null &&
        (widget.isOrderPayment || _amountReady || _awaitingCode);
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
          key: const Key('card-pay-button'),
          onPressed: canAct ? (_awaitingCode ? _confirmCode : _pay) : null,
          child: _busy
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  _awaitingCode
                      ? tr(context, 'gl_confirm')
                      : tr(context, 'dash_do_pay'),
                  style: const TextStyle(color: Colors.white),
                ),
        ),
      ),
    );
  }
}

final NumberFormat _wholeMoney = NumberFormat.decimalPattern('ru');
final NumberFormat _fractionalMoney = NumberFormat('#,##0.00', 'ru');

String _formatMoney(double value) => value == value.roundToDouble()
    ? _wholeMoney.format(value)
    : _fractionalMoney.format(value);

/// Valyuta kodi bo'sh bo'lsa qo'shilmaydi; summa hech qachon o'girilmaydi.
String _withCurrency(double value, String currencyId) {
  final amount = _formatMoney(value);
  final code = currencyLabel(currencyId);
  return code.isEmpty ? amount : '$amount $code';
}
