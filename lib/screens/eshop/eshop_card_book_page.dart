import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:no_screenshot/no_screenshot.dart';
import 'package:provider/provider.dart';

import '../../api/cards_api.dart';
import '../../core/api_exception.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/mysettings.dart';
import '../../models/customer_card.dart';
import 'eshop_theme.dart';

/// «Bank kartalarim» — karta kitobi (§8.5.7).
///
/// Eski ilovaning `bank_cards_page.dart` ekranining o'rnini bosadi va uning
/// tartibini saqlaydi: AppBar'ning o'ng chekkasida `+`, rasmli karta
/// plitkalari, chapga surib o'chirish, ro'yxat bo'sh bo'lsa markazda
/// qo'shish tugmasi. Profilda, o'sha joyida turadi.
///
/// ## Eski ekrandan uchta farq — ikkalasi ham kontrakt talabi
///
/// 1. **CVV yo'q.** Eski ekran Dubay raqamlari uchun CVV so'rardi va uni
///    o'z serverimizga yuborardi. Yangi oqimda bank CVV so'ramaydi va u
///    ilovada umuman bo'lmaydi (§8.5.6.5).
/// 2. **Karta raqami saqlanmaydi va qaytarilmaydi.** Eski ekran PAN ni
///    o'zimizning serverda ochiq saqlab, ro'yxatda to'liq ko'rsatardi.
///    Endi server uni **shifrlangan** holda saqlaydi va hech qachon
///    qaytarmaydi — plitkada faqat [CustomerCard.maskedPan] chiziladi.
/// 3. **Muddati o'tgan karta ro'yxatda qoladi** (§8.5.7): kulrang holda,
///    «muddati o'tgan» yozuvi bilan. Server uni o'zi o'chirmaydi va to'lovga
///    taklif qilinmaydi — faqat o'chirish mumkin.
///
/// ## Saqlashda bank chaqirilmaydi
///
/// `POST /eshop/cards` — bu faqat ro'yxatga yozish: na token, na SMS, na
/// tekshiruv (§8.5.7). Noto'g'ri raqam **birinchi to'lovda** bilinadi, o'sha
/// yerda bankning xatosi ko'rsatiladi. Shuning uchun bu ekranda «karta
/// tasdiqlandi» degan ma'no beradigan hech narsa yozilmaydi.
///
/// ## Skrinshot
///
/// Ekran ochilganda skrinshot **o'chiriladi** (`no_screenshot`, §8.5.6.5
/// p.4) va chiqishda qaytariladi: karta raqami terilayotgan oynani
/// skrinshot ham, recent-apps ko'rinishi ham olmasligi kerak.
///
/// ## Qayerda ko'rsatiladi
///
/// Faqat `payment-providers` da `cardApi: true` qatori bo'lganda — buni
/// **chaqiruvchi** hal qiladi. `/eshop/cards` endpointlari gateway'ni
/// tekshirmaydi (Q159): bayroqsiz ham `200` qaytaradi, ya'ni server bu
/// ekranni to'xtatmaydi.
class EshopCardBookPage extends StatefulWidget {
  const EshopCardBookPage({super.key, this.api});

  /// Testlar o'z klientini beradi; `null` bo'lsa [Eshop.instance] ustida
  /// quriladi.
  final CardsApi? api;

  @override
  State<EshopCardBookPage> createState() => _EshopCardBookPageState();
}

class _EshopCardBookPageState extends State<EshopCardBookPage> {
  /// Eski ekrandagi fon rasmlari — plitkalar ketma-ket shular bilan
  /// chiziladi.
  static const _backgrounds = [
    'assets/images/blue_card.png',
    'assets/images/card_backgr.png',
    'assets/images/bank_background.jpg',
    'assets/images/backgroundimage.png',
  ];

  final _noScreenshot = NoScreenshot.instance;

  CardsApi? _api;
  bool _loading = true;
  ApiException? _loadError;
  List<CustomerCard> _cards = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Karta raqami ko'rinadigan ekran: skrinshot va recent-apps
    // ko'rinishi o'chiriladi (§8.5.6.5 p.4).
    // Brauzerda skrinshotni bloklab bo'lmaydi; plagin webda yo'q.
    if (!kIsWeb) _noScreenshot.screenshotOff();
    _prepare();
  }

  @override
  void dispose() {
    if (!kIsWeb) _noScreenshot.screenshotOn();
    super.dispose();
  }

  Future<void> _prepare() async {
    var api = widget.api;
    if (api == null) {
      // `await` dan oldin o'qiladi: async orasida `context` ga tegilmaydi.
      final settings = context.read<MySettings>();
      final eshop = await Eshop.instance(
        languageCode: () => settings.locale.languageCode,
      );
      api = CardsApi(eshop.client);
    }
    if (!mounted) return;
    _api = api;
    await _load();
  }

  Future<void> _load() async {
    final api = _api;
    if (api == null) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final cards = await api.cards();
      if (!mounted) return;
      setState(() {
        _cards = cards;
        _loading = false;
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

  // --------------------------------------------------------------- amallar

  /// Kartani o'chiradi.
  ///
  /// Eski ekrandagidek **qo'shimcha tasdiqsiz**: surish va qizil tugmani
  /// bosish o'zi ataylab qilinadigan ikki qadam. Amal ham qaytarib
  /// bo'lmaydigan emas — bank chaqirilmaydi, o'tgan to'lovlarga ta'sir
  /// qilmaydi va kartani qaytadan qo'shsa bo'ladi (§8.5.7). Bu
  /// `/eshop/saved-cards` dan farq qiladi: u yerda token **bankda ham**
  /// o'chadi, shuning uchun o'sha yerda tasdiq so'raladi.
  Future<void> _delete(CustomerCard card) async {
    final api = _api;
    if (api == null || _busy) return;
    setState(() => _busy = true);
    try {
      await api.deleteCard(card.id);
      if (!mounted) return;
      setState(() {
        _cards = [
          for (final c in _cards)
            if (c.id != card.id) c,
        ];
        _busy = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _say(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _say(tr(context, 'unknown_error'));
    }
  }

  Future<void> _openAddDialog() async {
    final added = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _AddCardDialog(api: _api),
    );
    if (added != true || !mounted) return;
    _say(tr(context, 'card_saved'));
    // Ro'yxat **serverdan** qayta o'qiladi: default karta o'zgargan
    // bo'lishi mumkin va tartibni server beradi.
    await _load();
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return EshopScaffold(
      appBar: eshopAppBar(
        context,
        title: tr(context, 'my_bank_cards'),
        centerTitle: true,
        actions: [
          IconButton(
            key: const Key('card-book-add'),
            onPressed: _loading || _busy ? null : _openAddDialog,
            icon: const Icon(Icons.add),
            tooltip: tr(context, 'add_card'),
          ),
        ],
      ),
      body: SafeArea(top: false, child: _body()),
      // Eski ekranda ham FAB **faqat ro'yxat bo'sh bo'lganda** ko'rinardi:
      // kartasi borlar uchun AppBar'dagi `+` yetarli.
      floatingActionButton: _cards.isEmpty && !_loading && _loadError == null
          ? FloatingActionButton(
              key: const Key('card-book-fab'),
              onPressed: _busy ? null : _openAddDialog,
              backgroundColor: Theme.of(context).primaryColor,
              child: const Icon(Icons.add, color: Colors.white),
            )
          : null,
    );
  }

  Widget _body() {
    if (_loading) return const EshopLoader();

    final error = _loadError;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: GlassCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cloud_off_outlined,
                    size: 56, color: Colors.grey.shade500),
                const SizedBox(height: 16),
                Text(
                  tr(context, 'cards_load_failed'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                // Server matni allaqachon tarjima qilingan.
                Text(
                  error.message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.grey.shade700,
                      ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(tr(context, 'gl_retry')),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_cards.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.credit_card_off_outlined,
                size: 60, color: Colors.grey.shade500),
            const SizedBox(height: 16),
            Text(
              '${tr(context, 'list_empty')} :(',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Colors.grey.shade700,
                  ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        itemCount: _cards.length,
        itemBuilder: (context, index) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _cardTile(_cards[index], index),
        ),
      ),
    );
  }

  Widget _cardTile(CustomerCard card, int index) {
    final background = _backgrounds[index % _backgrounds.length];
    return Slidable(
      key: ValueKey('card-${card.id}'),
      endActionPane: ActionPane(
        extentRatio: 0.30,
        motion: const ScrollMotion(),
        children: [
          SlidableAction(
            borderRadius: BorderRadius.circular(16),
            backgroundColor: Colors.red,
            foregroundColor: Colors.white,
            icon: Icons.delete,
            label: tr(context, 'gl_delete'),
            onPressed: (_) => _delete(card),
          ),
        ],
      ),
      child: Opacity(
        // Muddati o'tgan karta kulrang: to'lovga yaramaydi, lekin qator
        // qoladi — mijoz uni o'zi o'chiradi (§8.5.7).
        opacity: card.isPayable ? 1 : 0.55,
        child: Container(
          height: 175,
          width: double.infinity,
          decoration: BoxDecoration(
            image: DecorationImage(
              image: AssetImage(background),
              fit: BoxFit.cover,
            ),
            color: Theme.of(context).primaryColor,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  // Nom berilmagan bo'lsa maska sarlavha bo'lib qoladi.
                  card.label ?? tr(context, 'gl_pay_card'),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w500,
                      ),
                ),
                const SizedBox(height: 18),
                Text(
                  // **Faqat maska** — karta raqami ilovada yo'q.
                  _spacedPan(card.maskedPan),
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        letterSpacing: 1.5,
                      ),
                ),
                const Spacer(),
                Row(
                  children: [
                    if (card.expiry != null)
                      Text(
                        card.expiry!,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              color: Colors.white,
                              fontSize: 18,
                            ),
                      ),
                    const Spacer(),
                    if (card.expired)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          tr(context, 'card_expired'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else if (card.isDefault)
                      const Icon(Icons.star, color: Colors.white, size: 20),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// `561468******2486` → `5614 68** **** 2486` — eski ekrandagi
  /// to'rttalab ajratish.
  static String _spacedPan(String? masked) {
    if (masked == null || masked.isEmpty) return '•••• •••• •••• ••••';
    final buffer = StringBuffer();
    for (var i = 0; i < masked.length; i++) {
      if (i > 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(masked[i]);
    }
    return buffer.toString();
  }
}

/// «Karta qo'shish» oynasi — eski ekrandagi dialogning o'zi, **CVV siz**.
class _AddCardDialog extends StatefulWidget {
  const _AddCardDialog({required this.api});

  final CardsApi? api;

  @override
  State<_AddCardDialog> createState() => _AddCardDialogState();
}

class _AddCardDialogState extends State<_AddCardDialog> {
  final _formKey = GlobalKey<FormState>();
  final _pan = TextEditingController();
  final _expiry = TextEditingController();
  final _label = TextEditingController();

  bool _saving = false;
  String? _serverError;

  @override
  void dispose() {
    // Karta raqami xotirada ham qolmaydi (§8.5.6.5 p.1).
    _pan.clear();
    _expiry.clear();
    _pan.dispose();
    _expiry.dispose();
    _label.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final api = widget.api;
    if (api == null || _saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _saving = true;
      _serverError = null;
    });
    try {
      await api.addCard(
        pan: _pan.text,
        expiry: _expiry.text,
        label: _label.text,
      );
      if (!mounted) return;
      // Maydonlar darhol tozalanadi.
      _pan.clear();
      _expiry.clear();
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        // Serverning matni: dublikat kartada u «Bu karta allaqachon
        // saqlangan» deydi (Q162).
        _serverError = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _serverError = tr(context, 'unknown_error');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(tr(context, 'add_card')),
          InkWell(
            onTap: _saving ? null : () => Navigator.of(context).pop(false),
            child: const Icon(Icons.cancel),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('card-pan'),
                controller: _pan,
                autofocus: true,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  CardNumberInputFormatter(),
                ],
                decoration:
                    _dialogField(context, tr(context, 'enter_card_number')),
                validator: (value) {
                  final digits = (value ?? '').replaceAll(' ', '');
                  if (digits.isEmpty) {
                    return tr(context, 'enter_card_number');
                  }
                  // Server 16–19 raqam qabul qiladi (UzCard / Humo — 16).
                  if (digits.length < 16 || digits.length > 19) {
                    return tr(context, 'card_number_length');
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('card-expiry'),
                controller: _expiry,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  ExpiryDateInputFormatter(),
                ],
                decoration: _dialogField(
                  context,
                  tr(context, 'enter_card_expiry'),
                  hint: 'MM/YY',
                ),
                validator: _validateExpiry,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('card-label'),
                controller: _label,
                enabled: !_saving,
                maxLength: 50,
                buildCounter: (_,
                        {required currentLength,
                        required isFocused,
                        required maxLength}) =>
                    null,
                decoration:
                    _dialogField(context, tr(context, 'enter_card_name')),
              ),
              if (_serverError != null) ...[
                const SizedBox(height: 12),
                Text(
                  _serverError!,
                  style: TextStyle(color: Colors.red.shade700, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            key: const Key('card-save'),
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(tr(context, 'profile_save')),
          ),
        ),
      ],
    );
  }

  /// Eski ekrandagi tekshiruvning o'zi: `MM/YY`, oy `01`–`12`, muddati
  /// o'tmagan.
  ///
  /// Server ham tekshiradi (`400`), lekin bu yerda ushlash mijozga tezroq
  /// javob beradi va keraksiz so'rovni to'xtatadi.
  String? _validateExpiry(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return tr(context, 'enter_card_expiry');
    if (!RegExp(r'^\d{2}/\d{2}$').hasMatch(text)) {
      return tr(context, 'wrong_formate');
    }
    final parts = text.split('/');
    final month = int.tryParse(parts[0]) ?? 0;
    final year = int.tryParse(parts[1]) ?? 0;
    if (month < 1 || month > 12) return tr(context, 'wrong_month');

    final now = DateTime.now();
    final currentYear = now.year % 100;
    if (year < currentYear || (year == currentYear && month < now.month)) {
      return tr(context, 'expired_date_card');
    }
    return null;
  }
}

/// Dialog ichidagi maydonning ko'rinishi — eski `bank_cards_page.dart`
/// dagidek: kulrang to'ldirish, kulrang ramka, radius 10.
///
/// `eshopInputDecoration` bu yerda **ishlatilmaydi**: u oq ramka chizadi,
/// u esa devor qog'ozi ustida ko'rinadi, oq dialog ichida esa butunlay
/// yo'qoladi va maydon oddiy matnga o'xshab qoladi.
InputDecoration _dialogField(BuildContext context, String label,
    {String? hint}) {
  OutlineInputBorder border(Color color) => OutlineInputBorder(
        borderSide: BorderSide(color: color),
        borderRadius: BorderRadius.circular(10),
      );
  return InputDecoration(
    isDense: true,
    filled: true,
    fillColor: Colors.grey.shade200,
    labelText: label,
    hintText: hint,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    border: border(Colors.grey),
    enabledBorder: border(Colors.grey),
    focusedBorder: border(Theme.of(context).primaryColor),
    errorBorder: border(Colors.red),
    focusedErrorBorder: border(Colors.red),
  );
}

/// Karta raqamini to'rttalab ajratadi (eski ekrandan ko'chirilgan).
class CardNumberInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    // Server 19 raqamgacha qabul qiladi.
    final limited = digits.length > 19 ? digits.substring(0, 19) : digits;

    final buffer = StringBuffer();
    for (var i = 0; i < limited.length; i++) {
      if (i > 0 && i % 4 == 0) buffer.write(' ');
      buffer.write(limited[i]);
    }
    final formatted = buffer.toString();
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

/// `MMYY` → `MM/YY` (eski ekrandan ko'chirilgan).
class ExpiryDateInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 4) digits = digits.substring(0, 4);

    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 2) buffer.write('/');
      buffer.write(digits[i]);
    }
    final formatted = buffer.toString();
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}
