/// Indicative arithmetic only. The server alone issues a payable quote.
/// Exact rational math avoids binary floating-point rounding in CFA and EUR.
class TransferAmountPreview {
  static (BigInt, BigInt) _fraction(String value) {
    final parts = value.split('.');
    final decimals = parts.length == 1 ? '' : parts[1];
    return (BigInt.parse(parts[0] + decimals), BigInt.from(10).pow(decimals.length));
  }

  static num convert({required num amount, required String rate,
    required bool reverse, required int precision}) {
    if (!amount.isFinite || amount <= 0 || precision < 0 || precision > 8) return 0;
    try {
      final (a, ad) = _fraction(amount.toString());
      final (r, rd) = _fraction(rate);
      if (r <= BigInt.zero) return 0;
      final scale = BigInt.from(10).pow(precision);
      final numerator = a * (reverse ? rd : r) * scale;
      final denominator = ad * (reverse ? r : rd);
      final quotient = numerator ~/ denominator;
      final remainder = numerator % denominator;
      final roundUp = reverse ? remainder > BigInt.zero : remainder * BigInt.from(2) >= denominator;
      final rounded = quotient + (roundUp ? BigInt.one : BigInt.zero);
      return precision == 0 ? rounded.toInt() : rounded.toDouble() / scale.toDouble();
    } on FormatException {
      return 0;
    }
  }
}
