import '../enums/enums.dart';
import 'config.dart';

T? byId<T>(Iterable<T> items, String id) {
  for (final item in items) {
    if (_idOf(item as Object) == id) return item;
  }
  return null;
}

String _idOf(Object entity) => (entity as dynamic).id as String;

class Member {
  Member({
    required this.id,
    required this.memberNumber,
    required this.name,
    required this.email,
    required this.tierId,
    required this.status,
    required this.joinedAt,
    required this.note,
  });
  final String id;
  final String memberNumber;
  final String name;
  final String email;
  final String tierId;
  String status;
  final String joinedAt;
  final String note;
}

class MembershipTier {
  MembershipTier({
    required this.id,
    required this.name,
    required this.rank,
    required this.benefits,
    required this.quickChargeEligibleDefault,
    required this.offerIds,
  });
  final String id;
  final String name;
  final int rank;
  final List<String> benefits;
  final bool quickChargeEligibleDefault;
  final List<String> offerIds;
}

class Membership {
  Membership({
    required this.id,
    required this.memberId,
    required this.tierId,
    required this.status,
    required this.validFrom,
    required this.validUntil,
  });
  final String id;
  final String memberId;
  final String tierId;
  String status;
  String validFrom;
  String validUntil;
}

class MembershipCard {
  MembershipCard({
    required this.id,
    required this.memberId,
    required this.cardNumber,
    required this.status,
    required this.issuedAt,
    this.revokedAt,
  });
  final String id;
  final String memberId;
  final String cardNumber;
  String status;
  final String issuedAt;
  String? revokedAt;
}

class QrToken {
  QrToken({
    required this.id,
    required this.tokenId,
    required this.cardId,
    required this.status,
    required this.issuedAt,
    this.revokedAt,
    this.expiresAt,
  });
  final String id;
  final String tokenId;
  final String cardId;
  String status;
  final String issuedAt;
  String? revokedAt;
  String? expiresAt;
}

class BusinessCategory {
  BusinessCategory({required this.id, required this.name});
  final String id;
  final String name;
}

class CommissionCategory {
  CommissionCategory({
    required this.id,
    required this.name,
    required this.defaultCommissionRateBps,
  });
  final String id;
  final String name;
  String? defaultCommissionRateBps;
}

class Business {
  Business({
    required this.id,
    required this.name,
    required this.status,
    required this.businessCategoryId,
    required this.customCommissionRateBps,
    required this.description,
    required this.locations,
    required this.appliedAt,
    required this.reviewedAt,
    this.currencyCode = 'VND',
    this.partnerFeeBearerPolicy,
  });
  final String id;
  final String name;
  String status;
  final String businessCategoryId;
  String? customCommissionRateBps;
  String? partnerFeeBearerPolicy;
  final String description;
  final List<String> locations;
  final String appliedAt;
  String? reviewedAt;
  final String currencyCode;
}

class CatalogItem {
  CatalogItem({
    required this.id,
    required this.businessId,
    required this.commissionCategoryId,
    required this.itemKind,
    required this.name,
    required this.priceMinor,
    required this.description,
    this.currencyCode = 'VND',
  });
  final String id;
  final String businessId;
  final String? commissionCategoryId;
  final String itemKind;
  final String name;
  final String priceMinor;
  final String description;
  final String currencyCode;
}

class MemberOffer {
  MemberOffer({
    required this.id,
    required this.businessId,
    required this.catalogItemId,
    required this.tierId,
    required this.discountType,
    required this.discountBps,
    required this.discountValueMinor,
    required this.quickChargeEligible,
    required this.label,
    required this.maxRedemptionsPerMember,
  });
  final String id;
  final String businessId;
  final String? catalogItemId;
  final String tierId;
  String discountType;
  String discountBps;
  String discountValueMinor;
  final bool quickChargeEligible;
  final String label;

  /// Offer-scoped allowance per member. `null` means unlimited, which is how
  /// every seeded Gate 1 offer is configured; an admin may set a limit through
  /// [AppRepository.updateOffer].
  int? maxRedemptionsPerMember;
}

/// Durable record of one successful benefit redemption. Rejected attempts are
/// retained on the idempotency claim instead: they never create a row, consume
/// an allowance or reserve a reference.
class BenefitRedemption {
  BenefitRedemption({
    required this.id,
    required this.businessId,
    required this.memberId,
    required this.offerId,
    required this.reference,
    required this.idempotencyKey,
    required this.outcome,
    required this.createdAt,
  });
  final String id;
  final String businessId;
  final String memberId;
  final String offerId;
  final String reference;
  final String idempotencyKey;
  final RedemptionOutcome outcome;
  final String createdAt;
}

class Order {
  Order({
    required this.id,
    required this.displayId,
    required this.orderKind,
    required this.memberId,
    required this.businessId,
    required this.subtotalMinor,
    required this.memberDiscountMinor,
    required this.commissionBaseMinor,
    required this.customerPayableMinor,
    required this.orderStatus,
    required this.createdAt,
    required this.idempotencyKey,
    required this.description,
    required this.quoteLines,
    this.currencyCode = 'VND',
  });
  final String id;
  final String displayId;
  final String orderKind;
  final String? memberId;
  final String businessId;
  final String subtotalMinor;
  final String memberDiscountMinor;
  final String commissionBaseMinor;
  final String customerPayableMinor;
  String orderStatus;
  final String createdAt;
  final String? idempotencyKey;
  final String description;
  final List<QuoteLineInput> quoteLines;
  final String currencyCode;
}

class QuoteLineInput {
  QuoteLineInput({
    this.id,
    this.orderItemId,
    this.catalogItemId,
    this.itemNameSnapshot = '',
    this.quantity = '1',
    this.unitPriceMinor = '0',
    this.lineDiscountMinor = '0',
    this.rateBps,
    this.rateSource,
    this.rateBpsSnapshot,
    this.rateSourceSnapshot,
    this.commissionCategoryIdSnapshot,
    this.currencyCode = 'VND',
  });
  final String? id;
  final String? orderItemId;
  final String? catalogItemId;
  final String itemNameSnapshot;
  final Object quantity;
  final Object unitPriceMinor;
  final Object lineDiscountMinor;
  final Object? rateBps;
  final String? rateSource;
  final Object? rateBpsSnapshot;
  final String? rateSourceSnapshot;
  final String? commissionCategoryIdSnapshot;
  final String currencyCode;
}

class OrderItem {
  OrderItem({
    required this.id,
    required this.orderId,
    required this.catalogItemId,
    required this.itemNameSnapshot,
    required this.quantity,
    required this.unitPriceMinor,
    required this.lineSubtotalMinor,
    required this.lineDiscountMinor,
    required this.lineCommissionBaseMinor,
    this.currencyCode = 'VND',
  });
  final String id;
  final String orderId;
  final String? catalogItemId;
  final String itemNameSnapshot;
  final String quantity;
  final String unitPriceMinor;
  final String lineSubtotalMinor;
  final String lineDiscountMinor;
  final String lineCommissionBaseMinor;
  final String currencyCode;
}

class CartEntry {
  CartEntry({
    required this.id,
    required this.businessId,
    required this.catalogItemId,
    required this.itemNameSnapshot,
    required this.quantity,
    required this.unitPriceMinor,
    required this.lineDiscountMinor,
    this.currencyCode = 'VND',
  });
  final String id;
  final String businessId;
  final String catalogItemId;
  final String itemNameSnapshot;
  String quantity;
  final String unitPriceMinor;
  final String lineDiscountMinor;
  final String currencyCode;
}

class Payment {
  Payment({
    required this.id,
    required this.orderId,
    required this.paymentMode,
    required this.amountMinor,
    required this.providerFeeMinor,
    required this.providerFeeBearer,
    required this.verificationLevel,
    required this.paymentStatus,
    required this.originalRefundableMinor,
    required this.cumulativeRefundedMinor,
    required this.remainingRefundableMinor,
    required this.createdAt,
    this.currencyCode = 'VND',
    this.failureReason,
    this.refundId,
    required this.captureSource,
  });
  final String id;
  final String orderId;
  final String paymentMode;
  final String amountMinor;
  final String providerFeeMinor;
  final String providerFeeBearer;

  /// Verification label. Mutable only through the guarded demo provider-event
  /// path, which never touches historical rows.
  String verificationLevel;
  String paymentStatus;
  final String originalRefundableMinor;
  String cumulativeRefundedMinor;
  String remainingRefundableMinor;
  final String createdAt;
  final String currencyCode;
  final String? failureReason;
  String? refundId;

  /// Where this record's captured state came from. Required so provenance can
  /// never be implied by a default value. Mutable only through the guarded
  /// demo provider-event path, which refuses to rewrite historical rows.
  CaptureSource captureSource;
}

class PaymentAllocation {
  PaymentAllocation({
    required this.id,
    required this.paymentId,
    required this.beneficiaryType,
    required this.expectedAmountMinor,
    required this.actualAmountMinor,
    required this.allocationStatus,
    required this.failureReason,
    required this.updatedAt,
    this.currencyCode = 'VND',
  });
  final String id;
  final String paymentId;
  final String beneficiaryType;
  final String expectedAmountMinor;
  String actualAmountMinor;
  String allocationStatus;
  String? failureReason;
  String updatedAt;
  final String currencyCode;
}

class PaymentAttempt {
  PaymentAttempt({
    required this.id,
    required this.orderId,
    required this.outcome,
    required this.paymentId,
    required this.paymentMode,
    required this.idempotencyKey,
    required this.createdAt,
    required this.reason,
  });
  final String id;
  final String orderId;
  final String outcome;
  final String? paymentId;
  final String paymentMode;
  final String? idempotencyKey;
  final String createdAt;
  final String? reason;
}

/// One idempotency claim, keyed by canonical namespace rather than by the raw
/// caller key. Claim state and completed result are deliberately separate:
/// a `CLAIMED` record carries no result and must never be replayed, but it is
/// retained so an identical retry can re-evaluate the same attempt.
class IdempotencyRecord {
  IdempotencyRecord({
    required this.namespace,
    required this.operation,
    required this.status,
    required this.fingerprint,
    required this.createdAt,
    this.orderId,
    this.paymentId,
    this.assessmentId,
    this.resultRef,
    this.completedAt,
    this.attempts = 1,
    this.lastFailure,
  });
  final String namespace;
  final String operation;
  IdempotencyStatus status;
  final String fingerprint;
  final String createdAt;
  String? orderId;
  String? paymentId;
  String? assessmentId;

  /// Result identifier for operations that produce no transaction — currently
  /// the [BenefitRedemption] id. Null for checkout operations.
  String? resultRef;

  /// How many times this namespace+fingerprint attempt has been evaluated. A
  /// retry of a rejected or failed attempt increments this instead of creating a
  /// second claim.
  int attempts;

  /// Typed marker for why the last attempt produced no completed result.
  /// `null` while the attempt is running or after it completes.
  String? lastFailure;
  String? completedAt;
}

class CommissionAssessment {
  CommissionAssessment({
    required this.id,
    required this.orderId,
    required this.paymentId,
    required this.businessId,
    required this.commissionBaseMinor,
    required this.commissionMinor,
    required this.merchantNetMinor,
    required this.commissionStatus,
    required this.createdAt,
    this.invoiceId,
    this.currencyCode = 'VND',
  });
  final String id;
  final String orderId;
  final String paymentId;
  final String businessId;
  String commissionBaseMinor;
  String commissionMinor;
  String merchantNetMinor;
  String commissionStatus;
  final String createdAt;
  String? invoiceId;
  final String currencyCode;
}

class AssessmentLine {
  AssessmentLine({
    required this.id,
    required this.assessmentId,
    required this.orderItemId,
    required this.commissionCategoryIdSnapshot,
    required this.rateBpsSnapshot,
    required this.rateSource,
    required this.commissionBaseMinor,
    required this.commissionMinor,
    required this.merchantNetMinor,
    required this.originalCommissionBaseMinor,
    required this.originalCommissionMinor,
    required this.cumulativeRefundedCommissionBaseMinor,
    required this.remainingCommissionBaseRefundableMinor,
    required this.cumulativeCommissionReversedMinor,
    required this.remainingCommissionMinor,
    this.currencyCode = 'VND',
  });
  final String id;
  final String assessmentId;
  final String? orderItemId;
  final String? commissionCategoryIdSnapshot;
  final String rateBpsSnapshot;
  final String rateSource;
  final String commissionBaseMinor;
  final String commissionMinor;
  final String merchantNetMinor;
  final String originalCommissionBaseMinor;
  final String originalCommissionMinor;
  String cumulativeRefundedCommissionBaseMinor;
  String remainingCommissionBaseRefundableMinor;
  String cumulativeCommissionReversedMinor;
  String remainingCommissionMinor;
  final String currencyCode;
}

class MerchantInvoice {
  MerchantInvoice({
    required this.id,
    required this.businessId,
    required this.invoiceNumber,
    required this.assessmentIds,
    required this.totalCommissionMinor,
    required this.adjustmentsMinor,
    required this.creditAppliedMinor,
    required this.amountDueMinor,
    required this.invoiceStatus,
    required this.createdAt,
    this.currencyCode = 'VND',
    this.paidAt,
    this.paidAmountMinor,
    this.paymentJournalId,
  });
  final String id;
  final String businessId;
  final String invoiceNumber;
  final List<String> assessmentIds;
  final String totalCommissionMinor;
  String adjustmentsMinor;
  String creditAppliedMinor;
  String amountDueMinor;
  String invoiceStatus;
  final String createdAt;
  final String currencyCode;
  String? paidAt;
  String? paidAmountMinor;
  String? paymentJournalId;
}

class InvoiceAdjustment {
  InvoiceAdjustment({
    required this.id,
    required this.invoiceId,
    required this.assessmentId,
    required this.refundId,
    required this.amountMinor,
    required this.reason,
    required this.createdAt,
    this.currencyCode = 'VND',
    this.journalId,
  });
  final String id;
  final String invoiceId;
  final String assessmentId;
  final String refundId;
  final String amountMinor;
  final String reason;
  final String createdAt;
  final String currencyCode;
  String? journalId;
}

class MerchantCreditNote {
  MerchantCreditNote({
    required this.id,
    required this.businessId,
    required this.invoiceId,
    required this.assessmentId,
    required this.refundId,
    required this.amountMinor,
    required this.remainingAmountMinor,
    required this.appliedMinor,
    required this.status,
    required this.reason,
    required this.createdAt,
    this.currencyCode = 'VND',
    this.journalId,
    this.appliedToInvoiceId,
  });
  final String id;
  final String businessId;
  final String invoiceId;
  final String assessmentId;
  final String refundId;
  final String amountMinor;
  String remainingAmountMinor;
  String appliedMinor;
  String status;
  final String reason;
  final String createdAt;
  String currencyCode;
  String? journalId;
  String? appliedToInvoiceId;
}

class Refund {
  Refund({
    required this.id,
    required this.paymentId,
    required this.orderId,
    required this.cashRefundMinor,
    required this.originalRefundableMinor,
    required this.cumulativeRefundedMinor,
    required this.remainingRefundableMinor,
    required this.totalCommissionReversedMinor,
    required this.refundChannel,
    required this.refundSettlement,
    required this.note,
    required this.createdAt,
    this.currencyCode = 'VND',
    this.journalId,
    this.invoiceAdjustmentId,
    this.creditNoteId,
  });
  final String id;
  final String paymentId;
  final String orderId;
  final String cashRefundMinor;
  final String originalRefundableMinor;
  final String cumulativeRefundedMinor;
  final String remainingRefundableMinor;
  final String totalCommissionReversedMinor;
  final String refundChannel;
  final String refundSettlement;
  final String note;
  final String createdAt;
  final String currencyCode;
  String? journalId;
  String? invoiceAdjustmentId;
  String? creditNoteId;
}

class RefundLineAllocation {
  RefundLineAllocation({
    required this.id,
    required this.refundId,
    required this.commissionAssessmentLineId,
    required this.cashRefundMinor,
    required this.commissionableBaseRefundMinor,
    required this.incrementalCommissionReversedMinor,
    this.currencyCode = 'VND',
  });
  final String id;
  final String refundId;
  final String commissionAssessmentLineId;
  final String cashRefundMinor;
  final String commissionableBaseRefundMinor;
  final String incrementalCommissionReversedMinor;
  final String currencyCode;
}

class JournalPosting {
  JournalPosting({
    required this.account,
    required this.side,
    required this.amountMinor,
    this.currencyCode = 'VND',
  });
  final String account;
  final String side;
  final String amountMinor;
  final String currencyCode;
}

class LedgerJournal {
  LedgerJournal({
    required this.id,
    required this.orderId,
    required this.memo,
    required this.createdAt,
    required this.mark,
    required this.postings,
    this.refundId,
  });
  final String id;
  final String orderId;
  final String memo;
  final String createdAt;
  final String mark;
  final List<JournalPosting> postings;
  String? refundId;
}

/// Mutable in-memory application state. Mock repositories own one instance;
/// a future server repository will never expose this object to the client.
class AppState {
  AppState({
    required this.config,
    required this.members,
    required this.membershipTiers,
    required this.memberships,
    required this.membershipCards,
    required this.qrTokens,
    required this.businessCategories,
    required this.commissionCategories,
    required this.businesses,
    required this.catalogItems,
    required this.memberOffers,
    required this.orders,
    required this.orderItems,
    required this.payments,
    required this.paymentAllocations,
    required this.commissionAssessments,
    required this.commissionAssessmentLines,
    required this.merchantInvoices,
    required this.invoiceAdjustments,
    required this.merchantCreditNotes,
    required this.benefitRedemptions,
    required this.refunds,
    required this.refundLineAllocations,
    required this.ledgerJournals,
    required this.paymentAttempts,
    required this.idempotencyKeys,
    required this.cart,
    this.activeRole = DemoRole.member,
    this.activeMemberId = 'mem-alex',
    this.activeBusinessId = 'biz-kanso',
  });

  final OperatingConfig config;
  final List<Member> members;
  final List<MembershipTier> membershipTiers;
  final List<Membership> memberships;
  final List<MembershipCard> membershipCards;
  final List<QrToken> qrTokens;
  final List<BusinessCategory> businessCategories;
  final List<CommissionCategory> commissionCategories;
  final List<Business> businesses;
  final List<CatalogItem> catalogItems;
  final List<MemberOffer> memberOffers;
  final List<Order> orders;
  final List<OrderItem> orderItems;
  final List<Payment> payments;
  final List<PaymentAllocation> paymentAllocations;
  final List<CommissionAssessment> commissionAssessments;
  final List<AssessmentLine> commissionAssessmentLines;
  final List<MerchantInvoice> merchantInvoices;
  final List<InvoiceAdjustment> invoiceAdjustments;
  final List<MerchantCreditNote> merchantCreditNotes;
  final List<BenefitRedemption> benefitRedemptions;
  final List<Refund> refunds;
  final List<RefundLineAllocation> refundLineAllocations;
  final List<LedgerJournal> ledgerJournals;
  final List<PaymentAttempt> paymentAttempts;
  final Map<String, IdempotencyRecord> idempotencyKeys;
  List<CartEntry> cart;
  DemoRole activeRole;
  String activeMemberId;
  String activeBusinessId;
}
