import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/catalog_api.dart';
import '../../core/api_config.dart';
import '../../core/api_exception.dart';
import '../../core/cart_store.dart';
import '../../core/cashback_calc.dart';
import '../../core/cashback_rate_store.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/mysettings.dart';
import '../../models/cart_line.dart';
import '../../models/product_detail.dart';
// Faqat ikki yordamchi olinadi: stepper qadami va miqdor formati savat
// ekranidagi bilan **bir xil** bo'lishi kerak, qoidani ikkinchi joyda qayta
// yozish esa ular bir-biridan ajralib ketishiga olib keladi. Savat ekranining
// o'ziga bu sahifa murojaat qilmaydi — unga o'tish ham yo'q.
import 'eshop_cart_page.dart' show formatQty, stepForLine;
import 'eshop_cashback_text.dart';
import 'eshop_theme.dart';
import '../../core/currency.dart';

/// Yangi `/eshop` backendining mahsulot sahifasi: `GET /eshop/products/{id}`.
///
/// Sahifa mahsulotni ko'rsatadi va uni **savatga qo'shadi**; savat ekraniga
/// yoki boshqa ekranlarga o'tish bu yerda yo'q — yagona navigatsiya orqaga
/// qaytish.
///
/// [api] testlar uchun: berilmasa [Eshop] ning yagona klienti ustida
/// [CatalogApi] quriladi (sessiya butun ilovada bitta bo'lishi shart).
class EshopProductPage extends StatefulWidget {
  const EshopProductPage({
    super.key,
    required this.productId,
    this.title,
    this.api,
    this.cartStore,
    this.cashbackRate,
  });

  final int productId;

  /// Yuklanish paytida app bar bo'sh turmasligi uchun ro'yxatdan kelgan nom.
  final String? title;

  final CatalogApi? api;

  /// Savat. Testlar o'zini beradi; `null` bo'lsa [SharedPreferences] ustida
  /// quriladi va saqlangan savat o'qiladi (aks holda bu sahifadan qo'shilgan
  /// qator avvalgi qatorlarni o'chirib yuborardi).
  /// Keshbek kursi (§22.17): sahifa ochilganda yangilanadi. Ma'lum bo'lsa
  /// pastki panelda tanlangan miqdorning keshbek summasi chiziladi; `null`
  /// yoki noma'lum bo'lsa — faqat yuqoridagi foiz belgilari.
  final CashbackRateStore? cashbackRate;

  final CartStore? cartStore;

  @override
  State<EshopProductPage> createState() => _EshopProductPageState();
}

class _EshopProductPageState extends State<EshopProductPage> {
  /// Narx formati legacy ekranlardagidek: guruhlangan butun son, kasrsiz.
  static final NumberFormat _money = NumberFormat('#,##0', 'ru');

  final PageController _gallery = PageController();

  ProductDetail? _detail;
  ApiException? _error;
  bool _loading = true;
  int _imageIndex = 0;

  /// Tanlangan birlik: savat qatori shu birlikda yasaladi.
  ProductUnit? _unit;

  /// Savat. `null` — hali qurilmagan (prefs kutilyapti).
  CartStore? _cart;

  /// Savatni shu sahifa qurganmi: tashlash (dispose) faqat shunda bizning ish,
  /// aks holda uni test yoki chaqiruvchi boshqaradi.
  bool _ownsCart = false;

  /// Savatga qo'shiladigan miqdor **tanlangan birlikda**. Detal yuklangandan
  /// keyin qadamga tenglashtiriladi.
  double _qty = 1;

  /// Foydalanuvchi miqdorga tegdimi — savat kech kelganda uning
  /// tanlovini bosib o'tmaslik uchun.
  bool _qtyTouched = false;

  final TextEditingController _qtyField = TextEditingController(text: '1');
  final FocusNode _qtyFocus = FocusNode();

  /// Maydondan allaqachon o'qilgan matn: fokus yo'qolishi va `onSubmitted`
  /// birgalikda bitta kiritishni ikki marta o'qimasligi uchun.
  String _appliedQty = '1';

  @override
  void initState() {
    super.initState();
    _qtyFocus.addListener(_onQtyFocusChanged);
    widget.cashbackRate?.addListener(_onCashbackRate);
    widget.cashbackRate?.refresh();
    final injected = widget.cartStore;
    if (injected != null) {
      _cart = injected;
    } else {
      _bootstrapCart();
    }
    _load();
  }

  Future<void> _bootstrapCart() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final store = CartStore(prefs);
    // Saqlangan savat o'qilmasa `addOrUpdate` bo'sh savatni yozib, mijozning
    // avvalgi qatorlarini o'chirib yuborardi.
    await store.load();
    if (!mounted) {
      store.dispose();
      return;
    }
    setState(() {
      _cart = store;
      _ownsCart = true;
    });
    // Savat va mahsulot detali parallel yuklanadi. Detal oldin kelgan bo'lsa,
    // miqdor savatni ko'rmasdan bir qadamga o'rnatilgan — savatdagi miqdorni
    // endi ko'rsatamiz. Foydalanuvchi allaqachon terib ulgurgan bo'lsa
    // tegmaymiz.
    if (_detail != null && !_qtyTouched) _setQty(_qtyInCartOrStep());
  }

  void _onCashbackRate() {
    if (mounted) setState(() {});
  }

  /// Fokus yo'qolganda kiritilgan miqdor qabul qilinadi.
  void _onQtyFocusChanged() {
    if (!_qtyFocus.hasFocus) {
      _qtyTouched = true;
      _readQty();
    }
  }

  @override
  void dispose() {
    _gallery.dispose();
    // Tinglovchi avval olinadi: `dispose` fokusni ham bo'shatadi va
    // `setState` ga tushib qolmasligi kerak.
    _qtyFocus.removeListener(_onQtyFocusChanged);
    widget.cashbackRate?.removeListener(_onCashbackRate);
    _qtyFocus.dispose();
    _qtyField.dispose();
    // Savatni faqat o'zimiz qurgan bo'lsak tashlaymiz: tashqaridan berilgani
    // chaqiruvchining (yoki testning) mulki.
    if (_ownsCart) _cart?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    // `await` dan oldin olinadi: async orasida `context` dan o'qish mumkin emas.
    final settings = context.read<MySettings>();
    try {
      final api = widget.api ??
          CatalogApi(
            (await Eshop.instance(
              languageCode: () => settings.locale.languageCode,
            ))
                .client,
          );
      final detail = await api.product(widget.productId);
      // Oldindan tanlanadigan birlik — mahsulot **aslida sotiladigan** birlik
      // (`item.salesUnit`), ro'yxatning birinchisi emas. Birinchisi baza
      // birligi: quti bilan sotiladigan mahsulotda u "dona" bo'lib qoladi va
      // mijoz savatga noto'g'ri birlikda qo'shib yuborardi.
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _unit = _defaultUnit(detail);
        _loading = false;
      });
      _setQty(_qtyInCartOrStep());
    } on ApiException catch (e) {
      _fail(e);
    } catch (e) {
      // `SessionExpired` va kutilmagan istisnolar: sahifa hech qayerga
      // o'tmaydi, umumiy "qayta urinib ko'ring" holatini ko'rsatadi.
      _fail(ApiException.serverFault('mahsulot sahifasi: $e'));
    }
  }

  /// Mahsulot sotiladigan birlikni tanlaydi; topilmasa — baza birligi.
  ///
  /// `item.salesUnit` va `units[]` alohida kelgani uchun moslik `uomId`
  /// bo'yicha qidiriladi.
  ProductUnit? _defaultUnit(ProductDetail detail) {
    if (!detail.hasUnitSelector) return null;
    final sold = detail.item.salesUnit?.uomId;
    if (sold != null) {
      for (final u in detail.units) {
        if (u.uomId == sold) return u;
      }
    }
    return detail.units.first;
  }

  void _fail(ApiException e) {
    if (!mounted) return;
    setState(() {
      _error = e;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<MySettings>(context);
    final detail = _detail;

    return EshopScaffold(
      // Eski `detail_page.dart` devor qog'ozli emas, **oq fonli** sahifa
      // edi. Shuning uchun bu ekran boshqalardan farq qiladi — bu xato
      // emas, eski ilovada ham shunday bo'lgan.
      //
      // Eski ekranda `extendBodyBehindAppBar` bor edi, bu yerda yo'q.
      // U bilan yuqoriga surilgan mazmun `AppBar` ostida qolib, bosib
      // bo'lmaydigan tasma hosil qiladi — buni test tutib oldi (birlik
      // chipi `AppBar` ostiga tushib, bosilmay qolgan). Eski ekranda ham
      // shu kamchilik bor edi; uni ko'chirishdan ma'no yo'q.
      backgroundColor: Colors.white,
      appBar: eshopAppBar(
        context,
        title: detail?.item.name ?? widget.title ?? '',
        // Eski `detail_page.dart`: sarlavha markazda va `primaryColor`
        // rangida.
        centerTitle: true,
        titleColor: Theme.of(context).primaryColor,
        // Oq fon ustida oq sarlavha va oq ikonka ko'rinmaydi.
        foregroundColor: Colors.black87,
        // Eski ekranda tugma shisha kvadrat ichida edi, lekin u faqat
        // galereya rasmi `AppBar` ostidan o'tgani uchun ko'rinardi. Rasm
        // endi `AppBar` ostiga kirmaydi, ya'ni oq kvadrat oq fonda
        // ko'rinmay qoladi — eski ekrandagi ikonka rangi (`black87`)
        // bilan oddiy tugma qoldirildi.
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black87),
          // `maybePop` — `pop` emas: sahifa ildiz route sifatida ochilganda
          // (shell ichida, yoki testda `home:`) `pop` Navigator'ni bo'shatib
          // yuborardi. `maybePop` bunday holatda hech narsa qilmaydi.
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: _body(settings, detail),
      // Panel faqat detal yuklangandan keyin: yuklanish va xato holatlarida
      // qo'shadigan narsa yo'q.
      bottomNavigationBar: _loading || _error != null || detail == null
          ? null
          : _cartBar(),
    );
  }

  Widget _body(MySettings settings, ProductDetail? detail) {
    // Bu ekran oq fonli — oq spinner ko'rinmaydi.
    if (_loading) {
      return EshopLoader(color: Theme.of(context).primaryColor);
    }
    final error = _error;
    if (error != null) return _errorView(error);
    if (detail == null) return const SizedBox.shrink();
    return _content(settings, detail);
  }

  // --- Xato holatlari -------------------------------------------------------

  /// Har bir xato — to'liq ekran. `404` da Retry yo'q: mahsulot o'chirilgan
  /// yoki aktiv emas, qayta so'rov baribir shu javobni qaytaradi.
  Widget _errorView(ApiException error) {
    final gone = error.status == 404;
    final noWarehouse = error.isNoRouteWarehouse;

    final String text;
    final IconData icon;
    if (gone) {
      text = tr(context, 'product_gone');
      icon = Icons.remove_shopping_cart_outlined;
    } else if (noWarehouse) {
      text = tr(context, 'product_no_warehouse');
      icon = Icons.warehouse_outlined;
    } else {
      text = error.message;
      icon = Icons.cloud_off_outlined;
    }

    return Center(
      child: GlassCard(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 56, color: Colors.grey.shade400),
            const SizedBox(height: 16),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: Colors.grey.shade800),
            ),
            const SizedBox(height: 24),
            if (gone)
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back),
                label: Text(tr(context, 'gl_back')),
              )
            else
              ElevatedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: Text(tr(context, 'gl_retry')),
              ),
          ],
        ),
      ),
    );
  }

  // --- Mazmun ---------------------------------------------------------------

  Widget _content(MySettings settings, ProductDetail detail) {
    final item = detail.item;
    final images = _galleryUrls(detail);
    final description =
        detail.description?.forLanguage(settings.locale.languageCode);
    final badges = _badges(detail);
    final files = detail.videosFirst;

    // Raqamli klaviaturada iOS'da «Return» tugmasi yo'q: usiz uni
    // yopishning yo'li qolmaydi va mijoz ekrandan chiqishga majbur
    // bo'ladi. Tananing bo'sh joyiga bosish yopadi.
    //
    // `onTapOutside` ishlatilmadi: u barmoq **tushganda** fokusni olib
    // tashlaydi, galereyaning `onTap` i esa barmoq ko'tarilganda ishlaydi
    // — o'sha paytda fokus allaqachon yo'q bo'lib, bitta bosish ham
    // klaviaturani yopib, ham to'liq ekranni ochib yuborardi.
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _dismissKeyboard,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _gallerySection(images),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                ),
                if (item.format != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    item.format!,
                    style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                  ),
                ],
                // `brandName` ko'rsatilmaydi. ERP dagi brend yozuvining
                // nomi, `men` da u hamma mahsulotda bir xil — «DJOLISMAN»,
                // ya'ni mijozga hech narsa aytmaydigan takroriy qator.
                // Eski ilova ham bu maydonni hech qayerda ishlatmagan.
                // Belgilar nom bilan narx orasida: «Xit savdo» va «36
                // mijoz sotib olgan» sotib olishga undaydigan ma'lumot,
                // ular narx kartasining ostida qolib ketmasligi kerak.
                if (badges.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: badges),
                ],
                const SizedBox(height: 20),
                _priceStockCard(detail),
                // Miqdor **pastki panelda** (`_cartBar`), tanada emas.
                // Tanada turganda u uzun sahifaning o'rtasida qolib
                // ketardi: mijoz "Savatga qo'shish" ni ko'rib turib,
                // miqdorni o'zgartirish uchun yuqoriga qaytishi kerak
                // edi. Endi ikkalasi bir joyda, doim ko'rinib turadi.
                if (detail.hasUnitSelector) ...[
                  const SizedBox(height: 20),
                  _unitSelector(detail),
                ],
                if (description != null) ...[
                  const SizedBox(height: 20),
                  _block(
                    tr(context, 'product_description'),
                    // Server Markdown yuborishi mumkin, lekin render qilish
                    // keyingi vazifa: matn xuddi kelganidek ko'rsatiladi.
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        color: Colors.grey.shade800,
                      ),
                    ),
                    icon: Icons.description_outlined,
                  ),
                ],
                if (detail.specs.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _block(tr(context, 'product_specs'), _specs(detail.specs),
                      icon: Icons.list_alt_outlined),
                ],
                if (files.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _block(tr(context, 'product_files'), _files(files),
                      icon: Icons.folder_outlined),
                ],
              ],
            ),
          ),
          ],
        ),
      ),
    );
  }

  /// Shisha kartochka — legacy mahsulot sahifasidagi bloklar bilan bir xil
  /// shakl.
  Widget _block(String title, Widget child, {IconData? icon}) => GlassCard(
        stretch: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassCardTitle(title: title, icon: icon),
            const SizedBox(height: 12),
            child,
          ],
        ),
      );

  // --- Galereya -------------------------------------------------------------

  Widget _gallerySection(List<String> images) {
    // Eski `detail_page.dart`: galereya kartaga solinmagan, butun kenglik
    // bo'ylab oq yuzada turadi va shaffof `AppBar` ostidan o'tadi. Oynali
    // orqaga tugmasi aynan shu rasm ustida ko'rinadi — kartaga solinsa,
    // tugma oq fonda ko'rinmay qoladi.
    //
    // Balandlik 450 dan 300 ga tushirildi: 450 da rasm ekranning yarmidan
    // ko'pini egallab, narx va miqdor pastga siqilib ketardi. Rasmni
    // yaqindan ko'rish endi to'liq ekranda ([_openFullScreen]).
    const galleryHeight = 300.0;

    if (images.isEmpty) {
      return Container(
        height: galleryHeight,
        width: double.infinity,
        color: Colors.white,
        alignment: Alignment.center,
        child: Icon(
          Icons.image_not_supported_outlined,
          size: 56,
          color: Colors.grey.shade400,
        ),
      );
    }

    return Column(
      children: [
        Container(
          height: galleryHeight,
          width: double.infinity,
          color: Colors.white,
          child: PageView.builder(
            controller: _gallery,
            itemCount: images.length,
            onPageChanged: (i) => setState(() => _imageIndex = i),
            itemBuilder: (context, index) => GestureDetector(
              // Rasm bosilganda to'liq ekran: kartochkada u 300 dp ga
              // sig'dirilgan, mahsulotning yorlig'idagi mayda yozuvni esa
              // shu o'lchamda o'qib bo'lmaydi.
              //
              // Klaviatura ochiq bo'lsa birinchi bosish **faqat uni
              // yopadi**: aks holda mijoz miqdorni terib bo'lib ekranni
              // bo'shatmoqchi bo'lganda kutilmaganda to'liq ekranga
              // tushib qolardi.
              onTap: () {
                if (_qtyFocus.hasFocus) {
                  _dismissKeyboard();
                  return;
                }
                _openFullScreen(images, index);
              },
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Hero(
                  tag: 'product-image-${images[index]}',
                  child: Image.network(
                    images[index],
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stack) => Icon(
                      Icons.broken_image_outlined,
                      size: 56,
                      color: Colors.grey.shade400,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (images.length > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              images.length,
              (index) => AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: _imageIndex == index ? 24 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: _imageIndex == index
                      ? Theme.of(context).primaryColor
                      : Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Galereyani to'liq ekranda ochadi, [index] dagi rasmdan boshlab.
  ///
  /// Qaytib kelganda galereya **o'sha rasmda** qoladi: to'liq ekranda
  /// varaqlab, yopgandan keyin boshiga qaytib ketishi chalg'ituvchi bo'lardi.
  Future<void> _openFullScreen(List<String> images, int index) async {
    final shown = await Navigator.of(context).push<int>(
      MaterialPageRoute<int>(
        fullscreenDialog: true,
        builder: (_) => _FullScreenGallery(images: images, initialIndex: index),
      ),
    );
    if (!mounted || shown == null || shown == _imageIndex) return;
    setState(() => _imageIndex = shown);
    if (_gallery.hasClients) _gallery.jumpToPage(shown);
  }

  List<String> _galleryUrls(ProductDetail detail) {
    final urls = <String>[];
    final main = detail.mainImage;
    void add(String? raw) {
      final url = _absoluteUrl(raw);
      if (url != null && !urls.contains(url)) urls.add(url);
    }

    if (main != null) add(main.imageUrl ?? main.mediumUrl ?? main.thumbnailUrl);
    for (final image in detail.images) {
      if (identical(image, main)) continue;
      add(image.imageUrl ?? image.mediumUrl ?? image.thumbnailUrl);
    }
    // Galereya bo'sh bo'lsa — mahsulotning o'z rasmi. Kichik (qirqilgan)
    // nusxa emas: `displayImageUrl` to'liq rasmni afzal ko'radi.
    if (urls.isEmpty) add(detail.item.displayImageUrl);
    return urls;
  }

  /// Server-relative yo'l (`/files/...`) absolute havolaga aylantiriladi;
  /// absolute (presigned S3) havola o'zgarmaydi.
  String? _absoluteUrl(String? raw) {
    final url = raw?.trim();
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    return url.startsWith('/')
        ? '${ApiConfig.baseUrl}$url'
        : '${ApiConfig.baseUrl}/$url';
  }

  // --- Narx, qoldiq, badge --------------------------------------------------

  Widget _priceStockCard(ProductDetail detail) {
    final item = detail.item;
    final buyable = item.isBuyable;

    // Narx va qoldiq eski mahsulot ekranidagidek shisha kartochkada; narxsiz
    // mahsulot esa qizil yuzada — eski ekranda ham shoshilinch blok rangli
    // yuza bilan ajralib turardi.
    return GlassCard(
      stretch: true,
      tint: buyable ? null : Colors.red,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (buyable)
            // Eski ekrandagi tartib: chapda "Narx" yorlig'i va katta narx,
            // o'ngda esa qoldiq chipi.
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(context, 'price'),
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        _money.format(item.unitPrice!),
                        if (currencyLabel(item.currencyId).isNotEmpty)
                          currencyLabel(item.currencyId),
                      ].join(' '),
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).primaryColor,
                      ),
                    ),
                  ],
                ),
                _stockChip(item.stock),
              ],
            )
          else
            // `unitPrice == null` — shartnoma bo'yicha "mavjud emas": bunday
            // qator baribir `409 ESHOP_NO_PRICE` bilan rad etiladi.
            Row(
              children: [
                Icon(Icons.block, size: 20, color: Colors.red.shade400),
                const SizedBox(width: 8),
                Text(
                  tr(context, 'product_no_price'),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Colors.red.shade400,
                  ),
                ),
              ],
            ),
          if (!buyable && item.stockText != null) ...[
            const SizedBox(height: 8),
            // Narxsiz mahsulotda chip chizilmaydi (o'ng tomon bo'sh), shuning
            // uchun qoldiq holati shu yerda — **soni emas**, faqat bor-yo'qligi.
            Text(
              tr(context, (item.stock ?? 0) > 0 ? 'exist_in_wh' : 'not_in_stock'),
              style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
            ),
          ],
        ],
      ),
    );
  }

  /// Qoldiq chipi — eski ekrandagi yashil/qizil kvadratcha.
  ///
  /// **Soni ko'rsatilmaydi**, faqat bor-yo'qligi: egasining qarori
  /// (2026-10-24), eski ilovada ham «Available in warehouse» yozilgan,
  /// son emas. Server `stockText` ni beradi, lekin u ekranga chiqmaydi.
  Widget _stockChip(double? stock) {
    final has = (stock ?? 0) > 0;
    final color = has ? Colors.green : Colors.red;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Icon(
            has ? Icons.check_circle : Icons.cancel,
            color: color,
            size: 20,
          ),
          const SizedBox(height: 4),
          Text(
            tr(context, has ? 'exist_in_wh' : 'not_in_stock'),
            style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
          ),
        ],
      ),
    );
  }

  List<Widget> _badges(ProductDetail detail) {
    final item = detail.item;
    final customers = item.orderedByCustomers30d ?? 0;
    return [
      // «Keshbek N%» faqat kurs noma'lum bo'lsa (404 / `rate: null`): kurs
      // bor paytda pastki paneldagi «Keshbek: X UZS» uni takrorlardi.
      // `cashbackExtraPercent` allaqachon `cashbackPercent` ichida.
      if (item.hasCashback && !_cashbackRateKnown)
        _badge(
          trp(context, 'product_cashback_badge',
              {'percent': formatQty(item.cashbackPercent!)}),
          Colors.green,
        ),
      if (item.hasExtraCashback)
        _badge(
          trp(context, 'product_cashback_today',
              {'percent': formatQty(item.cashbackExtraPercent!)}),
          Colors.amber,
        ),
      if (item.featured) _badge(tr(context, 'product_featured'), Colors.orange),
      if (item.bestseller) _badge(tr(context, 'product_bestseller'), Colors.deepPurple),
      // `1` ko'rsatilmaydi: bitta mijozni oshkor qilmaslik uchun chegara 2 (Q25).
      if (customers >= 2) _badge(
          trp(context, 'product_bought_by', {'count': customers}),
          Colors.teal,
        ),
    ];
  }

  Widget _badge(String text, MaterialColor color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color.shade700,
          ),
        ),
      );

  // --- Birlik tanlagich -----------------------------------------------------

  Widget _unitSelector(ProductDetail detail) => _block(
        tr(context, 'product_unit'),
        icon: Icons.straighten_outlined,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final unit in detail.units)
              ChoiceChip(
                label: Text(unit.name),
                selected: _unit?.uomId == unit.uomId,
                onSelected: (_) => _selectUnit(unit),
              ),
          ],
        ),
      );

  /// Birlikni tanlaydi va miqdorni **qadamga qaytaradi**.
  ///
  /// Bir birlik uchun kiritilgan miqdor boshqasida ma'nosiz: "2 кор" dan "2
  /// шт" ga jimgina o'tib ketish mijoz kutgan narsa emas, "0.5 кг" esa paket
  /// birligida umuman qabul qilinmaydi.
  void _selectUnit(ProductUnit unit) {
    if (_unit?.uomId == unit.uomId) return;
    setState(() => _unit = unit);
    _setQty(_qtyInCartOrStep());
  }

  /// Shu mahsulot savatda shu birlikda turgan bo'lsa — o'sha miqdor, aks holda
  /// bir qadam ("кг" bilan sotiladigan mahsulotda `1` emas, `0.001`).
  ///
  /// Nega savatdagi miqdor ko'rsatiladi: `CartStore.addOrUpdate` bir xil
  /// mahsulot va birlik uchun qatorni **almashtiradi**, qo'shmaydi. Stepper
  /// har safar `1` dan boshlansa, savatda 3 quti turgan mijoz yana 2 qo'shib,
  /// jami 5 bo'ladi deb o'ylaydi-yu, savatda 2 qolib ketadi. Hozirgi miqdorni
  /// ko'rsatsak, tugma "qo'shish" emas, "shu miqdorga o'rnatish" bo'lib
  /// o'qiladi va ekranda nima bo'layotgani ko'rinib turadi.
  double _qtyInCartOrStep() {
    final line = _lineFor(1);
    if (line != null) {
      final existing = _cart?.lineFor(line.productId, line.uomId);
      if (existing != null) return existing.qty;
    }
    return _step;
  }

  // --- Savatga qo'shish -----------------------------------------------------

  /// Stepper qadami: savat ekranidagi qoida bilan bir xil ([stepForLine]).
  double get _step {
    final line = _lineFor(1);
    return line == null ? 1 : stepForLine(line);
  }

  /// Hozirgi tanlovdan savat qatorini yasaydi; qator savatga tushmasa `null`.
  ///
  /// `unitPrice == null` bo'lgan mahsulot savatga **tushmaydi** (§10): bunday
  /// qator checkout'da `409 ESHOP_NO_PRICE` oladi (§6.3), shuning uchun u
  /// savatgacha ham bormasligi kerak.
  ///
  /// [CartLine.unitPrice] — **baza birligining** narxi (§3) va aynan shu
  /// holida saqlanadi: [factor] ga ko'paytirilmaydi, summani
  /// [CartLine.amount] o'zi `qty × factor × unitPrice` deb hisoblaydi.
  CartLine? _lineFor(double qty) {
    final detail = _detail;
    if (detail == null) return null;
    final item = detail.item;
    final price = item.unitPrice;
    if (price == null) return null;

    final selected = _unit;
    final sales = item.salesUnit;
    final int uomId;
    final String uomName;
    final double factor;
    final bool base;
    if (selected != null) {
      uomId = selected.uomId;
      uomName = selected.name;
      factor = selected.factor;
      base = selected.base;
    } else if (sales != null) {
      // Tanlagich yo'q (birlik bitta yoki `units[]` kelmagan) — mahsulot
      // **aslida sotiladigan** birlik serverning `salesUnit` ida.
      uomId = sales.uomId;
      uomName = sales.name;
      factor = sales.factor;
      base = sales.base;
    } else if (detail.units.length == 1) {
      final only = detail.units.first;
      uomId = only.uomId;
      uomName = only.name;
      factor = only.factor;
      base = only.base;
    } else {
      // Na `salesUnit`, na `units[]`: mahsulot baza birligida sotiladi va
      // uning `uomId` si javobda yo'q — serverda `uomId` siz qator ham baza
      // birligi deb o'qiladi (§7), shuning uchun `0` shu holatning belgisi.
      uomId = 0;
      uomName = item.baseUomName ?? '';
      factor = 1;
      base = true;
    }

    return CartLine(
      productId: item.id,
      name: item.name,
      uomId: uomId,
      uomName: uomName,
      factor: factor,
      base: base,
      qty: qty,
      unitPrice: price,
      currencyId: item.currencyId,
      stock: item.stock,
      // Savat qatorida rasm ko'rsatiladi, savat esa katalogsiz ham
      // ochiladi — shuning uchun havola qator bilan birga saqlanadi.
      imageUrl: item.tileImageUrl,
    );
  }

  /// Miqdorni o'rnatadi va maydonni shu qiymatga tenglashtiradi.
  void _setQty(double qty) {
    if (!mounted) return;
    final text = formatQty(qty);
    setState(() {
      _qty = qty;
      _qtyField.text = text;
      _appliedQty = text;
    });
  }

  /// Maydondagi matnni o'qiydi va hozirgi miqdorni qaytaradi.
  ///
  /// Tugmani bosish fokusni olib qo'ymaydi, shuning uchun "savatga" bosilganda
  /// ham shu yerdan o'tiladi — aks holda kiritilgan miqdor e'tiborsiz qolardi.
  ///
  /// Bo'sh yoki o'qilmaydigan matn **jimgina `0` ga aylanmaydi**: maydon
  /// oldingi miqdorga qaytadi (mijoz shunchaki tahrirni tugatmagan).
  double _readQty() {
    final text = _qtyField.text.trim();
    if (text == _appliedQty) return _qty;
    // Vergul ham qabul qilinadi: raqam klaviaturasi ru/uz da vergul beradi.
    final parsed = double.tryParse(text.replaceAll(',', '.'));
    if (parsed == null) {
      _setQty(_qty);
      return _qty;
    }
    _appliedQty = text;
    if (mounted) setState(() => _qty = parsed);
    return parsed;
  }

  /// Miqdorni bir qadamga suradi va 3 kasrda yumaloqlaydi (savat ekranidagidek:
  /// `0.001` ni ketma-ket qo'shish `0.30000000000000004` berib qo'yardi).
  static double _shifted(double qty, double step) =>
      double.parse((qty + step).toStringAsFixed(3));

  /// Qatorni savatga beradi.
  ///
  /// Qoidalarni [CartStore] tekshiradi va rad etgan miqdor uchun xabari tayyor
  /// bo'ladi (masalan paketdagi kasr miqdor) — shuning uchun o'z matnimiz
  /// yozilmaydi, store'ning xabari ko'rsatiladi.
  ///
  /// Qoldiqdan oshgan miqdor **to'smaydi**: server qoldiqni tekshirmaydi va
  /// bunday buyurtmani qabul qiladi (Q117), panel faqat ogohlantiradi.
  /// Raqamli klaviaturani yopadi va maydondagi qiymatni o'qib oladi.
  void _dismissKeyboard() {
    if (!_qtyFocus.hasFocus) return;
    // Fokusni olib tashlash `_onQtyFocusChanged` ni ishga tushiradi, u esa
    // terilgan matnni miqdorga aylantiradi.
    _qtyFocus.unfocus();
  }

  Future<void> _addToCart() async {
    final store = _cart;
    if (store == null) return;
    // Tugma klaviatura ochiq turganda bosilishi mumkin: avval yopiladi,
    // aks holda u savat ekranining ustida qolib ketardi.
    _dismissKeyboard();
    final line = _lineFor(_readQty());
    if (line == null) return;
    try {
      await store.addOrUpdate(line);
      if (!mounted) return;
      _snack(
        trp(context, 'product_added_to_cart', {
          'qty': formatQty(line.qty),
          'unit': line.uomName,
        }),
      );
    } on ArgumentError catch (error) {
      if (!mounted) return;
      _snack(error.message?.toString() ?? tr(context, 'gl_qty_rejected'));
    }
  }

  void _snack(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Eski ekrandagi yashil «Keshbek: N» (§22.17 2-qism): tanlangan birlik va
  /// miqdorning keshbegi, serverning formulasi bilan ([cashbackForLine]).
  /// Har `−` / `+` da qayta hisoblanadi.
  ///
  /// Kurs noma'lum (endpoint `404` yoki `rate: null`), valyuta boshqa,
  /// mahsulotda foiz yo'q yoki miqdor `0` — qator yo'q: foiz baribir
  /// yuqoridagi belgilarda turibdi, summa o'ylab topilmaydi.
  bool get _cashbackRateKnown {
    final rate = widget.cashbackRate?.value;
    return rate != null && rate.enabled != false && rate.rate != null;
  }

  Widget? _cashbackAmount(CartLine line) {
    final item = _detail?.item;
    final rate = widget.cashbackRate?.value;
    final multiplier = rate?.rate;
    if (item == null || rate == null || multiplier == null) return null;
    if (rate.enabled == false || !item.hasCashback || !(line.qty > 0)) {
      return null;
    }
    final order = rate.orderCurrencyId;
    if (order != null && line.currencyId != null && order != line.currencyId) {
      return null;
    }
    final cashback = cashbackForLine(
      line,
      rate: multiplier,
      percent: item.cashbackPercent,
      extraPercent: item.cashbackExtraPercent,
    );
    if (cashback == null) return null;
    return Text(
      trp(context, 'cashback_amount', {
        'amount': formatCashback(cashback.amount, rate.cashbackCurrencyId),
      }),
      key: const ValueKey('product-cashback-amount'),
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: Colors.green.shade800,
      ),
    );
  }

  /// Pastdagi yopishib turuvchi panel: stepper va "Savatga qo'shish".
  ///
  /// Narxsiz mahsulotda panelning o'zi yo'q — qator savatga tushmaydi (§10) va
  /// kartochkada allaqachon "Narx yo'q" yozilgan.
  Widget? _cartBar() {
    final line = _lineFor(_qty);
    if (line == null) return null;
    final step = stepForLine(line);
    final previous = _shifted(_qty, -step);

    // Panel ham devor qog'ozi ustida turadi: eski ekranlardagi oq `0.4`
    // pastki panel (`EshopBottomBar` o'zi `SafeArea` qo'yadi).
    return EshopBottomBar(
      // Panel ichida miqdor maydoni bor: klaviatura ochilganda u
      // ko'rinmay qolmasligi kerak.
      liftForKeyboard: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (line.exceedsStock) ...[
            _stockWarning(line),
            const SizedBox(height: 8),
          ],
          // Yuqori qator: chapda jami, **o'ngda miqdor**. Boshqaruv o'ng
          // tomonda turgani ataylab — ko'pchilik telefonni o'ng qo'lda
          // ushlaydi va bosh barmoq o'ng chetga yaqinroq yetadi. Summa
          // esa faqat o'qiladi, unga yetib borish shart emas.
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(context, 'gl_summa'),
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    // Jamini `CartLine` hisoblaydi (miqdor x faktor x narx) —
                    // ekran o'z formulasini yozmaydi.
                    [
                      _money.format(line.amount),
                      if (currencyLabel(line.currencyId).isNotEmpty)
                        currencyLabel(line.currencyId),
                    ].join(' '),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).primaryColor,
                    ),
                  ),
                  if (_cashbackAmount(line) case final cashback?) cashback,
                ],
              ),
              const Spacer(),
              _stepper(line, step, previous),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const ValueKey('product-add'),
              // Savat hali qurilmagan (prefs kutilyapti) — qator
              // yo'qolib ketmasligi uchun tugma shu paytda o'chirilgan.
              onPressed: _cart == null ? null : _addToCart,
              icon: const Icon(Icons.add_shopping_cart, size: 18),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              label: Text(
                tr(context, 'product_add_to_cart'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Miqdor boshqaruvi — pastki panelda, "Savatga qo'shish" ning ustida.
  ///
  /// Eski ekranda tugmalar 56x56 edi va stepper butun kenglikni egallardi,
  /// chunki u tanadagi alohida kartada turardi. Panelda yoniga jami summa
  /// ham sig'ishi kerak, shuning uchun o'lchamlar kichraytirildi: tugmalar
  /// 44x44, o'rtadagi maydon esa belgilangan kenglikda (`Expanded` panelda
  /// ishlamaydi — qator cheksiz kenglikda o'lchanadi).
  Widget _stepper(CartLine line, double step, double previous) => Row(
        children: [
          _stepButton(
            key: const ValueKey('product-dec'),
            icon: Icons.remove,
            tooltip: tr(context, 'gl_decrease'),
            // Noldan past miqdorni store rad etardi — tugma o'chiriladi.
            onPressed: previous <= 0
                ? null
                : () {
                    _qtyTouched = true;
                    _setQty(_shifted(_readQty(), -step));
                  },
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 72,
            child: GlassSlot(
              opacity: 0.8,
              borderColor: Colors.grey.shade300,
              child: SizedBox(
                height: 44,
                child: Center(
                  child: TextField(
                key: const ValueKey('product-qty'),
                controller: _qtyField,
                focusNode: _qtyFocus,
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
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                    onSubmitted: (_) => _readQty(),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _stepButton(
            key: const ValueKey('product-inc'),
            icon: Icons.add,
            tooltip: tr(context, 'gl_increase'),
            onPressed: () {
              _qtyTouched = true;
              _setQty(_shifted(_readQty(), step));
            },
          ),
        ],
      );

  /// `primaryColor` tugma, 44x44 (eski ekranda 56x56 edi — panelga
  /// ko'chirilgach kichraytirildi).
  Widget _stepButton({
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: enabled
              ? Theme.of(context).primaryColor
              : Colors.grey.shade300,
          borderRadius: BorderRadius.circular(12),
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.2),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(12),
            onTap: onPressed,
            child: Icon(
              icon,
              color: enabled ? Colors.white : Colors.grey.shade500,
              size: 24,
            ),
          ),
        ),
      ),
    );
  }

  /// Qoldiqdan oshgan miqdor haqida **ogohlantirish**: qo'shish to'smaydi,
  /// server qoldiqni tekshirmaydi va buyurtmani qabul qiladi (Q117).
  Widget _stockWarning(CartLine line) => Container(
        width: double.infinity,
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
                // Qoldiq soni bu yerda ham yozilmaydi (egasining qarori,
                // 2026-10-24): mijoz omborda nechta borligini bilmasligi
                // kerak, faqat so'ragani yetmasligini.
                tr(context, 'gl_stock_warning'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.amber.shade900,
                    ),
              ),
            ),
          ],
        ),
      );

  // --- Xususiyatlar ---------------------------------------------------------

  Widget _specs(List<ProductSpec> specs) {
    // Guruhsiz xususiyatlar bitta umumiy bo'limda; guruhlar server tartibida.
    final groups = <String?, List<ProductSpec>>{};
    for (final spec in specs) {
      if (spec.name == null && spec.value == null) continue;
      groups.putIfAbsent(spec.group, () => <ProductSpec>[]).add(spec);
    }

    final rows = <Widget>[];
    for (final entry in groups.entries) {
      if (entry.key != null) {
        if (rows.isNotEmpty) rows.add(const SizedBox(height: 12));
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              entry.key!,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        );
      }
      rows.addAll(entry.value.map(_specRow));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }

  Widget _specRow(ProductSpec spec) {
    final swatch = spec.type?.toUpperCase() == 'COLOR'
        ? _swatchColor(spec.colorCode)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              spec.name ?? '',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
            ),
          ),
          const SizedBox(width: 12),
          if (swatch != null) ...[
            Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: swatch,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: Colors.grey.shade400),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              spec.value ?? '',
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  /// `#RRGGBB`, `RRGGBB` yoki `#AARRGGBB`; tanilmagan qiymat — kvadrat yo'q
  /// (tur noma'lum bo'lsa qiymat oddiy matn bo'lib qoladi).
  Color? _swatchColor(String? code) {
    var hex = code?.trim() ?? '';
    if (hex.startsWith('#')) hex = hex.substring(1);
    if (hex.length == 6) hex = 'FF$hex';
    if (hex.length != 8) return null;
    final value = int.tryParse(hex, radix: 16);
    return value == null ? null : Color(value);
  }

  // --- Fayllar --------------------------------------------------------------

  Widget _files(List<ProductFile> files) => Column(
        children: [
          for (final file in files)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(_fileIcon(file), color: Theme.of(context).primaryColor),
              title: Text(
                file.name ?? tr(context, 'product_file_default'),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              subtitle: file.type == null ? null : Text(file.type!),
              trailing: file.url == null
                  ? null
                  : const Icon(Icons.open_in_new, size: 18),
              onTap: file.url == null ? null : () => _openFile(file),
            ),
        ],
      );

  IconData _fileIcon(ProductFile file) => switch (file.type?.toUpperCase()) {
        'VIDEO' => Icons.play_circle_outline,
        'PDF' => Icons.picture_as_pdf_outlined,
        'IMAGE' => Icons.image_outlined,
        _ => Icons.insert_drive_file_outlined,
      };

  /// Faylni tashqi ilovada ochadi.
  ///
  /// Havola **hech qachon diskka cache qilinmaydi**: presigned manzil 60
  /// daqiqadan keyin o'ladi va saqlangan nusxa foydalanuvchiga ishlamaydigan
  /// fayl ko'rsatadi. Shuning uchun u faqat shu yerda, detal javobidan
  /// o'qilgan holda ishlatiladi va `Authorization` headerisiz ochiladi.
  Future<void> _openFile(ProductFile file) async {
    final url = _absoluteUrl(file.url);
    if (url == null) return;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }
}

/// Rasmni to'liq ekranda, yaqinlashtirib ko'rish.
///
/// Qo'shimcha paket olinmadi: `InteractiveViewer` Flutter'ning o'zida bor va
/// shu ekran uchun yetarli — surish, chimdib kattalashtirish va ikki marta
/// bosish. Mahsulot yorlig'idagi tarkib va ishlatish qoidasi mayda yozilgan,
/// ularni 450 dp lik galereyada o'qib bo'lmaydi.
class _FullScreenGallery extends StatefulWidget {
  const _FullScreenGallery({required this.images, required this.initialIndex});

  final List<String> images;
  final int initialIndex;

  @override
  State<_FullScreenGallery> createState() => _FullScreenGalleryState();
}

class _FullScreenGalleryState extends State<_FullScreenGallery>
    with SingleTickerProviderStateMixin {
  late final PageController _pages;
  late int _index = widget.initialIndex;

  /// Har rasmning o'z transformatsiyasi — varaqlaganda zoom tashlanadi.
  final Map<int, TransformationController> _zoom = {};

  /// Ikki marta bosishdagi animatsiya.
  ///
  /// `initState` da quriladi, dangasa `late final` bilan emas: mijoz hech
  /// qachon ikki marta bosmasa, dangasa maydon birinchi marta `dispose()`
  /// da o'qilardi va o'sha yerda `AnimationController` qurish «deactivated
  /// widget» xatosini berardi.
  late final AnimationController _anim;
  Animation<Matrix4>? _zoomAnim;

  @override
  void initState() {
    super.initState();
    _pages = PageController(initialPage: widget.initialIndex);
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
  }

  @override
  void dispose() {
    _pages.dispose();
    _anim.dispose();
    for (final c in _zoom.values) {
      c.dispose();
    }
    super.dispose();
  }

  TransformationController _controllerFor(int index) =>
      _zoom.putIfAbsent(index, TransformationController.new);

  /// Ikki marta bosish: 1x ↔ 2.5x, bosilgan nuqta markazda qoladi.
  void _toggleZoom(int index, Offset position) {
    final controller = _controllerFor(index);
    final zoomed = controller.value.getMaxScaleOnAxis() > 1.01;
    final target = zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translateByDouble(-position.dx * 1.5, -position.dy * 1.5, 0, 1)
          ..scaleByDouble(2.5, 2.5, 2.5, 1));

    _zoomAnim = Matrix4Tween(begin: controller.value, end: target)
        .animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic))
      ..addListener(() => controller.value = _zoomAnim!.value);
    _anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      // Fonda qora, shuning uchun status bar belgilari oq bo'lishi kerak.
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        leading: IconButton(
          key: const ValueKey('image-close'),
          icon: const Icon(Icons.close),
          // Qaysi rasmda to'xtagani chaqiruvchiga qaytariladi.
          onPressed: () => Navigator.of(context).pop(_index),
          tooltip: tr(context, 'gl_close'),
        ),
        title: widget.images.length > 1
            ? Text(
                '${_index + 1} / ${widget.images.length}',
                style: const TextStyle(fontSize: 16),
              )
            : null,
        centerTitle: true,
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: widget.images.length,
        onPageChanged: (i) {
          // Oldingi rasmning zoomi tashlanadi: qaytib kelganda u
          // kattalashgan holda turishi kutilmagan bo'lardi.
          _controllerFor(_index).value = Matrix4.identity();
          setState(() => _index = i);
        },
        itemBuilder: (context, index) => GestureDetector(
          onDoubleTapDown: (d) => _toggleZoom(index, d.localPosition),
          // `onDoubleTap` bo'sh bo'lsa ham kerak: usiz `onDoubleTapDown`
          // umuman chaqirilmaydi.
          onDoubleTap: () {},
          child: InteractiveViewer(
            transformationController: _controllerFor(index),
            minScale: 1,
            maxScale: 5,
            child: Center(
              child: Hero(
                tag: 'product-image-${widget.images[index]}',
                child: Image.network(
                  widget.images[index],
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stack) => const Icon(
                    Icons.broken_image_outlined,
                    size: 56,
                    color: Colors.white54,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
