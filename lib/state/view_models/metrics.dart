import '../../domain/currency/currency.dart';
import '../../domain/entities/entities.dart';

T? findById<T>(Iterable<T> items, String id) {
  for (final item in items) {
    if ((item as dynamic).id == id) return item;
  }
  return null;
}

List<AssessmentLine> linesFor(AppState state, String assessmentId) => state
    .commissionAssessmentLines
    .where((l) => l.assessmentId == assessmentId)
    .toList();

Map<String, String> assessmentSummary(AppState state, CommissionAssessment? a) {
  if (a == null) {
    return {
      'original': '0',
      'reversed': '0',
      'remaining': '0',
      'fullyReversed': 'true',
    };
  }
  final lines = linesFor(state, a.id);
  if (lines.isEmpty) {
    return {
      'original': a.commissionMinor,
      'reversed': '0',
      'remaining': a.commissionMinor,
      'fullyReversed': (toMinor(a.commissionMinor) == BigInt.zero).toString(),
    };
  }
  final original = sumMinor(lines.map((l) => l.originalCommissionMinor));
  final reversed = sumMinor(
    lines.map((l) => l.cumulativeCommissionReversedMinor),
  );
  final remaining = sumMinor(lines.map((l) => l.remainingCommissionMinor));
  return {
    'original': original,
    'reversed': reversed,
    'remaining': remaining,
    'fullyReversed': (toMinor(remaining) == BigInt.zero).toString(),
  };
}

/// Open merchant credit for one business in one currency.
///
/// The currency is required: an unqualified credit balance would add minor units
/// across currencies, which is meaningless.
String openCreditBalance(
  AppState state, {
  required String currencyCode,
  String? businessId,
}) => sumMinor(
  state.merchantCreditNotes
      .where(
        (n) =>
            n.status == 'OPEN' &&
            n.currencyCode == currencyCode &&
            (businessId == null || n.businessId == businessId),
      )
      .map((n) => n.remainingAmountMinor),
);

/// Monetary admin figures for exactly one currency.
///
/// Every amount here is expressed in [currencyCode]'s minor unit and was summed
/// only from records carrying that currency. Amounts from different currencies
/// are never added together.
class AdminMetrics {
  AdminMetrics({
    required this.currencyCode,
    required this.totalMembers,
    required this.activeMemberships,
    required this.approvedPartners,
    required this.pendingApplications,
    required this.gmv,
    required this.commissionAccrued,
    required this.commissionReceived,
    required this.commissionReversed,
    required this.merchantCreditBalance,
    required this.commissionAwaitingSplit,
    required this.grossReceivables,
    required this.outstandingReceivables,
    required this.grossReceivablesMinor,
    required this.openMerchantCreditsMinor,
    required this.netReceivableExposureMinor,
    required this.residualCreditLiabilityMinor,
    required this.reconciliationCount,
  });

  final String currencyCode;
  final int totalMembers;
  final int activeMemberships;
  final int approvedPartners;
  final int pendingApplications;
  final String gmv;
  final String commissionAccrued;
  final String commissionReceived;
  final String commissionReversed;
  final String merchantCreditBalance;
  final String commissionAwaitingSplit;
  final String grossReceivables;
  final String outstandingReceivables;
  final String grossReceivablesMinor;
  final String openMerchantCreditsMinor;
  final String netReceivableExposureMinor;
  final String residualCreditLiabilityMinor;
  final int reconciliationCount;

  CurrencyConfig get currency => CurrencyCode.of(currencyCode).config;
}

/// Full admin inspection report: directory counts plus one independent bucket
/// per currency. The UI must render each bucket separately.
class AdminReport {
  AdminReport({
    required this.totalMembers,
    required this.activeMemberships,
    required this.approvedPartners,
    required this.pendingApplications,
    required this.currencies,
    required this.byCurrency,
  });

  final int totalMembers;
  final int activeMemberships;
  final int approvedPartners;
  final int pendingApplications;

  /// Sorted currency codes with at least one monetary record, or `['VND']` when
  /// the dataset holds no money at all.
  final List<String> currencies;
  final Map<String, AdminMetrics> byCurrency;

  AdminMetrics operator [](String currencyCode) =>
      byCurrency[currencyCode] ??
      (throw ArgumentError('No admin metrics for $currencyCode'));
}

AdminReport computeAdminReport(AppState state) {
  final activeMemberships = state.memberships
      .where((m) => m.status == 'ACTIVE')
      .length;
  final approvedPartners = state.businesses
      .where((b) => b.status == 'APPROVED')
      .length;
  final pendingApplications = state.businesses
      .where((b) => b.status == 'PENDING')
      .length;

  final currencies =
      <String>{
        ...state.orders.map((o) => o.currencyCode),
        ...state.payments.map((p) => p.currencyCode),
        ...state.commissionAssessments.map((a) => a.currencyCode),
        ...state.commissionAssessmentLines.map((l) => l.currencyCode),
        ...state.merchantInvoices.map((i) => i.currencyCode),
        ...state.merchantCreditNotes.map((n) => n.currencyCode),
        ...state.paymentAllocations.map((a) => a.currencyCode),
      }.toList()..sort();
  if (currencies.isEmpty) currencies.add(CurrencyConfig.vnd.code);

  return AdminReport(
    totalMembers: state.members.length,
    activeMemberships: activeMemberships,
    approvedPartners: approvedPartners,
    pendingApplications: pendingApplications,
    currencies: List.unmodifiable(currencies),
    byCurrency: Map.unmodifiable({
      for (final code in currencies) code: computeAdminMetrics(state, currencyCode: code),
    }),
  );
}

/// Admin figures for a single currency. Callers must name the currency: there is
/// no aggregate-across-currencies mode, because such a number would be
/// meaningless.
AdminMetrics computeAdminMetrics(
  AppState state, {
  required String currencyCode,
}) {
  final currency = CurrencyCode.of(currencyCode).code;

  final paidOrders = state.orders.where(
    (o) => o.orderStatus == 'PAID' && o.currencyCode == currency,
  );
  final gmv = sumMinor(paidOrders.map((o) => o.customerPayableMinor));

  final mode2PaymentIds = state.payments
      .where((p) => p.paymentMode == 'MODE_2_DIRECT')
      .map((p) => p.id)
      .toSet();
  final mode2Assessments = state.commissionAssessments
      .where(
        (a) => mode2PaymentIds.contains(a.paymentId) && a.currencyCode == currency,
      )
      .toList();
  final uninvoiced = mode2Assessments
      .where(
        (a) =>
            a.invoiceId == null &&
            ['ACCRUED', 'PARTIALLY_REVERSED'].contains(a.commissionStatus),
      )
      .toList();
  final accrued = sumMinor(
    uninvoiced.map((a) => assessmentSummary(state, a)['remaining']!),
  );
  final awaitingSplit = sumMinor(
    state.paymentAllocations
        .where(
          (a) =>
              a.allocationStatus != 'SETTLED' &&
              a.beneficiaryType == 'VOID' &&
              a.currencyCode == currency,
        )
        .map((a) => a.expectedAmountMinor),
  );

  final openInvoices = state.merchantInvoices
      .where(
        (i) =>
            ['ISSUED', 'ADJUSTED'].contains(i.invoiceStatus) &&
            i.currencyCode == currency,
      )
      .toList();
  final exposureKeys = <String>{
    ...uninvoiced.map((a) => a.businessId),
    ...openInvoices.map((i) => i.businessId),
    ...state.merchantCreditNotes
        .where((n) => n.status == 'OPEN' && n.currencyCode == currency)
        .map((n) => n.businessId),
  };
  var gross = BigInt.zero;
  var net = BigInt.zero;
  var openCredits = BigInt.zero;
  var residualCredit = BigInt.zero;
  for (final businessId in exposureKeys) {
    final uninvoicedForBusiness = sumMinor(
      uninvoiced
          .where((a) => a.businessId == businessId)
          .map((a) => assessmentSummary(state, a)['remaining']!),
    );
    final dueForBusiness = sumMinor(
      openInvoices
          .where((i) => i.businessId == businessId)
          .map((i) => i.amountDueMinor),
    );
    final grossForBusiness =
        toMinor(uninvoicedForBusiness) + toMinor(dueForBusiness);
    final credit = toMinor(
      openCreditBalance(
        state,
        businessId: businessId,
        currencyCode: currency,
      ),
    );
    gross += grossForBusiness;
    openCredits += credit;
    net += grossForBusiness > credit ? grossForBusiness - credit : BigInt.zero;
    residualCredit += credit > grossForBusiness
        ? credit - grossForBusiness
        : BigInt.zero;
  }

  final paidInvoices = state.merchantInvoices
      .where(
        (i) => i.invoiceStatus == 'PAID' && i.currencyCode == currency,
      )
      .toList();
  final receivedFromInvoices = sumMinor(
    paidInvoices.map((i) => i.paidAmountMinor ?? i.amountDueMinor),
  );
  final receivedMode1 = sumMinor(
    state.commissionAssessments
        .where(
          (a) =>
              a.commissionStatus == 'PAID' &&
              !mode2PaymentIds.contains(a.paymentId) &&
              a.currencyCode == currency,
        )
        .map((a) => a.commissionMinor),
  );
  final receivedMode2Uninvoiced = sumMinor(
    mode2Assessments
        .where((a) => a.commissionStatus == 'PAID' && a.invoiceId == null)
        .map((a) => a.commissionMinor),
  );
  final received =
      (toMinor(receivedFromInvoices) +
              toMinor(receivedMode1) +
              toMinor(receivedMode2Uninvoiced))
          .toString();
  final reversed = sumMinor(
    state.commissionAssessmentLines
        .where(
          (line) =>
              line.currencyCode == currency &&
              mode2Assessments.any((a) => a.id == line.assessmentId),
        )
        .map((line) => line.cumulativeCommissionReversedMinor),
  );
  final reconciliation = state.paymentAllocations
      .where(
        (a) =>
            a.allocationStatus == 'RECONCILIATION_REQUIRED' &&
            a.currencyCode == currency,
      )
      .length;

  return AdminMetrics(
    currencyCode: currency,
    totalMembers: state.members.length,
    activeMemberships: state.memberships
        .where((m) => m.status == 'ACTIVE')
        .length,
    approvedPartners: state.businesses
        .where((b) => b.status == 'APPROVED')
        .length,
    pendingApplications: state.businesses
        .where((b) => b.status == 'PENDING')
        .length,
    gmv: gmv,
    commissionAccrued: accrued,
    commissionReceived: received,
    commissionReversed: reversed,
    merchantCreditBalance: openCreditBalance(state, currencyCode: currency),
    commissionAwaitingSplit: awaitingSplit,
    grossReceivables: gross.toString(),
    outstandingReceivables: net.toString(),
    grossReceivablesMinor: gross.toString(),
    openMerchantCreditsMinor: openCredits.toString(),
    netReceivableExposureMinor: net.toString(),
    residualCreditLiabilityMinor: residualCredit.toString(),
    reconciliationCount: reconciliation,
  );
}

class PartnerMetrics {
  PartnerMetrics({
    required this.currencyCode,
    required this.transactionCount,
    required this.grossVolume,
    required this.mode1SettledMerchantNet,
    required this.mode1PendingAllocations,
    required this.mode2Accrued,
    required this.mode2Invoiced,
    required this.mode1Count,
    required this.mode2Count,
  });

  /// The business's transaction currency. Every amount below is in this
  /// currency only.
  final String currencyCode;
  final int transactionCount;
  final String grossVolume;
  final String mode1SettledMerchantNet;
  final String mode1PendingAllocations;
  final String mode2Accrued;
  final String mode2Invoiced;
  final int mode1Count;
  final int mode2Count;

  CurrencyConfig get currency => CurrencyCode.of(currencyCode).config;
}

PartnerMetrics computePartnerMetrics(AppState state, String businessId) {
  final currency = findById(state.businesses, businessId)?.currencyCode ??
      CurrencyConfig.vnd.code;
  final orders = state.orders
      .where((o) => o.businessId == businessId && o.currencyCode == currency)
      .toList();
  final paid = orders.where((o) => o.orderStatus == 'PAID').toList();
  final payments = state.payments
      .where((p) => paid.any((o) => o.id == p.orderId))
      .toList();
  final mode1Payments = payments
      .where((p) => p.paymentMode == 'MODE_1_SPLIT')
      .toList();
  final mode2Payments = payments
      .where((p) => p.paymentMode == 'MODE_2_DIRECT')
      .toList();
  final assessments = state.commissionAssessments
      .where((a) => a.businessId == businessId)
      .toList();
  final allocations = state.paymentAllocations
      .where((a) => mode1Payments.any((p) => p.id == a.paymentId))
      .toList();
  final merchantAllocations = allocations
      .where((a) => a.beneficiaryType == 'MERCHANT')
      .toList();
  final invoices = state.merchantInvoices
      .where((i) => i.businessId == businessId)
      .toList();
  return PartnerMetrics(
    currencyCode: currency,
    transactionCount: paid.length,
    grossVolume: sumMinor(paid.map((o) => o.customerPayableMinor)),
    mode1SettledMerchantNet: sumMinor(
      merchantAllocations
          .where((a) => a.allocationStatus == 'SETTLED')
          .map((a) => a.actualAmountMinor),
    ),
    mode1PendingAllocations: sumMinor(
      allocations
          .where((a) => a.allocationStatus != 'SETTLED')
          .map((a) => a.expectedAmountMinor),
    ),
    mode2Accrued: sumMinor(
      assessments
          .where(
            (a) =>
                [
                  'ACCRUED',
                  'PARTIALLY_REVERSED',
                ].contains(a.commissionStatus) &&
                a.invoiceId == null &&
                mode2Payments.any((p) => p.id == a.paymentId),
          )
          .map((a) => assessmentSummary(state, a)['remaining']!),
    ),
    mode2Invoiced: sumMinor(
      invoices
          .where(
            (i) => [
              'ISSUED',
              'ADJUSTED',
              'PAID',
              'CREDITED',
            ].contains(i.invoiceStatus),
          )
          .map(
            (i) => i.invoiceStatus == 'PAID'
                ? (i.paidAmountMinor ?? i.amountDueMinor)
                : i.amountDueMinor,
          ),
    ),
    mode1Count: mode1Payments.length,
    mode2Count: mode2Payments.length,
  );
}

/// Balanced journal inspection helper for tests and admin UI.
BigInt accountTotal(
  AppState state,
  String account,
  String side, {
  Set<String>? orderIds,
}) => toMinor(
  sumMinor(
    state.ledgerJournals
        .where((j) => orderIds == null || orderIds.contains(j.orderId))
        .expand((j) => j.postings)
        .where((p) => p.account == account && p.side == side)
        .map((p) => p.amountMinor),
  ),
);
