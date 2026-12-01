import '../../domain/entities/entities.dart';

/// Provider-originated events. In Gate 1 these are simulated, but the contract
/// is distinct from user checkout intents so future webhook handlers can
/// implement it without trusting client input.
abstract class ProviderEventRepository {
  Future<Payment> recordProviderCapture(String orderId);
  Future<PaymentAllocation> recordProviderRoutingAcknowledgement(
    String allocationId, {
    required String eventId,
  });
}

/// System/worker-originated settlement events. Requires trusted event origin
/// and evidence; never accepts a client-supplied "expected" amount as proof.
abstract class SystemSettlementRepository {
  Future<PaymentAllocation> settleVoidAllocation({
    required String allocationId,
    required String currencyCode,
    required String eventId,
    required String evidenceRef,
    required String actualAmountMinor,
  });
  Future<PaymentAllocation> settleMerchantAllocation({
    required String allocationId,
    required String currencyCode,
    required String eventId,
    required String evidenceRef,
    required String actualAmountMinor,
  });
}

/// Explicitly labelled Gate 1 simulator. These helpers drive the mock state
/// machine from the demo UI; they are not production authorization or
/// provider integrations.
abstract class DemoLifecycleSimulator {
  Future<TransactionResultWithIds> simulateMode1Capture();
  Future<List<PaymentAllocation>> simulateRoutingAcknowledgement(
    String paymentId,
  );
  Future<PaymentAllocation> simulateVoidSettlement(String paymentId);
  Future<PaymentAllocation> simulateMerchantSettlement(String paymentId);
  Future<void> expireQrToken(String tokenId);
}

class TransactionResultWithIds {
  const TransactionResultWithIds({
    required this.orderId,
    required this.paymentId,
    required this.assessmentId,
    required this.paymentStatus,
    required this.allocationStatuses,
    required this.assessmentStatus,
  });
  final String orderId;
  final String paymentId;
  final String assessmentId;
  final String paymentStatus;
  final List<String> allocationStatuses;
  final String assessmentStatus;
}
