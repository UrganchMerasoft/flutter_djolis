import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../../api/consignment_api.dart';
import '../../api/notifications_api.dart';
import '../../core/api_config.dart';
import '../../core/api_exception.dart';
import '../../core/eshop_runtime.dart';
import '../../core/l10n.dart';
import '../../core/mysettings.dart';
import '../../core/parsing.dart';
import '../../models/app_notification.dart';
import '../../models/story.dart';
import 'eshop_consignment_page.dart';
import 'eshop_theme.dart';

/// Yangi `/eshop` backendining bildirishnomalar ekrani: tepada storylar
/// (§14), pastida feed (§13).
///
/// ## Nega ekran ochilishida majburiy yangilanadi
///
/// Invoice sababli bo'lgan status o'zgarishlari (`ACCEPTED` → `PROCESSING` →
/// `COMPLETED` / `CANCELLED`) **umuman** push ham, feed qatori ham bermaydi,
/// `ORDER_RETURNED` esa hech qachon yuborilmaydi (N14, Q77): faqat buyurtma
/// yaratilishi va ofis qo'lda ko'chirgan statuslar xabar qiladi. Ya'ni
/// bildirishnoma kelishini kutib turgan feed jimgina eskirib qolardi —
/// mijoz ekranni ochadi, lekin eski ro'yxatni ko'radi. Shuning uchun
/// [initState] da ham, pastga tortishda ham ro'yxat serverdan qayta
/// o'qiladi va push kelishi hech qayerda shart qilib qo'yilmagan.
///
/// ## Nega yangiliklar karuseli yo'q
///
/// Eski ilovaning "Yangiliklar" bloki (`tezol_news`: caption, picture, dark
/// caption) **ataylab tashlangan** — uning o'rnini storylar egalladi va
/// yangiliklar endpointi umuman qurilmaydi (Q143, yakuniy; §14). Ofisning
/// mijozga yozgan matni endi `BROADCAST` bildirishnomasi bo'lib shu feedga
/// tushadi. Karuselni "unutib qoldirilgan" deb qaytarib qo'ymang: u ortida
/// server tomoni yo'q.
///
/// ## Nega video-bildirishnoma pleyeri yo'q
///
/// Eski `notif.video_url` → `ReelsView` yo'li ham tashlangan: ofis
/// broadcastga faqat rasm (`imageUrl`) qo'ya oladi, `mediaUrl` / `mediaType`
/// maydonlari qatorda bor-u, broadcast ekrani ularni to'ldira olmaydi (N12,
/// Q78). Shuning uchun bu ekranda video pleyer yo'q — qator rasmni
/// ko'rsatadi. Video stories uchun pleyer bor (§14 da `mediaType = VIDEO`
/// rasman mavjud), bildirishnoma qatori uchun emas.
///
/// ## Qatorni bosish nima qiladi
///
/// Bosish qatorni **o'qilgan** qilib belgilaydi (`POST /{id}/read`,
/// idempotent). `referenceType` bo'yicha ekranga o'tish (`SALES_ORDER` →
/// buyurtma detali, `DEBT_PAYMENT` → qarz ekrani, §13) bu yerdan
/// chaqirilmaydi: bu ekranda `OrdersApi` ham, marshrutlar hosti ham yo'q va
/// ularni shu fayl uchun yaratish ikkinchi, mustaqil sessiya ochardi. Qator
/// bosilishi baribir **hamma** turda ishlaydi — hatto `referenceType` noma'lum
/// bo'lsa ham — chunki o'qilgan deb belgilash navigatsiyaga bog'liq emas.
/// `BROADCAST` ning "oddiy detal ko'rinishi" (sarlavha, rasm, matn, sana)
/// qatorning o'zida to'liq chiziladi: serverda yuklab olinadigan boshqa narsa
/// yo'q (§13).
///
/// ## Nega FCM tokeni bu yerda ro'yxatdan o'tmaydi
///
/// `POST /eshop/fcm-token/register` **login**dan keyin, `/remove` esa
/// **logout**da chaqiriladi (§13). Ekran ochilishiga bog'lab qo'yilsa,
/// token ekran ochilmaguncha serverga bormasdi va chiqib ketgan
/// foydalanuvchining qurilmasi pushni olishda davom etardi. Shuning uchun
/// bu fayl [NotificationsApi.registerFcmToken] ni ham,
/// [NotificationsApi.removeFcmToken] ni ham chaqirmaydi.
class EshopNotificationsPage extends StatefulWidget {
  const EshopNotificationsPage({super.key, this.api, this.consignmentApi});

  /// Nomli marshrut: push bosilganda `firebase_api.dart` shu yerga olib
  /// keladi. Push tanasining o'zi hujjatlashtirilmagan (Q151), shuning uchun
  /// chuqur havola aniq qatorga emas, tasmaning o'ziga boradi va tasma
  /// ochilganda qayta o'qiladi.
  static const String route = '/eshop-notifications';

  /// Testlar o'z klientini beradi; `null` bo'lsa [Eshop.instance] ustida
  /// quriladi.
  final NotificationsApi? api;

  /// Konsignatsiya detali uchun (§23). `null` bo'lsa o'sha ekran o'z
  /// klientini [Eshop.instance] ustida quradi.
  final ConsignmentApi? consignmentApi;

  @override
  State<EshopNotificationsPage> createState() => _EshopNotificationsPageState();
}

class _EshopNotificationsPageState extends State<EshopNotificationsPage> {
  /// §13 dagi default bilan bir xil.
  static const int _pageSize = 20;

  NotificationsApi? _api;

  final List<AppNotification> _items = <AppNotification>[];

  /// Optimistik "o'qildi" qoplamasi: model o'zgarmas, shuning uchun server
  /// javobini kutmasdan qo'yilgan belgi shu yerda saqlanadi. Xato bo'lsa
  /// id shu to'plamdan olib tashlanadi va qator yana o'qilmagan bo'ladi.
  final Set<int> _readLocally = <int>{};

  List<Story> _stories = const <Story>[];

  /// Keyingi so'raladigan sahifa raqami.
  int _nextPage = 0;

  /// Oxirgi sahifa to'liq keldimi: javobda jami son ekranga chiqmaydi,
  /// shuning uchun "yana bor" to'liq sahifa bo'yicha aniqlanadi.
  bool _hasMore = true;

  bool _loading = false;

  /// Hech bo'lmasa bitta muvaffaqiyatli javob keldimi: xato butun ekranni
  /// egallaydimi yoki banner bo'lib chiqadimi — shunga bog'liq.
  bool _loadedOnce = false;

  bool _markingAll = false;

  ApiException? _error;

  /// Foydalanuvchi yopgan xato. Obyektning o'zi eslanadi, bayroq emas:
  /// keyingi yangilash yangi xato bersa, banner qaytib chiqishi kerak.
  ApiException? _dismissedError;

  @override
  void initState() {
    super.initState();
    final injected = widget.api;
    if (injected != null) {
      _api = injected;
      _reloadAll();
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
    setState(() => _api = NotificationsApi(eshop.client));
    await _reloadAll();
  }

  /// Ekran ochilishi va pastga tortish — yagona yuklash nuqtalari (N14, Q77:
  /// pushni kutish mumkin emas, sinf izohiga qarang).
  Future<void> _reloadAll() =>
      Future.wait<void>([_loadStories(), _fetch(replace: true)]);

  /// `GET /eshop/stories` (§14).
  ///
  /// Strip qo'shimcha blok: uning xatosi butun ekranni ham, bannerni ham
  /// egallamaydi — aks holda storylar yiqilgani uchun mijoz o'z
  /// bildirishnomalarini o'qiy olmay qolardi. Xato bo'lsa oldingi ro'yxat
  /// joyida qoladi (birinchi yuklashda u bo'sh, ya'ni strip chizilmaydi).
  Future<void> _loadStories() async {
    final api = _api;
    if (api == null) return;
    try {
      final stories = await api.stories();
      if (!mounted) return;
      setState(() => _stories = stories);
    } on ApiException catch (e) {
      debugPrint('stories: $e');
    }
  }

  /// `GET /eshop/notifications?page=&size=` (§13).
  Future<void> _fetch({required bool replace}) async {
    final api = _api;
    if (api == null || _loading) return;
    final page = replace ? 0 : _nextPage;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final batch = await api.list(page: page, size: _pageSize);
      if (!mounted) return;
      setState(() {
        if (replace) {
          _items.clear();
          // Server `isRead` ni o'zi qaytaradi — eski optimistik qoplama
          // yangi javob ustiga qolib ketmasligi kerak.
          _readLocally.clear();
        }
        // Server eng yangisini birinchi qaytaradi va boshqa sort parametri
        // yo'q (§13) — ro'yxat shu tartibda chiziladi, qayta saralanmaydi.
        _items.addAll(batch);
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

  bool _isRead(AppNotification n) =>
      n.isRead == true || _readLocally.contains(n.id);

  bool get _hasUnread => _items.any((n) => !_isRead(n));

  /// `POST /eshop/notifications/{id}/read` (idempotent, §13).
  ///
  /// Belgi darhol qo'yiladi, lekin chaqiruv yiqilsa **qaytariladi**: aks
  /// holda qator o'qilgan bo'lib ko'rinardi-yu, serverda o'qilmagan bo'lib
  /// qolardi va badge keyingi ochilishda yana ko'tarilib, mijoz qaysi
  /// xabarni ko'rmaganini topa olmasdi.
  /// Qator bosilganda: **o'qilgan** deb belgilanadi va — konsignatsiya
  /// qatorida — yetkazma detali ochiladi (§23, 2026-11-09).
  ///
  /// ## Nega faqat konsignatsiya
  ///
  /// Bu ekranda marshrutlar hosti yo'q (fayl sarlavhasiga qarang), shuning
  /// uchun `SALES_ORDER` va `DEBT_PAYMENT` hamon bu yerdan ochilmaydi:
  /// ularga `OrdersApi` va boshqa ekranlarning holati kerak.
  /// [EshopConsignmentDetailPage] esa o'z klientini **o'zi** quradi, ya'ni
  /// unga hech qanday host kerak emas — shu sababli u istisno.
  ///
  /// O'qilgan deb belgilash navigatsiyaga **bog'liq emas**: u avval
  /// bajariladi va yiqilsa ham ekran baribir ochiladi.
  Future<void> _onTap(AppNotification n) async {
    await _markRead(n);
    if (!mounted) return;
    final id = n.referenceId;
    if (!n.opensConsignment || id == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EshopConsignmentDetailPage(
          transferId: id,
          api: widget.consignmentApi,
        ),
      ),
    );
  }

  Future<void> _markRead(AppNotification n) async {
    final api = _api;
    if (api == null || _isRead(n)) return;
    setState(() => _readLocally.add(n.id));
    try {
      await api.markRead(n.id);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _readLocally.remove(n.id));
      _say(trp(context, 'notif_mark_read_failed', {'message': e.message}));
    }
  }

  /// `POST /eshop/notifications/read-all` (§13).
  ///
  /// Server **hamma** qatorni belgilaydi, shu jumladan hali yuklanmaganini
  /// ham; bu yerda esa faqat ekrandagi qatorlarning belgisi olinadi.
  Future<void> _markAllRead() async {
    final api = _api;
    if (api == null || _markingAll) return;
    final previous = Set<int>.from(_readLocally);
    setState(() {
      _markingAll = true;
      _readLocally.addAll(_items.map((n) => n.id));
    });
    try {
      await api.markAllRead();
      if (!mounted) return;
      setState(() => _markingAll = false);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _readLocally
          ..clear()
          ..addAll(previous);
        _markingAll = false;
      });
      _say(trp(context, 'notif_mark_all_failed', {'message': e.message}));
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _openStory(int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _StoryViewerPage(stories: _stories, initialIndex: index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return EshopScaffold(
      appBar: eshopAppBar(
        context,
        title: tr(context, 'warnings'),
        centerTitle: true,
        actions: [
          // Faqat o'qilmagan qator bo'lsa: hamma qator o'qilgan bo'lsa bu
          // tugma hech narsani o'zgartirmas, shunchaki bitta chaqiruv
          // yuborardi.
          //
          // O'qilmaganlar soni `GET /eshop/notifications/unread-count` dan
          // **so'ralmaydi**: ro'yxatning o'zida `isRead` bor, ikkinchi
          // chaqiruv esa birinchisi bilan ziddiyatga tushib, tugma
          // ko'rinib-ko'rinmay turardi. Badge (shell) uchun o'sha endpoint
          // o'z joyida ishlatiladi.
          if (_hasUnread)
            IconButton(
              key: const Key('notifications-mark-all'),
              tooltip: tr(context, 'notif_mark_all'),
              onPressed: _markingAll ? null : _markAllRead,
              icon: const Icon(Icons.done_all),
            ),
        ],
      ),
      // Klient hali qurilmagan (Eshop.instance kutilyapti) — foydalanuvchi
      // uchun bu ham yuklanish.
      body: _api == null ? const EshopLoader() : _body(),
    );
  }

  Widget _body() {
    final error = _error;

    if (!_loadedOnce) {
      if (error != null) {
        return _FullScreenError(error: error, onRetry: _reloadAll);
      }
      return const EshopLoader();
    }

    return Column(
      children: [
        // Ro'yxat turganda xato uni o'chirmaydi: eskirgan ma'lumot ham
        // bo'sh ekrandan foydaliroq.
        if (error != null && error != _dismissedError)
          _StaleBanner(
            message: error.message,
            onDismiss: () => setState(() => _dismissedError = error),
          ),
        // Storylar bo'lmasa **hech narsa** chizilmaydi (§14): bo'sh strip
        // "bugun story yo'q" degan yangi xabar bo'lardi, hujjat esa buni
        // talab qilmaydi.
        if (_stories.isNotEmpty)
          _StoriesStrip(stories: _stories, onTap: _openStory),
        Expanded(
          child: RefreshIndicator(
            // Pastga tortish — 0-sahifadan qayta o'qiydi va storylarni ham
            // yangilaydi.
            onRefresh: _reloadAll,
            child: _items.isEmpty ? const _EmptyFeed() : _list(),
          ),
        ),
      ],
    );
  }

  Widget _list() {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: _items.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _items.length) return _loadMore();
        final item = _items[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _NotificationCard(
            item: item,
            read: _isRead(item),
            onTap: () => _onTap(item),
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
                key: const Key('notifications-load-more'),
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

/// Feeddagi bitta qator.
class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.item,
    required this.read,
    required this.onTap,
  });

  final AppNotification item;
  final bool read;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).primaryColor;
    final title =
        parseNonBlank(item.title) ?? _typeFallbackTitle(context, item.type);
    final body = parseNonBlank(item.body);
    final image = _absoluteUrl(parseNonBlank(item.imageUrl));

    return GlassCard(
      key: Key('notification-row-${item.id}'),
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      // O'qilmagan qator ko'zga tashlanadi: eski ekranda ham ajratuvchi
      // belgi qalinroq, rangli ramka edi.
      borderColor: read ? null : accent.withValues(alpha: 0.55),
      borderWidth: read ? null : 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(_icon(item.type), size: 20, color: Colors.grey.shade700),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style:
                      Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight:
                                read ? FontWeight.w600 : FontWeight.w700,
                          ),
                ),
              ),
              if (!read) ...[
                const SizedBox(width: 8),
                Container(
                  key: Key('notification-unread-${item.id}'),
                  width: 10,
                  height: 10,
                  margin: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
          // `body` bo'sh bo'lishi mumkin — faqat sarlavhali qator
          // (§13, BROADCAST).
          if (body != null) ...[
            const SizedBox(height: 8),
            Text(
              body,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.grey.shade800,
                    height: 1.35,
                  ),
            ),
          ],
          // Broadcast rasmi (§13). Video emas: N12 ga qarang.
          if (image != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                image,
                height: 160,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => GlassSlot(
                  child: SizedBox(
                    height: 160,
                    width: double.infinity,
                    child: Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        size: 32,
                        color: Colors.grey.shade400,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.schedule, size: 14, color: Colors.grey.shade600),
              const SizedBox(width: 4),
              Text(
                _formatDateTime(item.insertAt),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey.shade700,
                    ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Qator ikonkasi. Noma'lum (kelajakda qo'shiladigan) `type` umumiy
/// ikonkaga tushadi — §13 talab qilganidek, hech qachon yiqilmaydi.
IconData _icon(Object? type) => switch (type) {
      'ORDER_CREATED' => Icons.add_shopping_cart,
      'ORDER_ACCEPTED' => Icons.check_circle_outline,
      'ORDER_PROCESSING' => Icons.inventory_2_outlined,
      'ORDER_SHIPPED' => Icons.local_shipping_outlined,
      'ORDER_DELIVERED' => Icons.done_all,
      'ORDER_COMPLETED' => Icons.task_alt,
      'ORDER_CANCELLED' => Icons.cancel_outlined,
      'ORDER_RETURNED' => Icons.undo,
      'PAYMENT_RECEIVED' => Icons.payments_outlined,
      // §23 (2026-11-09): do'konga konsignatsiya tovari jo'natildi.
      'CONSIGNMENT_FILL_UP' => Icons.inventory_2_outlined,
      'BROADCAST' => Icons.campaign_outlined,
      _ => Icons.notifications_none,
    };

/// Sarlavhasiz qator uchun zahira matn: server `title` ni bermasa ham qator
/// bo'sh ko'rinmasligi kerak. Noma'lum `type` ham umumiy matnga tushadi.
String _typeFallbackTitle(BuildContext context, Object? type) => tr(
      context,
      type == 'BROADCAST' ? 'notif_title_message' : 'notif_title_default',
    );

/// Storylar lentasi (§14).
class _StoriesStrip extends StatelessWidget {
  const _StoriesStrip({required this.stories, required this.onTap});

  final List<Story> stories;
  final void Function(int index) onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const Key('notifications-stories'),
      height: 104,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        itemCount: stories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final story = stories[index];
          return _StoryBubble(
            key: Key('story-${story.id}'),
            story: story,
            onTap: () => onTap(index),
          );
        },
      ),
    );
  }
}

class _StoryBubble extends StatelessWidget {
  const _StoryBubble({super.key, required this.story, required this.onTap});

  final Story story;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final caption = parseNonBlank(story.caption);
    // `thumbnailUrl` bo'lmasa rasmning o'zi: video uchun esa faqat ikonka
    // qoladi (video kadrini mijoz tomonida chizib bo'lmaydi).
    final isVideo = parseNonBlank(story.mediaType)?.toUpperCase() == 'VIDEO';
    final preview = _absoluteUrl(parseNonBlank(story.thumbnailUrl)) ??
        (isVideo ? null : _absoluteUrl(parseNonBlank(story.mediaUrl)));

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(32),
      child: SizedBox(
        width: 68,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60,
              height: 60,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).primaryColor,
                  width: 2,
                ),
              ),
              child: ClipOval(
                child: preview == null
                    ? Container(
                        color: Colors.grey.shade100,
                        alignment: Alignment.center,
                        child: Icon(
                          isVideo
                              ? Icons.play_circle_outline
                              : Icons.photo_outlined,
                          size: 24,
                          color: Colors.grey.shade500,
                        ),
                      )
                    : Image.network(
                        preview,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stack) => Container(
                          color: Colors.grey.shade100,
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.photo_outlined,
                            size: 24,
                            color: Colors.grey.shade500,
                          ),
                        ),
                      ),
              ),
            ),
            if (caption != null) ...[
              const SizedBox(height: 4),
              Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey.shade800,
                      fontSize: 11,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Storyni to'liq ekranda ko'rsatadigan oddiy sahifalagich.
///
/// Avtomatik o'tish (`durationSeconds` bo'yicha taymer) **ataylab yo'q**:
/// mijoz o'zi suradi. Taymer qo'shilsa, video uzunligi bilan `durationSeconds`
/// mos kelmagan holatda kadr yarmida kesilib qolardi, hujjat esa ikkisining
/// munosabatini aytmaydi (§14).
class _StoryViewerPage extends StatefulWidget {
  const _StoryViewerPage({required this.stories, required this.initialIndex});

  final List<Story> stories;
  final int initialIndex;

  @override
  State<_StoryViewerPage> createState() => _StoryViewerPageState();
}

class _StoryViewerPageState extends State<_StoryViewerPage> {
  late final PageController _controller =
      PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.stories[_index];
    final caption = parseNonBlank(story.caption);

    return Scaffold(
      key: const Key('story-viewer'),
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: widget.stories.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (context, index) => _StoryFrame(
                story: widget.stories[index],
                active: index == _index,
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                key: const Key('story-close'),
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close, color: Colors.white),
                tooltip: tr(context, 'gl_close'),
              ),
            ),
            if (widget.stories.length > 1)
              Positioned(
                top: 20,
                left: 16,
                child: Text(
                  '${_index + 1}/${widget.stories.length}',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ),
            if (caption != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: 24,
                child: Text(
                  caption,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Bitta story kadri: rasm yoki video (§14, `mediaType`).
class _StoryFrame extends StatelessWidget {
  const _StoryFrame({required this.story, required this.active});

  final Story story;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final url = _absoluteUrl(parseNonBlank(story.mediaUrl));
    if (url == null) return const _StoryBroken();

    if (parseNonBlank(story.mediaType)?.toUpperCase() == 'VIDEO') {
      return _StoryVideo(url: url, active: active);
    }
    return Center(
      child: Image.network(
        url,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stack) => const _StoryBroken(),
      ),
    );
  }
}

class _StoryBroken extends StatelessWidget {
  const _StoryBroken();

  @override
  Widget build(BuildContext context) => const Center(
        child: Icon(Icons.broken_image_outlined, size: 56, color: Colors.white38),
      );
}

/// Video story. `video_player` ilovada allaqachon bor (eski `ReelsView`),
/// shuning uchun yangi paket qo'shilmaydi.
class _StoryVideo extends StatefulWidget {
  const _StoryVideo({required this.url, required this.active});

  final String url;
  final bool active;

  @override
  State<_StoryVideo> createState() => _StoryVideoState();
}

class _StoryVideoState extends State<_StoryVideo> {
  late final VideoPlayerController _controller;
  bool _ready = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    // Xato yutilmaydi-yu, ekranni ham yiqitmaydi: havola o'lik bo'lsa
    // (presigned URL muddati tugagan) mijoz "ochilmadi" belgisini ko'radi.
    _controller.initialize().then((_) {
      if (!mounted) return;
      _controller.setLooping(true);
      if (widget.active) _controller.play();
      setState(() => _ready = true);
    }).catchError((Object e) {
      debugPrint('story video: $e');
      if (!mounted) return;
      setState(() => _failed = true);
    });
  }

  @override
  void didUpdateWidget(covariant _StoryVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_ready) return;
    // Boshqa kadrga surilganda ovoz orqadan kelib turmaydi.
    if (widget.active) {
      _controller.play();
    } else {
      _controller.pause();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const _StoryBroken();
    if (!_ready) {
      return const EshopLoader();
    }
    return Center(
      child: AspectRatio(
        aspectRatio: _controller.value.aspectRatio,
        child: Stack(
          alignment: Alignment.center,
          children: [
            VideoPlayer(_controller),
            IconButton(
              onPressed: () => setState(() {
                _controller.value.isPlaying
                    ? _controller.pause()
                    : _controller.play();
              }),
              icon: Icon(
                _controller.value.isPlaying
                    ? Icons.pause_circle_outline
                    : Icons.play_circle_outline,
                size: 64,
                color: Colors.white54,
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
            Icon(Icons.cloud_off_outlined, size: 56, color: Colors.grey.shade500),
            const SizedBox(height: 16),
            Text(
              tr(context, 'notif_load_failed'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              // Server matni allaqachon tarjima qilingan — qayta yozilmaydi.
              error.message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.grey.shade700,
                  ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              key: const Key('notifications-retry'),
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
      key: const Key('notifications-banner'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      // Eski dizaynda ogohlantirish bloki to'q sariq yuzada edi.
      tint: Colors.orange,
      // Sarlavha emas, oddiy matn: bu yerda serverning xato matni turadi,
      // uni `GlassCardTitle` qalin sarlavhaga aylantirib yuborardi va
      // yopiladigan banner ustidagi haqiqiy to'siqdan baland yangrardi.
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
            key: const Key('notifications-banner-close'),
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

class _EmptyFeed extends StatelessWidget {
  const _EmptyFeed();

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
                  Icon(Icons.notifications_none,
                      size: 56, color: Colors.grey.shade400),
                  const SizedBox(height: 16),
                  Text(
                    tr(context, 'notif_empty_title'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr(context, 'notif_empty_text'),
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

final DateFormat _stampFormat = DateFormat('dd.MM.yyyy HH:mm');

/// Sana va soat. Qiymat UTC-bayroqli devor-soat (`core/parsing.dart`):
/// `toLocal()` chaqirilmaydi, maydonlar bo'yicha formatlanadi.
String _formatDateTime(Object? value) =>
    value is DateTime ? _stampFormat.format(value) : '—';

/// `imageUrl` / `mediaUrl` server-relative yo'l ham, absolute (presigned S3)
/// havola ham bo'lishi mumkin — birinchisiga baza manzil qo'shiladi.
String? _absoluteUrl(String? raw) {
  if (raw == null) return null;
  if (Uri.tryParse(raw)?.hasScheme ?? false) return raw;
  return raw.startsWith('/')
      ? '${ApiConfig.baseUrl}$raw'
      : '${ApiConfig.baseUrl}/$raw';
}
