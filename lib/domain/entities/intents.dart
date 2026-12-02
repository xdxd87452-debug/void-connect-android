import 'dart:convert';

/// Untrusted client intents. These contain references and quantities only —
/// never prices, commission rates, fee bearers, settlement amounts or statuses.
///
/// Gate 1 identifiers (`memberId`, `businessId`) are simulation metadata, not
/// authorization controls. Gate 2 must derive the real actor from authenticated
/// server identity.
///
/// Idempotency namespace: exactly `(businessId, operation, idempotencyKey)`.
/// Member context lives in the canonical fingerprint *where it is actually
/// modeled*: `CatalogCheckoutIntent.memberId`, `MerchantAttestedSaleIntent.memberId`
/// and the token-derived member ID used by a redemption attempt. Reusing a key
/// with a different member payload is therefore a fingerprint conflict, not a
/// separate namespace.
///
/// Individual operator identity is absent from Gate 1. `operatorBusinessId`
/// selects a business context, not a person, and `DemoRole` is a demo session
/// selector rather than authorization. No synthetic operator ID is inserted into
/// the namespace or the fingerprint, so operator identity is NOT covered by the
/// current fingerprint. Gate 2 must derive it from authenticated server identity
/// (`auth.uid()` in Supabase) and the business-operator authorization model, and
/// must decide explicitly whether it belongs in the namespace or the fingerprint.

enum RequestOperation {
  catalogCheckout,
  merchantAttestedSale,
  benefitRedemption,
}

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

/// Deterministic canonical JSON for a fingerprint payload.
///
/// Maps are emitted with keys sorted by name; list order is preserved because
/// list position is meaningful in the payload that carries it (catalog lines
/// are pre-sorted by the caller of this helper). No delimiter is ever joined by
/// hand, so a value containing `|` or `,` cannot collide with a neighbouring
/// field.
String canonicalFingerprint(Object? value) {
  if (value is Map) {
    final entries =
        value.entries.map((e) => MapEntry(e.key.toString(), e.value)).toList()
          ..sort((a, b) => a.key.compareTo(b.key));
    final buffer = StringBuffer('{');
    for (var i = 0; i < entries.length; i++) {
      if (i > 0) buffer.write(',');
      buffer
        ..write(jsonEncode(entries[i].key))
        ..write(':')
        ..write(canonicalFingerprint(entries[i].value));
    }
    buffer.write('}');
    return buffer.toString();
  }
  if (value is List) {
    return '[${value.map(canonicalFingerprint).join(',')}]';
  }
  return jsonEncode(value);
}

/// Fingerprint of the caller-controlled payload only.
///
/// Operation, business, actor and idempotency key are *not* included: they form
/// the idempotency namespace, so folding them in here would duplicate the
/// isolation guarantee and hide a namespace bug behind a fingerprint mismatch.
/// Authoritative resolved values (prices, rates, fee bearers) are deliberately
/// excluded — they are derived server-side, never asserted by the caller.
String intentFingerprint(Map<String, Object?> payload) =>
    canonicalFingerprint(payload);

/// Canonical catalog lines. Empty baskets, non-positive quantities and duplicate
/// item references are structural failures rejected before an idempotency claim
/// exists. Surviving lines are ordered by `catalogItemId` so two intents that
/// describe the same basket in a different order fingerprint identically.
///
/// Note on ordering: the repository still materialises order items in the
/// caller's supplied order. That is safe because a replay returns the stored
/// completed result instead of re-materialising anything, and because duplicate
/// item references are rejected before either path runs.
List<Map<String, Object?>> catalogIntentLines(CatalogCheckoutIntent intent) {
  if (intent.lines.isEmpty) {
    throw ArgumentError('At least one catalog line is required');
  }
  final seen = <String>{};
  final lines = <Map<String, Object?>>[];
  for (final line in intent.lines) {
    if (line.quantity <= 0) {
      throw RangeError('Quantity must be positive');
    }
    if (!seen.add(line.catalogItemId)) {
      throw ArgumentError(
        'Duplicate catalog item in intent: ${line.catalogItemId}',
      );
    }
    lines.add(<String, Object?>{
      'catalogItemId': line.catalogItemId,
      'quantity': line.quantity,
    });
  }
  lines.sort(
    (a, b) =>
        (a['catalogItemId'] as String).compareTo(b['catalogItemId'] as String),
  );
  return lines;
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
