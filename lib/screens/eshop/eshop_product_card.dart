import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api_config.dart';
import '../../core/currency.dart';
import '../../core/l10n.dart';
import '../../models/product.dart';
import 'eshop_free_label.dart';
import 'eshop_theme.dart';

/// Mahsulot kartochkasi: katalog ro'yxati va aksiya kartochkasidagi
/// «Товары» qadami uchun umumiy.
class EshopProductCard extends StatelessWidget {
  const EshopProductCard({
    super.key,
    required this.product,
    required this.currencyId,
    this.onTap,
    this.gift = false,
  });

  final Product product;
  final String currencyId;
  final VoidCallback? onTap;

  /// Aksiya sovg'asi (aksiya kartochkasidagi «Подарки»): narx va qoldiq
  /// o'rniga [EshopFreeLabel], xiralashmaydi — narxsiz yoki qoldiqsiz sovg'a
  /// ham bepul tovar bo'la oladi (spec §6).
  final bool gift;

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
                if (gift) ...[
                  const SizedBox(height: 8),
                  const EshopFreeLabel(),
                ] else ...[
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
              ],
            ),
          ),
        ],
      ),
    );

    // Sotib bo'lmaydigan mahsulot xiralashadi, lekin ro'yxatdan tushmaydi:
    // mijoz uning borligini ko'rishi kerak.
    return product.isBuyable || gift
        ? card
        : Opacity(opacity: 0.5, child: card);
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
