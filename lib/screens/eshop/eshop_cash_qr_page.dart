import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../api/cash_payment_qr_api.dart';
import '../../core/api_exception.dart';
import '../../core/currency.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/money_input.dart';
import '../../core/mysettings.dart';
import '../../models/cash_payment_qr.dart';
import 'eshop_theme.dart';

/// «QR orqali naqd to'lash» — agentga berilgan naqd pulni QR bilan tasdiqlash (§9.6).
///
/// Ikki bosqich, bitta ekran (karta to'lovidagi tartib): avval forma —
/// qancha pul berildi va qancha qaytim olindi; keyin QR — agent uni
/// skanerlaydi va to'lov shu zahoti serverda «Приём оплаты» bo'lib tushadi.
///
/// ## Bu online to'lov emas
///
/// Bank ham, karta ham, gateway ham ishtirok etmaydi. Shuning uchun bu ekran
/// `payment-providers` ga umuman qaramaydi va «Online to'lov mavjud emas»
/// holati bu yerda yo'q: yagona shart — `config.enabled`.
///
/// ## Uch qoida (buzilmasin)
///
/// 1. **`qrPayload` faqat xotirada.** U yaratish javobida bir marta keladi,
///    server o'zida faqat hash tutadi. Diskka yozilmaydi, `SharedPreferences`
///    ga tushmaydi, logga chiqmaydi.
/// 2. **Sanoq `secondsLeft` dan**, telefon soatidan emas: soati noto'g'ri
///    qurilmada kod o'lik tug'ilardi yoki tugaganidan keyin ham ko'rinardi.
/// 3. **Jami — serverniki.** Formadagi raqam `rate` bo'yicha chizilgan
///    **taxmin**, va u shundaydir deb aytiladi. Ilovada konvertatsiya
///    qarorlari qabul qilinmaydi (§19, Q90.11).
class EshopCashQrPage extends StatefulWidget {
  const EshopCashQrPage({
    super.key,
    required this.config,
    this.api,
    this.onPaid,
    this.mixedInvoiceId,
  });

  /// `GET /eshop/cash-payment-qr/config` javobi — ekranni ochgan joy
  /// allaqachon o'qigan bo'ladi, shuning uchun qayta so'ralmaydi.
  final CashQrConfig config;

  /// Testda almashtiriladi.
  final CashPaymentQrApi? api;

  /// To'lov tushgach: qarz va keshbek qayta o'qilishi kerak.
  final void Function(BuildContext context)? onPaid;

  /// Mijozning qaysi hujjati uchun to'layotgani (§9.6, 2026-11-10).
  ///
  /// Berilmasa — oddiy hisobga to'lov, va kuryerning ilovasi hujjatni o'zi
  /// aniqlaydi. Bu ekran uni faqat uzatadi, o'zi tanlamaydi.
  final int? mixedInvoiceId;

  @override
  State<EshopCashQrPage> createState() => _EshopCashQrPageState();
}

class _EshopCashQrPageState extends State<EshopCashQrPage> {
  /// Holat so'rovi oralig'i — §9.6: «every 2–3 s». Karta to'lovidagi bilan
  /// bir xil, ya'ni server uchun yangi yuk tartibi emas.
  static const Duration _pollInterval = Duration(seconds: 3);

  CashPaymentQrApi? _api;

  /// Berilgan pul: valyuta → maydon.
  final Map<String, TextEditingController> _received = {};

  /// Qaytim (bitta valyutada — §9.6 dagi «UZS change»).
  final TextEditingController _change = TextEditingController();

  CashPaymentQr? _created;
  bool _creating = false;
  bool _cancelling = false;
  String? _failure;

  /// Xususiyat chaqiruv paytida o'chirilgan (`CASH_QR_OFF`,
  /// `CASH_TENDER_DISABLED`): ekranda boshqa urinish taklif qilinmaydi.
  bool _switchedOff = false;

  /// Yuboriladigan hujjat id'si. Server uni rad etsa (`409
  /// CASH_QR_INVOICE_NOT_FOUND`) maydon **tushirib qoldiriladi**: hujjat
  /// shunchaki havola, usiz ham to'lov o'tadi (§9.6).
  int? _invoiceId;

  Timer? _tick;
  Timer? _poll;
  int _secondsLeft = 0;

  @override
  void initState() {
    super.initState();
    for (final code in widget.config.usableCurrencies) {
      _received[code] = TextEditingController();
    }
    // Hamma maydon tahrirlanganda tugma holati va taxminiy jami yangilansin.
    for (final c in _received.values) {
      c.addListener(_onEdited);
    }
    _change.addListener(_onEdited);
    _invoiceId = widget.mixedInvoiceId;
    _prepare();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _poll?.cancel();
    for (final c in _received.values) {
      c.dispose();
    }
    _change.dispose();
    super.dispose();
  }

  void _onEdited() {
    if (mounted) setState(() {});
  }

  Future<void> _prepare() async {
    var api = widget.api;
    if (api == null) {
      // `await` dan oldin o'qiladi: async orasida `context` ga tegilmaydi.
      final settings = context.read<MySettings>();
      final eshop = await Eshop.instance(
        languageCode: () => settings.locale.languageCode,
      );
      api = CashPaymentQrApi(eshop.client);
    }
    if (!mounted) return;
    setState(() => _api = api);
  }

  // --------------------------------------------------------------- forma

  /// Qaytim qaysi valyutada so'raladi.
  ///
  /// §9.6 da bu — so'm qatori: qaytim mahalliy pulda beriladi, qarz esa
  /// dollarda bo'lishi mumkin. Shuning uchun qarz valyutasidan **boshqasi**
  /// tanlanadi; bitta valyuta bo'lsa — o'sha.
  String? get _changeCurrency {
    final codes = widget.config.usableCurrencies;
    if (codes.isEmpty) return null;
    final debt = widget.config.debtCurrencyId;
    for (final code in codes) {
      if (code != debt) return code;
    }
    return codes.first;
  }

  /// Maydondagi matn — ajratgichlar bilan («1 000 000,50»), shuning uchun
  /// son `parseMoneyInput` orqali o'qiladi. Nol va manfiy qiymat «yo'q» deb
  /// hisoblanadi: serverga faqat haqiqiy summa ketadi.
  double? _value(TextEditingController c) {
    final parsed = parseMoneyInput(c.text);
    return parsed != null && parsed > 0 ? parsed : null;
  }

  /// Serverga ketadigan qatorlar.
  List<CashQrLine> get _lines {
    final out = <CashQrLine>[];
    for (final entry in _received.entries) {
      final amount = _value(entry.value);
      if (amount != null) {
        out.add(CashQrLine.received(currencyId: entry.key, amount: amount));
      }
    }
    final changeCurrency = _changeCurrency;
    final change = _value(_change);
    if (changeCurrency != null && change != null) {
      out.add(CashQrLine.change(currencyId: changeCurrency, amount: change));
    }
    return out;
  }

  /// Hech bo'lmasa bitta **berilgan pul** qatori bo'lsa tugma yonadi.
  ///
  /// Yolg'iz qaytim qatori — to'lov emas; server uni
  /// `CASH_TENDER_TOTAL_NOT_POSITIVE` bilan rad etardi, lekin mijozni u
  /// yergacha yetkazishning hojati yo'q.
  bool get _ready =>
      !_creating &&
      _api != null &&
      _received.values.any((c) => _value(c) != null);

  /// Formadagi **taxminiy** jami — faqat `rate` kelgan bo'lsa.
  ///
  /// Bu ko'rsatkich, qaror emas: serverning `totalAmount` i ustun va QR
  /// ekranida aynan u chiziladi. Kurs kelmasa raqam umuman chizilmaydi —
  /// o'zimiz kurs o'ylab topmaymiz (§19).
  double? get _approxTotal {
    final rate = widget.config.rate;
    final debt = widget.config.debtCurrencyId;
    if (rate == null || rate <= 0 || debt == null) return null;

    double? toDebt(double amount, String currency) {
      if (currency == debt) return amount;
      // Kurs — «bir dollarga shuncha so'm», ya'ni qarz valyutasi maxraj.
      return amount / rate;
    }

    var total = 0.0;
    var seen = false;
    for (final line in _lines) {
      final value = toDebt(line.amount, line.currencyId);
      if (value == null) return null;
      total += line.sign * value;
      seen = true;
    }
    return seen ? total : null;
  }

  Future<void> _create() async {
    final api = _api;
    if (api == null || _creating) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _creating = true;
      _failure = null;
    });
    try {
      final created = await api.create(
        lines: _lines,
        mixedInvoiceId: _invoiceId,
      );
      if (!mounted) return;
      setState(() {
        _created = created;
        _creating = false;
      });
      _startCountdown(created.secondsLeft ?? widget.config.ttlSeconds ?? 120);
      _startPolling();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        // Hujjat yaroqsiz bo'lsa — uni tashlab, hujjatsiz davom etamiz.
        if (e.businessRule == 'CASH_QR_INVOICE_NOT_FOUND') {
          _invoiceId = null;
          _failure = tr(context, 'cashqr_invoice_not_found');
        } else {
          _failure = e.message;
        }
        // Bu ikkisi — «xususiyat o'chirilgan», ya'ni qayta urinish bekor.
        _switchedOff = e.businessRule == 'CASH_QR_OFF' ||
            e.businessRule == 'CASH_TENDER_DISABLED';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _failure = tr(context, 'cashqr_create_failed');
      });
    }
  }

  // ----------------------------------------------------------------- QR

  void _startCountdown(int seconds) {
    _tick?.cancel();
    setState(() => _secondsLeft = seconds < 0 ? 0 : seconds);
    if (_secondsLeft == 0) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _secondsLeft = _secondsLeft > 0 ? _secondsLeft - 1 : 0);
      if (_secondsLeft == 0) {
        _tick?.cancel();
        // Oxirgi so'rov: agent aynan shu soniyada ulgurgan bo'lishi mumkin.
        unawaited(_refresh());
        _stopPolling();
      }
    });
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(_pollInterval, (_) => unawaited(_refresh()));
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
  }

  /// Holatni o'qiydi. Xatosi **ko'rsatilmaydi**: QR ekranda turibdi va
  /// bitta yiqilgan so'rov uni olib tashlashi noto'g'ri bo'lardi — keyingi
  /// urinish uch soniyadan keyin.
  Future<void> _refresh() async {
    final api = _api;
    final created = _created;
    if (api == null || created == null) return;
    try {
      final latest = await api.status(created.id);
      if (!mounted) return;
      setState(() {
        // `qrPayload` javobda `null` bo'lib keladi — ko'rsatib turgan kodni
        // yo'qotmaslik uchun u eskisidan olinadi.
        _created = _merge(created, latest);
      });
      if (latest.secondsLeft != null && latest.isPending) {
        // Server vaqti ustun: telefon taymeri sekin yoki tez ketishi mumkin.
        _secondsLeft = latest.secondsLeft!;
      }
      if (latest.isFinal) {
        _tick?.cancel();
        _stopPolling();
        if (latest.isPaid) widget.onPaid?.call(context);
      }
    } on ApiException {
      // Jimgina: keyingi urinish.
    } catch (_) {
      // Jimgina.
    }
  }

  /// Yangi holat + eskidagi bir martalik maydonlar.
  static CashPaymentQr _merge(CashPaymentQr old, CashPaymentQr latest) =>
      CashPaymentQr(
        id: latest.id == 0 ? old.id : latest.id,
        status: latest.status,
        reference: latest.reference ?? old.reference,
        qrPayload: old.qrPayload,
        shareText: old.shareText,
        customerName: latest.customerName ?? old.customerName,
        secondsLeft: latest.secondsLeft,
        currencyId: latest.currencyId ?? old.currencyId,
        totalReceived: latest.totalReceived ?? old.totalReceived,
        totalChange: latest.totalChange ?? old.totalChange,
        totalAmount: latest.totalAmount ?? old.totalAmount,
        notes: latest.notes ?? old.notes,
        lines: latest.lines.isEmpty ? old.lines : latest.lines,
        cashTenderNumber: latest.cashTenderNumber,
        salesRepName: latest.salesRepName,
        deliverName: latest.deliverName,
        // Hujjat yaratishda ham kelishi mumkin, keyin esa kuryernikidan.
        mixedInvoiceId: latest.mixedInvoiceId ?? old.mixedInvoiceId,
        mixedInvoiceNumber:
            latest.mixedInvoiceNumber ?? old.mixedInvoiceNumber,
      );

  Future<void> _share() async {
    final text = _created?.shareText;
    if (text == null || text.isEmpty) return;
    // iPad/iOS 26 da `sharePositionOrigin` majburiy — buyurtmalar ekranidagi
    // yondashuvning o'zi.
    Rect origin = const Rect.fromLTWH(0, 0, 100, 100);
    final box = context.findRenderObject();
    if (box is RenderBox && box.size.width > 0 && box.size.height > 0) {
      origin = box.localToGlobal(Offset.zero) & box.size;
    }
    await SharePlus.instance.share(
      ShareParams(text: text, sharePositionOrigin: origin),
    );
  }

  Future<void> _cancel() async {
    final api = _api;
    final created = _created;
    if (api == null || created == null || _cancelling) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'cashqr_cancel_confirm_title')),
        content: Text(tr(dialogContext, 'cashqr_cancel_confirm_body')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr(dialogContext, 'gl_no')),
          ),
          TextButton(
            key: const Key('cashqr-cancel-yes'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr(dialogContext, 'gl_yes')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _cancelling = true);
    try {
      final cancelled = await api.cancel(created.id);
      if (!mounted) return;
      _tick?.cancel();
      _stopPolling();
      setState(() {
        _created = _merge(created, cancelled);
        _cancelling = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _cancelling = false;
        _failure = e.message;
      });
      // Bekor qilib bo'lmasa — holat o'zgargan: agent ulgurgan yoki vaqt
      // tugagan. Ekran haqiqatni serverdan o'qisin.
      unawaited(_refresh());
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cancelling = false;
        _failure = tr(context, 'cashqr_cancel_failed');
      });
    }
  }

  /// «Yangi kod» — o'sha qatorlar bilan qaytadan.
  void _again() {
    _tick?.cancel();
    _stopPolling();
    setState(() {
      _created = null;
      _failure = null;
      _secondsLeft = 0;
    });
  }

  // --------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final created = _created;
    return EshopScaffold(
      appBar: eshopAppBar(context, title: tr(context, 'cashqr_title')),
      body: SafeArea(
        child: GestureDetector(
          // Klaviatura tanaga teginishda yopiladi: mahsulot ekranidagi qoida.
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: created == null ? _form() : _code(created),
        ),
      ),
    );
  }

  // --- forma -------------------------------------------------------------

  Widget _form() {
    final approx = _approxTotal;
    final debt = widget.config.debtCurrencyId;
    final changeCurrency = _changeCurrency;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              GlassCard(
                stretch: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GlassCardTitle(
                      title: tr(context, 'cashqr_title'),
                      icon: Icons.qr_code_2_rounded,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr(context, 'cashqr_intro'),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Colors.grey.shade800,
                          ),
                    ),
                    if (widget.config.isRequired) ...[
                      const SizedBox(height: 8),
                      Text(
                        tr(context, 'cashqr_required_hint'),
                        key: const Key('cashqr-required-hint'),
                        style:
                            Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: Colors.grey.shade800,
                                  fontWeight: FontWeight.w600,
                                ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              GlassCard(
                stretch: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final code in widget.config.usableCurrencies) ...[
                      _amountField(
                        key: Key('cashqr-received-$code'),
                        controller: _received[code]!,
                        label: _rowLabel('cashqr_received', code),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (changeCurrency != null)
                      _amountField(
                        key: const Key('cashqr-change'),
                        controller: _change,
                        label: _rowLabel('cashqr_change', changeCurrency),
                      ),
                  ],
                ),
              ),
              if (approx != null && debt != null) ...[
                const SizedBox(height: 12),
                GlassCard(
                  stretch: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trp(context, 'cashqr_total_approx', {
                          'amount': _withCurrency(approx, debt),
                        }),
                        key: const Key('cashqr-approx-total'),
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr(context, 'cashqr_total_note'),
                        style:
                            Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: Colors.grey.shade800,
                                ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_failure != null) ...[
                const SizedBox(height: 12),
                _notice(
                  icon: Icons.error_outline,
                  color: Colors.red,
                  text: _failure!,
                ),
              ],
            ],
          ),
        ),
        EshopBottomBar(
          liftForKeyboard: true,
          child: SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              key: const Key('cashqr-create'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).primaryColor,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(30),
                ),
              ),
              onPressed: _switchedOff || !_ready ? null : _create,
              child: _creating
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      tr(context, 'cashqr_create'),
                      style: const TextStyle(color: Colors.white),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  /// Qator yorlig'i. `USD` ekranda ko'rsatilmaydi (`currencyLabel`), shuning
  /// uchun kod bo'sh bo'lsa yorliq valyutasiz qoladi.
  String _rowLabel(String key, String currencyId) {
    final code = currencyLabel(currencyId);
    return code.isEmpty
        ? tr(context, key)
        : trp(context, '${key}_in', {'currency': code});
  }

  Widget _amountField({
    required Key key,
    required TextEditingController controller,
    required String label,
  }) {
    return TextField(
      key: key,
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      // Mingliklar terish payti ajratiladi: «1 000 000» yetti xonali
      // raqamdan ko'zni uzmasdan o'qiladi. Formatter o'zi filtrlaydi —
      // yonida `FilteringTextInputFormatter` turishi mumkin emas, u guruh
      // ajratgichini qirqib tashlaydi.
      inputFormatters: const [MoneyInputFormatter()],
      textInputAction: TextInputAction.next,
      decoration: eshopInputDecoration(context, labelText: label),
    );
  }

  // --- QR va natija ------------------------------------------------------

  Widget _code(CashPaymentQr created) {
    if (created.isPaid) return _paid(created);
    if (created.isCancelled) return _closed(created, cancelled: true);
    if (created.isExpired || _secondsLeft == 0 && !created.isPending) {
      return _closed(created, cancelled: false);
    }
    if (_secondsLeft == 0) return _closed(created, cancelled: false);
    return _pending(created);
  }

  Widget _pending(CashPaymentQr created) {
    final payload = created.qrPayload;
    final total = created.totalAmount;
    final currency = created.currencyId;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        GlassCard(
          stretch: true,
          child: Column(
            children: [
              Text(
                tr(context, 'cashqr_scan_title'),
                key: const Key('cashqr-scan-title'),
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              if (payload != null && payload.isNotEmpty)
                GlassSlot(
                  opacity: 1,
                  padding: const EdgeInsets.all(12),
                  child: QrImageView(
                    key: const Key('cashqr-image'),
                    data: payload,
                    version: QrVersions.auto,
                    size: 230,
                    backgroundColor: Colors.white,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                  ),
                ),
              const SizedBox(height: 12),
              if (total != null)
                Text(
                  _withCurrency(total, currency ?? ''),
                  key: const Key('cashqr-total'),
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              const SizedBox(height: 6),
              Text(
                trp(context, 'cashqr_expires_in', {
                  'time': _clock(_secondsLeft),
                }),
                key: const Key('cashqr-countdown'),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: _secondsLeft <= 20
                          ? Colors.red.shade700
                          : Colors.grey.shade800,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (created.shareText != null)
          SizedBox(
            width: double.infinity,
            height: 46,
            child: OutlinedButton.icon(
              key: const Key('cashqr-share'),
              onPressed: _share,
              icon: const Icon(Icons.ios_share_rounded),
              label: Text(tr(context, 'cashqr_share')),
            ),
          ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: TextButton(
            key: const Key('cashqr-cancel'),
            onPressed: _cancelling ? null : _cancel,
            child: Text(
              tr(context, 'cashqr_cancel'),
              style: TextStyle(color: Colors.red.shade700),
            ),
          ),
        ),
        if (_failure != null) ...[
          const SizedBox(height: 12),
          _notice(
            icon: Icons.error_outline,
            color: Colors.red,
            text: _failure!,
          ),
        ],
      ],
    );
  }

  Widget _paid(CashPaymentQr created) {
    final total = created.totalAmount;
    final receipt = created.cashTenderNumber;
    // Kuryer ham, agent ham bo'lishi mumkin; ofis kassirida ikkalasi `null`.
    final takenBy = created.takenByName;
    final invoice = created.mixedInvoiceNumber;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      children: [
        GlassCard(
          stretch: true,
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(Icons.check_circle_rounded,
                  size: 56, color: Colors.green.shade600),
              const SizedBox(height: 12),
              Text(
                tr(context, 'cashqr_paid_title'),
                key: const Key('cashqr-paid-title'),
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (total != null) ...[
                const SizedBox(height: 8),
                Text(
                  _withCurrency(total, created.currencyId ?? ''),
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
              if (takenBy != null) ...[
                const SizedBox(height: 8),
                Text(
                  trp(context, 'cashqr_paid_rep', {'name': takenBy}),
                  key: const Key('cashqr-taken-by'),
                ),
              ],
              if (invoice != null) ...[
                const SizedBox(height: 4),
                Text(
                  trp(context, 'cashqr_paid_invoice', {'number': invoice}),
                  key: const Key('cashqr-invoice'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey.shade800,
                      ),
                ),
              ],
              if (receipt != null) ...[
                const SizedBox(height: 4),
                Text(
                  trp(context, 'cashqr_paid_receipt', {'number': receipt}),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey.shade800,
                      ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: ElevatedButton(
            key: const Key('cashqr-done'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).primaryColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
            ),
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(
              tr(context, 'gl_close'),
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }

  /// Vaqt tugadi yoki bekor qilindi — ikkalasida ham yo'l bitta: yangi kod.
  Widget _closed(CashPaymentQr created, {required bool cancelled}) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      children: [
        GlassCard(
          stretch: true,
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(
                cancelled ? Icons.cancel_outlined : Icons.timer_off_outlined,
                size: 52,
                color: Colors.grey.shade700,
              ),
              const SizedBox(height: 12),
              Text(
                tr(context,
                    cancelled ? 'cashqr_cancelled_title' : 'cashqr_expired_title'),
                key: const Key('cashqr-closed-title'),
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                tr(context,
                    cancelled ? 'cashqr_cancelled_body' : 'cashqr_expired_body'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.grey.shade800,
                    ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: ElevatedButton(
            key: const Key('cashqr-again'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).primaryColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
            ),
            onPressed: _again,
            child: Text(
              tr(context, 'cashqr_new_code'),
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }

  Widget _notice({
    required IconData icon,
    required Color color,
    required String text,
  }) {
    return GlassCard(
      stretch: true,
      tint: color.withValues(alpha: 0.08),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              key: const Key('cashqr-failure'),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

/// `m:ss` — sanoq uchun.
String _clock(int seconds) {
  final safe = seconds < 0 ? 0 : seconds;
  final m = safe ~/ 60;
  final s = safe % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

final NumberFormat _wholeMoney = NumberFormat.decimalPattern('ru');
final NumberFormat _fractionalMoney = NumberFormat('#,##0.00', 'ru');

String _formatMoney(double value) => value == value.roundToDouble()
    ? _wholeMoney.format(value)
    : _fractionalMoney.format(value);

/// Summa + valyuta kodi. `USD` chizilmaydi (`currencyLabel`, 2026-11-07).
String _withCurrency(double value, String currencyId) {
  final amount = _formatMoney(value);
  final code = currencyLabel(currencyId);
  return code.isEmpty ? amount : '$amount $code';
}
