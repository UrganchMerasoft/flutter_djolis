/// Pul hisobi uchun kichik o'nlik son: butun `BigInt` va kasr xonalari soni.
///
/// Nega `double` emas: keshbekni ilova serverning o'zi buyurtma saqlaganda
/// qiladigan hisob bilan **tiyinigacha bir xil** chiqarishi kerak
/// (2026-11-17 javobi, §22.17 1-qism). Server o'nlik sonlarda hisoblaydi,
/// `double` esa ba'zi qatorlarda 0.01 ga adashadi. Loyihada `decimal` paketi
/// yo'q va kerak bo'lgani faqat ko'paytirish, qo'shish va HALF_UP
/// yaxlitlash — shuning uchun shu yerda.
class Decimal implements Comparable<Decimal> {
  const Decimal._(this._unscaled, this._scale);

  /// Qiymat = [_unscaled] / 10^[_scale]. [_scale] hech qachon manfiy emas.
  final BigInt _unscaled;
  final int _scale;

  static final Decimal zero = Decimal._(BigInt.zero, 0);

  static final RegExp _pattern =
      RegExp(r'^([+-]?)(\d*)(?:\.(\d*))?(?:[eE]([+-]?\d+))?$');

  /// `"12087.53"`, `"-1.5"`, `"8.2644628e-5"`, `"12100"`; boshqa matn `null`.
  static Decimal? tryParse(String text) {
    final match = _pattern.firstMatch(text.trim());
    if (match == null) return null;
    final whole = match.group(2) ?? '';
    final fraction = match.group(3) ?? '';
    if (whole.isEmpty && fraction.isEmpty) return null;
    final exponent = int.tryParse(match.group(4) ?? '0');
    if (exponent == null) return null;

    var unscaled = BigInt.parse('$whole$fraction'.isEmpty ? '0' : '$whole$fraction');
    if (match.group(1) == '-') unscaled = -unscaled;
    var scale = fraction.length - exponent;
    if (scale < 0) {
      unscaled *= BigInt.from(10).pow(-scale);
      scale = 0;
    }
    return Decimal._(unscaled, scale);
  }

  /// `double` ning eng qisqa yozuvi orqali: `15.5` → `15.5`, `0.3` → `0.3`.
  ///
  /// Serverdan kelgan narx va kurs JSON'da allaqachon `double` bo'lib
  /// o'qiladi. 15 ta qiymatli raqamgacha bo'lgan son shu yozuvda aynan
  /// serverdagidek qaytadi — narx va so'm kursi uchun bu yetarli.
  static Decimal? fromDouble(double value) =>
      value.isFinite ? tryParse(value.toString()) : null;

  bool get isZero => _unscaled == BigInt.zero;

  bool get isNegative => _unscaled.isNegative;

  Decimal operator *(Decimal other) =>
      Decimal._(_unscaled * other._unscaled, _scale + other._scale);

  Decimal operator +(Decimal other) {
    final scale = _scale > other._scale ? _scale : other._scale;
    return Decimal._(
      _rescaled(scale) + other._rescaled(scale),
      scale,
    );
  }

  /// 10^[places] ga bo'lish (foiz uchun `movePointLeft(2)`), aniq.
  Decimal movePointLeft(int places) => Decimal._(_unscaled, _scale + places);

  /// [decimals] xonaga HALF_UP (Java `RoundingMode.HALF_UP`: yarim noldan
  /// uzoqqa). Kam xonali son o'zgarmaydi.
  Decimal round(int decimals) {
    if (_scale <= decimals) return this;
    final divisor = BigInt.from(10).pow(_scale - decimals);
    final magnitude = _unscaled.abs();
    var quotient = magnitude ~/ divisor;
    if ((magnitude % divisor) * BigInt.two >= divisor) quotient += BigInt.one;
    return Decimal._(_unscaled.isNegative ? -quotient : quotient, decimals);
  }

  double toDouble() => double.parse(toString());

  BigInt _rescaled(int scale) => _unscaled * BigInt.from(10).pow(scale - _scale);

  @override
  int compareTo(Decimal other) {
    final scale = _scale > other._scale ? _scale : other._scale;
    return _rescaled(scale).compareTo(other._rescaled(scale));
  }

  @override
  bool operator ==(Object other) => other is Decimal && compareTo(other) == 0;

  @override
  int get hashCode => toDouble().hashCode;

  @override
  String toString() {
    final digits = _unscaled.abs().toString().padLeft(_scale + 1, '0');
    final sign = _unscaled.isNegative ? '-' : '';
    if (_scale == 0) return '$sign$digits';
    final point = digits.length - _scale;
    return '$sign${digits.substring(0, point)}.${digits.substring(point)}';
  }
}
