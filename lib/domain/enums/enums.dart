/// Domain status values. Names intentionally match the HTML/Vite reference
/// strings so parity tests and logs remain directly comparable.

enum MemberStatus { ACTIVE, INACTIVE, SUSPENDED }

enum MembershipStatus { ACTIVE, EXPIRED, REVOKED, PENDING }

enum CardStatus { ACTIVE, REVOKED }

enum TokenStatus { ACTIVE, EXPIRED, REVOKED }

enum BusinessStatus { APPROVED, PENDING, REJECTED, SUSPENDED }

enum ItemKind { PRODUCT, SERVICE }

enum OrderStatus {
  DRAFT,
  AWAITING_PAYMENT,
  PAID,
  CANCELLED,
  EXPIRED,
  PARTIALLY_REFUNDED,
  REFUNDED,
  DISPUTED,
}

enum PaymentMode { MODE_1_SPLIT, MODE_2_DIRECT }

enum PaymentStatus {
  PENDING,
  SUCCEEDED,
  FAILED,
  PARTIALLY_REFUNDED,
  REFUNDED,
  DISPUTED,
}

/// How a payment's captured state was established.
///
/// `PROVIDER_VERIFIED` is retained only so historical seed rows keep the label
/// they were recorded with. Gate 1 has no payment provider, so no *new* record
/// may claim it; new captures use the explicit `DEMO_*` values.
enum VerificationLevel {
  UNVERIFIED,
  PROVIDER_VERIFIED,
  MERCHANT_CONFIRMED,
  DEMO_SIMULATED,
  DEMO_PROVIDER_EVENT,
}

/// Truthful origin of a payment record. Every payment must state where its
/// captured state came from; there is no default, so a new construction site
/// cannot silently inherit a misleading provenance.
enum CaptureSource { DEMO_SIMULATED, DEMO_PROVIDER_EVENT, LEGACY_SEED }

/// Outcome of a benefit redemption attempt. Only `SUCCEEDED` rows consume an
/// offer-scoped allowance or reserve a redemption reference.
enum RedemptionOutcome { SUCCEEDED, REJECTED }

/// Idempotency lifecycle. A `CLAIMED` record means an attempt owns the key but
/// has not produced a durable result yet, so a replay must not be served from
/// it. Only `COMPLETED` records are replayable.
enum IdempotencyStatus { CLAIMED, COMPLETED }

enum AllocationStatus { PENDING, PROCESSING, SETTLED, RECONCILIATION_REQUIRED }

enum BeneficiaryType { VOID, MERCHANT }

enum CommissionStatus { ACCRUED, INVOICED, PAID, PARTIALLY_REVERSED, REVERSED }

enum RateSource { PARTNER_OVERRIDE, CATEGORY_RATE, GLOBAL_DEFAULT }

enum DiscountType { FIXED, PERCENT }

enum OfferContext { CART, QUICK_CHARGE }

enum FeeBearer { PLATFORM, MERCHANT, CUSTOMER, SHARED, UNSPECIFIED }

enum InvoiceStatus { ISSUED, ADJUSTED, PAID, CREDITED }

enum CreditNoteStatus { OPEN, APPLIED }

enum RefundChannel { MERCHANT_OFF_PLATFORM, VOID_SIMULATED_CLEARING }

enum RefundSettlement { MERCHANT_CONFIRMED, SIMULATED_PROVIDER }

enum DemoRole { member, partner, admin }

/// Text helpers keep stored values stable across the mock and future RPC layer.
extension EnumText on Enum {
  String get wire => name;
}
