import 'package:flutter/foundation.dart';

import '../../domain/entities/entities.dart';
import '../../domain/enums/enums.dart';
import '../../domain/financial_engine/refund.dart';
import '../../repositories/interfaces/app_repository.dart';

/// UI talks only to this controller. Financial decisions stay in the domain
/// layer; the controller merely forwards intents and publishes state changes.
class AppController extends ChangeNotifier {
  AppController({required this.repository});

  final AppRepository repository;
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

  Future<String?> redeemBenefit({
    required String memberId,
    required String businessId,
    required String redemptionReference,
  }) => _run(
    () => repository.redeemBenefit(
      memberId: memberId,
      businessId: businessId,
      redemptionReference: redemptionReference,
    ),
    'Benefit redeemed once against the unique reference',
  );

  Future<void> setGlobalRate(Object bps) => _run(
    () => repository.setGlobalDefaultRate(bps),
    'Global commission rate updated',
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
  }) => _run(
    () => repository.submitTransaction(
      intentKey: intentKey,
      existingOrderId: existingOrderId,
      orderKind: orderKind,
      memberId: memberId,
      businessId: businessId,
      mode: mode,
      lines: lines,
      description: description,
      providerFeeMinor: providerFeeMinor,
      providerFeeBearer: providerFeeBearer,
      simulateMerchantAllocationFailure: simulateMerchantAllocationFailure,
    ),
    'Simulated capture recorded — no real money moved',
  );

  Future<Order> createDraftOrder({
    required String orderKind,
    required String memberId,
    required String businessId,
    required List<QuoteLineInput> lines,
    required String description,
  }) => _run(
    () => repository.createDraftOrder(
      orderKind: orderKind,
      memberId: memberId,
      businessId: businessId,
      lines: lines,
      description: description,
    ),
    'Draft order created',
  );

  Future<Payment> recordFailedAttempt(
    String orderId, {
    String reason = 'Simulated provider decline',
  }) => _run(
    () => repository.recordFailedAttempt(orderId, reason: reason),
    'Simulated provider decline recorded',
  );

  Future<PaymentAllocation> reconcileAllocation(String id, Object actual) =>
      _run(
        () => repository.reconcileAllocation(id, actual),
        'Allocation reconciled',
      );

  Future<Order> flagDispute(String orderId) =>
      _run(() => repository.flagDispute(orderId), 'Order flagged as disputed');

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
