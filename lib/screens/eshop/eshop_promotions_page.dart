import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api_config.dart';
import '../../core/l10n.dart';
import '../../core/promotions_store.dart';
import '../../models/promotion.dart';
import 'eshop_free_label.dart';
import 'eshop_theme.dart';

final DateFormat _dayFormat = DateFormat('dd.MM.yyyy');

/// Aksiyalar ro'yxati («Мои акции»).
///
/// Ilovaning umumiy uslubida (`eshop_theme.dart`): devor qog'ozi fon,
/// shaffof AppBar, har aksiya — `GlassCard`. Eski `my_promo_page.dart`
/// ning oddiy Material oq qutisi bu yerda ishlatilmaydi: u boshqa
/// ekranlardan ajralib, qora AppBar bilan chiqardi.
///
/// Kartochka sahifasi bu yerda emas: [onOpen] orqali chaqiruvchi ochadi.
class EshopPromotionsPage extends StatefulWidget {
  const EshopPromotionsPage({
    super.key,
    required this.store,
    required this.onOpen,
  });

  final PromotionsStore store;
  final void Function(BuildContext context, int id) onOpen;

  @override
  State<EshopPromotionsPage> createState() => _EshopPromotionsPageState();
}

class _EshopPromotionsPageState extends State<EshopPromotionsPage> {
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_changed);
    _load();
  }

  @override
  void dispose() {
    widget.store.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load({bool force = false}) async {
    setState(() => _loading = true);
    await widget.store.load(force: force);
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final Widget body;
    if (_loading && store.items.isEmpty) {
      body = const EshopLoader();
    } else if (store.error != null && store.items.isEmpty) {
      body = _Message(
        icon: Icons.cloud_off_outlined,
        text: store.error!.message,
        action: OutlinedButton(
          onPressed: () => _load(force: true),
          child: Text(tr(context, 'gl_retry')),
        ),
      );
    } else if (store.items.isEmpty) {
      body = _Message(
        icon: Icons.card_giftcard_outlined,
        text: tr(context, 'promo_empty_now'),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: () => widget.store.load(force: true),
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          itemCount: store.items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 14),
          itemBuilder: (context, i) => _PromotionCard(
            item: store.items[i],
            onOpen: () => widget.onOpen(context, store.items[i].id),
          ),
        ),
      );
    }
    return EshopScaffold(
      appBar: eshopAppBar(
        context,
        title: tr(context, 'my_discounts'),
        centerTitle: true,
      ),
      body: SafeArea(top: false, child: body),
    );
  }
}

/// Bo'sh / xato holati — devor qog'ozi ustida o'qilishi uchun karta ichida.
class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: GlassCard(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: Colors.grey.shade600),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyLarge
                  ?.copyWith(color: Colors.grey.shade800),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// Ro'yxatdagi bitta aksiya. **Butun kartochka** bosiladi — «Batafsil»
/// faqat ko'rsatkich, alohida tugma emas.
class _PromotionCard extends StatelessWidget {
  const _PromotionCard({required this.item, required this.onOpen});

  final PromotionItem item;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.primaryColor;
    final image = item.imageMediumUrl;
    final muted = Colors.grey.shade700;
    return GlassCard(
      key: Key('promotion-card-${item.id}'),
      onTap: onOpen,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (image != null)
            AspectRatio(
              aspectRatio: 16 / 9,
              child: CachedNetworkImage(
                imageUrl: _absoluteUrl(image),
                fit: BoxFit.cover,
                errorWidget: (context, _, __) => const SizedBox.shrink(),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (image == null) ...[
                      GlassSlot(
                        padding: const EdgeInsets.all(8),
                        child: Icon(Icons.card_giftcard, color: primary),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Text(
                        item.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                if (item.summary.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    item.summary,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: Colors.grey.shade800, height: 1.3),
                  ),
                ],
                if (item.standalone || item.usedUp) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (item.standalone)
                        _Badge(
                          key: Key('promotion-standalone-${item.id}'),
                          text: tr(context, 'promo_only_from_card'),
                          color: EshopFreeLabel.color,
                          icon: Icons.info_outline,
                        ),
                      if (item.usedUp)
                        _Badge(
                          key: Key('promotion-used-up-${item.id}'),
                          text: tr(context, 'promo_used_up'),
                          color: muted,
                          icon: Icons.check_circle_outline,
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Divider(height: 1, color: Colors.white.withValues(alpha: 0.6)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.event_outlined, size: 16, color: muted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        trp(context, 'promo_until',
                            {'date': _dayFormat.format(item.dateTo)}),
                        style:
                            theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    ),
                    Text(
                      tr(context, 'promo_more'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 20, color: primary),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Server-nisbiy havola (mahsulot rasmlari kabi) — `ApiConfig.baseUrl` bilan.
  static String _absoluteUrl(String raw) {
    if (Uri.tryParse(raw)?.hasScheme ?? false) return raw;
    return raw.startsWith('/')
        ? '${ApiConfig.baseUrl}$raw'
        : '${ApiConfig.baseUrl}/$raw';
  }
}

/// Kichik rangli belgi («faqat aksiyadan», «foydalangansiz»).
class _Badge extends StatelessWidget {
  const _Badge({
    super.key,
    required this.text,
    required this.color,
    required this.icon,
  });

  final String text;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
