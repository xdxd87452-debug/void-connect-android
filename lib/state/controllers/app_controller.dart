import 'package:flutter/foundation.dart';

import '../../domain/entities/entities.dart';
import '../../domain/entities/intents.dart';
import '../../domain/enums/enums.dart';
import '../../domain/financial_engine/refund.dart';
import '../../repositories/interfaces/app_repository.dart';
import '../../repositories/interfaces/lifecycle_intents.dart';
import '../../repositories/mock/mock_repository.dart';

/// UI talks only to this controller. Financial decisions stay in the domain
/// layer; the controller merely forwards intents and publishes state changes.
class AppController extends ChangeNotifier {
  AppController({
    required this.repository,
    ProviderEventRepository? providerEvents,
    SystemSettlementRepository? systemEvents,
    DemoLifecycleSimulator? simulator,
  }) : providerEvents =
           providerEvents ??
           (repository is ProviderEventRepository
               ? repository as ProviderEventRepository
               : null),
       systemEvents =
           systemEvents ??
           (repository is SystemSettlementRepository
               ? repository as SystemSettlementRepository
               : null),
       simulator =
           simulator ??
           (repository is DemoLifecycleSimulator
               ? repository as DemoLifecycleSimulator
               : null);

  final AppRepository repository;
  final ProviderEventRepository? providerEvents;
  final SystemSettlementRepository? systemEvents;
  final DemoLifecycleSimulator? simulator;
  String? _lastError;
  String? _lastMessage;
  bool _busy = false;

  AppState get state => repository.snapshot;
  String? get lastError => _lastError;
  String? get lastMessage => _lastMessage;
  bool get busy => _busy;

  Future<T> _run<T>(
    Future<T> Function() action, [
    String? successMessage,
  ]) async {
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      final result = await action();
      _lastMessage = successMessage;
      _busy = false;
      notifyListeners();
      return result;
    } catch (error) {
      _lastError = error.toString().replaceFirst('Exception: ', '');
      _lastMessage = null;
      _busy = false;
      notifyListeners();
      rethrow;
    }
  }

  void dismissMessage() {
    _lastError = null;
    _lastMessage = null;
    notifyListeners();
  }

  Future<void> resetDemo() => _run(
    () => repository.resetDemoData(),
    'Demo data restored to seed state',
  );

  Future<Member> onboardMember(String name, String email) => _run(
    () => repository.onboardMember(name: name, email: email),
    'Demo member created (Core tier, no assumed pricing)',
  );

  Future<QrToken> regenerateQr(String cardId) => _run(
    () => repository.regenerateQrToken(cardId),
    'Demo QR token regenerated',
  );

  Future<MembershipCard> revokeCard(String cardId) =>
      _run(() => repository.revokeCard(cardId), 'Card and QR token revoked');

  Future<MembershipCard> reactivateCard(String cardId) => _run(
    () => repository.reactivateCard(cardId),
    'Card reactivated with a new QR token',
  );

  Future<void> setMemberStatus(String memberId, String status) => _run(
    () => repository.setMemberStatus(memberId, status),
    'Member status updated',
  );

  Future<void> setMembershipStatus(String id, String status) => _run(
    () => repository.setMembershipStatus(id, status),
    'Membership status updated',
  );

  Future<QrVerificationResult> verifyQrToken(String tokenId) => _run(
    () => repository.verifyQrToken(tokenId: tokenId),
    'QR token verified (no benefit consumed)',
  );

  Future<void> expireQrToken(String tokenId) => _run(
    () => simulator?.expireQrToken(tokenId) ?? Future.value(),
    'Demo QR token expired',
  );

  Future<String?> redeemBenefit({
    required String tokenId,
    required String businessId,
    required String offerId,
    required String redemptionReference,
    required String idempotencyKey,
  }) => _run(
    () => repository.redeemBenefit(
      tokenId: tokenId,
      businessId: businessId,
      offerId: offerId,
      redemptionReference: redemptionReference,
      idempotencyKey: idempotencyKey,
    ),
    'Benefit redeemed once against the unique reference',
  );

  Future<void> setGlobalRate(Object bps) => _run(
    () => repository.setGlobalDefaultRate(bps),
    'Global commission rate updated',
  );

  Future<void> setGlobalFeeBearerPolicy(String policy) => _run(
    () => repository.setGlobalFeeBearerPolicy(policy),
    'Global fee bearer policy updated',
  );

  Future<void> updateCategory(String id, Object? bps) => _run(
    () => repository.updateCommissionCategory(id, bps),
    'Category rate updated',
  );

  Future<void> updateBusiness(String id, Map<String, dynamic> patch) =>
      _run(() => repository.updateBusiness(id, patch), 'Business updated');

  Future<void> updateOffer(String id, Map<String, dynamic> patch) =>
      _run(() => repository.updateOffer(id, patch), 'Offer updated');

  Future<void> reviewBusiness(String id, String decision) => _run(
    () => repository.reviewBusiness(id, decision),
    'Application $decision',
  );

  Future<void> addToCart(String itemId, {int quantity = 1}) => _run(
    () => repository.addToCart(itemId, quantity: quantity),
    'Added to cart',
  );

  Future<void> updateCartQuantity(String cartId, int quantity) =>
      _run(() => repository.updateCartQuantity(cartId, quantity));

  Future<void> clearCart() => _run(repository.clearCart, 'Cart cleared');

  Future<TransactionResult> submitCatalogCheckout(
    CatalogCheckoutIntent intent,
  ) => _run(
    () => repository.submitCatalogCheckout(intent),
    'Simulated capture recorded — no real money moved',
  );

  Future<TransactionResult> submitMerchantAttestedSale(
    MerchantAttestedSaleIntent intent,
  ) => _run(
    () => repository.submitMerchantAttestedSale(intent),
    'Simulated merchant-confirmed sale recorded — no real money moved',
  );

  Future<Order> createDraftOrder(CatalogCheckoutIntent intent) =>
      _run(() => repository.createDraftOrder(intent), 'Draft order created');

  Future<Payment> recordFailedAttempt(
    String orderId, {
    String reason = 'Simulated provider decline',
  }) => _run(
    () => repository.recordFailedAttempt(orderId, reason: reason),
    'Simulated provider decline recorded',
  );

  Future<PaymentAllocation> reconcileAllocation(String id, Object actual) =>
      _run(
        () => (repository as MockAppRepository).reconcileAllocation(id, actual),
        'Legacy allocation reconciled',
      );

  Future<Order> flagDispute(String orderId) =>
      _run(() => repository.flagDispute(orderId), 'Order flagged as disputed');

  Future<TransactionResultWithIds?> advanceMode1Lifecycle(String paymentId) =>
      _run(() async {
        if (simulator == null) return null;
        await simulator!.simulateRoutingAcknowledgement(paymentId);
        await simulator!.simulateVoidSettlement(paymentId);
        await simulator!.simulateMerchantSettlement(paymentId);
        return TransactionResultWithIds(
          orderId: paymentId,
          paymentId: paymentId,
          assessmentId: '',
          paymentStatus: 'SUCCEEDED',
          allocationStatuses: state.paymentAllocations
              .where((a) => a.paymentId == paymentId)
              .map((a) => a.allocationStatus)
              .toList(),
          assessmentStatus: state.commissionAssessments
              .firstWhere((a) => a.paymentId == paymentId)
              .commissionStatus,
        );
      }, 'Demo Mode 1 lifecycle advanced — no real settlement occurred');

  Future<RefundResult> executeRefund({
    required String paymentId,
    required Object cashRefundMinor,
    required List<RefundSelection> lineSelections,
    String note = '',
  }) => _run(
    () => repository.executeRefund(
      paymentId: paymentId,
      cashRefundMinor: cashRefundMinor,
      lineSelections: lineSelections,
      note: note,
    ),
    'Simulated refund recorded — no real money moved',
  );

  Future<MerchantInvoice> generateInvoice(
    String businessId,
    List<String> ids,
  ) => _run(
    () => repository.generateInvoice(businessId, ids),
    'Simulated invoice issued',
  );

  Future<MerchantInvoice> markInvoicePaid(String invoiceId) => _run(
    () => repository.markInvoicePaid(invoiceId),
    'Simulated invoice payment recorded — no bank settlement occurred',
  );

  Future<void> switchRole(DemoRole role) => _run(
    () => repository.setActiveRole(role),
    'Demo role switched (not authorization)',
  );

  Future<void> switchMember(String memberId) => _run(
    () => repository.setActiveMember(memberId),
    'Active demo member switched',
  );

  Future<void> switchBusiness(String businessId) => _run(
    () => repository.setActiveBusiness(businessId),
    'Partner workspace context switched',
  );
}
