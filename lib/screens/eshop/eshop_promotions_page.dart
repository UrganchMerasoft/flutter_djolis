import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api_config.dart';
import '../../core/l10n.dart';
import '../../core/promotions_store.dart';
import '../../models/promotion.dart';
import 'eshop_free_label.dart';

final DateFormat _dayFormat = DateFormat('dd.MM.yyyy');

/// Aksiyalar ro'yxati («Мои акции»).
///
/// Ko'rinishi eski `my_promo_page.dart` dagidek: AppBar'da `my_discounts`,
/// har aksiya chegarasi kulrang oq kartochka, bo'sh holat kulrang matn.
/// Yangi maydonlar (rasm, qisqa mazmun, sana, belgilar) shu kartochkaga
/// qo'shilgan.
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
      body = const Center(child: CircularProgressIndicator());
    } else if (store.error != null && store.items.isEmpty) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              store.error!.message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => _load(force: true),
              child: Text(tr(context, 'gl_retry')),
            ),
          ],
        ),
      );
    } else if (store.items.isEmpty) {
      body = Center(
        child: Text(
          tr(context, 'promo_empty_now'),
          style: const TextStyle(
            fontSize: 16,
            color: Colors.grey,
            fontWeight: FontWeight.w400,
          ),
        ),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: () => widget.store.load(force: true),
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: store.items.length,
          itemBuilder: (context, i) => _PromotionCard(
            item: store.items[i],
            onOpen: () => widget.onOpen(context, store.items[i].id),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(tr(context, 'my_discounts')),
      ),
      body: body,
    );
  }
}

class _PromotionCard extends StatelessWidget {
  const _PromotionCard({required this.item, required this.onOpen});

  final PromotionItem item;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final image = item.imageMediumUrl;
    return Container(
      margin: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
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
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: theme.textTheme.titleLarge?.copyWith(fontSize: 16),
                ),
                if (item.summary.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    item.summary,
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 14),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  trp(context, 'promo_until',
                      {'date': _dayFormat.format(item.dateTo)}),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: Colors.grey.shade700),
                ),
                if (item.standalone) ...[
                  const SizedBox(height: 6),
                  Text(
                    tr(context, 'promo_only_from_card'),
                    key: Key('promotion-standalone-${item.id}'),
                    style: const TextStyle(
                      color: EshopFreeLabel.color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (item.usedUp) ...[
                  const SizedBox(height: 6),
                  Text(
                    tr(context, 'promo_used_up'),
                    key: Key('promotion-used-up-${item.id}'),
                    style: TextStyle(
                      color: Colors.grey.shade700,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onOpen,
              child: Text(tr(context, 'promo_more')),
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
