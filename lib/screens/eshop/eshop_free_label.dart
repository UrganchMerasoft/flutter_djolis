import 'package:flutter/material.dart';

import '../../core/l10n.dart';

/// Bepul (aksiya sovg'asi) qator belgisi: narx va summa o'rniga (spec §10.4).
///
/// [qty] berilmasa «🎁 Бесплатно», berilsa miqdor belgisi «🎁 1 dona».
class EshopFreeLabel extends StatelessWidget {
  const EshopFreeLabel({super.key, this.qty, this.uomName});

  /// Ko'rsatiladigan magenta rang (spec §10.4).
  static const Color color = Color(0xFFC2185B);

  final double? qty;
  final String? uomName;

  @override
  Widget build(BuildContext context) {
    final q = qty;
    final text = q == null
        ? '🎁 ${tr(context, 'promo_free')}'
        : '🎁 ${_qty(q)}${uomName == null || uomName!.isEmpty ? '' : ' $uomName'}';
    return Text(
      text,
      style: const TextStyle(color: color, fontWeight: FontWeight.bold),
    );
  }

  static String _qty(double q) {
    if (q == q.roundToDouble()) return q.toInt().toString();
    return q.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
  }
}
