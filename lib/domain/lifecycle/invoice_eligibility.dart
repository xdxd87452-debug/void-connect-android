import '../currency/currency.dart';
import '../entities/entities.dart';

/// Public domain predicate used by repositories, controllers and parity tests.
bool isAssessmentInvoiceable(
  AppState state,
  CommissionAssessment? assessment, {
  String? businessId,
}) {
  if (assessment == null) return false;
  if (assessment.invoiceId != null) return false;
  if (businessId != null && assessment.businessId != businessId) return false;
  final payment = state.payments.cast<Payment?>().firstWhere(
    (p) => p?.id == assessment.paymentId,
    orElse: () => null,
  );
  if (payment?.paymentMode != 'MODE_2_DIRECT') return false;
  if (![
    'ACCRUED',
    'PARTIALLY_REVERSED',
  ].contains(assessment.commissionStatus)) {
    return false;
  }
  final lines = state.commissionAssessmentLines
      .where((l) => l.assessmentId == assessment.id)
      .toList();
  if (lines.isEmpty) return false;
  final remaining = sumMinor(lines.map((l) => l.remainingCommissionMinor));
  if (toMinor(remaining) <= BigInt.zero) return false;
  return true;
}
