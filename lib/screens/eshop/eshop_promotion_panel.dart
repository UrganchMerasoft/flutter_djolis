import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import '../../core/promotion_cart_controller.dart';
import '../../models/promotion_evaluation.dart';
import 'eshop_theme.dart';

/// Savatdagi «Акции» paneli (spec §7, §10).
///
/// Matnlar serverdan **o'zgartirilmasdan** chiziladi, telefonda hech narsa
/// hisoblanmaydi. Natija `failed` / `rejected` da ham saqlanib turadi, lekin
/// u joriy savatniki emas: shu holatlarda faqat o'z qatori chiziladi.
/// `loading` paytida oldingi natija miltillamasligi uchun ko'rinib turadi,
/// ammo sovg'a tanlash tugmasi o'chiq (eskirgan hisob ustiga tanlanmasin).
class EshopPromotionPanel extends StatelessWidget {
  const EshopPromotionPanel({
    super.key,
    required this.controller,
    required this.onPickGift,
  });

  final PromotionCartController controller;
  final void Function(GiftDue) onPickGift;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    switch (controller.status) {
      case PromotionCartStatus.idle:
      case PromotionCartStatus.unsupported:
        return const SizedBox.shrink();
      case PromotionCartStatus.failed:
        return _card(context, [_line(context, tr(context, 'promo_calc_at_checkout'))]);
      case PromotionCartStatus.rejected:
        final message = controller.rejection?.message ?? '';
        if (message.isEmpty) return const SizedBox.shrink();
        return _card(context, [_line(context, message)]);
      case PromotionCartStatus.loading:
      case PromotionCartStatus.ready:
        final r = controller.result;
        final fresh = controller.isFresh;
        final loading = controller.status == PromotionCartStatus.loading;
        if (r == null || !(fresh || loading)) return const SizedBox.shrink();
        return _content(context, r, canPick: fresh);
    }
  }

  Widget _content(
    BuildContext context,
    PromotionEvaluation r, {
    required bool canPick,
  }) {
    final rows = <Widget>[
      for (final a in r.applied)
        if (a.text.isNotEmpty) _line(context, a.text, icon: Icons.local_offer_outlined),
      for (final g in r.gifts)
        if (g.needsChoice) _pickButton(context, g, canPick),
      for (final h in r.hints)
        if (h.text.isNotEmpty) _line(context, h.text, icon: Icons.lightbulb_outline),
      for (final a in r.adjustments)
        if (a.text.isNotEmpty) _line(context, a.text, icon: Icons.info_outline),
      for (final n in r.quietNotApplied)
        _line(
          context,
          trp(context, 'promo_not_applied', {'name': n.name ?? '#${n.promotionId}'}),
          muted: true,
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return _card(context, rows);
  }

  Widget _card(BuildContext context, List<Widget> rows) {
    return GlassCard(
      stretch: true,
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GlassCardTitle(
            title: tr(context, 'promo_panel_title'),
            icon: Icons.card_giftcard,
          ),
          const SizedBox(height: 8),
          ...rows,
        ],
      ),
    );
  }

  Widget _line(
    BuildContext context,
    String text, {
    IconData? icon,
    bool muted = false,
  }) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: muted ? Colors.black54 : null,
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: Colors.black54),
            const SizedBox(width: 6),
          ],
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
  }

  Widget _pickButton(BuildContext context, GiftDue g, bool enabled) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          key: Key('promo-pick-gift-${g.promotionId}'),
          onPressed: enabled ? () => onPickGift(g) : null,
          icon: const Icon(Icons.card_giftcard),
          label: Text(tr(context, 'promo_pick_gift')),
        ),
      ),
    );
  }
}
