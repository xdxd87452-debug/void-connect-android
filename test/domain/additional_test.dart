import 'package:flutter_test/flutter_test.dart';

import 'package:void_connect/domain/accounting/journal.dart';
import 'package:void_connect/domain/commission/commission.dart';
import 'package:void_connect/domain/currency/currency.dart';
import 'package:void_connect/domain/entities/entities.dart';
import 'package:void_connect/domain/financial_engine/refund.dart';
import 'package:void_connect/domain/lifecycle/state_machine.dart';
import 'package:void_connect/repositories/interfaces/app_repository.dart';
import 'package:void_connect/repositories/mock/mock_repository.dart';
import 'package:void_connect/state/view_models/metrics.dart';

void main() {
  Future<({CommissionAssessment assessment, Payment payment})> mode2(
    MockAppRepository repo, {
    required String key,
    String businessId = 'biz-kanso',
    String amount = '100000',
    String? categoryRate,
  }) async {
    final result = await repo.submitTransaction(
      intentKey: key,
      memberId: 'mem-alex',
      businessId: businessId,
      mode: 'MODE_2_DIRECT',
      lines: [
        QuoteLineInput(
          itemNameSnapshot: 'Additional test item',
          quantity: '1',
          unitPriceMinor: amount,
          rateBpsSnapshot: categoryRate ?? '1000',
          rateSourceSnapshot: categoryRate == null
              ? 'GLOBAL_DEFAULT'
              : 'CATEGORY_RATE',
        ),
      ],
    );
    return (assessment: result.assessment!, payment: result.payment!);
  }

  Future<RefundResult> refund(
    MockAppRepository repo,
    String paymentId,
    String cash,
  ) async {
    final payment = findById(repo.snapshot.payments, paymentId)!;
    final assessment = repo.snapshot.commissionAssessments.firstWhere(
      (a) => a.orderId == payment.orderId,
    );
    final line = linesFor(repo.snapshot, assessment.id).first;
    return repo.executeRefund(
      paymentId: paymentId,
      cashRefundMinor: cash,
      lineSelections: [
        RefundSelection(
          commissionAssessmentLineId: line.id,
          cashRefundMinor: cash,
          commissionableBaseRefundMinor: cash,
        ),
      ],
    );
  }

  test('currency precision supports nonzero fraction digits but VND is the only enabled currency', () {
    expect(formatMoney('1234', CurrencyConfig.testUsd), '\$12.34');
    expect(formatMoney('1', CurrencyConfig.testUsd), '\$0.01');
    expect(formatMoney('100000'), '₫100,000');
    expect(CurrencyConfig.vnd.fractionDigits, 0);
    expect(CurrencyConfig.testUsd.enabled, isFalse);
    expect(CurrencyConfig.isEnabled('VND'), isTrue);
    expect(CurrencyConfig.isEnabled('USD'), isFalse);
  });

  test('mixed-currency carts and payments are rejected', () async {
    expect(
      () => quoteCart([
        QuoteLineInput(
          itemNameSnapshot: 'a',
          unitPriceMinor: '1000',
          currencyCode: 'VND',
        ),
        QuoteLineInput(
          itemNameSnapshot: 'b',
          unitPriceMinor: '1000',
          currencyCode: 'USD',
        ),
      ]),
      throwsA(isA<RangeError>()),
    );
    final repo = MockAppRepository();
    await expectLater(
      repo.submitTransaction(
        intentKey: 'mixed-currency',
        businessId: 'biz-kanso',
        lines: [
          QuoteLineInput(
            itemNameSnapshot: 'a',
            unitPriceMinor: '1000',
            currencyCode: 'USD',
          ),
        ],
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('commission snapshot survives later rate changes', () async {
    final repo = MockAppRepository();
    await repo.setGlobalDefaultRate('1500');
    await repo.updateCommissionCategory('cc-beverages', '1200');
    await repo.updateBusiness('biz-northstar', {
      'customCommissionRateBps': '1200',
    });
    final created = await mode2(
      repo,
      key: 'snapshot-before',
      businessId: 'biz-northstar',
      amount: '100000',
      categoryRate: '1200',
    );
    final line = linesFor(repo.snapshot, created.assessment.id).first;
    expect(line.rateBpsSnapshot, '1200');
    expect(line.commissionMinor, '12000');

    await repo.setGlobalDefaultRate('1000');
    await repo.updateCommissionCategory('cc-beverages', '800');
    await repo.updateBusiness('biz-northstar', {
      'customCommissionRateBps': '0',
    });
    expect(line.rateBpsSnapshot, '1200');
    expect(line.commissionMinor, '12000');
    expect(created.assessment.commissionMinor, '12000');
  });

  test('12% partner override resolves before category and global rates', () {
    final quote = quoteCart([
      QuoteLineInput(
        itemNameSnapshot: 'override',
        quantity: '1',
        unitPriceMinor: '100000',
        rateBps: '1200',
        rateSource: 'PARTNER_OVERRIDE',
      ),
    ]);
    expect(quote.commissionMinor, '12000');
    expect(quote.merchantNetMinor, '88000');
    final resolution = resolveCommissionRate(
      partnerOverrideBps: '1200',
      categoryRateBps: '1500',
      globalDefaultBps: '1000',
    );
    expect(resolution.rateBps, '1200');
    expect(resolution.rateSource, 'PARTNER_OVERRIDE');
  });

  test(
    'provider fee bearer remains UNSPECIFIED unless explicitly supplied',
    () async {
      final repo = MockAppRepository();
      final created = await mode2(repo, key: 'fee-bearer-default');
      final payment = findById(repo.snapshot.payments, created.payment.id)!;
      expect(payment.providerFeeBearer, 'UNSPECIFIED');
      expect(payment.providerFeeMinor, '0');
    },
  );

  test(
    'Mode 1 capture, routing and settlement are separate lifecycle events',
    () async {
      final repo = MockAppRepository();
      final result = await repo.submitTransaction(
        intentKey: 'mode1-lifecycle',
        businessId: 'biz-kanso',
        memberId: 'mem-alex',
        mode: 'MODE_1_SPLIT',
        lines: [
          QuoteLineInput(
            itemNameSnapshot: 'Split',
            quantity: '1',
            unitPriceMinor: '100000',
          ),
        ],
        simulateMerchantAllocationFailure: true,
      );
      final payment = findById(repo.snapshot.payments, result.payment!.id)!;
      final allocations = repo.snapshot.paymentAllocations
          .where((a) => a.paymentId == payment.id)
          .toList();
      final voidAllocation = allocations.firstWhere(
        (a) => a.beneficiaryType == 'VOID',
      );
      final merchantAllocation = allocations.firstWhere(
        (a) => a.beneficiaryType == 'MERCHANT',
      );
      expect(payment.paymentStatus, 'SUCCEEDED');
      expect(voidAllocation.allocationStatus, 'SETTLED');
      expect(merchantAllocation.allocationStatus, 'RECONCILIATION_REQUIRED');
      expect(result.assessment!.commissionStatus, 'PAID');
      await repo.reconcileAllocation(
        merchantAllocation.id,
        merchantAllocation.expectedAmountMinor,
      );
      expect(merchantAllocation.allocationStatus, 'SETTLED');
      expect(result.assessment!.commissionStatus, 'PAID');
      await expectLater(
        repo.reconcileAllocation(
          voidAllocation.id,
          voidAllocation.expectedAmountMinor,
        ),
        throwsA(isA<StateError>()),
      );
    },
  );

  test('partial then final refund reverses all commission and clears refundable cash', () async {
    final repo = MockAppRepository();
    final created = await mode2(repo, key: 'final-refund');
    await refund(repo, created.payment.id, '40000');
    await refund(repo, created.payment.id, '60000');
    final payment = findById(repo.snapshot.payments, created.payment.id)!;
    expect(payment.remainingRefundableMinor, '0');
    expect(payment.paymentStatus, 'REFUNDED');
    expect(created.assessment.commissionStatus, 'REVERSED');
    expect(
      linesFor(
        repo.snapshot,
        created.assessment.id,
      ).first.remainingCommissionMinor,
      '0',
    );
  });

  test('over-refund is rejected before any state mutation', () async {
    final repo = MockAppRepository();
    final created = await mode2(repo, key: 'over-refund');
    await expectLater(
      refund(repo, created.payment.id, '100001'),
      throwsA(isA<RangeError>()),
    );
    final payment = findById(repo.snapshot.payments, created.payment.id)!;
    expect(payment.cumulativeRefundedMinor, '0');
    expect(repo.snapshot.refunds.isEmpty, isTrue);
  });

  test(
    'invoice adjustment and post-payment credit note remain distinct reactions',
    () async {
      final repo = MockAppRepository();
      final unpaid = await mode2(repo, key: 'adjustment-extra');
      final invoice = await repo.generateInvoice('biz-kanso', [
        unpaid.assessment.id,
      ]);
      final adjusted = await refund(repo, unpaid.payment.id, '20000');
      expect(adjusted.invoiceAdjustment!.amountMinor, '2000');
      expect(invoice.amountDueMinor, '8000');
      expect(invoice.invoiceStatus, 'ADJUSTED');
      expect(adjusted.creditNote, isNull);

      final paid = await mode2(repo, key: 'credit-extra');
      final paidInvoice = await repo.generateInvoice('biz-kanso', [
        paid.assessment.id,
      ]);
      await repo.markInvoicePaid(paidInvoice.id);
      final credited = await refund(repo, paid.payment.id, '20000');
      expect(credited.invoiceAdjustment, isNull);
      expect(credited.creditNote!.status, 'OPEN');
      expect(paidInvoice.totalCommissionMinor, '10000');
      expect(paidInvoice.paidAmountMinor, '10000');
    },
  );

  test('merchant credits are isolated by business and currency', () async {
    final repo = MockAppRepository();
    final first = await mode2(repo, key: 'credit-isolation-extra');
    final invoice = await repo.generateInvoice('biz-kanso', [
      first.assessment.id,
    ]);
    await repo.markInvoicePaid(invoice.id);
    final result = await refund(repo, first.payment.id, '30000');
    result.creditNote!.currencyCode = 'USD';
    final second = await mode2(
      repo,
      key: 'credit-isolation-next',
      amount: '50000',
    );
    final next = await repo.generateInvoice('biz-kanso', [
      second.assessment.id,
    ]);
    expect(next.creditAppliedMinor, '0');
    expect(next.amountDueMinor, '5000');
    expect(result.creditNote!.status, 'OPEN');
  });

  test('journal builder rejects an unbalanced transaction', () {
    expect(
      () => buildBalancedJournal(
        BalancedJournal(
          orderId: 'o1',
          memo: 'unbalanced',
          debitAccount: 'Debit',
          debitAmountMinor: '100',
          creditPostings: const [JournalCredit('Credit', '99')],
        ),
      ),
      throwsA(isA<StateError>()),
    );
    final balanced = buildBalancedJournal(
      BalancedJournal(
        orderId: 'o2',
        memo: 'balanced',
        debitAccount: 'Debit',
        debitAmountMinor: '100',
        creditPostings: const [
          JournalCredit('Credit A', '40'),
          JournalCredit('Credit B', '60'),
        ],
      ),
    );
    final postings = balanced['postings'] as List<Map<String, dynamic>>;
    expect(sideTotal(postings, 'DEBIT'), sideTotal(postings, 'CREDIT'));
    expect(balanced['mark'], 'SIMULATED_DEMO_ONLY');
  });

  test(
    'duplicate operations cannot create duplicate financial effects',
    () async {
      final repo = MockAppRepository();
      final created = await mode2(repo, key: 'duplicate-op');
      final reused = await repo.submitTransaction(
        intentKey: 'duplicate-op',
        businessId: 'biz-kanso',
      );
      expect(reused.reused, isTrue);
      expect(reused.order!.id, created.assessment.orderId);
      expect(repo.snapshot.orders.length, 6);
      final invoice = await repo.generateInvoice('biz-kanso', [
        created.assessment.id,
      ]);
      await repo.markInvoicePaid(invoice.id);
      await expectLater(
        repo.markInvoicePaid(invoice.id),
        throwsA(isA<StateError>()),
      );
      expect(
        repo.snapshot.ledgerJournals
            .where((j) => j.orderId == invoice.id)
            .length,
        1,
      );
    },
  );

  test('invalid order and invoice transitions are rejected', () {
    expect(
      () => assertOrderTransition('REFUNDED', 'PAID'),
      throwsA(isA<StateError>()),
    );
    expect(
      () => assertInvoiceTransition('PAID', 'ISSUED'),
      throwsA(isA<StateError>()),
    );
    expect(
      () => assertAllocationTransition('SETTLED', 'PENDING'),
      throwsA(isA<StateError>()),
    );
  });

  test('expired membership and QR verification do not authorize duplicate redemption', () async {
    final repo = MockAppRepository();
    await expectLater(
      repo.redeemBenefit(
        memberId: 'mem-jordan',
        businessId: 'biz-kanso',
        redemptionReference: 'redeem-jordan',
      ),
      throwsA(isA<StateError>()),
    );
    final redeemed = await repo.redeemBenefit(
      memberId: 'mem-alex',
      businessId: 'biz-kanso',
      redemptionReference: 'redeem-alex-1',
    );
    expect(redeemed, 'redeem-alex-1');
    await expectLater(
      repo.redeemBenefit(
        memberId: 'mem-alex',
        businessId: 'biz-kanso',
        redemptionReference: 'redeem-alex-1',
      ),
      throwsA(isA<StateError>()),
    );
  });

  test(
    'open credits never cross business boundaries in Admin metrics',
    () async {
      final repo = MockAppRepository();
      final first = await mode2(repo, key: 'metrics-isolation');
      final invoice = await repo.generateInvoice('biz-kanso', [
        first.assessment.id,
      ]);
      await repo.markInvoicePaid(invoice.id);
      await refund(repo, first.payment.id, '30000');
      final metrics = computeAdminMetrics(repo.snapshot);
      expect(metrics.merchantCreditBalance, '3000');
      expect(
        metrics.outstandingReceivables,
        metrics.grossReceivables,
        reason: 'the Kanso credit cannot reduce Northstar receivables',
      );
    },
  );
}
