import 'package:intl/intl.dart';

import '../../core/cashback_rate_store.dart';
import '../../core/currency.dart';
import '../../core/decimal.dart';
import '../../core/l10n.dart';
import 'package:flutter/widgets.dart';

final NumberFormat _whole = NumberFormat.decimalPattern('ru');
final NumberFormat _fractional = NumberFormat('#,##0.00', 'ru');

/// Keshbek summasi (§22.17 3-qism). So'mda butun so'mga HALF_UP (eski ilova
/// ham butun so'm ko'rsatardi, backend bunga ruxsat bergan), boshqa valyutada
/// 2 xona. Jami summa qatorlarning **2 xonali** qiymatidan bir marta
/// formatlanadi, formatlangan qatorlar qo'shilmaydi.
///
/// [withCode] `false` — savat qatoridagidek faqat raqam. Valyuta kodi
/// [currencyLabel] orqali (USD ko'rsatilmaydi).
String formatCashback(Decimal amount, String? currencyId,
    {bool withCode = true}) {
  final decimals = currencyId?.trim().toUpperCase() == 'UZS' ? 0 : 2;
  final value = amount.round(decimals).toDouble();
  final text = value == value.roundToDouble()
      ? _whole.format(value)
      : _fractional.format(value);
  if (!withCode) return text;
  final code = currencyLabel(currencyId);
  return code.isEmpty ? text : '$text $code';
}

/// Foiz: `7`, `12.5` — keraksiz nollarsiz.
String formatCashbackPercent(double percent) {
  if (percent == percent.roundToDouble()) return percent.toInt().toString();
  return percent
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// Kampaniya ulushi qatori: «shundan Juma bonusi: 2 420 UZS» (§22.17 6-qism,
/// djolis juma kampaniyasi). Nom serverdan; kelmasa umumiy «bugungi bonus».
String cashbackBonusText(BuildContext context, Decimal bonus,
    String? currencyId, CashbackRateStore? store) {
  final amount = formatCashback(bonus, currencyId);
  final name = store?.campaignName;
  return name == null
      ? trp(context, 'cashback_of_which_bonus', {'amount': amount})
      : trp(context, 'cashback_of_which_named',
          {'name': name, 'amount': amount});
}
