import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/l10n.dart';
import '../../core/sales_hold_store.dart';
import 'eshop_theme.dart';

/// «Yangi buyurtmalar to'xtatilgan» banneri (2026-12-03 yangilanishi, 4-band).
///
/// Asosiy ekranda va savatda turadi (hujjat aytganidek), checkout'da esa
/// `409 CUSTOMER_ON_SALES_HOLD` dan keyin chiqadi. Mijoz blokda bo'lmasa
/// hech narsa chizmaydi.
///
/// Matn ilovaning o'zi: serverning xabari xodimlar ilovasi bilan umumiy va
/// «mijoz blokda, realizatsiya yozilmaydi» deb ofis tilida yozilgan — hujjat
/// shu `businessRule` uchun o'z matnini ko'rsatishga ruxsat beradi. Sabab
/// ham, blok turi ham mijozga kelmaydi, shuning uchun ular yozilmaydi.
class SalesHoldBanner extends StatelessWidget {
  const SalesHoldBanner({
    super.key,
    required this.store,
    this.padding = const EdgeInsets.only(bottom: 12),
    this.forceVisible = false,
  });

  /// `null` — holat ulanmagan (alohida ochilgan ekran, test), banner yo'q.
  final SalesHoldStore? store;
  final EdgeInsetsGeometry padding;

  /// Holat ulanmagan bo'lsa ham chizish — checkout'da server `409` bergan
  /// holat uchun.
  final bool forceVisible;

  @override
  Widget build(BuildContext context) {
    final hold = store;
    if (hold == null) {
      return forceVisible ? _banner(context, null) : const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: hold,
      builder: (context, _) => hold.onHold || forceVisible
          ? _banner(context, hold.companyPhone)
          : const SizedBox.shrink(),
    );
  }

  Widget _banner(BuildContext context, String? phone) {
    final red = Colors.red;
    final bodyStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: red.shade900,
        );
    return Padding(
      padding: padding,
      child: GlassCard(
        key: const Key('sales-hold-banner'),
        tint: red,
        stretch: true,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassCardTitle(
              icon: Icons.pause_circle_outline,
              title: tr(context, 'sales_hold_title'),
              color: red.shade900,
            ),
            const SizedBox(height: 4),
            Text(tr(context, 'sales_hold_body'), style: bodyStyle),
            if (phone != null) ...[
              const SizedBox(height: 4),
              InkWell(
                key: const Key('sales-hold-phone'),
                onTap: () => _call(phone),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.phone, size: 16, color: red.shade900),
                      const SizedBox(width: 6),
                      Text(
                        phone,
                        style: bodyStyle?.copyWith(
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.underline,
                          decorationColor: red.shade900,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static Future<void> _call(String phone) async {
    final digits = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (digits.isEmpty) return;
    try {
      await launchUrl(Uri(scheme: 'tel', path: digits));
    } catch (_) {
      // Qo'ng'iroq ilovasi yo'q (planshet, simulyator) — raqam ekranda turibdi.
    }
  }
}
