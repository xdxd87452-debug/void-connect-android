import 'package:flutter_test/flutter_test.dart';

import 'package:void_connect/domain/accounting/fee_policy.dart';
import 'package:void_connect/domain/accounting/journal.dart';
import 'package:void_connect/domain/commission/commission.dart';
import 'package:void_connect/domain/currency/currency.dart';
import 'package:void_connect/domain/entities/entities.dart';
import 'package:void_connect/domain/entities/intents.dart';
import 'package:void_connect/domain/enums/enums.dart';
import 'package:void_connect/domain/financial_engine/refund.dart';
import 'package:void_connect/domain/lifecycle/state_machine.dart';
import 'package:void_connect/repositories/interfaces/app_repository.dart';
import 'package:void_connect/repositories/mock/mock_repository.dart';
import 'package:void_connect/state/view_models/metrics.dart';

void main() {
  Future<({CommissionAssessment assessment, Payment payment, Order order})>
  mode2(
    MockAppRepository repo,
    String key, {
    String businessId = 'biz-kanso',
    String amount = '100000',
  }) async {
    final result = await repo.submitMerchantAttestedSale(
      MerchantAttestedSaleIntent(
        idempotencyKey: key,
        businessId: businessId,
        memberId: 'mem-alex',
        amountMinor: amount,
        reference: 'Additional test sale',
      ),
    );
    return (
      assessment: result.assessment!,
      payment: result.payment!,
      order: result.order!,
    );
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
    expect(formatMoney('100000', CurrencyConfig.vnd), '₫100,000');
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
      repo.submitMerchantAttestedSale(
        MerchantAttestedSaleIntent(
          idempotencyKey: 'mixed-currency',
          businessId: 'biz-kanso',
          amountMinor: '1000',
          reference: 'mixed',
          currencyCode: 'USD',
        ),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('commission snapshot survives later rate changes', () async {
    final repo = MockAppRepository();
    await repo.updateBusiness('biz-northstar', {
      'customCommissionRateBps': '1200',
    });
    final created = await mode2(
      repo,
      'snapshot-before',
      businessId: 'biz-northstar',
      amount: '100000',
    );
    final line = linesFor(repo.snapshot, created.assessment.id).first;
    expect(line.rateBpsSnapshot, '1200');
    expect(line.commissionMinor, '12000');
    await repo.updateBusiness('biz-northstar', {
      'customCommissionRateBps': '0',
    });
    expect(line.rateBpsSnapshot, '1200');
    expect(line.commissionMinor, '12000');
  });

  test(
    '12% partner override resolves before category and global rates',
    () async {
      final resolution = resolveCommissionRate(
        partnerOverrideBps: '1200',
        categoryRateBps: '1500',
        globalDefaultBps: '1000',
      );
      expect(resolution.rateBps, '1200');
      expect(resolution.rateSource, 'PARTNER_OVERRIDE');
      final repo = MockAppRepository();
      final created = await mode2(
        repo,
        'override-12',
        businessId: 'biz-northstar',
        amount: '100000',
      );
      expect(created.assessment.commissionMinor, '12000');
      expect(created.assessment.merchantNetMinor, '88000');
    },
  );

  test('provider fee bearer is resolved, never client supplied', () async {
    final repo = MockAppRepository();
    final created = await mode2(repo, 'fee-bearer-default');
    final payment = findById(repo.snapshot.payments, created.payment.id)!;
    expect(payment.providerFeeBearer, 'UNSPECIFIED');
    expect(payment.providerFeeMinor, '0');
    await repo.updateBusiness('biz-kanso', {
      'partnerFeeBearerPolicy': 'MERCHANT',
    });
    final second = await mode2(repo, 'fee-bearer-policy');
    expect(
      findById(repo.snapshot.payments, second.payment.id)!.providerFeeBearer,
      'MERCHANT',
    );
    expect(
      resolveFeeBearerPolicy(
        partnerFeeBearerPolicy: 'PLATFORM',
        globalFeeBearerPolicy: 'MERCHANT',
      ),
      'PLATFORM',
    );
  });

  test(
    'Mode 1 capture, routing acknowledgement and settlement are separate',
    () async {
      final repo = MockAppRepository();
      final created = await repo.simulateMode1Capture();
      expect(created.paymentStatus, 'SUCCEEDED');
      expect(created.assessmentStatus, 'ACCRUED');
      expect(created.allocationStatuses, ['PENDING', 'PENDING']);
      final journalCountBefore = repo.snapshot.ledgerJournals.length;

      final routed = await repo.simulateRoutingAcknowledgement(
        created.paymentId,
      );
      expect(routed.map((a) => a.allocationStatus).toList(), [
        'PROCESSING',
        'PROCESSING',
      ]);
      expect(
        repo.snapshot.ledgerJournals.length,
        journalCountBefore,
        reason: 'routing acknowledgement must not create a financial journal',
      );
      expect(
        findById(
          repo.snapshot.commissionAssessments,
          created.assessmentId,
        )!.commissionStatus,
        'ACCRUED',
      );

      await repo.simulateVoidSettlement(created.paymentId);
      final voidAllocation = repo.snapshot.paymentAllocations.firstWhere(
        (a) => a.paymentId == created.paymentId && a.beneficiaryType == 'VOID',
      );
      expect(voidAllocation.allocationStatus, 'SETTLED');
      expect(
        findById(
          repo.snapshot.commissionAssessments,
          created.assessmentId,
        )!.commissionStatus,
        'PAID',
      );

      await repo.simulateMerchantSettlement(created.paymentId);
      final merchantAllocation = repo.snapshot.paymentAllocations.firstWhere(
        (a) =>
            a.paymentId == created.paymentId && a.beneficiaryType == 'MERCHANT',
      );
      expect(merchantAllocation.allocationStatus, 'SETTLED');
      expect(
        findById(
          repo.snapshot.commissionAssessments,
          created.assessmentId,
        )!.commissionStatus,
        'PAID',
      );
    },
  );

  test('partial then final refund reverses all commission and clears refundable cash', () async {
    final repo = MockAppRepository();
    final created = await mode2(repo, 'final-refund');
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
    final created = await mode2(repo, 'over-refund');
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
      final unpaid = await mode2(repo, 'adjustment-extra');
      final invoice = await repo.generateInvoice('biz-kanso', [
        unpaid.assessment.id,
      ]);
      final adjusted = await refund(repo, unpaid.payment.id, '20000');
      expect(adjusted.invoiceAdjustment!.amountMinor, '2000');
      expect(invoice.amountDueMinor, '8000');
      expect(invoice.invoiceStatus, 'ADJUSTED');
      expect(adjusted.creditNote, isNull);

      final paid = await mode2(repo, 'credit-extra');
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
    final first = await mode2(repo, 'credit-isolation-extra');
    final invoice = await repo.generateInvoice('biz-kanso', [
      first.assessment.id,
    ]);
    await repo.markInvoicePaid(invoice.id);
    final result = await refund(repo, first.payment.id, '30000');
    result.creditNote!.currencyCode = 'USD';
    final second = await mode2(repo, 'credit-isolation-next', amount: '50000');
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
      final created = await mode2(repo, 'duplicate-op');
      final reused = await mode2(repo, 'duplicate-op');
      expect(reused.assessment.id, created.assessment.id);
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
    await repo.setActiveRole(DemoRole.partner);
    final jordan = await repo.verifyQrToken(
      tokenId: 'vq_2b8e54a9c1f0736de5aa',
      operatorBusinessId: 'biz-kanso',
    );
    expect(jordan.identityVerified, isTrue);
    expect(jordan.offersEligible, isFalse);
    await expectLater(
      repo.redeemBenefit(
        tokenId: 'vq_2b8e54a9c1f0736de5aa',
        businessId: 'biz-kanso',
        offerId: 'offer-kanso-plus',
        redemptionReference: 'redeem-jordan',
        idempotencyKey: 'redeem-jordan-key',
      ),
      throwsA(isA<StateError>()),
    );
    // Maya holds the Plus tier the Kanso offer targets, so she is eligible.
    final maya = await repo.verifyQrToken(
      tokenId: 'vq_c41d0b7a62e95830f7de',
      operatorBusinessId: 'biz-kanso',
    );
    expect(maya.identityVerified, isTrue);
    await repo.redeemBenefit(
      tokenId: 'vq_c41d0b7a62e95830f7de',
      businessId: 'biz-kanso',
      offerId: 'offer-kanso-plus',
      redemptionReference: 'redeem-maya',
      idempotencyKey: 'redeem-maya-key',
    );
    // A *different* idempotency key cannot reuse an already-successful
    // reference: reference uniqueness is independent of the key.
    await expectLater(
      repo.redeemBenefit(
        tokenId: 'vq_c41d0b7a62e95830f7de',
        businessId: 'biz-kanso',
        offerId: 'offer-kanso-plus',
        redemptionReference: 'redeem-maya',
        idempotencyKey: 'redeem-maya-key-retry',
      ),
      throwsA(isA<StateError>()),
    );
  });

  test(
    'open credits never cross business or currency boundaries in Admin metrics',
    () async {
      final repo = MockAppRepository();
      final first = await mode2(repo, 'metrics-isolation');
      final invoice = await repo.generateInvoice('biz-kanso', [
        first.assessment.id,
      ]);
      await repo.markInvoicePaid(invoice.id);
      final result = await refund(repo, first.payment.id, '30000');
      result.creditNote!.currencyCode = 'USD';
      await mode2(repo, 'metrics-isolation-second');

      // R-02: each currency is reported on its own. A USD credit must never be
      // added to a VND receivable, and it stays visible in the USD bucket.
      final vnd = computeAdminMetrics(repo.snapshot, currencyCode: 'VND');
      expect(vnd.grossReceivablesMinor, '13333');
      expect(vnd.netReceivableExposureMinor, '13333');
      expect(
        vnd.openMerchantCreditsMinor,
        '0',
        reason: 'a USD credit is not a VND credit',
      );
      expect(vnd.residualCreditLiabilityMinor, '0');

      final usd = computeAdminMetrics(repo.snapshot, currencyCode: 'USD');
      expect(usd.openMerchantCreditsMinor, '3000');
      expect(usd.grossReceivablesMinor, '0');
      expect(usd.netReceivableExposureMinor, '0');
      expect(
        usd.residualCreditLiabilityMinor,
        '3000',
        reason: 'a USD credit with no USD receivable remains a USD liability',
      );

      final report = computeAdminReport(repo.snapshot);
      expect(report.currencies, containsAll(<String>['USD', 'VND']));
      expect(report['USD'].openMerchantCreditsMinor, '3000');
      expect(report['VND'].openMerchantCreditsMinor, '0');
    },
  );
}
