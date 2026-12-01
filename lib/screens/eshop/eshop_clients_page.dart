import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../api/catalog_api.dart';
import '../../api/customers_api.dart';
import '../../core/api_exception.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/mysettings.dart';
import '../../models/end_customer.dart';
import '../../models/end_customer_limit.dart';
import '../../models/product.dart';
import '../../models/retail_price.dart';
import 'eshop_theme.dart';
import '../../core/currency.dart';

/// Yangi `/eshop` backendining «Mijozlar» (oxirgi xaridorlar) ekrani — §20.
///
/// Diler o'z mijozlarining ro'yxatini yuritadi va ular uchun **chakana
/// narx** belgilaydi. Bu §20 ning 1- va 2-fazasi; boshqa hech narsa emas.
///
/// ## Vaqtinchalik kirish kodi bu yerda YO'Q — unutilgani uchun emas
///
/// Eski ekran (`lib/screens/home/profile_page/clients_page.dart`) har mijoz
/// uchun `POST /api-djolis/mijoz-qr` bilan 6 xonali kod chiqarardi: oxirgi
/// mijoz shu kod bilan **o'zining alohida ilovasiga** kirardi. O'sha ilova —
/// oxirgi xaridor ilovasi — **5-bosqich** (Q135) va hali qurilmagan:
/// `/eshop/end-customer/**` serverda mavjud emas, §20 esa faqat 1- va
/// 2-bosqichni qamraydi. Kod tugmasi qo'yilsa, u mavjud bo'lmagan endpointga
/// ketardi yoki mijoz kira olmaydigan ilova uchun kod berardi. Shuning uchun
/// bu faylda kod tugmasi, QR va nusxa olish oqimi **ataylab yo'q** — va
/// `EndCustomerInDTO` da parol maydoni ham yo'q (§21.3). 5-bosqich ishga
/// tushganda qo'shiladi, undan oldin emas.
///
/// ## Qidiruv va status filtri — faqat SERVER tomonida
///
/// §20.7 ro'yxat bilan birga qidiruv va status filtrini talab qiladi, va
/// ikkalasi ham `GET /eshop/end-customers` da bor (§20.3). Shuning uchun
/// ikkalasi ham **serverga** `search` / `status` bo'lib ketadi va har
/// o'zgarishda ro'yxat 0-sahifadan qayta o'qiladi.
///
/// **Lokal filtr hech qachon qurilmaydi.** Yuklangan sahifalar ustidan
/// filtrlash qidiruvga o'xshab, hali yuklanmagan mijozlarni jimgina
/// o'tkazib yuborardi: diler «Dilnoza» ni yozib «topilmadi» degan javob
/// olardi, holbuki mijoz serverda bor, shunchaki 3-sahifada
/// (`eshop_orders_page.dart` dagi bilan bir xil sabab).
///
/// ## O'chirish yo'q
///
/// §20.3: ilovada `DELETE` ham, anonimlashtirish ham yo'q. Faol/nofaol
/// qilish bor, o'chirish esa ERP xodimining ishi.
class EshopClientsPage extends StatefulWidget {
  const EshopClientsPage({super.key, this.api, this.catalogApi});

  /// Testlar o'z klientini beradi; `null` bo'lsa [Eshop.instance] ustida
  /// quriladi.
  final CustomersApi? api;

  /// Chakana narxlar ekrani uchun katalog.
  ///
  /// Nega bu yerda umuman katalog kerak: `GET /eshop/retail-prices` **faqat**
  /// `productIds` bilan ishlaydi — «hamma chakana narxlarim» degan
  /// sahifalanadigan chaqiruv API da **yo'q** (§20.4,
  /// `docs/ESHOP_API_CUSTOMERS.md` «Ochiq bo'shliqlar»). Narxlar shu sababli
  /// katalogdagi ko'rinadigan mahsulotlarning id'si bilan so'raladi, mahsulot
  /// nomi ham shu javobdan keladi (`ResolvedRetailPriceDTO` da nom yo'q).
  final CatalogApi? catalogApi;

  @override
  State<EshopClientsPage> createState() => _EshopClientsPageState();
}

class _EshopClientsPageState extends State<EshopClientsPage> {
  CustomersApi? _api;
  CatalogApi? _catalog;

  @override
  void initState() {
    super.initState();
    final injected = widget.api;
    if (injected != null) {
      _api = injected;
      _catalog = widget.catalogApi;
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
      _api = CustomersApi(eshop.client);
      // Ikkalasi ham bitta klient ustida: `eshop_runtime.dart` ning bosh
      // izohidagi sabab (bir sessiya — bitta klient).
      _catalog = widget.catalogApi ?? CatalogApi(eshop.client);
    });
  }

  @override
  Widget build(BuildContext context) {
    final api = _api;
    final catalog = _catalog;
    return EshopScaffold(
      appBar: eshopAppBar(
        context,
        title: tr(context, 'clients'),
        centerTitle: true,
        actions: [
          // Katalogsiz chakana narx ekranini ochib bo'lmaydi (yuqoridagi
          // izoh): tugma shuning uchun shartli.
          if (api != null && catalog != null)
            IconButton(
              key: const Key('clients-retail-prices'),
              tooltip: tr(context, 'clients_retail_prices'),
              icon: const Icon(Icons.sell_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EshopRetailPricesPage(
                    api: api,
                    catalog: catalog,
                  ),
                ),
              ),
            ),
        ],
      ),
      // Klient hali qurilmagan (Eshop.instance kutilyapti) — foydalanuvchi
      // uchun bu ham yuklanish.
      body: api == null ? const EshopLoader() : _ClientsList(api: api),
    );
  }
}

/// Mijozlar ro'yxati: o'z sahifalanishi, o'z xatosi, o'z yangilanishi.
class _ClientsList extends StatefulWidget {
  const _ClientsList({required this.api});

  final CustomersApi api;

  @override
  State<_ClientsList> createState() => _ClientsListState();
}

class _ClientsListState extends State<_ClientsList> {
  /// §20.3 ning default'i bilan bir xil (server chegarasi `size ≤ 500`).
  static const int _pageSize = 20;

  final List<EndCustomer> _customers = <EndCustomer>[];

  /// Keyingi so'raladigan sahifa raqami.
  int _nextPage = 0;

  /// Oxirgi sahifa to'liq keldimi — «yana bor» shu bo'yicha aniqlanadi:
  /// [CustomersApi.list] faqat qatorlarni beradi, `totalElements` ni emas.
  bool _hasMore = true;

  bool _loading = false;

  /// Hech bo'lmasa bitta muvaffaqiyatli javob keldimi: xato butun ekranni
  /// egallaydimi yoki banner bo'lib chiqadimi — shunga bog'liq.
  bool _loadedOnce = false;

  ApiException? _error;

  /// `GET /eshop/end-customers/limit` (N6). `null` — hali kelmagan yoki
  /// yiqilgan (deploydan oldingi server): hisoblagich chizilmaydi, qo'shish
  /// ochiq qoladi va qarorni server beradi (`409 END_CUSTOMER_LIMIT_REACHED`).
  EndCustomerLimit? _limit;

  /// Foydalanuvchi yopgan xato. Obyektning o'zi eslanadi, bayroq emas:
  /// keyingi yangilash yangi xato bersa, banner qaytib chiqishi kerak.
  ApiException? _dismissedError;

  /// Optimistik faol/nofaol holat: `id` → ekranda ko'rsatiladigan qiymat.
  ///
  /// Nega modelning nusxasi emas: [CustomersApi.activate] va
  /// [CustomersApi.deactivate] `void` qaytaradi — yangilangan qator ataylab
  /// o'qilmaydi. Shu kichik xarita bilan qator **darhol** o'zgaradi, chaqiruv
  /// yiqilsa esa yozuv olib tashlanadi va qator modeldagi haqiqiy holatiga
  /// qaytadi: ekranda hech qachon yolg'on holat qolmaydi.
  final Map<int, bool> _activeOverride = <int, bool>{};

  /// Hozir faol/nofaol qilinayotgan qatorlar — takroriy bosishni to'xtatadi.
  final Set<int> _busy = <int>{};

  final TextEditingController _search = TextEditingController();

  /// Serverga yuborilgan qidiruv matni. Maydondagi matndan **ajratilgan**:
  /// har harfda so'rov yuborilmaydi, qidiruv tasdiqlanganda (yoki tozalanganda)
  /// yuboriladi.
  String _appliedSearch = '';

  /// `null` — hamma statuslar. Qolgan qiymatlar [EndCustomer.statuses] dan;
  /// [CustomersApi.list] noma'lum qiymatni `ArgumentError` bilan rad etadi,
  /// shuning uchun ular faqat shu konstantalardan olinadi.
  String? _status;

  /// Filtr yoki qidiruv yoqilgan — bo'sh ro'yxatning matni shunga qarab
  /// o'zgaradi («mijoz yo'q» va «mos mijoz topilmadi» bir narsa emas).
  bool get _filtered => _appliedSearch.isNotEmpty || _status != null;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // Ekran ochilishida majburiy yangilash: mijozni ERP xodimi ham qo'shishi
    // mumkin (`source: "STAFF"`, §20.3), ya'ni ro'yxat ilovadan tashqarida
    // o'zgaradi va keshga ishonib bo'lmaydi.
    _reload();
  }

  bool _isActive(EndCustomer c) => _activeOverride[c.id] ?? c.isActive;

  /// Ro'yxat bilan birga limit ham qayta o'qiladi: mijoz qo'shilgan,
  /// faollashtirilgan yoki xodim ERP da o'zgartirgan bo'lishi mumkin.
  Future<void> _reload() {
    unawaited(_loadLimit());
    return _fetch(replace: true);
  }

  Future<void> _loadLimit() async {
    EndCustomerLimit? limit;
    try {
      limit = await widget.api.limit();
    } catch (_) {
      // Jimgina: hisoblagich faqat ishora, ekranning asosiy ishi ro'yxat.
      limit = null;
    }
    if (mounted) setState(() => _limit = limit);
  }

  Future<void> _fetch({required bool replace}) async {
    if (_loading) return;
    final page = replace ? 0 : _nextPage;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final batch = await widget.api.list(
        page: page,
        size: _pageSize,
        status: _status,
        search: _appliedSearch.isEmpty ? null : _appliedSearch,
      );
      if (!mounted) return;
      setState(() {
        if (replace) {
          _customers.clear();
          // Serverdan yangi holat keldi — optimistik ustma-ustliklar
          // keraksiz va eskirgan bo'lishi mumkin.
          _activeOverride.clear();
        }
        // Server eng yangisini birinchi qaytaradi va boshqa `sort` yo'q
        // (§20.3) — ro'yxat qayta saralanmaydi.
        _customers.addAll(batch);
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

  /// Qo'shish / tahrirlash formasi — **alohida route** ([EshopClientFormPage]).
  Future<void> _openForm({EndCustomer? customer}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EshopClientFormPage(api: widget.api, customer: customer),
      ),
    );
    if (saved == true && mounted) await _reload();
  }

  /// «3 / 5» va limit to'lganda sababi. Cheklov yo'q (`limit: null`) yoki
  /// javob kelmagan bo'lsa chizilmaydi.
  Widget _limitLine() {
    final limit = _limit;
    final max = limit?.limit;
    if (limit == null || max == null) return const SizedBox.shrink();
    final style = Theme.of(context).textTheme.bodySmall;
    return Padding(
      key: const Key('clients-limit'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              trp(context, 'clients_limit_counter', {
                'used': '${limit.used}',
                'limit': '$max',
              }),
              style: style,
            ),
            if (limit.isFull)
              Text(
                tr(context, 'clients_limit_full'),
                style: style?.copyWith(color: Colors.red.shade700),
              ),
          ],
        ),
      ),
    );
  }

  /// Faol / nofaol qilish: tasdiq, keyin optimistik yangilash.
  Future<void> _toggleActive(EndCustomer customer) async {
    final id = customer.id;
    if (_busy.contains(id)) return;
    final wasActive = _isActive(customer);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(
          ctx,
          wasActive ? 'clients_deactivate_title' : 'clients_activate_title',
        )),
        content: Text(
          trp(
            ctx,
            wasActive ? 'clients_deactivate_text' : 'clients_activate_text',
            {'name': customer.name},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr(ctx, 'gl_cancel')),
          ),
          TextButton(
            key: const Key('clients-toggle-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr(ctx, wasActive ? 'clients_deactivate' : 'clients_activate')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    // Optimistik: qator darhol yangi holatga o'tadi.
    setState(() {
      _activeOverride[id] = !wasActive;
      _busy.add(id);
    });

    final messenger = ScaffoldMessenger.of(context);
    try {
      if (wasActive) {
        await widget.api.deactivate(id);
      } else {
        await widget.api.activate(id);
      }
      if (!mounted) return;
      setState(() => _busy.remove(id));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        // Qaytarish: yozuv olib tashlansa, qator modeldagi haqiqiy holatiga
        // qaytadi.
        _activeOverride.remove(id);
        _busy.remove(id);
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(endCustomerErrorText(context, e)),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;

    if (!_loadedOnce) {
      if (error != null) {
        // Funksiya kompaniyada o'chirilgan (§20.2) — qayta urinish buni
        // hech qachon o'zgartirmaydi, shuning uchun tugma ham yo'q.
        if (isEndCustomerDisabled(error)) {
          return _DeadEndState(
            icon: Icons.person_off_outlined,
            title: tr(context, 'clients_disabled_title'),
            text: tr(context, 'clients_disabled_text'),
          );
        }
        return _FullScreenError(error: error, onRetry: _reload);
      }
      return const EshopLoader();
    }

    return Scaffold(
      // Bu `Scaffold` faqat suzuvchi tugma uchun: fon tepadagi
      // [EshopScaffold] ning devor qog'ozi bo'lib qolishi kerak.
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          // Ro'yxat turganda xato uni o'chirmaydi: eskirgan ma'lumot ham
          // bo'sh ekrandan foydaliroq.
          if (error != null && error != _dismissedError)
            _StaleBanner(
              message: endCustomerErrorText(context, error),
              onDismiss: () => setState(() => _dismissedError = error),
            ),
          _filterBar(),
          _limitLine(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _reload,
              child: _customers.isEmpty
                  ? _EmptyClients(filtered: _filtered)
                  : _list(),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('clients-add'),
        // Limit to'lsa yopiladi (N6); sababi ro'yxat tepasida yozilgan.
        onPressed: (_limit?.isFull ?? false) ? null : () => _openForm(),
        backgroundColor:
            (_limit?.isFull ?? false) ? Colors.grey.shade400 : null,
        icon: const Icon(Icons.person_add_alt_1),
        label: Text(tr(context, 'gl_add')),
      ),
    );
  }

  /// Qidiruv maydoni va status chiplari. Ikkalasi ham **serverga** ketadi
  /// (§20.3) — lokal filtr yo'q.
  ///
  /// Chip yorliqlari ko'plikda («Faollar», «Nofaollar»): qatordagi holat
  /// belgisi bilan bir xil so'z bo'lsa, ekranda ikkita «Faol» turardi va
  /// qaysi biri filtr, qaysi biri holat ekani bilinmasdi.
  Widget _filterBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('clients-search'),
            controller: _search,
            textInputAction: TextInputAction.search,
            // Har harfda so'rov yuborilmaydi: qidiruv tasdiqlanganda
            // yuboriladi (serverda debounce yo'q va ro'yxat har harfda
            // sakrab turardi).
            onSubmitted: _applySearch,
            // Faqat tozalash tugmasi paydo bo'lishi uchun: so'rov
            // yuborilmaydi.
            onChanged: (_) => setState(() {}),
            decoration: eshopInputDecoration(
              context,
              // Qidiruv maydoni ichida ikonka bor, shuning uchun eski
              // forma maydonining keng ichki bo'shlig'i bu yerda ortiqcha.
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              hintText: tr(context, 'clients_search_hint'),
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      key: const Key('clients-search-clear'),
                      tooltip: tr(context, 'gl_clear'),
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _search.clear();
                        _applySearch('');
                      },
                    ),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _statusChip(label: tr(context, 'gl_all'), value: null),
                const SizedBox(width: 8),
                _statusChip(
                  label: tr(context, 'clients_status_active'),
                  value: EndCustomer.statusActive,
                ),
                const SizedBox(width: 8),
                _statusChip(
                  label: tr(context, 'clients_status_inactive'),
                  value: EndCustomer.statusInactive,
                ),
                const SizedBox(width: 8),
                _statusChip(
                  label: tr(context, 'clients_status_anonymized'),
                  value: EndCustomer.statusAnonymized,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusChip({required String label, required String? value}) {
    return FilterChip(
      key: Key('clients-status-${value ?? 'all'}'),
      label: Text(label),
      selected: _status == value,
      onSelected: (_) {
        if (_status == value) return;
        setState(() => _status = value);
        _reload();
      },
    );
  }

  void _applySearch(String value) {
    final trimmed = value.trim();
    if (trimmed == _appliedSearch) return;
    setState(() => _appliedSearch = trimmed);
    _reload();
  }

  Widget _list() {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: _customers.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _customers.length) return _loadMore();
        final customer = _customers[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _ClientCard(
            customer: customer,
            active: _isActive(customer),
            busy: _busy.contains(customer.id),
            onEdit: () => _openForm(customer: customer),
            onToggleActive: () => _toggleActive(customer),
          ),
        );
      },
    );
  }

  Widget _loadMore() {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Center(
        child: _loading
            ? const EshopLoader(size: 28)
            : OutlinedButton.icon(
                key: const Key('clients-load-more'),
                onPressed: () => _fetch(replace: false),
                icon: const Icon(Icons.expand_more, size: 18),
                label: Text(tr(context, 'gl_load_more')),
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

/// Ro'yxatdagi bitta mijoz: ism, telefon va faol/nofaol belgisi.
///
/// Eski ekrandagi joylashuv saqlangan (ism tepada, o'ngda belgi, pastida
/// telefon) — dilerlar shu ko'rinishni biladi.
class _ClientCard extends StatelessWidget {
  const _ClientCard({
    required this.customer,
    required this.active,
    required this.busy,
    required this.onEdit,
    required this.onToggleActive,
  });

  final EndCustomer customer;
  final bool active;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onToggleActive;

  @override
  Widget build(BuildContext context) {
    // Anonimlashtirilgan qator o'zgartirilmaydi (§20.3; tahrir ham,
    // aktivlashtirish ham `409 END_CUSTOMER_ANONYMIZED` beradi) — tugmani
    // ko'rsatib, dilerni ishlamaydigan amalga olib borishdan ko'ra uni
    // umuman chizmaslik aniqroq.
    final editable = customer.isEditable;

    return GlassCard(
      padding: const EdgeInsets.all(12),
      onTap: editable ? onEdit : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  customer.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style:
                      Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                ),
              ),
              const SizedBox(width: 8),
              _StatusChip(customer: customer, active: active),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.phone_outlined,
                  size: 14, color: Colors.grey.shade600),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  formatEndCustomerPhone(customer.phone),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.grey.shade800,
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ),
            ],
          ),
          if (editable) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  key: Key('client-edit-${customer.id}'),
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: Text(tr(context, 'edit')),
                ),
                const SizedBox(width: 4),
                TextButton.icon(
                  key: Key('client-toggle-${customer.id}'),
                  onPressed: busy ? null : onToggleActive,
                  icon: Icon(
                    active
                        ? Icons.person_off_outlined
                        : Icons.person_outline,
                    size: 16,
                  ),
                  label: Text(tr(context, active ? 'clients_deactivate' : 'clients_activate')),
                  style: TextButton.styleFrom(
                    foregroundColor: active
                        ? Colors.red.shade700
                        : Colors.green.shade700,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Faol / nofaol / anonimlashtirilgan belgisi.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.customer, required this.active});

  final EndCustomer customer;

  /// Optimistik qiymat — [EndCustomer.isActive] ning o'zi emas (ro'yxat
  /// chaqiruv javobini kutmaydi).
  final bool active;

  @override
  Widget build(BuildContext context) {
    final anonymized = customer.isAnonymized;
    final label = tr(
      context,
      anonymized
          ? 'clients_anonymous'
          : active
              ? 'clients_active'
              : 'clients_inactive',
    );
    final color = anonymized
        ? Colors.grey
        : active
            ? Colors.green
            : Colors.orange;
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

/// Mijoz qo'shish / tahrirlash — **alohida route**, dialog emas.
///
/// Nega dialog emas: §20.3 formasida sakkizta maydon bor (ism, telefon,
/// email, manzil, ikkita koordinata, izoh va rozilik belgisi) va ular
/// telefon ekranining balandligidan oshadi. Dialog ichida bu o'zining ichki
/// scroll'i bilan klaviatura ostida qisilib qolardi, saqlash tugmasi esa
/// ko'rinmay ketardi. Eng muhimi — **`PUT` to'liq almashtirish** (§20.3):
/// forma har bir maydonini yuborishi shart, ya'ni «ikki maydonli tezkor
/// dialog» bu endpointga mos kelmaydi, u ko'rinmagan maydonlarni jimgina
/// tozalab tashlardi.
///
/// Alohida sahifada o'z yuklanish holati va o'z server xatosi bor —
/// ro'yxatning holatlariga umuman tegmaydi (`EshopOrderDetailPage` bilan
/// bir xil sabab).
class EshopClientFormPage extends StatefulWidget {
  const EshopClientFormPage({super.key, required this.api, this.customer});

  final CustomersApi api;

  /// `null` — yangi mijoz; aks holda tahrirlanayotgan qator.
  final EndCustomer? customer;

  @override
  State<EshopClientFormPage> createState() => _EshopClientFormPageState();
}

class _EshopClientFormPageState extends State<EshopClientFormPage> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _phone;

  /// `409 PHONE_FORMAT_MISMATCH` matni — **telefon maydoni ostida**
  /// ko'rsatiladi, formaning tepasidagi umumiy blokda emas (§20.6).
  ///
  /// Foydalanuvchi raqamni o'zgartirishi bilan tozalanadi: eski xato yangi
  /// qiymatga tegishli emas.
  String? _phoneServerError;
  late final TextEditingController _email;
  late final TextEditingController _address;
  late final TextEditingController _latitude;
  late final TextEditingController _longitude;
  late final TextEditingController _notes;

  /// Rozilik belgisi. Berilgan rozilikni ilova **bekor qila olmaydi**: §20.3
  /// bo'yicha `consentAt: null` saqlangan qiymatni qoldiradi va tozalash
  /// uchun hech qanday yo'l yo'q. Shuning uchun rozilik bor qatorda belgi
  /// o'rniga sana ko'rsatiladi.
  bool _consent = false;

  bool _saving = false;
  ApiException? _error;

  bool get _isEdit => widget.customer != null;

  /// Rozilik allaqachon serverda saqlangan.
  bool get _hasStoredConsent => widget.customer?.consentAt != null;

  @override
  void initState() {
    super.initState();
    final c = widget.customer;
    _name = TextEditingController(text: c?.name ?? '');
    // Telefon formatlangan holda ko'rsatiladi (§20.3) — server baribir
    // raqamlarni o'zi ajratib oladi, ya'ni ko'rinish bilan yuborilishi
    // mumkin.
    _phone = TextEditingController(
      // Yangi mijozda mamlakat kodi oldindan turadi (§20.3, 2026-11-11):
      // server endi 9 xonali raqamga `998` qo'shmaydi va shablon bo'lsa uni
      // rad etadi.
      text: c == null ? _defaultCountryCode : formatEndCustomerPhone(c.phone),
    );
    _email = TextEditingController(text: c?.email ?? '');
    _address = TextEditingController(text: c?.address ?? '');
    _latitude = TextEditingController(text: _coordText(c?.latitude));
    _longitude = TextEditingController(text: _coordText(c?.longitude));
    _notes = TextEditingController(text: c?.notes ?? '');
  }

  static String _coordText(double? value) => value == null ? '' : '$value';

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _address.dispose();
    _latitude.dispose();
    _longitude.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// Formadan serverga ketadigan tana.
  ///
  /// **`PUT` to'liq almashtirish** (§20.3): forma har bir maydonini yuboradi,
  /// bo'sh maydon `null` bo'lib ketadi va serverda tozalanadi — bu ataylab
  /// shunday, aks holda foydalanuvchi o'chirgan email saqlanib qolardi.
  ///
  /// Ikkita istisno (§20.3):
  /// - `attributes` — erkin biznes maydonlari; bu formada ular tahrir
  ///   **qilinmaydi** (sxemasi hujjatda yo'q va ularda tibbiy ma'lumot
  ///   bo'lishi taqiqlangan), shuning uchun `null` ketadi va serverdagi
  ///   xarita o'z holicha qoladi;
  /// - `consentAt` — `null` saqlangan vaqtni qoldiradi; yangi belgilangan
  ///   rozilik esa **belgilangan payt** bilan yuboriladi.
  Map<String, Object?> _body() {
    return <String, Object?>{
      'name': _name.text.trim(),
      'phone': _trimmedOrNull(_phone),
      'email': _trimmedOrNull(_email),
      'address': _trimmedOrNull(_address),
      'latitude': _parsedCoord(_latitude),
      'longitude': _parsedCoord(_longitude),
      'attributes': null,
      'consentAt':
          _hasStoredConsent || !_consent ? null : _isoLocal(DateTime.now()),
      'notes': _trimmedOrNull(_notes),
    };
  }

  static String? _trimmedOrNull(TextEditingController c) {
    final text = c.text.trim();
    return text.isEmpty ? null : text;
  }

  /// Koordinata: `NaN` / `Infinity` **son emas** deb qaraladi —
  /// [CustomersApi] ularni `ArgumentError` bilan rad etadi, foydalanuvchi esa
  /// buning o'rniga oddiy forma xatosini ko'rishi kerak.
  static double? _parsedCoord(TextEditingController c) {
    final value = double.tryParse(c.text.trim().replaceAll(',', '.'));
    if (value == null || !value.isFinite) return null;
    return value;
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    final navigator = Navigator.of(context);
    try {
      final body = _body();
      final existing = widget.customer;
      if (existing == null) {
        await widget.api.create(body);
      } else {
        await widget.api.update(existing.id, body);
      }
      if (!mounted) return;
      // Ro'yxat `true` ni ko'rib o'zini qayta o'qiydi.
      navigator.pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        // Telefon shabloniga mos kelmadi: xato aynan o'sha maydonga
        // tegishli, shuning uchun formaning tepasida emas, maydon ostida
        // ko'rsatiladi va terilgan qiymatlar joyida qoladi (§20.6).
        if (e.businessRule == 'PHONE_FORMAT_MISMATCH') {
          _error = null;
          _phoneServerError = _phoneFormatText(e);
        } else {
          _error = e;
        }
      });
      if (_phoneServerError != null) _formKey.currentState?.validate();
    }
  }

  /// Serverning tayyor matni; bo'lmasa — `example` dan quriladi.
  String _phoneFormatText(ApiException e) {
    final message = e.message.trim();
    final example = e.extra['example'];
    if (example is String && example.trim().isNotEmpty) {
      // Namuna ko'rsatilgani matndan foydaliroq: mijoz nima yozishini
      // ko'z bilan ko'radi.
      return trp(context, 'clients_phone_format', {'example': example.trim()});
    }
    return message.isEmpty ? tr(context, 'clients_phone_country_code') : message;
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return EshopScaffold(
      appBar: eshopAppBar(
        context,
        title: tr(context, _isEdit ? 'clients_edit_title' : 'clients_new_title'),
        centerTitle: true,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            // Server xatosi formaning tepasida turadi: `400` matni aynan
            // qaysi maydon noto'g'ri ekanini serverning o'z tilida aytadi va
            // uni qayta yozish shart emas (§20.6).
            if (error != null)
              _FormError(message: endCustomerErrorText(context, error)),
            _field(
              fieldKey: const Key('client-form-name'),
              controller: _name,
              label: '${tr(context, 'clients_name')} *',
              maxLength: CustomersApi.maxNameLength,
              textCapitalization: TextCapitalization.words,
              // §20.3: ism har doim majburiy.
              validator: (value) =>
                  (value ?? '').trim().isEmpty
                      ? tr(context, 'clients_name_required')
                      : null,
            ),
            _field(
              fieldKey: const Key('client-form-phone'),
              controller: _phone,
              label: '${tr(context, 'profile_phone')} *',
              maxLength: CustomersApi.maxPhoneLength,
              keyboardType: TextInputType.phone,
              inputFormatters: const [UzPhoneInputFormatter()],
              // Terilayotganda qayta tekshiriladi: serverning xatosi
              // tozalangach u darhol yo'qolishi kerak, `validate()` ni
              // kutib turmasdan.
              autovalidateMode: AutovalidateMode.onUserInteraction,
              // Raqam o'zgarsa serverning eski xatosi ma'nosini yo'qotadi.
              onChanged: (_) {
                if (_phoneServerError != null) {
                  setState(() => _phoneServerError = null);
                }
              },
              validator: _validatePhone,
            ),
            // Email majburiy bo'lishi **mumkin** (`endCustomerRequiredFields`),
            // lekin ilova bu sozlamani o'qiy olmaydi (§20.3) — shuning uchun
            // u bu yerda talab qilinmaydi va serverning `400` matni
            // ko'rsatiladi. Format ham lokal tekshirilmaydi: serverning
            // qoidasi hujjatda yozilmagan.
            _field(
              fieldKey: const Key('client-form-email'),
              controller: _email,
              label: tr(context, 'clients_email'),
              maxLength: CustomersApi.maxEmailLength,
              keyboardType: TextInputType.emailAddress,
            ),
            _field(
              fieldKey: const Key('client-form-address'),
              controller: _address,
              label: tr(context, 'profile_address'),
              maxLength: CustomersApi.maxAddressLength,
              maxLines: 2,
            ),
            // Xarita belgisi: §20.3 «Offer a map pin». Ilovaning `/eshop`
            // ekranlarida xarita paketi yo'q va uni faqat shu forma uchun
            // ulash — ruxsatlar, API kaliti va platforma sozlamalari bilan —
            // §20 talab qilmagan ish bo'lardi. Shuning uchun koordinatalar
            // ikkita son maydoni; serverga ketadigan ma'lumot aynan bir xil.
            Row(
              children: [
                Expanded(
                  child: _field(
                    fieldKey: const Key('client-form-latitude'),
                    controller: _latitude,
                    label: tr(context, 'clients_latitude'),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    validator: (_) => _validateCoords(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _field(
                    fieldKey: const Key('client-form-longitude'),
                    controller: _longitude,
                    label: tr(context, 'clients_longitude'),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    validator: (_) => _validateCoords(),
                  ),
                ),
              ],
            ),
            _field(
              fieldKey: const Key('client-form-notes'),
              controller: _notes,
              label: tr(context, 'gl_note'),
              maxLength: CustomersApi.maxNotesLength,
              maxLines: 3,
            ),
            const SizedBox(height: 8),
            _consentTile(),
            const SizedBox(height: 20),
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                key: const Key('client-form-save'),
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check, size: 18),
                label: Text(tr(context, _saving ? 'gl_saving' : 'profile_save')),
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            // Parol maydoni va vaqtinchalik kirish kodi tugmasi bu yerda ham
            // yo'q — sababi faylning bosh izohida (5-bosqich, Q135, §21.3).
          ],
        ),
      ),
    );
  }

  Widget _consentTile() {
    if (_hasStoredConsent) {
      return GlassCard(
        padding: const EdgeInsets.all(12),
        // Eski dizaynda tasdiqlangan rozilik yashil yuzada edi.
        tint: Colors.green,
        child: GlassCardTitle(
          icon: Icons.verified_user_outlined,
          title: trp(context, 'clients_consent_given', {
            'date': _dayFormat.format(widget.customer!.consentAt!),
          }),
          color: Colors.green.shade900,
        ),
      );
    }
    // Rozilik **lokal majburiy emas**: §20.3 faqat `name` va `phone` ni
    // mahalliy tekshirishni buyuradi, qolganini server aytadi.
    return CheckboxListTile(
      key: const Key('client-form-consent'),
      value: _consent,
      onChanged: (value) => setState(() => _consent = value ?? false),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
      title: Text(tr(context, 'clients_consent_label')),
      subtitle: Text(
        tr(context, 'clients_consent_hint'),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Colors.grey.shade700,
            ),
      ),
    );
  }

  Widget _field({
    required Key fieldKey,
    required TextEditingController controller,
    required String label,
    int? maxLength,
    int maxLines = 1,
    TextInputType? keyboardType,
    TextCapitalization textCapitalization = TextCapitalization.none,
    List<TextInputFormatter>? inputFormatters,
    void Function(String)? onChanged,
    AutovalidateMode? autovalidateMode,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: TextFormField(
        key: fieldKey,
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        onChanged: onChanged,
        textCapitalization: textCapitalization,
        autovalidateMode: autovalidateMode,
        validator: validator,
        // §20.3 dagi uzunlik chegaralari, [CustomersApi] ning
        // konstantalaridan: uzun matn kiritib bo'lmaydi, ya'ni foydalanuvchi
        // `400` ni (va `ArgumentError` ni) kutib o'tirmaydi.
        //
        // Maydonning o'z formatlovchisi **oldin** ishlaydi, uzunlik
        // chegarasi esa oxirida — aks holda chegara formatlashdan keyingi
        // bo'shliqlarni hisobga olmay qolardi.
        inputFormatters: [
          ...?inputFormatters,
          if (maxLength != null) LengthLimitingTextInputFormatter(maxLength),
        ],
        decoration: eshopInputDecoration(context, labelText: label),
      ),
    );
  }

  /// Telefon: bo'sh bo'lmasin va **mamlakat kodi bilan** yozilsin (§20.3,
  /// 2026-11-11).
  ///
  /// Uzunlik bu yerda tekshirilmaydi: server endi raqamni kompaniya
  /// shabloniga solishtiradi, shablonni esa ilova o'qiy olmaydi. Mos
  /// kelmasa `409 PHONE_FORMAT_MISMATCH` keladi va uning matni shu
  /// maydonning ostida chiqadi.
  ///
  /// Qolgan tekshiruvlar [CustomersApi] ning `ArgumentError` lari bilan
  /// **bir xil**: forma ularni oldin tutadi, shuning uchun saqlashda texnik
  /// istisno chiqmaydi.
  String? _validatePhone(String? value) {
    // Serverning javobi birinchi: u aniq shablonni biladi, biz esa yo'q.
    final fromServer = _phoneServerError;
    if (fromServer != null) return fromServer;

    final text = (value ?? '').trim();
    final digits = text.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return tr(context, 'clients_phone_required');

    // **Mamlakat kodi majburiy** (§20.3, 2026-11-11): server endi 9 xonali
    // raqamga `998` qo'shmaydi. Aniq uzunlik tekshirilmaydi — uni kompaniya
    // shabloni hal qiladi va ilova uni o'qiy olmaydi.
    if (!text.startsWith('+')) {
      return tr(context, 'clients_phone_country_code');
    }
    return null;
  }

  /// §20.3: ikkala koordinata birga yoki umuman yo'q.
  String? _validateCoords() {
    final lat = _latitude.text.trim();
    final lon = _longitude.text.trim();
    if (lat.isEmpty && lon.isEmpty) return null;
    if (lat.isEmpty || lon.isEmpty) {
      return tr(context, 'clients_coords_both');
    }
    if (_parsedCoord(_latitude) == null || _parsedCoord(_longitude) == null) {
      return tr(context, 'clients_coords_number');
    }
    return null;
  }
}

/// Chakana narxlar — **alohida route**.
///
/// Nega mijozlar ro'yxatining ichidagi bo'lim emas: bu butunlay boshqa
/// ma'lumot (mahsulotlar, mijozlar emas), o'z sahifalanishi va o'z
/// «Saqlash» tugmasi bor. Bitta ekranda ikkita mustaqil sahifalanish va
/// ikkita saqlash tugmasi turishi dilerni chalg'itardi, pastga tortish esa
/// qaysi ro'yxatni yangilashi noaniq bo'lib qolardi.
///
/// ## Nega katalog ham so'raladi
///
/// `GET /eshop/retail-prices` **faqat** `productIds` bilan ishlaydi (§20.4):
/// «hamma chakana narxlarim» degan sahifalanadigan chaqiruv API da yo'q va
/// `ResolvedRetailPriceDTO` da mahsulot nomi ham yo'q. Shuning uchun ekran
/// har sahifada avval katalogdan bir sahifa mahsulot oladi, so'ng aynan
/// o'sha id'lar uchun narxlarni so'raydi.
///
/// Mahsulotning o'zidagi `retailPrice` / `retailPriceSource` (§20.5)
/// **ishlatilmaydi**: u `NONE` da umuman yo'q va `converted` /
/// `originalUnitPrice` ni bermaydi — tahrir maydoni esa aynan saqlangan
/// qiymatni bilishi kerak.
///
/// Narx **faqat ma'lumot uchun** (§20.1): bu biz dilerdan oladigan narx emas,
/// diler o'z mijozlaridan oladigan narx. Shuning uchun ekranda bizning sotish
/// narximiz umuman ko'rsatilmaydi — ikkisi yonma-yon tursa, chalkashish
/// xavfi bor.
class EshopRetailPricesPage extends StatefulWidget {
  const EshopRetailPricesPage({
    super.key,
    required this.api,
    required this.catalog,
  });

  final CustomersApi api;
  final CatalogApi catalog;

  @override
  State<EshopRetailPricesPage> createState() => _EshopRetailPricesPageState();
}

/// Bitta qator: katalogdagi mahsulot va uning bugungi chakana narxi.
class _PriceRow {
  const _PriceRow({required this.product, required this.price});

  final Product product;
  final RetailPrice price;
}

class _EshopRetailPricesPageState extends State<EshopRetailPricesPage> {
  static const int _pageSize = 20;

  final List<_PriceRow> _rows = <_PriceRow>[];

  /// Foydalanuvchi kiritayotgan narxlar: `productId` → matn maydoni.
  final Map<int, TextEditingController> _controllers =
      <int, TextEditingController>{};

  /// Serverdan kelgan boshlang'ich narx: `productId` → son.
  /// **Faqat shu bilan solishtirilgan farqlar** saqlashga ketadi (§20.4).
  final Map<int, double?> _initial = <int, double?>{};

  /// Deploydan oldingi serverda sahifalar ulanganda bitta id ikki marta
  /// kelishi mumkin ([CatalogApi.search] izohi, N18) — dublikat qator
  /// chizilmaydi. Server tuzatilgandan keyin ham qoladi: zararsiz.
  final Set<int> _seen = <int>{};

  int _nextPage = 0;
  bool _hasMore = true;
  bool _loading = false;
  bool _loadedOnce = false;
  bool _saving = false;
  ApiException? _error;
  ApiException? _dismissedError;

  /// Kompaniyaning chakana valyutasi — serverdan kelgan birinchi qiymat
  /// (§20.4: u hamma qatorda bir xil). Hech qachon o'ylab topilmaydi.
  String? _currencyId;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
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
      final products = await widget.catalog.search(page: page, size: _pageSize);
      // `productIds` bo'sh bo'lsa [CustomersApi.retailPrices] `ArgumentError`
      // beradi — bo'sh sahifada chaqiruv umuman yuborilmaydi.
      final prices = <int, RetailPrice>{};
      if (products.isNotEmpty) {
        final list = await widget.api.retailPrices(
          productIds: products.map((p) => p.id).toList(),
        );
        for (final price in list) {
          prices[price.productId] = price;
        }
      }
      if (!mounted) return;

      setState(() {
        if (replace) _resetRows();
        for (final product in products) {
          if (!_seen.add(product.id)) continue;
          // Javobda bo'lmagan id — «narx yo'q»: server har bir so'ralgan id
          // uchun element qaytarishi kerak (§20.4), lekin yo'qligi butun
          // sahifani yo'qotmasligi kerak.
          final price = prices[product.id] ??
              RetailPrice(
                productId: product.id,
                source: RetailPrice.sourceNone,
                converted: false,
              );
          _currencyId ??= price.currencyId;
          _rows.add(_PriceRow(product: product, price: price));
          _initial[product.id] = price.unitPrice;
          _controllers[product.id] =
              TextEditingController(text: _priceText(price.unitPrice));
        }
        _nextPage = page + 1;
        _hasMore = products.length == _pageSize;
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

  /// Qayta yuklashda tahrirlar bekor bo'ladi: ular endi serverdagi yangi
  /// qiymatlarga emas, eskisiga nisbatan «o'zgargan» bo'lib qolardi va
  /// saqlashda eskirgan narx ketardi.
  void _resetRows() {
    _rows.clear();
    _seen.clear();
    _initial.clear();
    for (final c in _controllers.values) {
      c.dispose();
    }
    _controllers.clear();
    _currencyId = null;
  }

  /// Faqat **o'zgargan** qatorlar (§20.4: «Send only the products the user
  /// changed — the others keep their earlier price»).
  ///
  /// Solishtirish matn bo'yicha emas, songa aylantirilgandan keyin: `1000` va
  /// `1000.0` bir xil narx va ularni «o'zgargan» deb yuborish serverda
  /// keraksiz yangi narx ro'yxatini yaratardi.
  ///
  /// Bo'sh maydon ham, manfiy son ham yuborilmaydi: narxni **o'chirish**
  /// endpointi yo'q (§20.4), manfiy narx esa serverda `400`.
  List<Map<String, Object?>> _changedItems() {
    final items = <Map<String, Object?>>[];
    for (final row in _rows) {
      final controller = _controllers[row.product.id];
      if (controller == null) continue;
      final text = controller.text.trim();
      if (text.isEmpty) continue;
      final value = double.tryParse(text.replaceAll(',', '.'));
      if (value == null || !value.isFinite || value < 0) continue;
      if (_initial[row.product.id] == value) continue;
      items.add(<String, Object?>{
        'productId': row.product.id,
        'unitPrice': value,
      });
    }
    return items;
  }

  Future<void> _save() async {
    final items = _changedItems();
    final messenger = ScaffoldMessenger.of(context);
    if (items.isEmpty) {
      // Bo'sh `items` serverda `400` bo'lardi (§20.4) va
      // [CustomersApi.setRetailPrices] uni `ArgumentError` bilan to'xtatadi
      // — so'rov umuman yuborilmaydi.
      messenger.showSnackBar(
        SnackBar(content: Text(tr(context, 'clients_retail_no_changes'))),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await widget.api.setRetailPrices(items);
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(tr(context, 'clients_retail_saved')),
          backgroundColor: Colors.green.shade700,
        ),
      );
      // Saqlangandan keyin qayta o'qiladi: §20.4 ning o'zi javobni
      // e'tiborsiz qoldirib `GET` ni qaytadan o'qishni aytadi (`source`
      // `CUSTOMER` ga o'tadi, narx konvertatsiya qilinishi mumkin).
      await _reload();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(endCustomerErrorText(context, e)),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return EshopScaffold(
      appBar: eshopAppBar(
        context,
        title: tr(context, 'clients_retail_prices'),
        centerTitle: true,
      ),
      body: _body(),
      bottomNavigationBar: !_loadedOnce || _rows.isEmpty ? null : _saveBar(),
    );
  }

  Widget _body() {
    final error = _error;
    if (!_loadedOnce) {
      if (error != null) {
        if (isEndCustomerDisabled(error)) {
          return _DeadEndState(
            icon: Icons.sell_outlined,
            title: tr(context, 'clients_retail_disabled_title'),
            text: tr(context, 'clients_disabled_text'),
          );
        }
        return _FullScreenError(error: error, onRetry: _reload);
      }
      return const EshopLoader();
    }

    return Column(
      children: [
        if (error != null && error != _dismissedError)
          _StaleBanner(
            message: endCustomerErrorText(context, error),
            onDismiss: () => setState(() => _dismissedError = error),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _reload,
            child: _rows.isEmpty ? const _EmptyRetailPrices() : _list(),
          ),
        ),
      ],
    );
  }

  Widget _list() {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: _rows.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _rows.length) return _loadMore();
        final row = _rows[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _RetailPriceCard(
            row: row,
            controller: _controllers[row.product.id]!,
            currencyId: row.price.currencyId ?? _currencyId,
          ),
        );
      },
    );
  }

  Widget _loadMore() {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Center(
        child: _loading
            ? const EshopLoader(size: 28)
            : OutlinedButton.icon(
                key: const Key('retail-load-more'),
                onPressed: () => _fetch(replace: false),
                icon: const Icon(Icons.expand_more, size: 18),
                label: Text(tr(context, 'gl_load_more')),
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

  Widget _saveBar() {
    return EshopBottomBar(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: SizedBox(
        height: 48,
        child: ElevatedButton.icon(
          key: const Key('retail-save'),
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_outlined, size: 18),
          label: Text(tr(context, _saving ? 'gl_saving' : 'profile_save')),
          style: ElevatedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bitta mahsulotning chakana narxi.
class _RetailPriceCard extends StatelessWidget {
  const _RetailPriceCard({
    required this.row,
    required this.controller,
    required this.currencyId,
  });

  final _PriceRow row;
  final TextEditingController controller;

  /// Serverdan kelgan valyuta kodi; `null` bo'lsa umuman yozilmaydi.
  final String? currencyId;

  @override
  Widget build(BuildContext context) {
    final product = row.product;
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              const SizedBox(width: 8),
              _SourceChip(source: row.price.source),
            ],
          ),
          // Narx **baza birligi** uchun (§20.4) — qaysi birlik ekani
          // mahsulotdan keladi va o'ylab topilmaydi.
          if (product.baseUomName != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                trp(context, 'clients_per_unit', {'unit': product.baseUomName}),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey.shade700,
                    ),
              ),
            ),
          const SizedBox(height: 8),
          TextField(
            key: Key('retail-price-${product.id}'),
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration:
                eshopInputDecoration(
                  context,
                  labelText: tr(context, 'clients_retail_price'),
                )
                    // Valyuta serverdan keladi va hech qachon o'ylab
                    // topilmaydi (§20.4: `retailCurrency`).
                    .copyWith(suffixText: currencyLabel(currencyId)),
          ),
          // Konvertatsiya qilingan narx: saqlangan qiymat boshqa valyutada
          // bo'lgan va bugungi kurs bilan o'girilgan (§20.4). Asl qiymat
          // ko'rsatiladi, chunki maydondagi son endi u emas.
          if (row.price.converted && row.price.originalUnitPrice != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                trp(context, 'clients_saved_price', {
                  'value': '${_money(row.price.originalUnitPrice)} '
                          '${row.price.originalCurrencyId ?? ''}'
                      .trim(),
                }),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey.shade700,
                    ),
              ),
            ),
        ],
      ),
    );
  }
}

/// `source` yorlig'i: kimning narxi ko'rinmoqda (§20.4, §20.7.3).
class _SourceChip extends StatelessWidget {
  const _SourceChip({required this.source});

  final String source;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (source) {
      RetailPrice.sourceCustomer =>
        (tr(context, 'clients_source_own'), Colors.green),
      RetailPrice.sourceRrp =>
        (tr(context, 'clients_source_rrp'), Colors.blue),
      RetailPrice.sourceNone =>
        (tr(context, 'clients_source_none'), Colors.grey),
      // Server yangi qiymat qo'shsa, u xom holda chiqadi: boshqa holatga
      // o'xshatib qo'yish dilerni chalg'itardi.
      _ => (
        source.isEmpty ? tr(context, 'clients_source_unknown') : source,
        Colors.grey,
      ),
    };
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

// ---------------------------------------------------------------------------
// Umumiy holatlar va matnlar
// ---------------------------------------------------------------------------

/// Funksiya kompaniyada o'chirilganmi (§20.2).
///
/// **`errorCode` emas, `businessRule` tekshiriladi**: jonli serverda `409`
/// umumiy `errorCode: "DOC_BUSINESS_VIOLATION"` bilan keladi va aniq sabab
/// faqat `businessRule` da turadi.
bool isEndCustomerDisabled(ApiException e) =>
    e.status == 409 && e.businessRule == 'END_CUSTOMER_DISABLED';

/// §20.6 jadvalidagi matnlar.
///
/// Shoxlanish **`businessRule`** bo'yicha. Boshqa hamma holatda serverning
/// `message` i ko'rsatiladi — u allaqachon tarjima qilingan va qayta
/// yozilmaydi.
String endCustomerErrorText(BuildContext context, ApiException e) {
  if (e.status == 409) {
    switch (e.businessRule) {
      case 'END_CUSTOMER_DISABLED':
        return tr(context, 'clients_err_disabled');
      case 'END_CUSTOMER_LIMIT_REACHED':
        return tr(context, 'clients_err_limit');
      case 'END_CUSTOMER_PHONE_TAKEN':
        return tr(context, 'clients_err_phone_taken');
      case 'END_CUSTOMER_ANONYMIZED':
        return tr(context, 'clients_err_anonymized');
    }
  }
  if (e.status == 404) return tr(context, 'gl_not_found');
  return e.message;
}

/// Qayta urinish yordam bermaydigan holat: tugma ham ko'rsatilmaydi.
class _DeadEndState extends StatelessWidget {
  const _DeadEndState({
    required this.icon,
    required this.title,
    required this.text,
  });

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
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
              text,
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
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.cloud_off_outlined,
                size: 56, color: Colors.grey.shade500),
            const SizedBox(height: 16),
            Text(
              tr(context, 'gl_load_failed'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              endCustomerErrorText(context, error),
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
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      // Eski dizaynda ogohlantirish bloki to'q sariq yuzada edi.
      tint: Colors.orange,
      // Sarlavha emas, oddiy matn — serverning xato matni qalin sarlavhaga
      // aylanmasligi kerak.
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 18, color: Colors.orange.shade900),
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

/// Formaning tepasidagi server xatosi.
class _FormError extends StatelessWidget {
  const _FormError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      // Eski dizaynda server xatosi qizil yuzada edi.
      tint: Colors.red,
      // Sarlavha emas, oddiy matn — serverning xato matni qalin sarlavhaga
      // aylanmasligi kerak.
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: Colors.red.shade900),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.red.shade900,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyClients extends StatelessWidget {
  const _EmptyClients({required this.filtered});

  /// Qidiruv yoki status filtri yoqilgan: «mijoz yo'q» deyish yolg'on
  /// bo'lardi — mijoz bor, shunchaki filtr ostida qolgan.
  final bool filtered;

  @override
  Widget build(BuildContext context) => filtered
      ? _EmptyState(
          icon: Icons.search_off,
          title: tr(context, 'clients_empty_filtered_title'),
          text: tr(context, 'clients_empty_filtered_text'),
        )
      : _EmptyState(
          icon: Icons.people_outline,
          title: tr(context, 'clients_empty_title'),
          // Tugma yorlig'i ([gl_add]) matnga o'rinbosar bo'lib kiradi:
          // tugma nomi o'zgarsa, yo'l-yo'riq ham o'zgaradi.
          text: trp(context, 'clients_empty_text', {
            'add': tr(context, 'gl_add'),
          }),
        );
}

class _EmptyRetailPrices extends StatelessWidget {
  const _EmptyRetailPrices();

  @override
  Widget build(BuildContext context) => _EmptyState(
        icon: Icons.sell_outlined,
        title: tr(context, 'clients_retail_empty_title'),
        text: tr(context, 'clients_retail_empty_text'),
      );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.text,
  });

  final IconData icon;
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
                  Icon(icon, size: 56, color: Colors.grey.shade400),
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
                    text,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Colors.grey.shade700,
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

// ---------------------------------------------------------------------------
// Formatlash
// ---------------------------------------------------------------------------

final DateFormat _dayFormat = DateFormat('dd.MM.yyyy');

final NumberFormat _wholeMoney = NumberFormat.decimalPattern('ru');
final NumberFormat _fractionalMoney = NumberFormat('#,##0.00', 'ru');

/// Katalog va buyurtmalar ekranidagi bilan bir xil format: butun summa
/// kasrsiz, kasrli summa ikki xona bilan.
String _money(double? value) {
  if (value == null) return '—';
  return value == value.roundToDouble()
      ? _wholeMoney.format(value)
      : _fractionalMoney.format(value);
}

/// Tahrir maydoniga tushadigan matn: guruh ajratgichsiz, chunki u serverga
/// son bo'lib qaytishi kerak.
String _priceText(double? value) {
  if (value == null) return '';
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toString();
}

/// Telefonni ko'rsatish shakli (§20.3: «Display the phone formatted»).
///
/// Server raqamlarni mamlakat kodi bilan saqlaydi (`998901234567`). O'zbek
/// raqami `+998 90 123 45 67` ko'rinishida chiziladi; boshqa uzunlikdagi
/// raqam **o'zgartirilmaydi** — noto'g'ri bo'laklarga bo'lish raqamni
/// o'qishni qiyinlashtirardi.
/// Yangi mijoz formasi ochilganda turadigan mamlakat kodi.
///
/// `ApiConfig.tenantUz` — yagona ishlayotgan kompaniya, uning raqamlari
/// `+998`. Dubay tenant'i yaratilganda bu yerga uning kodi qo'shiladi
/// (`ApiConfig.tenantDubai` hali bo'sh, N1).
const String _defaultCountryCode = '+998 ';

/// `+998 XX XXX XX XX` ko'rinishiga keltiradi — **faqat `998` bilan
/// boshlangan raqamni**.
///
/// Boshqa mamlakat kodi terilsa matn o'zgarishsiz qoladi: maska qattiq
/// bo'lsa, chet el raqamini kiritib bo'lmasdi, holbuki kompaniyada shablon
/// umuman bo'lmasligi ham mumkin.
class UzPhoneInputFormatter extends TextInputFormatter {
  const UzPhoneInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty) return newValue;

    final digits = text.replaceAll(RegExp(r'\D'), '');
    if (!digits.startsWith('998')) return newValue;

    final d = digits.length > 12 ? digits.substring(0, 12) : digits;
    final out = StringBuffer('+998');
    void part(int from, int to) {
      if (d.length > from) {
        out.write(' ');
        out.write(d.substring(from, d.length < to ? d.length : to));
      }
    }

    part(3, 5);
    part(5, 8);
    part(8, 10);
    part(10, 12);

    final result = out.toString();
    return TextEditingValue(
      text: result,
      selection: TextSelection.collapsed(offset: result.length),
    );
  }
}

String formatEndCustomerPhone(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return '—';
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12 && digits.startsWith('998')) {
    return '+998 ${digits.substring(3, 5)} ${digits.substring(5, 8)} '
        '${digits.substring(8, 10)} ${digits.substring(10)}';
  }
  return value;
}

/// `consentAt` uchun ISO `LocalDateTime` (§20.3) — vaqt mintaqasi belgisisiz,
/// chunki server `LocalDateTime` kutadi (`2026-10-13T10:15:00`).
String _isoLocal(DateTime value) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${value.year.toString().padLeft(4, '0')}-${two(value.month)}-'
      '${two(value.day)}T${two(value.hour)}:${two(value.minute)}:'
      '${two(value.second)}';
}
