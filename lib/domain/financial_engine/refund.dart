import '../currency/currency.dart';

class RefundCashPlan {
  RefundCashPlan({
    required this.refundMinor,
    required this.originalRefundableMinor,
    required this.previousCumulativeRefundedMinor,
    required this.newCumulativeRefundedMinor,
    required this.newRemainingRefundableMinor,
    required this.fullyRefunded,
  });
  final String refundMinor;
  final String originalRefundableMinor;
  final String previousCumulativeRefundedMinor;
  final String newCumulativeRefundedMinor;
  final String newRemainingRefundableMinor;
  final bool fullyRefunded;
}

class RefundLineUpdate {
  RefundLineUpdate({
    required this.commissionAssessmentLineId,
    required this.cashRefundMinor,
    required this.commissionableBaseRefundMinor,
    required this.previousCumulativeRefundedBaseMinor,
    required this.newCumulativeRefundedBaseMinor,
    required this.newRemainingCommissionBaseRefundableMinor,
    required this.previousCumulativeCommissionReversedMinor,
    required this.targetCumulativeCommissionReversedMinor,
    required this.incrementalCommissionReversedMinor,
    required this.newCumulativeCommissionReversedMinor,
    required this.newRemainingCommissionMinor,
  });
  final String commissionAssessmentLineId;
  final String cashRefundMinor;
  final String commissionableBaseRefundMinor;
  final String previousCumulativeRefundedBaseMinor;
  final String newCumulativeRefundedBaseMinor;
  final String newRemainingCommissionBaseRefundableMinor;
  final String previousCumulativeCommissionReversedMinor;
  final String targetCumulativeCommissionReversedMinor;
  final String incrementalCommissionReversedMinor;
  final String newCumulativeCommissionReversedMinor;
  final String newRemainingCommissionMinor;
}

class RefundPlan {
  RefundPlan({
    required this.cash,
    required this.lineUpdates,
    required this.totalCommissionReversedMinor,
  });
  final RefundCashPlan cash;
  final List<RefundLineUpdate> lineUpdates;
  final String totalCommissionReversedMinor;
}

class RefundSelection {
  const RefundSelection({
    required this.commissionAssessmentLineId,
    required this.cashRefundMinor,
    required this.commissionableBaseRefundMinor,
  });
  final String commissionAssessmentLineId;
  final String cashRefundMinor;
  final String commissionableBaseRefundMinor;
}

/// Validate payment cash and every selected commissionable-base amount before
/// anything is applied. Reversals are proportional per line; a full base
/// reversal absorbs the entire original commission so no minor is stranded.
RefundPlan planRefund({
  required Map<String, dynamic> payment,
  required Iterable<Map<String, dynamic>> lines,
  required Object cashRefundMinor,
  required List<RefundSelection> lineSelections,
}) {
  final cash = toMinor(cashRefundMinor, 'cashRefundMinor');
  if (cash <= BigInt.zero) {
    throw RangeError('Cash refund must be greater than zero');
  }
  final originalRefundable = toMinor(
    payment['originalRefundableMinor'] ?? '0',
    'originalRefundableMinor',
  );
  final cumulativeRefunded = toMinor(
    payment['cumulativeRefundedMinor'] ?? '0',
    'cumulativeRefundedMinor',
  );
  final remainingRefundable = toMinor(
    payment['remainingRefundableMinor'] ??
        (originalRefundable - cumulativeRefunded).toString(),
    'remainingRefundableMinor',
  );
  if (cash > remainingRefundable) {
    throw RangeError(
      'Cash refund $cash exceeds remaining refundable $remainingRefundable',
    );
  }
  if (cumulativeRefunded + cash > originalRefundable) {
    throw RangeError('Cash refund would exceed the original refundable amount');
  }
  if (lineSelections.isEmpty) {
    throw RangeError(
      'At least one commission assessment line must be selected',
    );
  }

  final lineMap = <String, Map<String, dynamic>>{
    for (final line in lines) line['id'] as String: line,
  };
  final selectedCashTotal = sumMinor(
    lineSelections.map((s) => s.cashRefundMinor),
  );
  if (toMinor(selectedCashTotal) != cash) {
    throw RangeError(
      'Line cash allocations ($selectedCashTotal) must reconcile with payment cash refund ($cash)',
    );
  }

  final seen = <String>{};
  final updates = <RefundLineUpdate>[];
  var totalReversed = BigInt.zero;
  for (final selection in lineSelections) {
    final line = lineMap[selection.commissionAssessmentLineId];
    if (line == null) {
      throw RangeError(
        'Unknown commission assessment line: ${selection.commissionAssessmentLineId}',
      );
    }
    final id = line['id'] as String;
    if (seen.contains(id)) throw RangeError('Duplicate line selection: $id');
    seen.add(id);

    final selectionCash = toMinor(
      selection.cashRefundMinor,
      'selection.cashRefundMinor',
    );
    if (selectionCash <= BigInt.zero) {
      throw RangeError('Line cash refund must be greater than zero');
    }
    final base = toMinor(
      line['commissionBaseMinor'],
      'line.commissionBaseMinor',
    );
    final commission = toMinor(line['commissionMinor'], 'line.commissionMinor');
    final previousRefundedBase = toMinor(
      line['cumulativeRefundedCommissionBaseMinor'] ?? '0',
      'line.cumulativeRefundedCommissionBaseMinor',
    );
    final remainingBase = toMinor(
      line['remainingCommissionBaseRefundableMinor'] ??
          (base - previousRefundedBase).toString(),
      'line.remainingCommissionBaseRefundableMinor',
    );
    final baseRefund = toMinor(
      selection.commissionableBaseRefundMinor,
      'commissionableBaseRefundMinor',
    );
    if (baseRefund <= BigInt.zero) {
      throw RangeError(
        'Commissionable base refund must be greater than zero for each line',
      );
    }
    if (baseRefund > remainingBase) {
      throw RangeError(
        'Commissionable base refund $baseRefund exceeds remaining refundable base $remainingBase on line $id',
      );
    }
    if (selectionCash != baseRefund) {
      throw RangeError(
        'Line cash refund $selectionCash must equal commissionable base refund $baseRefund on line $id',
      );
    }

    final newRefundedBase = previousRefundedBase + baseRefund;
    if (newRefundedBase > base) {
      throw RangeError('Line commissionable base over-refund');
    }
    var targetCumulativeReversed = (commission * newRefundedBase) ~/ base;
    if (newRefundedBase == base) targetCumulativeReversed = commission;
    if (targetCumulativeReversed > commission) {
      targetCumulativeReversed = commission;
    }
    final previousReversed = toMinor(
      line['cumulativeCommissionReversedMinor'] ?? '0',
    );
    final incremental = targetCumulativeReversed - previousReversed;
    if (incremental < BigInt.zero) {
      throw RangeError('Commission reversal must not be negative');
    }
    final newRemainingBase = base - newRefundedBase;
    final newRemainingCommission = commission - targetCumulativeReversed;

    updates.add(
      RefundLineUpdate(
        commissionAssessmentLineId: id,
        cashRefundMinor: selectionCash.toString(),
        commissionableBaseRefundMinor: baseRefund.toString(),
        previousCumulativeRefundedBaseMinor: previousRefundedBase.toString(),
        newCumulativeRefundedBaseMinor: newRefundedBase.toString(),
        newRemainingCommissionBaseRefundableMinor: newRemainingBase.toString(),
        previousCumulativeCommissionReversedMinor: previousReversed.toString(),
        targetCumulativeCommissionReversedMinor: targetCumulativeReversed
            .toString(),
        incrementalCommissionReversedMinor: incremental.toString(),
        newCumulativeCommissionReversedMinor: targetCumulativeReversed
            .toString(),
        newRemainingCommissionMinor: newRemainingCommission.toString(),
      ),
    );
    totalReversed += incremental;
  }

  final newCumulative = cumulativeRefunded + cash;
  return RefundPlan(
    cash: RefundCashPlan(
      refundMinor: cash.toString(),
      originalRefundableMinor: originalRefundable.toString(),
      previousCumulativeRefundedMinor: cumulativeRefunded.toString(),
      newCumulativeRefundedMinor: newCumulative.toString(),
      newRemainingRefundableMinor: (originalRefundable - newCumulative)
          .toString(),
      fullyRefunded: originalRefundable - newCumulative == BigInt.zero,
    ),
    lineUpdates: updates,
    totalCommissionReversedMinor: totalReversed.toString(),
  );
}
