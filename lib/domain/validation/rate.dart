import '../currency/currency.dart';

const int bpsDenominator = 10000;

/// Integer basis points must be within [0, 10000]. Never coerce floats.
int assertRateBps(Object value, [String label = 'rateBps']) {
  final rate = toMinor(value, label);
  if (rate < BigInt.zero || rate > BigInt.from(bpsDenominator)) {
    throw RangeError(
      '$label must be an integer between 0 and 10000 bps (received $rate)',
    );
  }
  return rate.toInt();
}

const int globalDefaultRateBps = 1000;
