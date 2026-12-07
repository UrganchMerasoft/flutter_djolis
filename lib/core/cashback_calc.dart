import '../models/cart_line.dart';
import '../models/cashback.dart';
import '../models/product.dart';
import 'decimal.dart';

/// Bitta savat qatorining keshbegi — server buyurtmani saqlaganda aynan shu
/// hisobni qiladi (2026-11-17 javobi, §22.17 1-qism):
///
/// ```
/// unitPrice    = narx × factor, 8 xonaga HALF_UP
/// lineAmount   = qty × unitPrice, 4 xonaga HALF_UP
/// lineCashback = lineAmount × rate × cashbackPercent ÷ 100, 2 xonaga HALF_UP
/// ```
///
/// Hammasi o'nlik sonlarda va bir marta, qator oxirida yaxlitlanadi.
/// Natija keshbek valyutasida (`djolis` da so'm).
class LineCashback {
  const LineCashback({
    required this.lineAmount,
    required this.amount,
    required this.bonus,
  });

  /// Qator summasi buyurtma valyutasida, 4 xona.
  final Decimal lineAmount;

  /// Qatorning to'liq keshbegi (kampaniya ulushi ichida), 2 xona.
  final Decimal amount;

  /// Shundan bugungi kampaniya ulushi (`cashbackExtraPercent`), alohida
  /// yaxlitlangan. Kampaniya yo'q bo'lsa nol.
  final Decimal bonus;
}

/// [percent] yo'q yoki nol bo'lsa `null`: bunday qator keshbek bermaydi va
/// ekranda ko'rsatilmaydi.
LineCashback? cashbackForLine(
  CartLine line, {
  required Decimal rate,
  required double? percent,
  double? extraPercent,
}) {
  final rateOfPercent = _positive(percent);
  if (rateOfPercent == null) return null;
  final price = Decimal.fromDouble(line.unitPrice);
  final factor = Decimal.fromDouble(line.factor);
  final qty = Decimal.fromDouble(line.qty);
  if (price == null || factor == null || qty == null) return null;

  final unitPrice = (price * factor).round(8);
  final lineAmount = (qty * unitPrice).round(4);
  final base = lineAmount * rate;
  final extra = _positive(extraPercent);
  return LineCashback(
    lineAmount: lineAmount,
    amount: (base * rateOfPercent).movePointLeft(2).round(2),
    bonus: extra == null ? Decimal.zero : (base * extra).movePointLeft(2).round(2),
  );
}

Decimal? _positive(double? percent) {
  if (percent == null || !(percent > 0)) return null;
  return Decimal.fromDouble(percent);
}

/// Savat yoki checkout uchun keshbek ko'rinishi.
///
/// Uch holat (§22.17 2- va 4-qism):
/// - kompaniyada keshbek o'chiq (`enabled: false`) yoki hech bir qatorda foiz
///   yo'q → [isEmpty], hech narsa chizilmaydi;
/// - kurs ma'lum → har qator va jami summa ([hasAmounts]);
/// - kurs yo'q (`rate: null`, endpoint hali `404`) → faqat foiz. Chiziq
///   («—») ham, `1` kurs bilan hisob ham yo'q.
class CashbackPreview {
  const CashbackPreview._({
    required this.lines,
    this.total,
    this.bonus,
    this.currencyId,
    this.uniformPercent,
  });

  static const CashbackPreview none = CashbackPreview._(lines: {});

  /// Keshbekli qatorlar, kalit — [keyOf].
  final Map<String, LinePreview> lines;

  /// Qatorlar yig'indisi (o'zi alohida yaxlitlanmaydi). Faqat foiz
  /// ko'rsatiladigan holatda `null`.
  final Decimal? total;

  /// Shundan kampaniya ulushi; kampaniya yo'q bo'lsa `null`.
  final Decimal? bonus;

  /// Keshbek valyutasi (`cashbackCurrencyId`).
  final String? currencyId;

  /// Hamma keshbekli qatorda foiz bir xil bo'lsa — o'sha foiz. Faqat foiz
  /// holatida jami qatorga shu yoziladi.
  final double? uniformPercent;

  bool get isEmpty => lines.isEmpty;

  bool get hasAmounts => total != null;

  static String keyOf(CartLine line) => '${line.productId}:${line.uomId}';

  /// [productOf] — bugungi katalogdagi mahsulot (foiz shundan olinadi).
  ///
  /// Djolis farqlari (aksiyalar, 2026-12-05 javoblari Q5): keshbek qatorning
  /// **chegirmadan keyingi** summasidan hisoblanadi, bepul qator esa keshbek
  /// bermaydi. Shuning uchun:
  /// - sovg'a qatori (`promoRole: GIFT`) umuman hisobga olinmaydi;
  /// - [allowAmounts] `false` — savatda aksiya chegirmasi bor. `evaluate`
  ///   chegirmani qatorlarga bo'lib bermaydi, shuning uchun summa o'ylab
  ///   topilmaydi va faqat foiz ko'rsatiladi; aniq summani buyurtma beradi.
  static CashbackPreview build({
    required Iterable<CartLine> lines,
    required Product? Function(int productId) productOf,
    required CashbackRate? rate,
    bool allowAmounts = true,
  }) {
    if (rate?.enabled == false) return none;

    final withPercent = <CartLine, Product>{};
    for (final line in lines) {
      if (line.isGift) continue;
      final product = productOf(line.productId);
      if (product != null && product.hasCashback) withPercent[line] = product;
    }
    if (withPercent.isEmpty) return none;

    final percents = withPercent.values.map((p) => p.cashbackPercent!).toSet();
    final uniform = percents.length == 1 ? percents.single : null;

    final multiplier = rate?.rate;
    final computable = allowAmounts &&
        multiplier != null &&
        withPercent.keys.every((line) =>
            rate?.orderCurrencyId == null ||
            line.currencyId == null ||
            line.currencyId == rate!.orderCurrencyId);

    final previews = <String, LinePreview>{};
    var total = Decimal.zero;
    var bonus = Decimal.zero;
    for (final entry in withPercent.entries) {
      final product = entry.value;
      final cashback = computable
          ? cashbackForLine(
              entry.key,
              rate: multiplier,
              percent: product.cashbackPercent,
              extraPercent: product.cashbackExtraPercent,
            )
          : null;
      if (cashback != null) {
        total += cashback.amount;
        bonus += cashback.bonus;
      }
      previews[keyOf(entry.key)] = LinePreview(
        percent: product.cashbackPercent!,
        cashback: cashback,
      );
    }

    return CashbackPreview._(
      lines: previews,
      total: computable ? total : null,
      bonus: computable && !bonus.isZero ? bonus : null,
      currencyId: rate?.cashbackCurrencyId,
      uniformPercent: uniform,
    );
  }
}

class LinePreview {
  const LinePreview({required this.percent, this.cashback});

  final double percent;

  /// Kurs ma'lum bo'lmasa `null` — qatorda faqat foiz.
  final LineCashback? cashback;
}
