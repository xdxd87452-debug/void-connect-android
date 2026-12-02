import '../../domain/entities/entities.dart';
import '../../domain/entities/intents.dart';
import '../../domain/enums/enums.dart';
import '../../domain/financial_engine/refund.dart';

/// User-initiated intents only. Untrusted callers may express commercial
/// intent (catalog references, quantities, merchant-attested amounts) but can
/// never supply prices, commission rates, fee bearers, settlement states or
/// accounting outcomes.
abstract class AppRepository {
  AppState get snapshot;

  Future<void> resetDemoData();

  // Identity / entitlement lifecycle
  Future<Member> onboardMember({required String name, String email = ''});
  Future<QrToken> regenerateQrToken(String cardId);
  Future<MembershipCard> revokeCard(String cardId);
  Future<MembershipCard> reactivateCard(String cardId);
  Future<void> setMemberStatus(String memberId, String status);
  Future<void> setMembershipStatus(String membershipId, String status);
  Future<QrVerificationResult> verifyQrToken({
    required String tokenId,
    String? operatorBusinessId,
  });

  /// Redeems one offer for one member. The offer is identified explicitly so
  /// the offer-scoped allowance can be enforced; the reference is the merchant
  /// receipt and may back at most one successful redemption; the idempotency
  /// key makes a retry replay instead of double-redeeming.
  Future<String?> redeemBenefit({
    required String tokenId,
    required String businessId,
    required String offerId,
    required String redemptionReference,
    required String idempotencyKey,
  });

  // Configuration
  Future<void> setGlobalDefaultRate(Object rateBps);
  Future<void> setGlobalFeeBearerPolicy(String policy);
  Future<void> updateCommissionCategory(String categoryId, Object? rateBps);
  Future<void> updateBusiness(String businessId, Map<String, dynamic> patch);
  Future<void> updateOffer(String offerId, Map<String, dynamic> patch);
  Future<void> reviewBusiness(String businessId, String decision);

  // Cart — catalog references only.
  Future<void> addToCart(String catalogItemId, {int quantity = 1});
  Future<void> updateCartQuantity(String cartId, int quantity);
  Future<void> clearCart();

  // Order / payment user intents
  Future<TransactionResult> submitCatalogCheckout(CatalogCheckoutIntent intent);
  Future<TransactionResult> submitMerchantAttestedSale(
    MerchantAttestedSaleIntent intent,
  );
  Future<Order> createDraftOrder(CatalogCheckoutIntent intent);
  Future<Payment> recordFailedAttempt(
    String orderId, {
    String reason = 'Simulated provider decline',
  });
  Future<Order> flagDispute(String orderId);

  // Refunds and invoicing
  Future<RefundResult> executeRefund({
    required String paymentId,
    required Object cashRefundMinor,
    required List<RefundSelection> lineSelections,
    String note = '',
  });
  Future<MerchantInvoice> generateInvoice(
    String businessId,
    List<String> assessmentIds,
  );
  Future<MerchantInvoice> markInvoicePaid(String invoiceId);

  // Demo session context (role switching is NOT authorization)
  Future<void> setActiveRole(DemoRole role);
  Future<void> setActiveMember(String memberId);
  Future<void> setActiveBusiness(String businessId);
}

class TransactionResult {
  TransactionResult({
    required this.ok,
    required this.reused,
    required this.order,
    required this.payment,
    required this.assessment,
  });
  final bool ok;
  final bool reused;
  final Order? order;
  final Payment? payment;
  final CommissionAssessment? assessment;
}

class RefundResult {
  RefundResult({
    required this.refund,
    required this.plan,
    this.invoiceAdjustment,
    this.creditNote,
    this.journal,
  });
  final Refund refund;
  final RefundPlan plan;
  final InvoiceAdjustment? invoiceAdjustment;
  final MerchantCreditNote? creditNote;
  final LedgerJournal? journal;
}
