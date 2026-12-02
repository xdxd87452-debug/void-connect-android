import 'package:flutter_test/flutter_test.dart';

import 'package:void_connect/domain/commission/commission.dart';
import 'package:void_connect/domain/currency/currency.dart';
import 'package:void_connect/domain/entities/entities.dart';
import 'package:void_connect/domain/entities/intents.dart';
import 'package:void_connect/domain/entitlements/entitlement.dart';
import 'package:void_connect/domain/financial_engine/refund.dart';
import 'package:void_connect/domain/lifecycle/invoice_eligibility.dart';
import 'package:void_connect/repositories/interfaces/app_repository.dart';
import 'package:void_connect/repositories/mock/mock_repository.dart';
import 'package:void_connect/state/view_models/metrics.dart';

/// Reference: tests/state.test.js (20 tests). Names are preserved. Mode 1
/// lifecycle assertions follow the approved Gate 1 three-stage model; the
/// legacy reference settled the Void allocation at capture.
void main() {
  Matcher throwsMessage(String text) =>
      throwsA(predicate<Object?>((error) => error.toString().contains(text)));

  Future<({CommissionAssessment assessment, Payment payment, Order order})>
  createMode2Transaction(
    MockAppRepository repo, {
    required String intentKey,
    String amountMinor = '100000',
    String businessId = 'biz-kanso',
  }) async {
    final result = await repo.submitMerchantAttestedSale(
      MerchantAttestedSaleIntent(
        idempotencyKey: intentKey,
        businessId: businessId,
        memberId: 'mem-alex',
        amountMinor: amountMinor,
        reference: 'Mode 2 invoice/refund test',
      ),
    );
    return (
      assessment: result.assessment!,
      payment: result.payment!,
      order: result.order!,
    );
  }

  Future<RefundResult> refundLine(
    MockAppRepository repo,
    String paymentId,
    String cashRefundMinor,
  ) async {
    final payment = findById(repo.snapshot.payments, paymentId)!;
    final assessment = repo.snapshot.commissionAssessments.firstWhere(
      (a) => a.orderId == payment.orderId,
    );
    final line = linesFor(repo.snapshot, assessment.id).first;
    return repo.executeRefund(
      paymentId: paymentId,
      cashRefundMinor: cashRefundMinor,
      lineSelections: [
        RefundSelection(
          commissionAssessmentLineId: line.id,
          cashRefundMinor: cashRefundMinor,
          commissionableBaseRefundMinor: cashRefundMinor,
        ),
      ],
    );
  }

  String accountStr(
    AppState state,
    String account,
    String side, {
    Set<String>? orderIds,
  }) => accountTotal(state, account, side, orderIds: orderIds).toString();

  test('expired membership with active card/QR grants no benefits', () {
    final state = MockAppRepository().snapshot;
    final snapshot = verificationSnapshot(
      state,
      'mem-jordan',
      now: DateTime.utc(2026, 11, 30),
    );
    expect(
      state.memberships.firstWhere((m) => m.memberId == 'mem-jordan').status,
      'EXPIRED',
    );
    expect(
      state.membershipCards
          .firstWhere((c) => c.memberId == 'mem-jordan')
          .status,
      'ACTIVE',
    );
    expect(snapshot.qrValid, isTrue);
    expect(snapshot.offersEligible, isFalse);
    expect(snapshot.posVerificationActive, isFalse);
    expect(snapshot.reasons, contains('membership not active'));
  });

  test(
    'membership validity dates are enforced even when status says ACTIVE',
    () {
      final repo = MockAppRepository();
      final membership = repo.snapshot.memberships.firstWhere(
        (m) => m.memberId == 'mem-maya',
      );
      membership.status = 'ACTIVE';
      membership.validFrom = '2030-01-01';
      membership.validUntil = '2099-12-31';
      EntitlementSnapshot evaluate() => verificationSnapshot(
        repo.snapshot,
        'mem-maya',
        now: DateTime.utc(2026, 11, 30),
      );
      expect(evaluate().offersEligible, isFalse);
      membership.validFrom = '2020-01-01';
      membership.validUntil = '2021-12-31';
      expect(evaluate().offersEligible, isFalse);
      membership.validUntil = '2099-12-31';
      expect(evaluate().offersEligible, isTrue);
    },
  );

  test(
    'POS entitlement additionally requires active card and QR token',
    () async {
      final repo = MockAppRepository();
      expect(
        verificationSnapshot(repo.snapshot, 'mem-alex').posVerificationActive,
        isTrue,
      );
      await repo.revokeCard('card-alex');
      expect(
        verificationSnapshot(repo.snapshot, 'mem-alex').posVerificationActive,
        isFalse,
      );
      expect(
        () => repo.regenerateQrToken('card-alex'),
        throwsA(isA<StateError>()),
      );
    },
  );

  test('commission rates are integers between 0 and 10000 bps', () async {
    final repo = MockAppRepository();
    expect(calculateCommission('100000', '10000').commissionMinor, '100000');
    expect(calculateCommission('100000', '10000').merchantNetMinor, '0');
    expect(calculateCommission('100000', '0').commissionMinor, '0');
    expect(calculateCommission('100000', '0').merchantNetMinor, '100000');
    expect(
      () => calculateCommission('100000', '10001'),
      throwsA(isA<RangeError>()),
    );
    expect(
      () => calculateCommission('100000', '-1'),
      throwsA(isA<RangeError>()),
    );
    expect(
      () => resolveCommissionRate(partnerOverrideBps: '12000'),
      throwsA(isA<RangeError>()),
    );
    expect(
      () => resolveCommissionRate(globalDefaultBps: '12000'),
      throwsA(isA<RangeError>()),
    );
    expect(
      () => resolveOfferDiscount(
        offer: {
          'businessId': 'biz-kanso',
          'catalogItemId': null,
          'tierId': 'tier-plus',
          'discountType': 'PERCENT',
          'discountBps': '12000',
          'quickChargeEligible': false,
        },
        tierId: 'tier-plus',
        amountMinor: '100000',
      ),
      throwsA(isA<RangeError>()),
    );

    await expectLater(
      repo.setGlobalDefaultRate('10001'),
      throwsA(isA<RangeError>()),
    );
    expect(repo.snapshot.config.globalDefaultRateBps, '1000');
    await repo.setGlobalDefaultRate('10000');
    expect(repo.snapshot.config.globalDefaultRateBps, '10000');

    await expectLater(
      repo.updateCommissionCategory('cc-beverages', '10001'),
      throwsA(isA<RangeError>()),
    );
    await expectLater(
      repo.updateBusiness('biz-kanso', {'customCommissionRateBps': '10001'}),
      throwsA(isA<RangeError>()),
    );
    await expectLater(
      repo.updateOffer('offer-kanso-plus', {
        'discountType': 'PERCENT',
        'discountBps': '10001',
      }),
      throwsA(isA<RangeError>()),
    );
    await repo.updateCommissionCategory('cc-beverages', '10000');
    await repo.updateBusiness('biz-kanso', {'customCommissionRateBps': '0'});
    await repo.updateOffer('offer-kanso-plus', {
      'discountType': 'PERCENT',
      'discountBps': '10000',
    });
  });

  test(
    'allocation can only be SETTLED at exactly the expected amount',
    () async {
      final repo = MockAppRepository();
      final allocation = findById(
        repo.snapshot.paymentAllocations,
        'alloc-243-merchant',
      )!;
      expect(allocation.expectedAmountMinor, '450000');
      expect(allocation.allocationStatus, 'RECONCILIATION_REQUIRED');
      await expectLater(
        repo.reconcileAllocation(allocation.id, '100000'),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        repo.reconcileAllocation(allocation.id, '-1'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        repo.reconcileAllocation(allocation.id, '450001'),
        throwsA(isA<ArgumentError>()),
      );
      expect(allocation.allocationStatus, 'RECONCILIATION_REQUIRED');
      await repo.reconcileAllocation(allocation.id, '450000');
      expect(allocation.allocationStatus, 'SETTLED');
      expect(allocation.actualAmountMinor, '450000');
      expect(allocation.failureReason, isNull);
    },
  );

  test(
    'invoices accept uninvoiced Mode 2 assessments with remaining commission',
    () async {
      final repo = MockAppRepository();
      expect(
        isAssessmentInvoiceable(
          repo.snapshot,
          findById(repo.snapshot.commissionAssessments, 'assessment-242'),
        ),
        isTrue,
      );
      expect(
        isAssessmentInvoiceable(
          repo.snapshot,
          findById(repo.snapshot.commissionAssessments, 'assessment-241'),
        ),
        isFalse,
      );
      expect(
        isAssessmentInvoiceable(
          repo.snapshot,
          findById(repo.snapshot.commissionAssessments, 'assessment-243'),
        ),
        isFalse,
      );

      await expectLater(
        repo.generateInvoice('biz-kanso', ['assessment-241']),
        throwsMessage('Mode 1 split assessments cannot be invoiced'),
      );
      await expectLater(
        repo.generateInvoice('biz-northstar', ['assessment-243']),
        throwsMessage('Mode 1 split assessments cannot be invoiced'),
      );

      final invoice = await repo.generateInvoice('biz-northstar', [
        'assessment-242',
      ]);
      expect(invoice.invoiceStatus, 'ISSUED');
      await expectLater(
        repo.generateInvoice('biz-northstar', ['assessment-242']),
        throwsMessage('already been invoiced'),
      );
      await expectLater(
        repo.generateInvoice('biz-northstar', [
          'assessment-242',
          'assessment-242',
        ]),
        throwsMessage('Duplicate assessment'),
      );

      final partialRepo = MockAppRepository();
      final line = linesFor(partialRepo.snapshot, 'assessment-242').first;
      line.cumulativeCommissionReversedMinor = '1000';
      line.remainingCommissionMinor = '2333';
      final assessment = findById(
        partialRepo.snapshot.commissionAssessments,
        'assessment-242',
      )!;
      assessment.commissionStatus = 'PARTIALLY_REVERSED';
      expect(isAssessmentInvoiceable(partialRepo.snapshot, assessment), isTrue);
      final partialInvoice = await partialRepo.generateInvoice(
        'biz-northstar',
        ['assessment-242'],
      );
      expect(partialInvoice.totalCommissionMinor, '2333');
      expect(partialInvoice.amountDueMinor, '2333');
    },
  );

  test('invoice payment posts one balanced simulated journal', () async {
    final repo = MockAppRepository();
    final invoice = await repo.generateInvoice('biz-northstar', [
      'assessment-242',
    ]);
    await repo.markInvoicePaid(invoice.id);
    expect(invoice.invoiceStatus, 'PAID');
    expect(
      findById(
        repo.snapshot.commissionAssessments,
        'assessment-242',
      )!.commissionStatus,
      'PAID',
    );
    final journals = repo.snapshot.ledgerJournals
        .where((j) => j.orderId == invoice.id)
        .toList();
    expect(journals.length, 1);
    final journal = journals.first;
    expect(journal.mark, 'SIMULATED_DEMO_ONLY');
    final debits = sumMinor(
      journal.postings
          .where((p) => p.side == 'DEBIT')
          .map((p) => p.amountMinor),
    );
    final credits = sumMinor(
      journal.postings
          .where((p) => p.side == 'CREDIT')
          .map((p) => p.amountMinor),
    );
    expect(debits, invoice.totalCommissionMinor);
    expect(credits, invoice.totalCommissionMinor);
    expect(
      journal.postings.any(
        (p) => p.side == 'DEBIT' && p.account.contains('Simulated Bank'),
      ),
      isTrue,
    );
    expect(
      journal.postings.any(
        (p) =>
            p.side == 'CREDIT' &&
            p.account.contains('Merchant Commission Receivable'),
      ),
      isTrue,
    );
    await expectLater(
      repo.markInvoicePaid(invoice.id),
      throwsMessage('already PAID'),
    );
  });

  test('A. partial refund before invoice bills only the remaining Mode 2 commission', () async {
    final repo = MockAppRepository();
    final created = await createMode2Transaction(
      repo,
      intentKey: 'mode2-refund-before-invoice',
    );
    expect(created.assessment.commissionMinor, '10000');
    final result = await refundLine(repo, created.payment.id, '40000');
    expect(result.refund.totalCommissionReversedMinor, '4000');
    expect(created.assessment.commissionStatus, 'PARTIALLY_REVERSED');
    expect(
      computeAdminMetrics(
        repo.snapshot,
        currencyCode: 'VND',
      ).outstandingReceivables,
      '9333',
    );
    final invoice = await repo.generateInvoice('biz-kanso', [
      created.assessment.id,
    ]);
    expect(invoice.totalCommissionMinor, '6000');
    expect(invoice.amountDueMinor, '6000');
    expect(created.assessment.commissionStatus, 'INVOICED');
    await repo.markInvoicePaid(invoice.id);
    expect(invoice.paidAmountMinor, '6000');
  });

  test('B. refund after invoice issue creates an adjustment and reduces amount due', () async {
    final repo = MockAppRepository();
    final created = await createMode2Transaction(
      repo,
      intentKey: 'mode2-refund-after-issue',
    );
    final invoice = await repo.generateInvoice('biz-kanso', [
      created.assessment.id,
    ]);
    expect(invoice.totalCommissionMinor, '10000');
    expect(invoice.amountDueMinor, '10000');
    final result = await refundLine(repo, created.payment.id, '30000');
    expect(result.refund.totalCommissionReversedMinor, '3000');
    expect(result.invoiceAdjustment, isNotNull);
    expect(result.invoiceAdjustment!.amountMinor, '3000');
    expect(repo.snapshot.invoiceAdjustments.length, 1);
    expect(invoice.totalCommissionMinor, '10000');
    expect(invoice.adjustmentsMinor, '3000');
    expect(invoice.amountDueMinor, '7000');
    expect(invoice.invoiceStatus, 'ADJUSTED');
    await repo.markInvoicePaid(invoice.id);
    expect(invoice.paidAmountMinor, '7000');
    expect(created.assessment.commissionStatus, 'PAID');
    expect(
      linesFor(
        repo.snapshot,
        created.assessment.id,
      ).first.cumulativeCommissionReversedMinor,
      '3000',
    );
    await expectLater(
      repo.markInvoicePaid(invoice.id),
      throwsMessage('already PAID'),
    );
  });

  test('C. refund after invoice payment creates a merchant credit note and balanced journal', () async {
    final repo = MockAppRepository();
    final first = await createMode2Transaction(
      repo,
      intentKey: 'mode2-refund-after-payment',
    );
    final invoice = await repo.generateInvoice('biz-kanso', [
      first.assessment.id,
    ]);
    await repo.markInvoicePaid(invoice.id);
    expect(invoice.paidAmountMinor, '10000');
    final result = await refundLine(repo, first.payment.id, '30000');
    expect(result.refund.totalCommissionReversedMinor, '3000');
    expect(result.creditNote, isNotNull);
    expect(result.creditNote!.amountMinor, '3000');
    expect(result.creditNote!.remainingAmountMinor, '3000');
    expect(result.creditNote!.status, 'OPEN');
    expect(invoice.totalCommissionMinor, '10000');
    expect(invoice.invoiceStatus, 'PAID');
    expect(invoice.paidAmountMinor, '10000');
    final creditJournal = findById(
      repo.snapshot.ledgerJournals,
      result.creditNote!.journalId!,
    )!;
    expect(creditJournal.mark, 'SIMULATED_DEMO_ONLY');
    final metrics = computeAdminMetrics(repo.snapshot, currencyCode: 'VND');
    expect(metrics.commissionReversed, '3000');
    expect(
      metrics.openMerchantCreditsMinor,
      '3000',
      reason: 'open credit remains visible even without an open receivable',
    );

    final second = await createMode2Transaction(
      repo,
      intentKey: 'mode2-next-invoice-after-credit',
      amountMinor: '50000',
    );
    final secondInvoice = await repo.generateInvoice('biz-kanso', [
      second.assessment.id,
    ]);
    expect(secondInvoice.totalCommissionMinor, '5000');
    expect(secondInvoice.creditAppliedMinor, '3000');
    expect(secondInvoice.amountDueMinor, '2000');
    expect(result.creditNote!.status, 'APPLIED');
    await repo.markInvoicePaid(secondInvoice.id);
    expect(secondInvoice.paidAmountMinor, '2000');
  });

  test(
    'Mode 2 customer refunds post no Void customer-cash clearing movement',
    () async {
      final repo = MockAppRepository();
      final created = await createMode2Transaction(
        repo,
        intentKey: 'mode2-off-platform-refund',
      );
      final result = await refundLine(repo, created.payment.id, '40000');
      expect(result.refund.refundChannel, 'MERCHANT_OFF_PLATFORM');
      expect(result.refund.refundSettlement, 'MERCHANT_CONFIRMED');
      expect(result.journal, isNotNull);
      expect(
        result.journal!.postings.any(
          (p) =>
              RegExp(r'Payment Clearing|Refund Payable|Simulated Bank')
                  .hasMatch(p.account),
        ),
        isFalse,
      );
      expect(
        accountStr(repo.snapshot, 'Merchant Commission Receivable', 'CREDIT'),
        '4000',
      );
    },
  );

  test('one Mode 2 commission reversal produces exactly one revenue-reversal entry', () async {
    final repo = MockAppRepository();
    final created = await createMode2Transaction(
      repo,
      intentKey: 'mode2-single-reversal',
    );
    await refundLine(repo, created.payment.id, '40000');
    final reversals = repo.snapshot.ledgerJournals
        .expand((j) => j.postings)
        .where((p) => p.account == 'Void Commission Revenue (reversal)')
        .toList();
    expect(reversals.length, 1);
    expect(reversals.first.side, 'DEBIT');
    expect(reversals.first.amountMinor, '4000');
  });

  test(
    'Mode 2 refund reduces the commission receivable before invoice payment',
    () async {
      final repo = MockAppRepository();
      final created = await createMode2Transaction(
        repo,
        intentKey: 'mode2-receivable-before-invoice',
      );
      await refundLine(repo, created.payment.id, '40000');
      final related = {created.order.id};
      final debits = accountStr(
        repo.snapshot,
        'Merchant Commission Receivable',
        'DEBIT',
        orderIds: related,
      );
      final credits = accountStr(
        repo.snapshot,
        'Merchant Commission Receivable',
        'CREDIT',
        orderIds: related,
      );
      expect(debits, '10000');
      expect(credits, '4000');
      expect((toMinor(debits) - toMinor(credits)).toString(), '6000');
      final invoice = await repo.generateInvoice('biz-kanso', [
        created.assessment.id,
      ]);
      expect(invoice.amountDueMinor, '6000');
    },
  );

  test('paid-invoice refund creates one merchant credit liability and reconciles journals', () async {
    final repo = MockAppRepository();
    final first = await createMode2Transaction(
      repo,
      intentKey: 'mode2-paid-refund-reconcile',
    );
    final invoice = await repo.generateInvoice('biz-kanso', [
      first.assessment.id,
    ]);
    await repo.markInvoicePaid(invoice.id);
    final result = await refundLine(repo, first.payment.id, '30000');
    final note = result.creditNote!;
    expect(repo.snapshot.merchantCreditNotes.length, 1);
    expect(note.status, 'OPEN');
    expect(note.amountMinor, '3000');
    final related = {first.order.id, invoice.id, note.id};
    final receivableDebits = accountStr(
      repo.snapshot,
      'Merchant Commission Receivable',
      'DEBIT',
      orderIds: related,
    );
    final receivableCredits = accountStr(
      repo.snapshot,
      'Merchant Commission Receivable',
      'CREDIT',
      orderIds: related,
    );
    expect(receivableDebits, '10000');
    expect(receivableCredits, '10000');
    final revenueCredits = accountStr(
      repo.snapshot,
      'Void Commission Revenue',
      'CREDIT',
      orderIds: related,
    );
    final revenueReversals = accountStr(
      repo.snapshot,
      'Void Commission Revenue (reversal)',
      'DEBIT',
      orderIds: related,
    );
    expect(revenueCredits, '10000');
    expect(revenueReversals, '3000');
    expect(
      (toMinor(revenueCredits) - toMinor(revenueReversals)).toString(),
      '7000',
    );
    final liability = accountStr(
      repo.snapshot,
      'Merchant Credit Balance (simulated)',
      'CREDIT',
      orderIds: related,
    );
    final bank = accountStr(
      repo.snapshot,
      'Simulated Bank / Cash',
      'DEBIT',
      orderIds: related,
    );
    expect(liability, '3000');
    expect(bank, '10000');
    expect(
      toMinor(bank),
      toMinor(revenueCredits) - toMinor(revenueReversals) + toMinor(liability),
    );
  });

  test('partially reversed uninvoiced commission remains in Admin accrued reporting', () async {
    final repo = MockAppRepository();
    final created = await createMode2Transaction(
      repo,
      intentKey: 'mode2-admin-accrued-partial',
    );
    await refundLine(repo, created.payment.id, '40000');
    final before = computeAdminMetrics(repo.snapshot, currencyCode: 'VND');
    expect(before.commissionAccrued, '9333');
    expect(before.netReceivableExposureMinor, '9333');
    await repo.generateInvoice('biz-kanso', [created.assessment.id]);
    final after = computeAdminMetrics(repo.snapshot, currencyCode: 'VND');
    expect(after.commissionAccrued, '3333');
    expect(after.netReceivableExposureMinor, '9333');
  });

  test(
    'adjusted invoices remain visible in Partner invoiced reporting',
    () async {
      final repo = MockAppRepository();
      final first = await createMode2Transaction(
        repo,
        intentKey: 'mode2-partner-adjusted',
      );
      final invoice = await repo.generateInvoice('biz-kanso', [
        first.assessment.id,
      ]);
      await refundLine(repo, first.payment.id, '30000');
      expect(
        findById(
          repo.snapshot.commissionAssessments,
          first.assessment.id,
        )!.commissionStatus,
        'PARTIALLY_REVERSED',
      );
      expect(
        computePartnerMetrics(repo.snapshot, 'biz-kanso').mode2Invoiced,
        '7000',
      );
      await repo.markInvoicePaid(invoice.id);
      expect(
        computePartnerMetrics(repo.snapshot, 'biz-kanso').mode2Invoiced,
        '7000',
      );
    },
  );

  test('merchant credits cannot offset another business invoice', () async {
    final repo = MockAppRepository();
    final first = await createMode2Transaction(
      repo,
      intentKey: 'mode2-credit-isolation-paid',
    );
    final paidInvoice = await repo.generateInvoice('biz-kanso', [
      first.assessment.id,
    ]);
    await repo.markInvoicePaid(paidInvoice.id);
    final result = await refundLine(repo, first.payment.id, '30000');
    expect(result.creditNote!.amountMinor, '3000');
    final other = await createMode2Transaction(
      repo,
      intentKey: 'mode2-credit-isolation-other',
      businessId: 'biz-northstar',
      amountMinor: '50000',
    );
    final otherInvoice = await repo.generateInvoice('biz-northstar', [
      'assessment-242',
      other.assessment.id,
    ]);
    expect(otherInvoice.creditAppliedMinor, '0');
    expect(
      otherInvoice.totalCommissionMinor,
      '9333',
      reason: 'Northstar partner override resolves to 12%, not the legacy 10%',
    );
    expect(otherInvoice.amountDueMinor, '9333');
    expect(result.creditNote!.status, 'OPEN');
    final metrics = computeAdminMetrics(repo.snapshot, currencyCode: 'VND');
    expect(metrics.openMerchantCreditsMinor, '3000');
    expect(metrics.grossReceivablesMinor, '9333');
    expect(metrics.netReceivableExposureMinor, '9333');
  });

  test('multi-line partial refund reconciles cash and commissionable base per line', () async {
    final repo = MockAppRepository();
    await repo.updateCommissionCategory('cc-beverages', '1000');
    await repo.updateCommissionCategory('cc-experiences', '1500');
    repo.snapshot.catalogItems.add(
      CatalogItem(
        id: 'item-audit-experience',
        businessId: 'biz-kanso',
        commissionCategoryId: 'cc-experiences',
        itemKind: 'SERVICE',
        name: 'Audit experience',
        priceMinor: '100000',
        description: 'Second rated line',
      ),
    );
    final result = await repo.submitCatalogCheckout(
      CatalogCheckoutIntent(
        idempotencyKey: 'test-multiline-refund',
        businessId: 'biz-kanso',
        memberId: 'mem-alex',
        lines: const [
          CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 1),
          CatalogLineIntent(
            catalogItemId: 'item-audit-experience',
            quantity: 1,
          ),
        ],
      ),
    );
    final assessment = findById(
      repo.snapshot.commissionAssessments,
      result.assessment!.id,
    )!;
    final assessmentLines = linesFor(repo.snapshot, assessment.id);
    expect(assessmentLines.length, 2);
    expect(assessmentLines[0].rateBpsSnapshot, '1000');
    expect(assessmentLines[1].rateBpsSnapshot, '1500');

    await expectLater(
      repo.executeRefund(
        paymentId: result.payment!.id,
        cashRefundMinor: '30000',
        lineSelections: [
          RefundSelection(
            commissionAssessmentLineId: assessmentLines[0].id,
            cashRefundMinor: '10000',
            commissionableBaseRefundMinor: '15000',
          ),
          RefundSelection(
            commissionAssessmentLineId: assessmentLines[1].id,
            cashRefundMinor: '20000',
            commissionableBaseRefundMinor: '20000',
          ),
        ],
      ),
      throwsMessage('must equal commissionable base refund'),
    );

    final refundResult = await repo.executeRefund(
      paymentId: result.payment!.id,
      cashRefundMinor: '30000',
      lineSelections: [
        RefundSelection(
          commissionAssessmentLineId: assessmentLines[0].id,
          cashRefundMinor: '10000',
          commissionableBaseRefundMinor: '10000',
        ),
        RefundSelection(
          commissionAssessmentLineId: assessmentLines[1].id,
          cashRefundMinor: '20000',
          commissionableBaseRefundMinor: '20000',
        ),
      ],
      note: 'partial across two rates',
    );
    final allocations = repo.snapshot.refundLineAllocations
        .where((a) => a.refundId == refundResult.refund.id)
        .toList();
    expect(allocations.length, 2);
    expect(sumMinor(allocations.map((a) => a.cashRefundMinor)), '30000');
    for (final allocation in allocations) {
      expect(
        allocation.cashRefundMinor,
        allocation.commissionableBaseRefundMinor,
      );
    }
    expect(
      result.payment!.remainingRefundableMinor,
      '135000',
      reason: 'authoritative catalog prices total 165000',
    );
    expect(result.payment!.paymentStatus, 'PARTIALLY_REFUNDED');
    expect(assessment.commissionStatus, 'PARTIALLY_REVERSED');
    expect(
      sumMinor(assessmentLines.map((l) => l.cumulativeCommissionReversedMinor)),
      '4000',
    );
  });

  test(
    'retry reuses the frozen draft quote and validates business/member',
    () async {
      final repo = MockAppRepository();
      final draftIntent = CatalogCheckoutIntent(
        idempotencyKey: 'draft-retry',
        businessId: 'biz-kanso',
        memberId: 'mem-alex',
        lines: const [
          CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 2),
        ],
      );
      final draft = await repo.createDraftOrder(draftIntent);
      await repo.recordFailedAttempt(draft.id);
      final originalPayable = draft.customerPayableMinor;

      await expectLater(
        repo.submitCatalogCheckout(
          CatalogCheckoutIntent(
            idempotencyKey: 'retry-wrong-business',
            businessId: 'biz-atlas',
            memberId: 'mem-alex',
            existingOrderId: draft.id,
            lines: draftIntent.lines,
          ),
        ),
        throwsMessage('business/member does not match'),
      );
      await expectLater(
        repo.submitCatalogCheckout(
          CatalogCheckoutIntent(
            idempotencyKey: 'retry-wrong-member',
            businessId: 'biz-kanso',
            memberId: 'mem-maya',
            existingOrderId: draft.id,
            lines: draftIntent.lines,
          ),
        ),
        throwsMessage('business/member does not match'),
      );

      final retried = await repo.submitCatalogCheckout(
        CatalogCheckoutIntent(
          idempotencyKey: 'retry-valid',
          businessId: 'biz-kanso',
          memberId: 'mem-alex',
          existingOrderId: draft.id,
          lines: const [
            CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 7),
          ],
        ),
      );
      expect(retried.order!.id, draft.id);
      expect(retried.order!.customerPayableMinor, originalPayable);
      final storedItems = repo.snapshot.orderItems
          .where((i) => i.orderId == draft.id)
          .toList();
      expect(storedItems.length, 1);
      expect(storedItems.first.unitPriceMinor, '65000');
      expect(storedItems.first.quantity, '2');
      expect(storedItems.first.lineDiscountMinor, '0');
      expect(
        findById(repo.snapshot.payments, retried.payment!.id)!.amountMinor,
        originalPayable,
      );
      expect(repo.snapshot.orders.where((o) => o.id == draft.id).length, 1);
    },
  );

  test('admin receivables are Mode 2 only; Mode 1 exceptions stay in split metrics', () {
    final state = MockAppRepository().snapshot;
    expect(
      findById(state.commissionAssessments, 'assessment-243')!.commissionStatus,
      'PAID',
    );
    final metrics = computeAdminMetrics(state, currencyCode: 'VND');
    expect(metrics.netReceivableExposureMinor, '3333');
    expect(metrics.commissionAwaitingSplit, '10800');
    expect(metrics.reconciliationCount, 1);
  });
}
