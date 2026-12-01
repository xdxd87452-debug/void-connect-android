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

enum VerificationLevel { UNVERIFIED, PROVIDER_VERIFIED, MERCHANT_CONFIRMED }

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
