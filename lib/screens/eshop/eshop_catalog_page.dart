import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../api/catalog_api.dart';
import '../../core/api_config.dart';
import '../../core/api_exception.dart';
import '../../core/catalog_store.dart';
import '../../core/l10n.dart';
import '../../core/eshop_runtime.dart';
import '../../core/mysettings.dart';
import '../../core/product_search.dart';
import '../../models/catalog_taxonomy.dart';
import '../../models/product.dart';
import 'eshop_theme.dart';
import '../../core/currency.dart';

/// Yangi `/eshop` backendining katalog ekrani.
///
/// Ekran **hech narsani keshlamaydi va hech narsani yuklamaydi**: yuklash,
/// keshlash, 10 daqiqalik eskirish qoidasi va xatoni saqlab turish —
/// hammasi [CatalogStore] da. Bu yerda faqat holatni chizish va lokal filtr
/// ([filterProducts]) bor. Shu sababli qidiruv har harfda serverga chiqmaydi.
class EshopCatalogPage extends StatefulWidget {
  const EshopCatalogPage({
    super.key,
    this.store,
    this.onProductTap,
    this.onOpenNotifications,
  });

  /// Testlar o'z store'ini beradi; `null` bo'lsa [Eshop.instance] ustida
  /// quriladi va ekranning o'zi uni tashlab ketadi.
  final CatalogStore? store;

  /// Kartochka bosilganda chaqiriladi. `null` bo'lsa bosish hech narsa
  /// qilmaydi: mahsulot sahifasiga yo'lni chaqiruvchi ulaydi, ekranning o'zi
  /// Navigator bilan ishlamaydi.
  final void Function(BuildContext context, Product product)? onProductTap;

  /// Yuqori paneldagi qo'ng'iroq — eski ilovada ham katalog ustida turardi.
  /// `null` bo'lsa ikonka chizilmaydi (ekran alohida ochilganda).
  final void Function(BuildContext context)? onOpenNotifications;

  @override
  State<EshopCatalogPage> createState() => _EshopCatalogPageState();
}

class _EshopCatalogPageState extends State<EshopCatalogPage> {
  final TextEditingController _search = TextEditingController();

  CatalogStore? _store;

  /// Store'ni shu ekran qurganmi: tashlash (dispose) faqat shunda bizning ish,
  /// aks holda uni test yoki chaqiruvchi boshqaradi.
  bool _ownsStore = false;

  int? _subcategoryId;

  /// Tanlangan kategoriyaning nomi — ro'yxat tepasidagi sarlavha uchun.
  /// Id bo'yicha qidirib topish ham mumkin edi, lekin kategoriya ro'yxati
  /// yangilanganda nom yo'qolib qolmasin.
  String? _subcategoryName;

  int? _brandId;

  /// Foydalanuvchi yopgan xato. Obyektning o'zi eslanadi, bayroq emas: keyingi
  /// yangilash yangi xato bersa, banner qaytib chiqishi kerak.
  ApiException? _dismissedError;

  @override
  void initState() {
    super.initState();
    final injected = widget.store;
    if (injected != null) {
      _attach(injected, owns: false);
    } else {
      // `languageCode` har so'rovda qayta o'qilishi uchun settings'ning o'zi
      // saqlanadi, bir martalik qiymat emas.
      final settings = Provider.of<MySettings>(context, listen: false);
      _bootstrap(settings);
    }
  }

  Future<void> _bootstrap(MySettings settings) async {
    final eshop = await Eshop.instance(
      languageCode: () => settings.locale.languageCode,
    );
    if (!mounted) return;
    _attach(CatalogStore(CatalogApi(eshop.client)), owns: true);
  }

  void _attach(CatalogStore store, {required bool owns}) {
    _store = store;
    _ownsStore = owns;
    store.addListener(_onStoreChanged);
    // Yangi katalog bo'lsa store'ning o'zi so'rov yubormaydi — ekran
    // almashganda qayta yuklash bo'lmaydi.
    store.load();
    if (mounted) setState(() {});
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    final store = _store;
    if (store != null) {
      store.removeListener(_onStoreChanged);
      if (_ownsStore) store.dispose();
    }
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    // Store hali qurilmagan (Eshop.instance kutilyapti) — bu ham birinchi
    // yuklash, foydalanuvchi uchun farqi yo'q.
    if (store == null) return const _CatalogScaffold(child: _FirstLoad());

    final error = store.error;
    if (error != null && !store.hasCatalog) {
      return _CatalogScaffold(
        child: _FullScreenError(
          error: error,
          onRetry: () => store.load(force: true),
        ),
      );
    }

    if (!store.hasCatalog) return const _CatalogScaffold(child: _FirstLoad());

    final snapshot = store.snapshot!;
    final query = _search.text;

    // Eski ilovadagi tartib: katalog avval **kategoriyalar** ro'yxatini
    // ko'rsatadi, ichiga kirilgandan keyingina mahsulotlar chiqadi.
    // Qidiruv esa kategoriyadan qat'i nazar hamma mahsulot bo'ylab ishlaydi
    // — eski ekranda ham shunday edi.
    final searching = query.trim().isNotEmpty;
    final showCategories = !searching && _subcategoryId == null;

    final banner = error != null && error != _dismissedError
        ? _StaleBanner(
            message: error.message,
            onDismiss: () => setState(() => _dismissedError = error),
          )
        : null;

    if (showCategories) {
      return _CatalogScaffold(
        appBar: _appBar(store),
        child: Column(
          children: [
            if (banner != null) banner,
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => store.load(force: true),
                child: _CategoryList(
                  categories: store.categories,
                  onSelected: (category) => setState(() {
                    _subcategoryId = category.id;
                    _subcategoryName = category.name;
                  }),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final visible = filterProducts(
      snapshot.items,
      // Qidiruv paytida kategoriya filtri olib tashlanadi: eski ekranda
      // qidiruv butun katalog bo'ylab ishlagan.
      subcategoryId: searching ? null : _subcategoryId,
      brandId: _brandId,
      query: query,
    );

    return _CatalogScaffold(
      appBar: _appBar(store),
      child: Column(
        children: [
          if (!searching && _subcategoryName != null)
            _CategoryHeader(
              name: _subcategoryName!,
              onBack: () => setState(() {
                _subcategoryId = null;
                _subcategoryName = null;
              }),
            ),
          if (banner != null) banner,
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => store.load(force: true),
              child: visible.isEmpty
                  ? _EmptyResult(query: query)
                  : _ProductList(
                      products: visible,
                      fallbackCurrencyId: snapshot.currencyId,
                      onTap: widget.onProductTap == null
                          ? null
                          : (product) => widget.onProductTap!(context, product),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// Yuqori panel: eski ilovada sarlavha o'rnida **qidiruv maydoni**
  /// turardi, o'ng tomonida esa bildirishnoma qo'ng'irog'i.
  PreferredSizeWidget _appBar(CatalogStore store) {
    return eshopAppBar(
      context,
      titleWidget: _searchField(),
      actions: [
        // Brend filtri eski ilovada yo'q edi, lekin biz qo'shganmiz va u
        // kerak. Yuqori qatorni band qilmasligi uchun u ikonka — bosilganda
        // o'sha brend ro'yxati ochiladi.
        if (store.brands.isNotEmpty)
          IconButton(
            key: const Key('catalog-brand'),
            tooltip: tr(context, 'catalog_brand'),
            onPressed: () => _pickBrand(store.brands),
            icon: Icon(
              Icons.filter_alt_outlined,
              color: _brandId != null ? Theme.of(context).primaryColor : null,
            ),
          ),
        if (widget.onOpenNotifications != null)
          IconButton(
            key: const Key('catalog-notifications'),
            tooltip: tr(context, 'warnings'),
            onPressed: () => widget.onOpenNotifications!(context),
            icon: const Icon(Icons.notifications_none),
          ),
      ],
    );
  }

  Widget _searchField() {
    // Eski bosh ekrandagi qidiruv maydoni: devor qog'ozi ustida to'liq oq,
    // radius 12, chegarasi ko'rinmaydi (oq ustida oq).
    // Ikonka va tozalash tugmasi `InputDecoration` ning `prefixIcon` /
    // `suffixIcon` i orqali emas, oddiy `Row` bilan qo'yilgan. Sababi:
    // `InputDecorator` o'z balandligini ikonkalar bo'yicha hisoblaydi va
    // mazmunni qutining yuqori yarmiga tortib qo'yardi — ostida bo'sh oq
    // joy qolardi. `InputDecoration.collapsed` esa hech qanday o'z
    // bo'shlig'ini qo'shmaydi, shuning uchun matn qator markazida turadi.
    final grey = Colors.grey.shade600;
    return SizedBox(
      height: 40,
      child: GlassSlot(
        opacity: 1,
        borderColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            Icon(Icons.search, size: 20, color: grey),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _search,
                textAlignVertical: TextAlignVertical.center,
                decoration: InputDecoration.collapsed(
                  hintText: tr(context, 'gl_search'),
                  hintStyle: TextStyle(color: Colors.grey.shade500),
                ),
                style:
                    Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.2),
                // Filtr lokal: har harf uchun so'rov yuborilmaydi.
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (_search.text.isNotEmpty)
              InkWell(
                onTap: () {
                  FocusManager.instance.primaryFocus?.unfocus();
                  setState(() => _search.clear());
                },
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Icon(Icons.clear, size: 20, color: grey),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickBrand(List<CatalogBrand> brands) async {
    final choice = await showModalBottomSheet<_BrandChoice>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _BrandSheet(
        brands: brands,
        selectedId: _brandId,
      ),
    );
    if (choice == null || !mounted) return;
    setState(() => _brandId = choice.brandId);
  }
}

/// Tanlangan brend. `null` id — «barcha brendlar»; bekor qilingan sheet
/// (`null` natija) dan ajratish uchun alohida obyekt.
class _BrandChoice {
  const _BrandChoice(this.brandId);
  final int? brandId;
}

class _CatalogScaffold extends StatelessWidget {
  const _CatalogScaffold({required this.child, this.appBar});

  final Widget child;
  final PreferredSizeWidget? appBar;

  @override
  Widget build(BuildContext context) => EshopScaffold(
        appBar: appBar,
        body: SafeArea(bottom: false, child: child),
      );
}

/// Kategoriyalar ro'yxati — eski ilovaning katalog bo'limi aynan shundan
/// boshlanardi.
///
/// Karta o'lchamlari eski ekrandan: balandlik 120, ichida 56x56 ikonka
/// kvadrati (radius 14, `primaryColor` ning `0.2`/`0.15` gradienti),
/// yonida nom va mahsulot soni.
class _CategoryList extends StatelessWidget {
  const _CategoryList({required this.categories, required this.onSelected});

  final List<CatalogCategory> categories;
  final void Function(CatalogCategory) onSelected;

  @override
  Widget build(BuildContext context) {
    // Mahsuloti yo'q kategoriya ko'rsatilmaydi (§21.3) — eski ekran ham
    // `prodCount <= 0` bo'lganini tashlab ketardi.
    final visible = categories.where((c) => c.productCount > 0).toList();

    if (visible.isEmpty) {
      return LayoutBuilder(
        builder: (context, constraints) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: GlassCard(
                  margin: const EdgeInsets.all(16),
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.category_outlined,
                          size: 48, color: Colors.grey.shade500),
                      const SizedBox(height: 12),
                      Text(tr(context, 'catalog_no_category')),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final primary = Theme.of(context).primaryColor;
    return ListView.builder(
      key: const Key('catalog-categories'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final category = visible[index];
        return GlassCard(
          key: Key('category-${category.id}'),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          onTap: () => onSelected(category),
          child: SizedBox(
            height: 88,
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        primary.withValues(alpha: 0.2),
                        primary.withValues(alpha: 0.15),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Icon(Icons.list, color: primary, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        category.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                      ),
                      const SizedBox(height: 8),
                      _CountChip(count: category.productCount),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Kategoriyadagi mahsulot soni — eski ekrandagi kichik oq belgi.
class _CountChip extends StatelessWidget {
  const _CountChip({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return GlassSlot(
      borderRadius: 8,
      borderColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.inventory_2_outlined,
              size: 14, color: Colors.grey.shade700),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.grey.shade800,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tanlangan kategoriya sarlavhasi: orqaga tugmasi va nom — eski ekranda
/// mahsulotlar ro'yxati aynan shunday sarlavha bilan ochilardi.
class _CategoryHeader extends StatelessWidget {
  const _CategoryHeader({required this.name, required this.onBack});

  final String name;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      key: const Key('catalog-category-header'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        children: [
          GlassSlot(
            borderColor: Colors.white,
            opacity: 0.8,
            child: IconButton(
              key: const Key('catalog-category-back'),
              tooltip: tr(context, 'gl_back'),
              onPressed: onBack,
              icon: const Icon(Icons.chevron_left),
            ),
          ),
          Expanded(
            child: Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          // O'ngdagi bo'shliq: nom aynan markazda tursin.
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}

class _FirstLoad extends StatelessWidget {
  const _FirstLoad();

  @override
  Widget build(BuildContext context) => const EshopLoader();
}

/// Keshda katalog yo'q — butun ekran xato.
class _FullScreenError extends StatelessWidget {
  const _FullScreenError({required this.error, required this.onRetry});

  final ApiException error;
  final VoidCallback onRetry;

  /// Ombor biriktirilmagan mijoz — bu **bo'sh katalog emas**: qayta urinish
  /// yordam bermaydi, kompaniya mijozga route ombor biriktirishi kerak.
  /// Shuning uchun matn boshqa va "hech narsa topilmadi" ga o'xshamaydi.
  bool get _noWarehouse => error.isNoRouteWarehouse;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: GlassCard(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              _noWarehouse ? Icons.warehouse_outlined : Icons.cloud_off_outlined,
              size: 56,
              color: Colors.grey.shade500,
            ),
            const SizedBox(height: 16),
            Text(
              tr(context,
                  _noWarehouse
                      ? 'catalog_no_warehouse_title'
                      : 'catalog_load_failed'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              _noWarehouse
                  ? tr(context, 'catalog_no_warehouse_text')
                  // Server matni allaqachon tarjima qilingan — qayta
                  // yozilmaydi.
                  : error.message,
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

/// Keshdagi katalog turganda chiqadigan yopiladigan banner.
class _StaleBanner extends StatelessWidget {
  const _StaleBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.shade200),
      ),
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

class _BrandSheet extends StatelessWidget {
  const _BrandSheet({required this.brands, required this.selectedId});

  final List<CatalogBrand> brands;
  final int? selectedId;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Brend',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: brands.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return ListTile(
                    title: Text(tr(context, 'catalog_all_brands')),
                    trailing: selectedId == null ? const Icon(Icons.check) : null,
                    onTap: () =>
                        Navigator.of(context).pop(const _BrandChoice(null)),
                  );
                }
                final brand = brands[index - 1];
                return ListTile(
                  title: Text(brand.name),
                  trailing:
                      selectedId == brand.id ? const Icon(Icons.check) : null,
                  onTap: () =>
                      Navigator.of(context).pop(_BrandChoice(brand.id)),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyResult extends StatelessWidget {
  const _EmptyResult({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    // Pull-to-refresh ishlashi uchun bo'sh holat ham scrollable bo'lishi kerak.
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: GlassCard(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.search_off,
                        size: 56, color: Colors.grey.shade400),
                    const SizedBox(height: 16),
                    Text(
                      tr(context, 'catalog_nothing_found'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr(context, 'catalog_nothing_found_hint'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Colors.grey.shade700,
                          ),
                    ),
                    // `*xxx` — brend kodi bo'yicha filtr; u mahsulot javobida
                    // yo'q, demak lokal qidiruv bu so'rovni qoplay olmaydi.
                    // Qidiruv serverda bajarilmaydi, faqat aytiladi.
                    if (requiresServerSearch(query)) ...[
                      const SizedBox(height: 12),
                      Text(
                        tr(context, 'catalog_server_search_hint'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Colors.grey.shade700,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductList extends StatelessWidget {
  const _ProductList({
    required this.products,
    required this.fallbackCurrencyId,
    required this.onTap,
  });

  final List<Product> products;

  /// Mahsulotda valyuta bo'lmasa katalog valyutasi ishlatiladi. Ikkisi ham
  /// bo'sh bo'lsa kod umuman ko'rsatilmaydi — `UZS` o'ylab topilmaydi.
  final String fallbackCurrencyId;
  final void Function(Product product)? onTap;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: products.length,
      itemBuilder: (context, index) {
        final product = products[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _ProductCard(
            product: product,
            currencyId: product.currencyId ?? fallbackCurrencyId,
            onTap: onTap == null ? null : () => onTap!(product),
          ),
        );
      },
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.currencyId,
    required this.onTap,
  });

  final Product product;
  final String currencyId;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = GlassCard(
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Thumbnail(url: product.tileImageUrl),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                ),
                // Chip `stock` bo'yicha chiziladi, `stockText` bo'yicha
                // emas: holatni o'sha maydon aytadi. `stock` kelmasa
                // holat noma'lum — "Mavjud emas" deb yozish yolg'on
                // bo'lardi, shuning uchun chip umuman chizilmaydi.
                //
                // **Omborda bor mahsulotda ham chizilmaydi** (egasining
                // qarori): katalogdagi deyarli hamma qatorda turgani uchun
                // u ma'lumot bermay, shunchaki shovqin bo'lardi. Qoldiq
                // yo'qligi esa mijoz uchun muhim — o'sha holat qoladi.
                if (product.stock != null && product.stock! <= 0) ...[
                  const SizedBox(height: 8),
                  const _StockChip(inStock: false),
                ],
                const SizedBox(height: 8),
                if (product.isBuyable)
                  _price(context)
                else
                  // Narxi yo'q mahsulot savatga tushmaydi (§3): narx
                  // o'rniga yorliq, raqam emas.
                  Text(
                    tr(context, 'not_exist'),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    // Sotib bo'lmaydigan mahsulot xiralashadi, lekin ro'yxatdan tushmaydi:
    // mijoz uning borligini ko'rishi kerak.
    return product.isBuyable ? card : Opacity(opacity: 0.5, child: card);
  }

  Widget _price(BuildContext context) {
    final amount = _formatMoney(product.unitPrice!);
    final code = currencyLabel(currencyId);
    return Text(
      code.isEmpty ? amount : '$amount $code',
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: Theme.of(context).primaryColor,
          ),
    );
  }
}

/// Qoldiq belgisi — **soni ko'rsatilmaydi**, faqat bor-yo'qligi.
///
/// Egasining qarori (2026-10-24): mijoz omborda nechta qolganini
/// ko'rmasligi kerak. Server `stockText` ni ("37 шт") beradi, lekin u
/// ekranga chiqmaydi.
///
/// Katalog ro'yxatida chip **faqat qoldiq yo'q** mahsulotda chiziladi, shu
/// sababli rangi ham yashil emas: yashil «hammasi joyida» degan ma'no
/// berardi. Mahsulot ekranida ikkala holat ham ko'rsatilaveradi.
class _StockChip extends StatelessWidget {
  const _StockChip({required this.inStock});

  final bool inStock;

  @override
  Widget build(BuildContext context) {
    final color = inStock ? Colors.green : Colors.orange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.inventory_2_outlined, size: 12, color: color.shade700),
          const SizedBox(width: 4),
          Text(
            // «Mavjud emas» emas: u katalogda **narxsiz** mahsulot uchun
            // ishlatiladi, ikkisi bir xil matn bo'lsa mijoz qaysi biri
            // ekanini ajrata olmasdi.
            tr(context, inStock ? 'exist_in_wh' : 'not_in_stock'),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color.shade700,
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final raw = url;
    // Shisha kartaning ichidagi rasm uyasi — eski ekranlardagi oq ikonka
    // konteyneri bilan bir xil. Atrofida bo'shliq bor, shunda rasm uyaning
    // chetiga taqalib turmaydi.
    return SizedBox(
      width: 88,
      height: 88,
      child: GlassSlot(
        borderColor: Colors.white,
        padding: const EdgeInsets.all(8),
        child: raw == null
            ? Icon(Icons.image_not_supported_outlined,
                size: 28, color: Colors.grey.shade400)
            : ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CachedNetworkImage(
                  imageUrl: _absoluteUrl(raw),
                  // Rasm **`imageBuilder` ichida** chiziladi: ketma-ket
                  // `fit: BoxFit.contain` ni `CachedNetworkImage` ning o'ziga
                  // berib ko'rilgan, lekin u mahsulotning ustini va ostini
                  // kesib tashlagan (xuddi shu rasm mahsulot sahifasida
                  // oddiy `Image` bilan butun ko'rinadi). Oddiy `Image` ga
                  // o'tkazilsa, `contain` kutilgandek ishlaydi.
                  imageBuilder: (context, provider) => Image(
                    image: provider,
                    fit: BoxFit.contain,
                  ),
                  errorWidget: (context, _, __) => Icon(
                    Icons.image_not_supported_outlined,
                    size: 28,
                    color: Colors.grey.shade400,
                  ),
                ),
              ),
      ),
    );
  }

  /// `imageUrl` server-relative yo'l ham, absolute S3 havolasi ham bo'lishi
  /// mumkin — birinchisiga baza manzil qo'shiladi.
  static String _absoluteUrl(String raw) {
    if (Uri.tryParse(raw)?.hasScheme ?? false) return raw;
    return raw.startsWith('/')
        ? '${ApiConfig.baseUrl}$raw'
        : '${ApiConfig.baseUrl}/$raw';
  }
}

final NumberFormat _wholeMoney = NumberFormat.decimalPattern('ru');
final NumberFormat _fractionalMoney = NumberFormat('#,##0.00', 'ru');

/// Butun narx kasrsiz, kasrli narx ikki xona bilan: katalogda ikkisi ham
/// uchraydi va «12 000,00» ham, yo'qolgan tiyin ham xato ko'rinadi.
String _formatMoney(double value) => value == value.roundToDouble()
    ? _wholeMoney.format(value)
    : _fractionalMoney.format(value);
