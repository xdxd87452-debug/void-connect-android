import '../currency/currency.dart';
import '../entities/entities.dart';
import '../enums/enums.dart';
import '../validation/rate.dart';

class CommissionSplit {
  const CommissionSplit(this.commissionMinor, this.merchantNetMinor);
  final String commissionMinor;
  final String merchantNetMinor;
}

/// Floor-rounded bps split. commission + merchantNet === base always holds.
CommissionSplit calculateCommission(
  Object commissionBaseMinor,
  Object rateBps,
) {
  final base = toMinor(commissionBaseMinor, 'commissionBaseMinor');
  final rate = assertRateBps(rateBps, 'rateBps');
  if (base < BigInt.zero) {
    throw RangeError('commissionBaseMinor must not be negative');
  }
  final commission = (base * BigInt.from(rate)) ~/ BigInt.from(bpsDenominator);
  return CommissionSplit(commission.toString(), (base - commission).toString());
}

class RateResolution {
  const RateResolution(this.rateBps, this.rateSource);
  final String rateBps;
  final String rateSource;
}

/// Partner override > Category rate > Global default.
RateResolution resolveCommissionRate({
  Object? partnerOverrideBps,
  Object? categoryRateBps,
  Object globalDefaultBps = globalDefaultRateBps,
}) {
  final globalRate = assertRateBps(globalDefaultBps, 'globalDefaultBps');
  if (partnerOverrideBps != null && partnerOverrideBps != '') {
    return RateResolution(
      assertRateBps(partnerOverrideBps, 'partnerOverrideBps').toString(),
      RateSource.PARTNER_OVERRIDE.name,
    );
  }
  if (categoryRateBps != null && categoryRateBps != '') {
    return RateResolution(
      assertRateBps(categoryRateBps, 'categoryRateBps').toString(),
      RateSource.CATEGORY_RATE.name,
    );
  }
  return RateResolution(globalRate.toString(), RateSource.GLOBAL_DEFAULT.name);
}

/// Snapshot fields win over live rates so in-flight transactions cannot be
/// altered by later configuration edits. The input type lives in the domain
/// entities file so repositories, controllers and UI share one definition.

class QuotedLine {
  QuotedLine({
    required this.id,
    required this.orderItemId,
    required this.catalogItemId,
    required this.itemNameSnapshot,
    required this.quantity,
    required this.unitPriceMinor,
    required this.lineSubtotalMinor,
    required this.lineDiscountMinor,
    required this.lineCommissionBaseMinor,
    required this.rateBpsSnapshot,
    required this.rateSourceSnapshot,
    required this.commissionCategoryIdSnapshot,
    required this.lineCommissionMinor,
    required this.lineMerchantNetMinor,
    required this.currencyCode,
  });
  final String? id;
  final String? orderItemId;
  final String? catalogItemId;
  final String itemNameSnapshot;
  final String quantity;
  final String unitPriceMinor;
  final String lineSubtotalMinor;
  final String lineDiscountMinor;
  final String lineCommissionBaseMinor;
  final String rateBpsSnapshot;
  final String rateSourceSnapshot;
  final String? commissionCategoryIdSnapshot;
  final String lineCommissionMinor;
  final String lineMerchantNetMinor;
  final String currencyCode;
}

QuotedLine quoteCartLine(QuoteLineInput input) {
  final effectiveRateBps =
      input.rateBpsSnapshot ?? input.rateBps ?? globalDefaultRateBps;
  final effectiveRateSource =
      input.rateSourceSnapshot ??
      input.rateSource ??
      RateSource.GLOBAL_DEFAULT.name;
  final qty = toMinor(input.quantity, 'quantity');
  if (qty <= BigInt.zero) throw RangeError('quantity must be positive');
  final unit = toMinor(input.unitPriceMinor, 'unitPriceMinor');
  if (unit < BigInt.zero) {
    throw RangeError('unitPriceMinor must not be negative');
  }
  final discount = toMinor(input.lineDiscountMinor, 'lineDiscountMinor');
  if (discount < BigInt.zero) {
    throw RangeError('lineDiscountMinor must not be negative');
  }

  final lineSubtotal = unit * qty;
  if (discount > lineSubtotal) {
    throw RangeError('lineDiscountMinor exceeds line subtotal');
  }
  final commissionBase = lineSubtotal - discount;
  final split = calculateCommission(commissionBase, effectiveRateBps);
  return QuotedLine(
    id: input.id,
    orderItemId: input.orderItemId,
    catalogItemId: input.catalogItemId,
    itemNameSnapshot: input.itemNameSnapshot,
    quantity: qty.toString(),
    unitPriceMinor: unit.toString(),
    lineSubtotalMinor: lineSubtotal.toString(),
    lineDiscountMinor: discount.toString(),
    lineCommissionBaseMinor: commissionBase.toString(),
    rateBpsSnapshot: toMinor(effectiveRateBps, 'rateBps').toString(),
    rateSourceSnapshot: effectiveRateSource,
    commissionCategoryIdSnapshot: input.commissionCategoryIdSnapshot,
    lineCommissionMinor: split.commissionMinor,
    lineMerchantNetMinor: split.merchantNetMinor,
    currencyCode: input.currencyCode,
  );
}

class CartQuote {
  CartQuote({
    required this.lines,
    required this.subtotalMinor,
    required this.memberDiscountMinor,
    required this.commissionBaseMinor,
    required this.customerPayableMinor,
    required this.commissionMinor,
    required this.merchantNetMinor,
    required this.currencyCode,
  });
  final List<QuotedLine> lines;
  final String subtotalMinor;
  final String memberDiscountMinor;
  final String commissionBaseMinor;
  final String customerPayableMinor;
  final String commissionMinor;
  final String merchantNetMinor;
  final String currencyCode;
}

/// A cart has exactly one business, one currency and independently floored
/// commission per line. Mixed currencies are rejected.
CartQuote quoteCart(List<QuoteLineInput> lines) {
  if (lines.isEmpty) throw RangeError('quoteCart requires at least one line');
  final currencies = lines.map((l) => l.currencyCode).toSet();
  if (currencies.length != 1) {
    throw RangeError('Mixed-currency carts are not supported in Gate 1');
  }
  final currencyCode = currencies.single;
  if (!CurrencyConfig.isEnabled(currencyCode)) {
    throw RangeError('Unsupported currency for transactions: $currencyCode');
  }
  final quoted = lines.map(quoteCartLine).toList();
  final subtotal = sumMinor(quoted.map((l) => l.lineSubtotalMinor));
  final discount = sumMinor(quoted.map((l) => l.lineDiscountMinor));
  return CartQuote(
    lines: quoted,
    subtotalMinor: subtotal,
    memberDiscountMinor: discount,
    commissionBaseMinor: sumMinor(quoted.map((l) => l.lineCommissionBaseMinor)),
    customerPayableMinor: (toMinor(subtotal) - toMinor(discount)).toString(),
    commissionMinor: sumMinor(quoted.map((l) => l.lineCommissionMinor)),
    merchantNetMinor: sumMinor(quoted.map((l) => l.lineMerchantNetMinor)),
    currencyCode: currencyCode,
  );
}

CartQuote quoteQuickCharge({
  Object amountMinor = '0',
  Object discountMinor = '0',
  Object rateBps = globalDefaultRateBps,
  String rateSource = 'GLOBAL_DEFAULT',
  String? commissionCategoryIdSnapshot,
}) {
  return quoteCart([
    QuoteLineInput(
      id: 'qc-line',
      itemNameSnapshot: 'Quick Charge (ad-hoc)',
      quantity: 1,
      unitPriceMinor: amountMinor,
      lineDiscountMinor: discountMinor,
      rateBps: rateBps,
      rateSource: rateSource,
      commissionCategoryIdSnapshot: commissionCategoryIdSnapshot,
    ),
  ]);
}

/// Offer gating. Product offers never leak to Quick Charge or other items.
String resolveOfferDiscount({
  Map<String, dynamic>? offer,
  String? tierId,
  String context = 'CART',
  bool quickChargePerkSelected = false,
  Object amountMinor = '0',
  String? catalogItemId,
}) {
  if (offer == null) return '0';
  final offerTier = offer['tierId'] as String?;
  if (tierId != null && offerTier != tierId) return '0';
  final base = toMinor(amountMinor, 'offerAmountMinor');
  if (base <= BigInt.zero) return '0';
  final offerCatalogItemId = offer['catalogItemId'] as String?;
  if (offerCatalogItemId != null && catalogItemId != offerCatalogItemId) {
    return '0';
  }
  if (context == 'QUICK_CHARGE') {
    if (offerCatalogItemId != null) return '0';
    if (offer['quickChargeEligible'] != true || !quickChargePerkSelected) {
      return '0';
    }
  }
  BigInt discount;
  final type = offer['discountType'] as String?;
  if (type == 'PERCENT') {
    discount = toMinor(
      calculateCommission(base, offer['discountBps'] ?? '0').commissionMinor,
    );
  } else if (type == 'FIXED') {
    discount = toMinor(
      offer['discountValueMinor'] ?? '0',
      'discountValueMinor',
    );
    if (discount > base) discount = base;
  } else {
    return '0';
  }
  return (discount < BigInt.zero ? BigInt.zero : discount).toString();
}

Map<String, dynamic>? findApplicableOffer({
  required List<Map<String, dynamic>> offers,
  required String businessId,
  required String? tierId,
  String? catalogItemId,
}) {
  for (final offer in offers) {
    if (offer['businessId'] == businessId &&
        offer['tierId'] == tierId &&
        (offer['catalogItemId'] == null ||
            offer['catalogItemId'] == catalogItemId)) {
      return offer;
    }
  }
  return null;
}

/// Build a stored assessment line with all refund-tracking fields initialized.
Map<String, dynamic> buildAssessmentLine({
  required String id,
  required String assessmentId,
  String? orderItemId,
  String? commissionCategoryIdSnapshot,
  Object rateBpsSnapshot = globalDefaultRateBps,
  String rateSource = 'GLOBAL_DEFAULT',
  Object commissionBaseMinor = '0',
  String currencyCode = 'VND',
}) {
  final base = toMinor(commissionBaseMinor, 'commissionBaseMinor');
  final split = calculateCommission(base, rateBpsSnapshot);
  final commission = toMinor(split.commissionMinor);
  return {
    'id': id,
    'assessmentId': assessmentId,
    'orderItemId': orderItemId,
    'commissionCategoryIdSnapshot': commissionCategoryIdSnapshot,
    'rateBpsSnapshot': toMinor(rateBpsSnapshot, 'rateBps').toString(),
    'rateSource': rateSource,
    'commissionBaseMinor': base.toString(),
    'commissionMinor': commission.toString(),
    'merchantNetMinor': split.merchantNetMinor,
    'originalCommissionBaseMinor': base.toString(),
    'originalCommissionMinor': commission.toString(),
    'cumulativeRefundedCommissionBaseMinor': '0',
    'remainingCommissionBaseRefundableMinor': base.toString(),
    'cumulativeCommissionReversedMinor': '0',
    'remainingCommissionMinor': commission.toString(),
    'currencyCode': currencyCode,
  };
}

Map<String, String> aggregateAssessment(Iterable<Map<String, dynamic>> lines) {
  String sum(String key) =>
      sumMinor(lines.map((l) => (l[key] ?? '0') as Object));
  return {
    'commissionBaseMinor': sum('commissionBaseMinor'),
    'commissionMinor': sum('commissionMinor'),
    'merchantNetMinor': sum('merchantNetMinor'),
    'cumulativeRefundedCommissionBaseMinor': sum(
      'cumulativeRefundedCommissionBaseMinor',
    ),
    'cumulativeCommissionReversedMinor': sum(
      'cumulativeCommissionReversedMinor',
    ),
  };
}

String deriveCommissionStatus(
  Iterable<Map<String, dynamic>> lines, [
  String fallback = 'ACCRUED',
]) {
  if (lines.isEmpty) return fallback;
  final reversed = lines.every(
    (line) =>
        toMinor(line['remainingCommissionBaseRefundableMinor'] ?? '0') ==
        BigInt.zero,
  );
  final partial = lines.any(
    (line) =>
        toMinor(line['cumulativeCommissionReversedMinor'] ?? '0') > BigInt.zero,
  );
  if (reversed) return 'REVERSED';
  if (partial) return 'PARTIALLY_REVERSED';
  return fallback;
}

int _idSequence = 0;

/// Local duplicate-click guard only. NOT distributed/webhook idempotency.
String createIdempotencyKey(String prefix) {
  _idSequence += 1;
  return '$prefix-${_toBase36(DateTime.now().microsecondsSinceEpoch)}-$_idSequence';
}

String _toBase36(int value) {
  if (value == 0) return '0';
  const chars = '0123456789abcdefghijklmnopqrstuvwxyz';
  final buffer = StringBuffer();
  var remaining = value;
  while (remaining > 0) {
    buffer.write(chars[remaining % 36]);
    remaining ~/= 36;
  }
  return buffer.toString().split('').reversed.join();
}
