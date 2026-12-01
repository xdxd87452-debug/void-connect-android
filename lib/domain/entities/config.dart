import '../currency/currency.dart';

/// Configuration concepts are independent on purpose. A VND transaction does
/// not imply a country, locale, timezone, tax regime or payment provider.
class OperatingConfig {
  OperatingConfig({
    required this.countryCode,
    required this.currency,
    required this.locale,
    required this.timeZone,
    required this.taxPolicy,
    required this.paymentProvider,
    required this.paymentMethod,
    required this.commissionPolicy,
    String? globalDefaultRateBps,
    String? globalFeeBearerPolicy,
  }) : globalDefaultRateBps = globalDefaultRateBps ?? '1000',
       globalFeeBearerPolicy = globalFeeBearerPolicy ?? 'UNSPECIFIED';

  final String countryCode;
  final CurrencyConfig currency;
  final String locale;
  final String timeZone;
  final String taxPolicy;
  final String paymentProvider;
  final String paymentMethod;
  final String commissionPolicy;
  String globalDefaultRateBps;
  String globalFeeBearerPolicy;

  static OperatingConfig demo() => OperatingConfig(
    countryCode: 'UNSET',
    currency: CurrencyConfig.vnd,
    locale: 'en-US',
    timeZone: 'UTC',
    taxPolicy: 'PROVISIONAL_DEMO_SUBTOTAL_MINUS_DISCOUNT',
    paymentProvider: 'NONE_SIMULATED',
    paymentMethod: 'NONE_SIMULATED',
    commissionPolicy: 'PROVISIONAL_DEMO_POLICY_NOT_CONTRACTUAL',
  );

  Map<String, dynamic> toDebugMap() => {
    'countryCode': countryCode,
    'currencyCode': currency.code,
    'locale': locale,
    'timeZone': timeZone,
    'taxPolicy': taxPolicy,
    'paymentProvider': paymentProvider,
    'paymentMethod': paymentMethod,
    'commissionPolicy': commissionPolicy,
  };
}
