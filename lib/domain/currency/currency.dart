/// Currency configuration is deliberately separate from country, locale,
/// timezone, tax configuration and payment-provider configuration.
///
/// Monetary values are integer strings in the currency's minor unit. VND has
/// zero fraction digits in Gate 1; a non-zero-fraction test currency exists so
/// precision logic can be verified without enabling unsupported transactions.
class CurrencyConfig {
  const CurrencyConfig({
    required this.code,
    required this.symbol,
    required this.fractionDigits,
    this.enabled = true,
  });

  final String code;
  final String symbol;
  final int fractionDigits;
  final bool enabled;

  static const CurrencyConfig vnd = CurrencyConfig(
    code: 'VND',
    symbol: '\u20ab',
    fractionDigits: 0,
    enabled: true,
  );

  /// Test-only currency. Never enabled for Gate 1 transactions.
  static const CurrencyConfig testUsd = CurrencyConfig(
    code: 'USD',
    symbol: '\$',
    fractionDigits: 2,
    enabled: false,
  );

  static const List<CurrencyConfig> known = [vnd, testUsd];

  static CurrencyConfig of(String code) => known.firstWhere(
    (c) => c.code == code,
    orElse: () => throw ArgumentError('Unsupported currency: $code'),
  );

  static bool isEnabled(String code) =>
      known.any((c) => c.code == code && c.enabled);
}

/// Exact integer minor-unit conversion. Never uses floating point.
BigInt toMinor(Object value, [String label = 'amount']) {
  if (value is BigInt) return value;
  if (value is int) return BigInt.from(value);
  if (value is String) {
    final text = value.trim();
    if (RegExp(r'^-?\d+$').hasMatch(text)) return BigInt.parse(text);
  }
  throw FormatException(
    '$label: expected an integer minor-unit value, got $value',
  );
}

String minorString(Object value, [String label = 'amount']) =>
    toMinor(value, label).toString();

String sumMinor(Iterable<Object> values) {
  var total = BigInt.zero;
  for (final value in values) {
    total += toMinor(value);
  }
  return total.toString();
}

/// BigInt-safe display grouping with no Number conversion or exponent output.
String formatMoney(
  Object value, [
  CurrencyConfig currency = CurrencyConfig.vnd,
]) {
  final amount = toMinor(value, 'formatMoney');
  final negative = amount.isNegative;
  final digits = amount.abs().toString();
  final fractionDigits = currency.fractionDigits;
  var integerDigits = digits;
  var fraction = '';
  if (fractionDigits > 0) {
    final padded = digits.padLeft(fractionDigits + 1, '0');
    integerDigits = padded.substring(0, padded.length - fractionDigits);
    fraction = '.${padded.substring(padded.length - fractionDigits)}';
  }
  final buffer = StringBuffer();
  for (var i = 0; i < integerDigits.length; i++) {
    if (i > 0 && (integerDigits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(integerDigits[i]);
  }
  final spacer =
      currency.symbol.isNotEmpty &&
          RegExp(r'[A-Za-z]$').hasMatch(currency.symbol)
      ? ' '
      : '';
  return '${negative ? '-' : ''}${currency.symbol}$spacer$buffer$fraction';
}

String formatRate(Object rateBps) {
  final bps = toMinor(rateBps, 'rateBps');
  if (bps % BigInt.from(100) == BigInt.zero) {
    return '${bps ~/ BigInt.from(100)}%';
  }
  return '$bps bps';
}
