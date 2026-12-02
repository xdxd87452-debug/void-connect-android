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

/// Validated currency identity backed by the central registry. Reporting and
/// logging accept this value object rather than arbitrary currency strings, so
/// an unknown code fails at the boundary instead of being silently formatted as
/// the default currency.
class CurrencyCode {
  const CurrencyCode._(this.code);

  final String code;

  static const CurrencyCode vnd = CurrencyCode._('VND');
  static const CurrencyCode usd = CurrencyCode._('USD');

  static const List<CurrencyCode> known = [vnd, usd];

  /// Accepts a [CurrencyCode] or a string. Throws for anything outside the
  /// registry — there is deliberately no silent fallback.
  static CurrencyCode of(Object? value) {
    final resolved = tryOf(value);
    if (resolved == null) {
      throw ArgumentError('Unsupported currency code: $value');
    }
    return resolved;
  }

  static CurrencyCode? tryOf(Object? value) {
    if (value is CurrencyCode) return value;
    final normalized = (value ?? '').toString().trim().toUpperCase();
    for (final candidate in known) {
      if (candidate.code == normalized) return candidate;
    }
    return null;
  }

  CurrencyConfig get config => CurrencyConfig.of(code);

  bool get enabled => config.enabled;

  @override
  String toString() => code;

  @override
  bool operator ==(Object other) => other is CurrencyCode && other.code == code;

  @override
  int get hashCode => code.hashCode;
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
///
/// The currency is a required argument on purpose: there is no default, so a
/// caller cannot render a minor-unit amount in the wrong currency by omission.
String formatMoney(Object value, CurrencyConfig currency) {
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

/// Formats an amount in the currency named by [currencyCode]. An unknown code
/// throws rather than silently rendering in the default currency.
String formatMoneyIn(Object value, Object? currencyCode) =>
    formatMoney(value, CurrencyCode.of(currencyCode).config);
