import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import '../../core/cart_store.dart';
import '../../core/cashback_calc.dart';
import '../../core/cashback_rate_store.dart';
import '../../core/catalog_store.dart';
import '../../core/l10n.dart';
import '../../core/promotion_cart_controller.dart';
import '../../core/promotions_store.dart';
import '../../core/sales_hold_store.dart';
import '../../models/cart_line.dart';
import '../../models/product.dart';
import 'eshop_cashback_text.dart';
import 'eshop_free_label.dart';
import 'eshop_gift_picker.dart';
import 'eshop_promotion_panel.dart';
import 'eshop_sales_hold_banner.dart';
import 'eshop_theme.dart';
import '../../core/currency.dart';

/// Yangi `/eshop` backendining savat ekrani (§10).
///
/// Ekran **hech narsa hisoblamaydi va hech narsani tekshirmaydi**: miqdor
/// qoidalari, 200 qatorlik chegara, summalar va saqlash — hammasi
/// [CartStore] da. Bu yerda faqat holatni chizish, stepper qadamini tanlash va
/// store rad etgan miqdor uchun store'ning o'z xabarini ko'rsatish bor.
///
/// Savat serverda yo'q (Q118): bu ekran hech qanday so'rov yubormaydi.
class EshopCartPage extends StatefulWidget {
  const EshopCartPage({
    super.key,
    this.store,
    this.onCheckout,
    this.catalogStore,
    this.salesHold,
    this.promotions,
    this.promotionsStore,
    this.cashbackRate,
    this.isActive = true,
    this.title,
    this.header,
  });

  /// AppBar sarlavhasi; `null` bo'lsa «Корзина». Aksiya kartochkasining
  /// «Итог» qadami aksiya nomini beradi.
  final String? title;

  /// Ro'yxat ustidagi qism (aksiya kartochkasining qadamlar paneli).
  final Widget? header;

  /// Testlar o'z store'ini beradi; `null` bo'lsa [SharedPreferences] ustida
  /// quriladi va saqlangan savat o'qiladi.
  final CartStore? store;

  /// "Buyurtma berish" bosilganda chaqiriladi. `null` bo'lsa tugma o'chirilgan
  /// holatda turadi: checkout ekraniga yo'lni chaqiruvchi ulaydi, savat
  /// ekranining o'zi Navigator bilan ishlamaydi.
  final void Function(BuildContext context)? onCheckout;

  /// Keshbek foizini o'qish uchun katalog.
  ///
  /// Foiz qator bilan birga **saqlanmaydi**: unga bugungi kampaniya ulushi
  /// kiradi (§6.3), savat esa kunlab turadi — juma kuni qo'shilgan qator
  /// dushanba kuni eskirgan foizni ko'rsatib turardi. Shuning uchun u har
  /// safar katalogdan o'qiladi.
  ///
  /// `null` yoki katalog hali yuklanmagan bo'lsa foiz umuman chizilmaydi:
  /// taxminiy son ko'rsatishdan ko'rsatmaslik yaxshiroq.
  final CatalogStore? catalogStore;

  /// «Blok» holati (2026-12-03): blokda qatorlar ustida banner chiziladi va
  /// "Buyurtma berish" o'chadi. Savat o'zi tahrirlanaveradi — blok olingach
  /// o'sha savat darhol yuboriladi.
  final SalesHoldStore? salesHold;

  /// Savatdagi aksiya hisobi. `null` (yoki eski server — `unsupported`) bo'lsa
  /// ekran avvalgidek: panel ham, "К оплате" ham yo'q.
  final PromotionCartController? promotions;

  /// Sovg'a tanlash oynasi uchun aksiyalar keshi.
  final PromotionsStore? promotionsStore;

  /// Keshbek kursi (§22.17): ma'lum bo'lsa qatorda va pastki panelda summa,
  /// bo'lmasa (yoki `null`) faqat foiz. Tab ko'ringanda yangilanadi.
  final CashbackRateStore? cashbackRate;

  /// Savat tabi hozir ko'rinadimi (qobiq tablarni tirik saqlaydi): ko'ringan
  /// zahoti kurs yangilanadi.
  final bool isActive;

  @override
  State<EshopCartPage> createState() => _EshopCartPageState();
}

class _EshopCartPageState extends State<EshopCartPage> {
  CartStore? _store;

  /// Store'ni shu ekran qurganmi: tashlash (dispose) faqat shunda bizning ish,
  /// aks holda uni test yoki chaqiruvchi boshqaradi.
  bool _ownsStore = false;

  @override
  void initState() {
    super.initState();
    widget.salesHold?.addListener(_onStoreChanged);
    widget.promotions?.addListener(_onPromotionsChanged);
    widget.promotions?.activate();
    // Katalog savatdan keyin kelishi mumkin: keshbek foizi o'shanda chiziladi.
    widget.catalogStore?.addListener(_onStoreChanged);
    widget.cashbackRate?.addListener(_onStoreChanged);
    if (widget.isActive) widget.cashbackRate?.refresh();
    final injected = widget.store;
    if (injected != null) {
      _attach(injected, owns: false);
    } else {
      _bootstrap();
    }
  }

  Future<void> _bootstrap() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final store = CartStore(prefs);
    _attach(store, owns: true);
    // Saqlangan savat o'qilmasa ekran bo'sh savat ko'rsatib qolardi.
    await store.load();
  }

  void _attach(CartStore store, {required bool owns}) {
    _store = store;
    _ownsStore = owns;
    store.addListener(_onStoreChanged);
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(EshopCartPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.salesHold != widget.salesHold) {
      oldWidget.salesHold?.removeListener(_onStoreChanged);
      widget.salesHold?.addListener(_onStoreChanged);
    }
    if (oldWidget.catalogStore != widget.catalogStore) {
      oldWidget.catalogStore?.removeListener(_onStoreChanged);
      widget.catalogStore?.addListener(_onStoreChanged);
    }
    if (oldWidget.cashbackRate != widget.cashbackRate) {
      oldWidget.cashbackRate?.removeListener(_onStoreChanged);
      widget.cashbackRate?.addListener(_onStoreChanged);
    }
    if (widget.isActive && !oldWidget.isActive) widget.cashbackRate?.refresh();
    if (oldWidget.promotions != widget.promotions) {
      oldWidget.promotions?.removeListener(_onPromotionsChanged);
      oldWidget.promotions?.deactivate();
      widget.promotions?.addListener(_onPromotionsChanged);
      widget.promotions?.activate();
    }
  }

  /// Aksiya holati o'zgardi: jami qayta chiziladi; bir martalik xabar
  /// (masalan aksiya tugadi) bo'lsa snackbar bilan ko'rsatiladi.
  void _onPromotionsChanged() {
    if (!mounted) return;
    setState(() {});
    final promo = widget.promotions;
    final notice = promo?.notice;
    if (promo == null || notice == null || notice.isEmpty) return;
    promo.clearNotice();
    _snack(notice);
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.salesHold?.removeListener(_onStoreChanged);
    widget.promotions?.removeListener(_onPromotionsChanged);
    widget.promotions?.deactivate();
    widget.catalogStore?.removeListener(_onStoreChanged);
    widget.cashbackRate?.removeListener(_onStoreChanged);
    final store = _store;
    if (store != null) {
      store.removeListener(_onStoreChanged);
      if (_ownsStore) store.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    // Store hali qurilmagan (prefs kutilyapti) — foydalanuvchi uchun bu ham
    // yuklanish.
    final Widget body = store == null
        ? const EshopLoader()
        : store.isEmpty
            ? const _EmptyCart()
            : _lines(store);
    final header = widget.header;
    return EshopScaffold(
      appBar: eshopAppBar(context,
          title: widget.title ?? tr(context, 'home_card'), centerTitle: true),
      body: header == null
          ? body
          : Column(children: [header, Expanded(child: body)]),
      // Bo'sh savatda summalar paneli ko'rsatilmaydi: yig'ish uchun narsa yo'q.
      bottomNavigationBar: store == null || store.isEmpty
          ? null
          : _TotalsBar(
              cashback: _cashback(store),
              cashbackRate: widget.cashbackRate,
              lineCount: store.lineCount,
              total: store.total,
              currencyId: store.currencyId,
              promotions: widget.promotions,
              onCheckout: widget.onCheckout == null ||
                      (widget.salesHold?.onHold ?? false)
                  ? null
                  : () => widget.onCheckout!(context),
            ),
    );
  }

  Widget _lines(CartStore store) {
    final lines = store.lines;
    // Banner ro'yxatning birinchi elementi — qatorlar bilan birga suriladi.
    final banner = widget.salesHold?.onHold ?? false;
    final promo = widget.promotions;
    final cashback = _cashback(store);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: lines.length + (banner ? 1 : 0) + (promo == null ? 0 : 1),
      itemBuilder: (context, index) {
        if (banner) {
          if (index == 0) return SalesHoldBanner(store: widget.salesHold);
          index -= 1;
        }
        // Panel qatorlar ostida (spec §10).
        if (index == lines.length) return _panel(store, promo!);
        final line = lines[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _LineRow(
            // Kalit mahsulot+birlikdan: qator o'chganda Flutter qolgan
            // qatorlarning holatini (kiritilayotgan miqdorni) aralashtirib
            // yubormasligi kerak.
            key: ValueKey(
                'cart-row-${line.productId}-${line.uomId}${line.isGift ? '-gift-${line.promoId}' : ''}'),
            line: line,
            step: stepForLine(line),
            onQty: (qty) => _setQty(line, qty),
            onDelete: () => _delete(store, line),
            cashback: line.isGift
                ? null
                : cashback.lines[CashbackPreview.keyOf(line)],
            cashbackCurrencyId: cashback.currencyId,
          ),
        );
      },
    );
  }

  Widget _panel(CartStore store, PromotionCartController promo) {
    return EshopPromotionPanel(
      controller: promo,
      onPickGift: (due) {
        final promotions = widget.promotionsStore;
        if (promotions == null) return;
        showGiftPicker(
          context,
          due: due,
          promotions: promotions,
          cart: store,
        );
      },
    );
  }

  /// Miqdorni store'ga beradi. `true` — qabul qilindi.
  ///
  /// Qoidani buzgan miqdorni [CartStore.addOrUpdate] [ArgumentError] bilan rad
  /// etadi va xabari tayyor bo'ladi (masalan paketdagi kasr miqdor) — shuning
  /// uchun o'z matnimiz yozilmaydi, store'ning xabari ko'rsatiladi.
  Future<bool> _setQty(CartLine line, double qty) async {
    final store = _store;
    if (store == null) return false;
    try {
      await store.addOrUpdate(line.copyWith(qty: qty));
      return true;
    } on ArgumentError catch (error) {
      if (!mounted) return false;
      _snack(error.message?.toString() ?? tr(context, 'gl_qty_rejected'));
      return false;
    }
  }

  /// Savat keshbegi (§22.17): bugungi katalog foizi, kurs ma'lum bo'lsa
  /// summasi bilan.
  ///
  /// Foiz qator bilan birga **saqlanmaydi**: unga bugungi kampaniya ulushi
  /// kiradi (§6.3), savat esa kunlab turadi. Katalog berilmagan yoki hali
  /// yuklanmagan, yoki mahsulot katalogdan chiqib ketgan bo'lsa — qator
  /// keshbeksiz: eskirgan yoki taxminiy son ko'rsatilmaydi.
  ///
  /// Aksiya chegirmasi bor bo'lsa (`evaluate.discountAmount > 0`) keshbek
  /// chegirmadan keyingi summadan hisoblanadi, chegirma esa qatorlarga
  /// bo'linmay keladi — summa o'ylab topilmaydi, faqat foiz (aksiyalar Q5).
  CashbackPreview _cashback(CartStore store) {
    final items = widget.catalogStore?.snapshot?.items ?? const <Product>[];
    if (items.isEmpty) return CashbackPreview.none;
    final byId = {for (final p in items) p.id: p};
    final discount = widget.promotions?.result?.discountAmount ?? 0;
    return CashbackPreview.build(
      lines: store.lines,
      productOf: (id) => byId[id],
      rate: widget.cashbackRate?.value,
      allowAmounts: !(discount > 0),
    );
  }

  /// Qatorni o'chiradi.
  ///
  /// Tasdiq faqat **oxirgi** qatorda so'raladi: savatni butunlay bo'shatib
  /// qo'yish qaytarib bo'lmaydigandek ko'rinadi. Qolgan hollarda darhol
  /// o'chadi va "Qaytarish" taklif qilinadi — har o'chirishga dialog chiqarish
  /// savatni tahrirlashni og'irlashtiradi.
  Future<void> _delete(CartStore store, CartLine line) async {
    if (store.lineCount == 1) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr(context, 'cart_clear_title')),
          content: Text(
            trp(context, 'cart_last_line', {'name': line.name}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr(context, 'gl_cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(tr(context, 'gl_delete')),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await store.remove(
        line.productId,
        line.uomId,
        promoRole: line.promoRole,
        promoId: line.promoId,
      );
      return;
    }

    await store.remove(
      line.productId,
      line.uomId,
      promoRole: line.promoRole,
      promoId: line.promoId,
    );
    if (!mounted) return;
    _snack(
      trp(context, 'cart_line_removed', {'name': line.name}),
      action: SnackBarAction(
        label: tr(context, 'gl_undo'),
        // Qator oxiriga qaytadi (store qatorlarni qo'shilish tartibida
        // saqlaydi) — miqdor va narx snapshot'i o'zgarmaydi.
        onPressed: () => store.addOrUpdate(line),
      ),
    );
  }

  void _snack(String message, {SnackBarAction? action}) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message), action: action));
  }
}

/// Stepperning qadami.
///
/// API da «o'lchanadigan mahsulot» flagi **yo'q** — legacy `coeff == 1000`
/// ning o'rnini bosadigan maydon kelmaydi (Q42, N13). Kelishilgan o'rinbosar:
/// paket birligida qadam `1` (unda miqdor baribir butun bo'lishi shart), baza
/// birligida esa qadam birlik **nomidan** tanlanadi — og'irlik/uzunlik
/// (`кг`, `kg`, `м`, `m`) bo'lsa `0.001`, aks holda `1`.
double stepForLine(CartLine line) {
  if (line.isWholeUnit) return 1;
  return _fractionalUoms.contains(line.uomName.trim().toLowerCase())
      ? 0.001
      : 1;
}

const Set<String> _fractionalUoms = {'кг', 'kg', 'м', 'm'};

class _EmptyCart extends StatelessWidget {
  const _EmptyCart();

  @override
  Widget build(BuildContext context) {
    // Eski savat ekranidagidek: bo'sh holat ham shisha kartaning ichida.
    return Center(
      child: GlassCard(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.shopping_cart_outlined,
              size: 56,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 16),
            Text(
              tr(context, 'cart_empty'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              tr(context, 'cart_empty_hint'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.grey.shade700,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Savatning bitta qatori: nom, birlik, narx, stepper, summa va o'chirish.
class _LineRow extends StatefulWidget {
  const _LineRow({
    super.key,
    required this.line,
    required this.step,
    required this.cashback,
    required this.cashbackCurrencyId,
    required this.onQty,
    required this.onDelete,
  });

  final CartLine line;
  final double step;

  /// Qatorning bugungi keshbegi: kurs ma'lum bo'lsa summa, bo'lmasa foiz.
  /// `null` — ko'rsatilmaydi (foiz yo'q yoki sovg'a qatori).
  final LinePreview? cashback;

  /// Keshbek valyutasi (summani yaxlitlash uchun: so'm butun).
  final String? cashbackCurrencyId;

  /// Yangi miqdorni store'ga beradi; `false` qaytsa miqdor rad etilgan va
  /// maydon qatordagi haqiqiy miqdorga qaytariladi.
  final Future<bool> Function(double qty) onQty;
  final VoidCallback onDelete;

  @override
  State<_LineRow> createState() => _LineRowState();
}

class _LineRowState extends State<_LineRow> {
  late final TextEditingController _qty;
  final FocusNode _focus = FocusNode();

  /// Allaqachon store'ga berilgan (yoki store'dan kelgan) matn: fokus yo'qolishi
  /// va `onSubmitted` birgalikda bitta kiritishni ikki marta yubormasligi
  /// uchun.
  ///
  /// `initState` da to'ldiriladi, `late` initializer bilan emas: kechiktirilgan
  /// initializer birinchi o'qishda — ya'ni allaqachon kiritilgan matn bilan —
  /// bajarilib, har bir kiritishni "o'zgarmagan" deb o'tkazib yuborardi.
  late String _applied;

  @override
  void initState() {
    super.initState();
    _applied = formatQty(widget.line.qty);
    _qty = TextEditingController(text: _applied);
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(_LineRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Miqdor store'da o'zgargan (+/−, yoki boshqa ekran) — maydon shuni
    // ko'rsatishi kerak.
    if (widget.line.qty != oldWidget.line.qty) _reset();
  }

  @override
  void dispose() {
    _focus.dispose();
    _qty.dispose();
    super.dispose();
  }

  void _reset() {
    _qty.text = formatQty(widget.line.qty);
    _applied = _qty.text;
  }

  /// Maydonga kiritilgan miqdorni qo'llaydi.
  ///
  /// Bo'sh yoki o'qilmaydigan matn **jimgina `0` ga aylanmaydi**: qator
  /// o'zgarmaydi va maydon oldingi miqdorga qaytadi (nolni store baribir rad
  /// etardi, lekin mijoz buni xato sifatida ko'rishi kerak emas — u shunchaki
  /// tahrirni tugatmagan).
  Future<void> _commit() async {
    final text = _qty.text.trim();
    if (text == _applied) return;
    // Vergul ham qabul qilinadi: raqam klaviaturasi ru/uz da vergul beradi.
    final parsed = double.tryParse(text.replaceAll(',', '.'));
    if (parsed == null) {
      _reset();
      return;
    }
    _applied = text;
    final accepted = await widget.onQty(parsed);
    if (!mounted || accepted) return;
    _reset();
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Eski savat ekranidagi tartib: chapda mahsulot surati, o'ngda
          // nomi va narxi.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Thumbnail(url: line.imageUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                    ),
                    const SizedBox(height: 4),
                    _unitAndPrice(context, line),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('cart-del-${line.productId}-${line.uomId}'),
                onPressed: widget.onDelete,
                visualDensity: VisualDensity.compact,
                tooltip: tr(context, 'gl_delete'),
                icon: Icon(Icons.delete_outline,
                    size: 20, color: Colors.red.shade400),
              ),
            ],
          ),
          if (line.exceedsStock) ...[
            const SizedBox(height: 8),
            _StockWarning(line: line),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              _stepper(context, line),
              const Spacer(),
              // Eski savatdagidek qator keshbegi yashil belgida: kurs ma'lum
              // bo'lsa summa (valyutasiz, jami panelda valyuta bor), bo'lmasa
              // foiz (§22.17 2-qism).
              if (!line.isGift && widget.cashback != null) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: Colors.green.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.card_giftcard,
                          size: 12, color: Colors.green.shade800),
                      const SizedBox(width: 4),
                      Text(
                        widget.cashback!.cashback == null
                            ? '${formatCashbackPercent(widget.cashback!.percent)}%'
                            : formatCashback(
                                widget.cashback!.cashback!.amount,
                                widget.cashbackCurrencyId,
                                withCode: false,
                              ),
                        key: ValueKey(
                            'cart-line-cashback-${line.productId}-${line.uomId}'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.green.shade800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
              ],
              // Qator summasi eski ekrandagidek to'q rangli belgida.
              if (line.isGift)
                const EshopFreeLabel()
              else
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Theme.of(context).primaryColor,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _withCurrency(_formatMoney(line.amount), line.currencyId),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Birlik nomi va narx.
  ///
  /// `unitPrice` — **baza birligining** narxi (§3), paket narxi emas. Shuning
  /// uchun paket qatorida paketdagi baza birliklar soni ham yoziladi: aks holda
  /// «narx × miqdor» qator summasiga to'g'ri kelmagandek ko'rinardi.
  Widget _unitAndPrice(BuildContext context, CartLine line) {
    final price = _withCurrency(_formatMoney(line.unitPrice), line.currencyId);
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Colors.grey.shade700,
        );
    return Wrap(
      spacing: 8,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        GlassSlot(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          borderRadius: 6,
          borderColor: Colors.white,
          child: Text(
            line.uomName,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: Colors.grey.shade800,
                ),
          ),
        ),
        if (!line.isGift) Text(price, style: style),
        if (!line.base)
          Text('1 ${line.uomName} = ${formatQty(line.factor)}', style: style),
      ],
    );
  }

  Widget _stepper(BuildContext context, CartLine line) {
    final step = widget.step;
    final next = _shifted(line.qty, step);
    final previous = _shifted(line.qty, -step);
    // Miqdor maydoni eski mahsulot ekranidagidek: oq `0.8`, radius 12,
    // `grey.shade300` chegara.
    return GlassSlot(
      opacity: 0.8,
      borderColor: Colors.grey.shade300,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _stepButton(
            key: ValueKey('cart-dec-${line.productId}-${line.uomId}'),
            icon: Icons.remove,
            tooltip: tr(context, 'gl_decrease'),
            // Noldan past miqdorni store rad etardi — tugma shunchaki
            // o'chiriladi, o'chirish uchun alohida tugma bor.
            onPressed: previous <= 0 ? null : () => widget.onQty(previous),
          ),
          SizedBox(
            width: 72,
            child: TextField(
              key: ValueKey('cart-qty-${line.productId}-${line.uomId}'),
              controller: _qty,
              focusNode: _focus,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.numberWithOptions(
                decimal: !line.isWholeUnit,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 10),
              ),
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
              onSubmitted: (_) => _commit(),
            ),
          ),
          _stepButton(
            key: ValueKey('cart-inc-${line.productId}-${line.uomId}'),
            icon: Icons.add,
            tooltip: tr(context, 'gl_increase'),
            onPressed: () => widget.onQty(next),
          ),
        ],
      ),
    );
  }

  Widget _stepButton({
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    return IconButton(
      key: key,
      onPressed: onPressed,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      icon: Icon(icon, size: 18),
    );
  }

  /// Miqdorni bir qadamga suradi va 3 kasrda yumaloqlaydi.
  ///
  /// Yumaloqlash tekshiruv emas, double gigienasi: `0.001` ni ketma-ket
  /// qo'shish `0.30000000000000004` kabi qiymat berib, maydonda ham,
  /// barmoq izida ham ko'rinib qolardi. Qoidani baribir [CartStore] tekshiradi.
  static double _shifted(double qty, double step) =>
      double.parse((qty + step).toStringAsFixed(3));
}

/// Qoldiqdan oshgan miqdor haqida ogohlantirish.
///
/// Faqat **ogohlantirish**: server qoldiqni tekshirmaydi va bunday buyurtmani
/// qabul qiladi, yetmasligini ofis hisob-faktura chiqarayotganda ko'radi
/// (Q117). Shuning uchun qator ham, "Buyurtma berish" tugmasi ham hech qachon
/// bloklanmaydi.
class _StockWarning extends StatelessWidget {
  const _StockWarning({required this.line});

  final CartLine line;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.amber.shade300),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded,
              size: 16, color: Colors.amber.shade900),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              // Qoldiq soni yozilmaydi (egasining qarori, 2026-10-24):
              // mijoz omborda nechta borligini bilmasligi kerak, faqat
              // so'ragani yetmasligini.
              tr(context, 'gl_stock_warning'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.amber.shade900,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pastdagi yopishib turuvchi panel: qator soni, summa va checkout tugmasi.
class _TotalsBar extends StatelessWidget {
  const _TotalsBar({
    required this.cashback,
    this.cashbackRate,
    required this.lineCount,
    required this.total,
    required this.currencyId,
    required this.onCheckout,
    this.promotions,
  });

  /// Aksiya hisobi; `null` — avvalgi ko'rinish.
  final PromotionCartController? promotions;

  /// Savat keshbegi; bo'sh bo'lsa qator chizilmaydi.
  final CashbackPreview cashback;

  /// Kampaniya nomi uchun («shundan Juma bonusi: …»).
  final CashbackRateStore? cashbackRate;

  /// Eski savatdagi «Keshbek N» (§22.17 2-qism): jami qatorlarning 2 xonali
  /// qiymatidan, kampaniya ulushi uning **ichida** (6-qism). Kurs noma'lum
  /// bo'lsa foiz (hamma qatorda bir xil bo'lsa); chiziq hech qachon.
  List<Widget> _cashbackRows(BuildContext context) {
    if (cashback.isEmpty) return const [];
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Colors.green.shade800,
          fontWeight: FontWeight.w600,
        );
    final total = cashback.total;
    if (total != null) {
      final bonus = cashback.bonus;
      return [
        Text(
          trp(context, 'cashback_amount',
              {'amount': formatCashback(total, cashback.currencyId)}),
          key: const ValueKey('cart-cashback'),
          style: style,
        ),
        if (bonus != null)
          Text(
            cashbackBonusText(
                context, bonus, cashback.currencyId, cashbackRate),
            key: const ValueKey('cart-cashback-bonus'),
            style: style?.copyWith(fontWeight: FontWeight.w500, fontSize: 11),
          ),
      ];
    }
    final percent = cashback.uniformPercent;
    if (percent == null) return const [];
    return [
      Text(
        trp(context, 'product_cashback_badge',
            {'percent': formatCashbackPercent(percent)}),
        key: const ValueKey('cart-cashback'),
        style: style,
      ),
    ];
  }

  final int lineCount;

  /// [CartStore.total] — **faqat ko'rsatish uchun**: yakuniy summalar buyurtma
  /// javobidan keladi va ilova serverga narx ham, summa ham yubormaydi (§7,
  /// §8.1).
  final double total;

  /// Savat valyutasi; aralash savatda `null` — bunda kod umuman yozilmaydi,
  /// bitta valyuta belgisini o'ylab topish noto'g'ri bo'lardi.
  final String? currencyId;
  final VoidCallback? onCheckout;

  /// Aksiya qatori: yorliq va summa (server hisobi, telefonda hisoblanmaydi).
  Widget _extraRow(BuildContext context, String label, double amount,
      String? currency, Color? color) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: color ?? Colors.grey.shade700,
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: style),
        const SizedBox(width: 6),
        Text(_withCurrency(_formatMoney(amount), currency),
            style: style?.copyWith(fontWeight: FontWeight.w600)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final promo = promotions;
    // Faqat joriy savatga tegishli hisob ko'rsatiladi (`isFresh`): eskirgan
    // yoki yiqilgan natijadagi summa ustiga "К оплате" yozilmaydi.
    final fresh =
        promo != null && promo.isFresh && promo.result?.totalAmount != null
            ? promo.result
            : null;
    final approximate =
        fresh == null && promo?.status == PromotionCartStatus.failed;
    // Panel ham devor qog'ozi ustida turadi: eski ekranlardagi oq `0.4`
    // pastki panel (`EshopBottomBar` o'zi `SafeArea` qo'yadi).
    return EshopBottomBar(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Eski savat ekranidagi tartib: ikonka, yorliq va summa
                // bitta qatorda.
                Row(
                  children: [
                    Icon(Icons.receipt_long_outlined,
                        size: 16, color: Colors.grey.shade700),
                    const SizedBox(width: 6),
                    Text(
                      // `gl_summa_ord` oxirida ikki nuqta bor
                      // ("Buyurtma summasi:"), bu yerda esa u ortiqcha.
                      fresh != null
                          ? tr(context, 'promo_to_pay')
                          : tr(context, 'cart_total_label'),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Colors.grey.shade700,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  fresh != null
                      ? _withCurrency(
                          _formatMoney(fresh.totalAmount!), fresh.currencyId)
                      : '${approximate ? '≈ ' : ''}'
                          '${_withCurrency(_formatMoney(total), currencyId)}',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).primaryColor,
                      ),
                ),
                if (fresh != null && (fresh.discountAmount ?? 0) > 0)
                  _extraRow(context, tr(context, 'promo_discount'),
                      fresh.discountAmount!, fresh.currencyId, null),
                if (fresh != null && fresh.benefit > 0)
                  _extraRow(context, tr(context, 'promo_benefit'),
                      fresh.benefit, fresh.currencyId, Colors.green.shade800),
                ..._cashbackRows(context),
                Text(
                  trp(context, 'cart_line_count', {'count': lineCount}),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey.shade600,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton(
            onPressed: onCheckout,
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              tr(context, 'cart_checkout'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Miqdorni ko'rsatish: butun son kasrsiz, kasr esa keraksiz nollarsiz
/// (`0.001` ham, `12` ham o'qiladigan ko'rinishda chiqishi kerak).
String formatQty(double qty) {
  if (qty == qty.roundToDouble()) return qty.toStringAsFixed(0);
  var text = qty.toStringAsFixed(3);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  return text;
}

String _withCurrency(String amount, String? currencyId) {
  final code = currencyLabel(currencyId);
  return code.isEmpty ? amount : '$amount $code';
}

final NumberFormat _wholeMoney = NumberFormat.decimalPattern('ru');
final NumberFormat _fractionalMoney = NumberFormat('#,##0.00', 'ru');

/// Katalogdagi bilan bir xil format: butun summa kasrsiz, kasrli summa ikki
/// xona bilan.
String _formatMoney(double value) => value == value.roundToDouble()
    ? _wholeMoney.format(value)
    : _fractionalMoney.format(value);

/// Savat qataridagi mahsulot surati — katalogdagi uya bilan bir xil.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final raw = url;
    return SizedBox(
      width: 72,
      height: 72,
      child: GlassSlot(
        borderColor: Colors.white,
        padding: const EdgeInsets.all(6),
        child: raw == null
            ? Icon(Icons.image_not_supported_outlined,
                size: 24, color: Colors.grey.shade400)
            : ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CachedNetworkImage(
                  imageUrl: _absoluteUrl(raw),
                  // Rasm `imageBuilder` ichida chiziladi: `fit` ni
                  // `CachedNetworkImage` ning o'ziga berib bo'lmaydi, u
                  // mahsulotning ustini va ostini kesib tashlaydi.
                  imageBuilder: (context, provider) => Image(
                    image: provider,
                    fit: BoxFit.contain,
                  ),
                  errorWidget: (context, _, __) => Icon(
                    Icons.image_not_supported_outlined,
                    size: 24,
                    color: Colors.grey.shade400,
                  ),
                ),
              ),
      ),
    );
  }

  /// Havola server-relative ham, absolute S3 ham bo'lishi mumkin.
  static String _absoluteUrl(String raw) {
    if (Uri.tryParse(raw)?.hasScheme ?? false) return raw;
    return raw.startsWith('/')
        ? '${ApiConfig.baseUrl}$raw'
        : '${ApiConfig.baseUrl}/$raw';
  }
}
