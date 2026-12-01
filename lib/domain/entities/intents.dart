/// Untrusted client intents. These contain references and quantities only —
/// never prices, commission rates, fee bearers, settlement amounts or statuses.

enum RequestOperation { catalogCheckout, merchantAttestedSale }

class CatalogLineIntent {
  const CatalogLineIntent({
    required this.catalogItemId,
    required this.quantity,
  });
  final String catalogItemId;
  final int quantity;
}

class CatalogCheckoutIntent {
  const CatalogCheckoutIntent({
    required this.idempotencyKey,
    required this.businessId,
    required this.lines,
    this.memberId,
    this.offerId,
    this.currencyCode,
    this.orderKind = 'CART',
    this.existingOrderId,
  });
  final String idempotencyKey;
  final String businessId;
  final String? existingOrderId;
  final List<CatalogLineIntent> lines;
  final String? memberId;
  final String? offerId;
  final String? currencyCode;
  final String orderKind;
}

class MerchantAttestedSaleIntent {
  const MerchantAttestedSaleIntent({
    required this.idempotencyKey,
    required this.businessId,
    required this.amountMinor,
    required this.reference,
    this.memberId,
    this.currencyCode,
  });
  final String idempotencyKey;
  final String businessId;
  final String amountMinor;
  final String reference;
  final String? memberId;
  final String? currencyCode;
}

/// Canonical, deterministic fingerprint of caller-controlled intent fields.
/// Authoritative resolved values are deliberately excluded.
String intentFingerprint({
  required RequestOperation operation,
  required String actorKey,
  required String businessId,
  required String idempotencyKey,
  String lines = '',
  String? offerId,
  String? currencyAssertion,
}) {
  final normalizedOffer = offerId ?? '';
  final normalizedCurrency = currencyAssertion ?? '';
  return [
    operation.name,
    actorKey,
    businessId,
    idempotencyKey,
    lines,
    normalizedOffer,
    normalizedCurrency,
    '', // existingOrderId is handled separately in the repository gate
  ].join('|');
}

String catalogIntentLines(CatalogCheckoutIntent intent) {
  final normalized =
      intent.lines.map((l) => '${l.catalogItemId}x${l.quantity}').toList()
        ..sort();
  return normalized.join(',');
}

class QrVerificationResult {
  const QrVerificationResult({
    required this.tokenValid,
    required this.identityVerified,
    required this.memberId,
    required this.memberNumber,
    required this.memberName,
    required this.membershipStatus,
    required this.cardStatus,
    required this.offersEligible,
    required this.reasons,
  });
  final bool tokenValid;
  final bool identityVerified;
  final String memberId;
  final String memberNumber;
  final String memberName;
  final String membershipStatus;
  final String cardStatus;
  final bool offersEligible;
  final List<String> reasons;
}
