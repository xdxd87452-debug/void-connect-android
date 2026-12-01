import '../../domain/entities/entities.dart';
import '../../domain/enums/enums.dart';
import '../../domain/financial_engine/refund.dart';

/// All methods express server-authoritative intents. Client-supplied financial
/// outcomes (amounts, commission, settlement status) are never accepted as
/// authoritative inputs; future RPC implementations can enforce this.
abstract class AppRepository {
  AppState get snapshot;

  Future<void> resetDemoData();

  // Read models are derived by the domain layer from the repository snapshot.

  // Identity / entitlement lifecycle
  Future<Member> onboardMember({required String name, String email = ''});
  Future<QrToken> regenerateQrToken(String cardId);
  Future<MembershipCard> revokeCard(String cardId);
  Future<MembershipCard> reactivateCard(String cardId);
  Future<void> setMemberStatus(String memberId, String status);
  Future<void> setMembershipStatus(String membershipId, String status);
  Future<String?> redeemBenefit({
    required String memberId,
    required String businessId,
    required String redemptionReference,
  });

  // Configuration
  Future<void> setGlobalDefaultRate(Object rateBps);
  Future<void> updateCommissionCategory(String categoryId, Object? rateBps);
  Future<void> updateBusiness(String businessId, Map<String, dynamic> patch);
  Future<void> updateOffer(String offerId, Map<String, dynamic> patch);
  Future<void> reviewBusiness(String businessId, String decision);

  // Cart
  Future<void> addToCart(String catalogItemId, {int quantity = 1});
  Future<void> updateCartQuantity(String cartId, int quantity);
  Future<void> clearCart();

  // Order / payment lifecycle
  Future<TransactionResult> submitTransaction({
    String? intentKey,
    String? existingOrderId,
    String orderKind = 'CART',
    String? memberId,
    required String businessId,
    String mode = 'MODE_1_SPLIT',
    List<QuoteLineInput> lines = const [],
    String description = '',
    Object providerFeeMinor = '0',
    String providerFeeBearer = 'UNSPECIFIED',
    bool simulateMerchantAllocationFailure = false,
  });
  Future<Order> createDraftOrder({
    required String orderKind,
    required String memberId,
    required String businessId,
    required List<QuoteLineInput> lines,
    required String description,
  });
  Future<Payment> recordFailedAttempt(
    String orderId, {
    String reason = 'Simulated provider decline',
  });
  Future<PaymentAllocation> reconcileAllocation(
    String allocationId,
    Object confirmedActualMinor,
  );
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
