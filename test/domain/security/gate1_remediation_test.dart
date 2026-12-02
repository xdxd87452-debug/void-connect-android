import 'package:flutter_test/flutter_test.dart';

import 'package:void_connect/domain/currency/currency.dart';
import 'package:void_connect/domain/entities/entities.dart';
import 'package:void_connect/domain/entities/intents.dart';
import 'package:void_connect/domain/enums/enums.dart';
import 'package:void_connect/repositories/interfaces/app_repository.dart';
import 'package:void_connect/repositories/mock/mock_repository.dart';
import 'package:void_connect/services/logging/redacted_logger.dart';
import 'package:void_connect/state/view_models/metrics.dart';

/// Adversarial and boundary regression coverage for the Gate 1 remediation
/// scope (R-01 provenance, R-02 currency reporting, R-03 idempotency,
/// R-04 redemption, R-05 logging).
void main() {
  setUp(() => RedactedLogger.entries.clear());

  Future<TransactionResult> attested(
    MockAppRepository repo, {
    required String key,
    String businessId = 'biz-kanso',
    String? memberId = 'mem-alex',
    String amount = '100000',
    String reference = 'attested sale',
  }) => repo.submitMerchantAttestedSale(
    MerchantAttestedSaleIntent(
      idempotencyKey: key,
      businessId: businessId,
      memberId: memberId,
      amountMinor: amount,
      reference: reference,
    ),
  );

  Future<TransactionResult> checkout(
    MockAppRepository repo, {
    required String key,
    String businessId = 'biz-kanso',
    String? memberId = 'mem-alex',
    List<CatalogLineIntent> lines = const [
      CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 1),
    ],
  }) => repo.submitCatalogCheckout(
    CatalogCheckoutIntent(
      idempotencyKey: key,
      businessId: businessId,
      memberId: memberId,
      lines: lines,
    ),
  );

  Map<String, int> financialCounts(MockAppRepository repo) => {
    'orders': repo.snapshot.orders.length,
    'orderItems': repo.snapshot.orderItems.length,
    'payments': repo.snapshot.payments.length,
    'paymentAttempts': repo.snapshot.paymentAttempts.length,
    'paymentAllocations': repo.snapshot.paymentAllocations.length,
    'ledgerJournals': repo.snapshot.ledgerJournals.length,
    'commissionAssessments': repo.snapshot.commissionAssessments.length,
    'commissionAssessmentLines': repo.snapshot.commissionAssessmentLines.length,
    'idempotencyKeys': repo.snapshot.idempotencyKeys.length,
  };

  Future<void> expectStructuralRejection(
    MockAppRepository repo, {
    required String key,
    required List<CatalogLineIntent> lines,
  }) async {
    final before = financialCounts(repo);
    await expectLater(
      checkout(repo, key: key, lines: lines),
      throwsA(isA<ArgumentError>()),
    );
    expect(
      financialCounts(repo),
      before,
      reason: 'a structural failure leaves no claim and no financial mutation',
    );
  }

  // Membership.tierId is immutable; an eligibility change is a new membership
  // row, matching how Gate 2 would replace an entitlement rather than edit it.
  void promoteMembershipTier(
    MockAppRepository repo,
    String memberId,
    String tierId,
  ) {
    final memberships = repo.snapshot.memberships;
    final index = memberships.indexWhere((m) => m.memberId == memberId);
    final current = memberships[index];
    memberships[index] = Membership(
      id: current.id,
      memberId: current.memberId,
      tierId: tierId,
      status: current.status,
      validFrom: current.validFrom,
      validUntil: current.validUntil,
    );
  }

  group('R-01 capture provenance', () {
    test('a Mode 1 capture never claims provider verification', () async {
      final repo = MockAppRepository();
      final result = await checkout(repo, key: 'r01-mode1');
      final payment = result.payment!;
      expect(payment.captureSource, CaptureSource.DEMO_SIMULATED);
      expect(
        payment.verificationLevel,
        'DEMO_SIMULATED',
        reason: 'Gate 1 has no payment provider to verify anything',
      );
      expect(payment.verificationLevel, isNot('PROVIDER_VERIFIED'));
    });

    test(
      'a merchant-attested sale is merchant confirmed and demo captured',
      () async {
        final repo = MockAppRepository();
        final result = await attested(repo, key: 'r01-mode2');
        expect(result.payment!.captureSource, CaptureSource.DEMO_SIMULATED);
        expect(result.payment!.verificationLevel, 'MERCHANT_CONFIRMED');
      },
    );

    test(
      'historical seed rows keep their labels but declare seed provenance',
      () {
        final state = MockAppRepository().snapshot;
        final seedPayment = byId(state.payments, 'pay-241')!;
        expect(seedPayment.captureSource, CaptureSource.LEGACY_SEED);
        expect(
          seedPayment.verificationLevel,
          'PROVIDER_VERIFIED',
          reason: 'historical snapshots are preserved, not re-labelled',
        );
      },
    );

    test(
      'a declined attempt records demo provenance, not a provider event',
      () async {
        final repo = MockAppRepository();
        final draft = await repo.createDraftOrder(
          const CatalogCheckoutIntent(
            idempotencyKey: 'r01-draft',
            businessId: 'biz-kanso',
            memberId: 'mem-alex',
            lines: [
              CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 1),
            ],
          ),
        );
        final failed = await repo.recordFailedAttempt(draft.id);
        expect(failed.captureSource, CaptureSource.DEMO_SIMULATED);
        expect(failed.verificationLevel, 'UNVERIFIED');
      },
    );

    test('the demo provider event upgrades live provenance only', () async {
      final repo = MockAppRepository();
      final result = await checkout(repo, key: 'r01-upgrade');
      final upgraded = await repo.recordProviderCapture(result.order!.id);
      expect(upgraded.captureSource, CaptureSource.DEMO_PROVIDER_EVENT);
      expect(upgraded.verificationLevel, 'DEMO_PROVIDER_EVENT');

      await expectLater(
        repo.recordProviderCapture('order-241'),
        throwsA(isA<StateError>()),
        reason: 'historical seed provenance must not be rewritten',
      );
    });

    test(
      'a provider event cannot be recorded against an uncaptured order',
      () async {
        final repo = MockAppRepository();
        final draft = await repo.createDraftOrder(
          const CatalogCheckoutIntent(
            idempotencyKey: 'r01-draft-2',
            businessId: 'biz-kanso',
            memberId: 'mem-alex',
            lines: [
              CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 1),
            ],
          ),
        );
        await expectLater(
          repo.recordProviderCapture(draft.id),
          throwsA(isA<ArgumentError>()),
          reason:
              'a draft order has no payment row to attach a provider event to',
        );
      },
    );
  });

  group('R-02 currency-specific reporting and formatting', () {
    test('formatting is driven by the record currency, not a default', () {
      expect(formatMoney('65000', CurrencyConfig.vnd), '₫65,000');
      expect(formatMoney('65000', CurrencyConfig.testUsd), '\$650.00');
      expect(formatMoney('1', CurrencyConfig.testUsd), '\$0.01');
      expect(formatMoney('-5', CurrencyConfig.vnd), '-₫5');
      expect(formatMoneyIn('65000', 'USD'), '\$650.00');
      expect(formatMoneyIn('65000', 'vnd'), '₫65,000');
      expect(() => formatMoneyIn('1', 'EUR'), throwsA(isA<ArgumentError>()));
    });

    test('admin metrics refuse an unregistered currency', () {
      final state = MockAppRepository().snapshot;
      expect(
        () => computeAdminMetrics(state, currencyCode: 'EUR'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('the admin report exposes one independent bucket per currency', () {
      final state = MockAppRepository().snapshot;
      final report = computeAdminReport(state);
      expect(report.currencies, ['VND']);
      expect(report['VND'].currencyCode, 'VND');
      expect(
        report['VND'].gmv,
        computeAdminMetrics(state, currencyCode: 'VND').gmv,
      );
      expect(() => report['USD'], throwsA(isA<ArgumentError>()));
    });

    test('a VND total is never contaminated by a USD record', () {
      final base = MockAppRepository().snapshot;
      final target = base.orders.firstWhere((o) => o.orderStatus == 'PAID');
      final usdOrder = Order(
        id: target.id,
        displayId: target.displayId,
        orderKind: target.orderKind,
        memberId: target.memberId,
        businessId: target.businessId,
        subtotalMinor: target.subtotalMinor,
        memberDiscountMinor: target.memberDiscountMinor,
        commissionBaseMinor: target.commissionBaseMinor,
        customerPayableMinor: target.customerPayableMinor,
        orderStatus: target.orderStatus,
        createdAt: target.createdAt,
        idempotencyKey: target.idempotencyKey,
        description: target.description,
        quoteLines: target.quoteLines,
        currencyCode: 'USD',
      );
      final mixed = AppState(
        config: base.config,
        members: base.members,
        membershipTiers: base.membershipTiers,
        memberships: base.memberships,
        membershipCards: base.membershipCards,
        qrTokens: base.qrTokens,
        businessCategories: base.businessCategories,
        commissionCategories: base.commissionCategories,
        businesses: base.businesses,
        catalogItems: base.catalogItems,
        memberOffers: base.memberOffers,
        orders: [usdOrder, ...base.orders.where((o) => o.id != target.id)],
        orderItems: base.orderItems,
        payments: base.payments,
        paymentAllocations: base.paymentAllocations,
        commissionAssessments: base.commissionAssessments,
        commissionAssessmentLines: base.commissionAssessmentLines,
        merchantInvoices: base.merchantInvoices,
        invoiceAdjustments: base.invoiceAdjustments,
        merchantCreditNotes: base.merchantCreditNotes,
        benefitRedemptions: base.benefitRedemptions,
        refunds: base.refunds,
        refundLineAllocations: base.refundLineAllocations,
        ledgerJournals: base.ledgerJournals,
        paymentAttempts: base.paymentAttempts,
        idempotencyKeys: base.idempotencyKeys,
        cart: base.cart,
      );

      final usd = computeAdminMetrics(mixed, currencyCode: 'USD');
      final vnd = computeAdminMetrics(mixed, currencyCode: 'VND');
      expect(usd.gmv, target.customerPayableMinor);
      // The two buckets together account for every paid order exactly once, and
      // neither bucket contains the other's amount.
      final report = computeAdminReport(mixed);
      expect(report.currencies, ['USD', 'VND']);
      expect(
        sumMinor([usd.gmv, vnd.gmv]),
        sumMinor(report.byCurrency.values.map((m) => m.gmv)),
      );
      expect(vnd.gmv, isNot(usd.gmv));
    });
  });

  group('R-03 idempotency namespace, fingerprint and claim lifecycle', () {
    test('same key with a changed payload conflicts', () async {
      final repo = MockAppRepository();
      await attested(repo, key: 'r03-conflict', amount: '100000');
      await expectLater(
        attested(repo, key: 'r03-conflict', amount: '200000'),
        throwsA(
          predicate<Object?>(
            (e) => e.toString().contains('IDEMPOTENCY_CONFLICT'),
          ),
        ),
      );
      await expectLater(
        attested(repo, key: 'r03-conflict', reference: 'different reference'),
        throwsA(
          predicate<Object?>(
            (e) => e.toString().contains('IDEMPOTENCY_CONFLICT'),
          ),
        ),
      );
    });

    test('reordered catalog lines fingerprint identically', () async {
      final repo = MockAppRepository();
      final first = await checkout(
        repo,
        key: 'r03-order-a',
        lines: const [
          CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 1),
          CatalogLineIntent(catalogItemId: 'item-kanso-pour', quantity: 2),
        ],
      );
      final second = await checkout(
        repo,
        key: 'r03-order-a',
        lines: const [
          CatalogLineIntent(catalogItemId: 'item-kanso-pour', quantity: 2),
          CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 1),
        ],
      );
      expect(second.reused, isTrue);
      expect(second.order!.id, first.order!.id);
    });

    test(
      'a rejected request retains its claim and is re-evaluated on retry',
      () async {
        final repo = MockAppRepository();
        final ordersBefore = repo.snapshot.orders.length;
        // biz-harbor is PENDING, so the first attempt is a business-rule rejection.
        await expectLater(
          attested(repo, key: 'r03-retry', businessId: 'biz-harbor'),
          throwsA(isA<StateError>()),
        );
        expect(repo.snapshot.orders.length, ordersBefore);

        // The claim is retained without a completed result — deleting it would let
        // a changed payload reuse the key unnoticed.
        final claim = repo.snapshot.idempotencyKeys.values.firstWhere(
          (r) => r.namespace.contains('r03-retry'),
        );
        expect(claim.status, IdempotencyStatus.CLAIMED);
        expect(claim.completedAt, isNull);
        expect(claim.orderId, isNull);
        expect(claim.lastFailure, 'REJECTED');
        expect(claim.attempts, 1);

        await repo.reviewBusiness('biz-harbor', 'APPROVED');
        // The identical retry re-evaluates the retained claim and completes it.
        final retried = await attested(
          repo,
          key: 'r03-retry',
          businessId: 'biz-harbor',
        );
        expect(retried.reused, isFalse);
        expect(repo.snapshot.orders.length, ordersBefore + 1);
        expect(claim.status, IdempotencyStatus.COMPLETED);
        expect(claim.attempts, 2);
        expect(claim.lastFailure, isNull);
        expect(claim.orderId, retried.order!.id);
      },
    );

    test('a changed payload after a rejection conflicts', () async {
      final repo = MockAppRepository();
      await expectLater(
        attested(repo, key: 'r03-changed', businessId: 'biz-harbor'),
        throwsA(isA<StateError>()),
      );
      await repo.reviewBusiness('biz-harbor', 'APPROVED');
      await expectLater(
        attested(
          repo,
          key: 'r03-changed',
          businessId: 'biz-harbor',
          amount: '250000',
        ),
        throwsA(
          predicate<Object?>(
            (e) => e.toString().contains('IDEMPOTENCY_CONFLICT'),
          ),
        ),
        reason: 'a retained claim only re-evaluates an identical payload',
      );
    });

    test('a structurally invalid request creates no claim', () async {
      final repo = MockAppRepository();
      final recordsBefore = repo.snapshot.idempotencyKeys.length;
      await expectLater(
        attested(repo, key: '   '),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        checkout(
          repo,
          key: 'r03-dup-structural',
          lines: const [
            CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 1),
            CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 1),
          ],
        ),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        repo.redeemBenefit(
          tokenId: 'vq_c41d0b7a62e95830f7de',
          businessId: 'biz-kanso',
          offerId: 'offer-kanso-plus',
          redemptionReference: '  ',
          idempotencyKey: 'blank-reference',
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        repo.snapshot.idempotencyKeys.length,
        recordsBefore,
        reason: 'malformed requests never reserve a key',
      );
    });

    test('empty catalog lines are rejected before a claim exists', () async {
      final repo = MockAppRepository();
      await expectStructuralRejection(
        repo,
        key: 'r03-empty-lines',
        lines: const [],
      );
      expect(
        repo.snapshot.idempotencyKeys.values.any(
          (r) => r.namespace.contains('r03-empty-lines'),
        ),
        isFalse,
      );
    });

    test('zero quantity is rejected before a claim exists', () async {
      final repo = MockAppRepository();
      await expectStructuralRejection(
        repo,
        key: 'r03-zero-quantity',
        lines: const [
          CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 0),
        ],
      );
      expect(
        repo.snapshot.idempotencyKeys.values.any(
          (r) => r.namespace.contains('r03-zero-quantity'),
        ),
        isFalse,
      );
    });

    test('negative quantity is rejected before a claim exists', () async {
      final repo = MockAppRepository();
      await expectStructuralRejection(
        repo,
        key: 'r03-negative-quantity',
        lines: const [
          CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: -2),
        ],
      );
      expect(
        repo.snapshot.idempotencyKeys.values.any(
          (r) => r.namespace.contains('r03-negative-quantity'),
        ),
        isFalse,
      );
    });

    test(
      'a completed result replays even after pricing policy changes',
      () async {
        final repo = MockAppRepository();
        final original = await attested(repo, key: 'r03-policy');
        final originalCommission = original.assessment!.commissionMinor;
        await repo.setGlobalDefaultRate('2000');
        final replay = await attested(repo, key: 'r03-policy');
        expect(replay.reused, isTrue);
        expect(replay.assessment!.id, original.assessment!.id);
        expect(
          replay.assessment!.commissionMinor,
          originalCommission,
          reason: 'a replay must never re-price against current policy',
        );
        // A new key under the new policy does price differently.
        final fresh = await attested(repo, key: 'r03-policy-fresh');
        expect(fresh.assessment!.commissionMinor, isNot(originalCommission));
      },
    );

    test('different operations sharing a key stay independent', () async {
      final repo = MockAppRepository();
      final sale = await attested(repo, key: 'r03-shared');
      final cart = await checkout(repo, key: 'r03-shared');
      expect(cart.reused, isFalse);
      expect(cart.order!.id, isNot(sale.order!.id));
    });

    test('same business and key under different operations are separate namespaces', () async {
      final repo = MockAppRepository();
      const key = 'r03-three-ops';
      final sale = await attested(repo, key: key, reference: 'three-ops-sale');
      final cart = await checkout(repo, key: key);
      await repo.setActiveRole(DemoRole.partner);
      final reference = await repo.redeemBenefit(
        tokenId: 'vq_c41d0b7a62e95830f7de',
        businessId: 'biz-kanso',
        offerId: 'offer-kanso-plus',
        redemptionReference: 'three-ops-redemption',
        idempotencyKey: key,
      );
      expect(reference, 'three-ops-redemption');
      expect(cart.reused, isFalse);
      expect(cart.order!.id, isNot(sale.order!.id));

      final records = repo.snapshot.idempotencyKeys.values
          .where((r) => r.namespace.contains(key))
          .toList();
      expect(records, hasLength(3));
      expect(records.map((r) => r.operation).toSet(), {
        RequestOperation.catalogCheckout.name,
        RequestOperation.merchantAttestedSale.name,
        RequestOperation.benefitRedemption.name,
      });
      expect(
        records.every(
          (r) =>
              r.status == IdempotencyStatus.COMPLETED &&
              r.namespace.contains('biz-kanso'),
        ),
        isTrue,
        reason: 'one business/operation/key tuple per record',
      );
      // Each namespace replays its own result independently; a replay uses
      // the identical payload, not just the identical key.
      expect(
        (await attested(repo, key: key, reference: 'three-ops-sale')).order!.id,
        sale.order!.id,
      );
      expect((await checkout(repo, key: key)).order!.id, cart.order!.id);
    });

    test(
      'the claim is completed with its identifiers and never left dangling',
      () async {
        final repo = MockAppRepository();
        final result = await checkout(repo, key: 'r03-complete');
        final records = repo.snapshot.idempotencyKeys.values
            .where((r) => r.orderId == result.order!.id)
            .toList();
        expect(records, hasLength(1));
        expect(records.single.status, IdempotencyStatus.COMPLETED);
        expect(records.single.operation, RequestOperation.catalogCheckout.name);
        expect(records.single.paymentId, result.payment!.id);
        expect(records.single.assessmentId, result.assessment!.id);
        expect(records.single.completedAt, isNotNull);
        expect(
          repo.snapshot.idempotencyKeys.values.where(
            (r) => r.status == IdempotencyStatus.CLAIMED,
          ),
          isEmpty,
        );
      },
    );

    test('duplicate catalog items are rejected', () async {
      final repo = MockAppRepository();
      await expectLater(
        checkout(
          repo,
          key: 'r03-dup',
          lines: const [
            CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 1),
            CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 2),
          ],
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => catalogIntentLines(
          const CatalogCheckoutIntent(
            idempotencyKey: 'x',
            businessId: 'biz-kanso',
            lines: [
              CatalogLineIntent(catalogItemId: 'a', quantity: 1),
              CatalogLineIntent(catalogItemId: 'a', quantity: 1),
            ],
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('a failed capture mutates nothing', () async {
      final repo = MockAppRepository();
      final before = repo.snapshot;
      final orders = before.orders.length;
      final payments = before.payments.length;
      final assessments = before.commissionAssessments.length;
      final records = before.idempotencyKeys.length;
      await expectLater(
        checkout(
          repo,
          key: 'r03-no-mutation',
          lines: const [
            CatalogLineIntent(
              catalogItemId: 'item-northstar-studio',
              quantity: 1,
            ),
          ],
        ),
        throwsA(isA<StateError>()),
        reason: 'the item belongs to another business',
      );
      expect(repo.snapshot.orders.length, orders);
      expect(repo.snapshot.payments.length, payments);
      expect(repo.snapshot.commissionAssessments.length, assessments);
      // The business rejection is retained as a claim with no result, not
      // silently erased. Financial state remains untouched.
      expect(repo.snapshot.idempotencyKeys.length, records + 1);
      final claim = repo.snapshot.idempotencyKeys.values.firstWhere(
        (r) => r.namespace.contains('r03-no-mutation'),
      );
      expect(claim.status, IdempotencyStatus.CLAIMED);
      expect(claim.orderId, isNull);
      expect(claim.paymentId, isNull);
      expect(claim.completedAt, isNull);
      expect(claim.lastFailure, 'REJECTED');
    });

    test('a capture that fails mid-materialisation rolls back every row', () async {
      final repo = MockAppRepository();
      // A 100% member discount makes the payable zero, so the Mode 1 clearing
      // journal is unbalanced. The failure lands *after* the order, order items,
      // payment, attempt and both allocations have been appended — exactly the
      // window the transaction exists to cover.
      await repo.updateOffer('offer-kanso-plus', {
        'discountType': 'PERCENT',
        'discountBps': '10000',
      });
      final before = repo.snapshot;
      final orders = before.orders.length;
      final orderItems = before.orderItems.length;
      final payments = before.payments.length;
      final attempts = before.paymentAttempts.length;
      final allocations = before.paymentAllocations.length;
      final journals = before.ledgerJournals.length;
      final assessments = before.commissionAssessments.length;
      final lines = before.commissionAssessmentLines.length;

      await expectLater(
        repo.submitCatalogCheckout(
          const CatalogCheckoutIntent(
            idempotencyKey: 'r03-atomic',
            businessId: 'biz-kanso',
            memberId: 'mem-maya',
            offerId: 'offer-kanso-plus',
            lines: [
              CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 1),
            ],
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );

      final after = repo.snapshot;
      expect(after.orders.length, orders, reason: 'no orphan order');
      expect(after.orderItems.length, orderItems);
      expect(after.payments.length, payments, reason: 'no orphan payment');
      expect(after.paymentAttempts.length, attempts);
      expect(
        after.paymentAllocations.length,
        allocations,
        reason: 'no orphan allocation',
      );
      expect(after.ledgerJournals.length, journals);
      expect(after.commissionAssessments.length, assessments);
      expect(after.commissionAssessmentLines.length, lines);

      // The claim survives so the attempt is observable, but it holds no result.
      final claim = repo.snapshot.idempotencyKeys.values.firstWhere(
        (r) => r.namespace.contains('r03-atomic'),
      );
      expect(claim.status, IdempotencyStatus.CLAIMED);
      expect(claim.orderId, isNull);
      expect(claim.paymentId, isNull);
      expect(claim.lastFailure, 'INVALID');
    });
  });

  group('R-04 offer limits, tier eligibility and reference scope', () {
    // Seed entitlements: Maya is tier-plus and active; Alex and Jordan are
    // tier-core. Kanso and Northstar Plus offers target tier-plus, the Northstar
    // Core offer targets tier-core.
    const mayaToken = 'vq_c41d0b7a62e95830f7de';
    const alexToken = 'vq_7f3a91c2d84e6b05e91a';
    const jordanToken = 'vq_2b8e54a9c1f0736de5aa';

    Future<void> partnerMode(MockAppRepository repo) =>
        repo.setActiveRole(DemoRole.partner);

    Future<String?> redeem(
      MockAppRepository repo, {
      required String offerId,
      required String reference,
      required String key,
      String tokenId = mayaToken,
      String businessId = 'biz-kanso',
    }) => repo.redeemBenefit(
      tokenId: tokenId,
      businessId: businessId,
      offerId: offerId,
      redemptionReference: reference,
      idempotencyKey: key,
    );

    int succeededRows(MockAppRepository repo) => repo
        .snapshot
        .benefitRedemptions
        .where((r) => r.outcome == RedemptionOutcome.SUCCEEDED)
        .length;

    Matcher rejectsWith(String code) =>
        throwsA(predicate<Object?>((e) => e.toString().contains(code)));

    test('an offer limit caps successful redemptions per member', () async {
      final repo = MockAppRepository();
      await partnerMode(repo);
      await repo.updateOffer('offer-kanso-plus', {
        'maxRedemptionsPerMember': 2,
      });
      await redeem(
        repo,
        offerId: 'offer-kanso-plus',
        reference: 'L-1',
        key: 'LK-1',
      );
      await redeem(
        repo,
        offerId: 'offer-kanso-plus',
        reference: 'L-2',
        key: 'LK-2',
      );
      await expectLater(
        redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: 'L-3',
          key: 'LK-3',
        ),
        rejectsWith('OFFER_REDEMPTION_LIMIT_REACHED'),
      );
      expect(succeededRows(repo), 2);
      expect(repo.snapshot.benefitRedemptions, hasLength(2));
    });

    test(
      'a rejected attempt leaves no row and consumes no allowance',
      () async {
        final repo = MockAppRepository();
        await partnerMode(repo);
        await repo.updateOffer('offer-kanso-plus', {
          'maxRedemptionsPerMember': 2,
        });
        await redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: 'D-1',
          key: 'DK-1',
        );
        // Rejected: a different key reusing a successful reference.
        await expectLater(
          redeem(
            repo,
            offerId: 'offer-kanso-plus',
            reference: 'D-1',
            key: 'DK-2',
          ),
          rejectsWith('REFERENCE_ALREADY_REDEEMED'),
        );
        expect(succeededRows(repo), 1);
        expect(
          repo.snapshot.benefitRedemptions,
          hasLength(1),
          reason: 'a rejected redemption writes no row at all',
        );
        // The second allowance is still available.
        await redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: 'D-2',
          key: 'DK-3',
        );
        expect(succeededRows(repo), 2);
      },
    );

    test('the limit is per member, not global for the offer', () async {
      final repo = MockAppRepository();
      await partnerMode(repo);
      // Restore Jordan to an active, in-date Core membership so two eligible
      // members exist for the same Core offer.
      await repo.setMembershipStatus('membership-jordan', 'ACTIVE');
      repo.snapshot.memberships
              .firstWhere((m) => m.memberId == 'mem-jordan')
              .validUntil =
          '2030-12-31';
      await repo.updateOffer('offer-north-core', {
        'maxRedemptionsPerMember': 1,
      });

      await redeem(
        repo,
        offerId: 'offer-north-core',
        reference: 'PM-1',
        key: 'PMK-1',
        tokenId: alexToken,
        businessId: 'biz-northstar',
      );
      // Jordan has his own allowance for the same offer.
      await redeem(
        repo,
        offerId: 'offer-north-core',
        reference: 'PM-2',
        key: 'PMK-2',
        tokenId: jordanToken,
        businessId: 'biz-northstar',
      );
      expect(succeededRows(repo), 2);
      // Alex cannot exceed his own single allowance.
      await expectLater(
        redeem(
          repo,
          offerId: 'offer-north-core',
          reference: 'PM-3',
          key: 'PMK-3',
          tokenId: alexToken,
          businessId: 'biz-northstar',
        ),
        rejectsWith('OFFER_REDEMPTION_LIMIT_REACHED'),
      );
    });

    test('the limit is per offer, not per member', () async {
      final repo = MockAppRepository();
      await partnerMode(repo);
      await repo.updateOffer('offer-kanso-plus', {
        'maxRedemptionsPerMember': 1,
      });
      await repo.updateOffer('offer-north-plus', {
        'maxRedemptionsPerMember': 1,
      });
      await redeem(
        repo,
        offerId: 'offer-kanso-plus',
        reference: 'PO-1',
        key: 'POK-1',
      );
      // A different offer keeps its own allowance for the same member.
      await redeem(
        repo,
        offerId: 'offer-north-plus',
        reference: 'PO-2',
        key: 'POK-2',
        businessId: 'biz-northstar',
      );
      expect(succeededRows(repo), 2);
      await expectLater(
        redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: 'PO-3',
          key: 'POK-3',
        ),
        rejectsWith('OFFER_REDEMPTION_LIMIT_REACHED'),
      );
    });

    test(
      'a reference is unique within business, member and offer only',
      () async {
        final repo = MockAppRepository();
        await partnerMode(repo);
        await redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: 'SCOPE-1',
          key: 'SK-1',
        );
        // Same reference, different business and offer: a different redemption.
        await redeem(
          repo,
          offerId: 'offer-north-plus',
          reference: 'SCOPE-1',
          key: 'SK-2',
          businessId: 'biz-northstar',
        );
        expect(succeededRows(repo), 2);
        // Same reference, same business/member/offer, different key: rejected.
        await expectLater(
          redeem(
            repo,
            offerId: 'offer-kanso-plus',
            reference: 'SCOPE-1',
            key: 'SK-3',
          ),
          rejectsWith('REFERENCE_ALREADY_REDEEMED'),
        );
        expect(succeededRows(repo), 2);
      },
    );

    test(
      'an identical retry with the same key replays without a second row',
      () async {
        final repo = MockAppRepository();
        await partnerMode(repo);
        await redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: 'RP-1',
          key: 'RK-1',
        );
        final again = await redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: 'RP-1',
          key: 'RK-1',
        );
        expect(again, 'RP-1');
        expect(succeededRows(repo), 1);
      },
    );

    test(
      'an offer from another business is rejected without consuming anything',
      () async {
        final repo = MockAppRepository();
        await partnerMode(repo);
        await expectLater(
          redeem(
            repo,
            offerId: 'offer-north-plus',
            reference: 'B-1',
            key: 'BK-1',
          ),
          throwsA(isA<StateError>()),
        );
        expect(repo.snapshot.benefitRedemptions, isEmpty);
        // The reference is still usable for a legitimate redemption.
        await redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: 'B-1',
          key: 'BK-2',
        );
        expect(succeededRows(repo), 1);
      },
    );

    test('a limit of zero blocks every redemption for that offer', () async {
      final repo = MockAppRepository();
      await partnerMode(repo);
      await repo.updateOffer('offer-kanso-plus', {
        'maxRedemptionsPerMember': 0,
      });
      await expectLater(
        redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: 'Z-1',
          key: 'ZK-1',
        ),
        rejectsWith('OFFER_REDEMPTION_LIMIT_REACHED'),
      );
      expect(repo.snapshot.benefitRedemptions, isEmpty);
    });

    test('an invalid limit is rejected at configuration time', () async {
      final repo = MockAppRepository();
      await expectLater(
        repo.updateOffer('offer-kanso-plus', {'maxRedemptionsPerMember': -1}),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        repo.updateOffer('offer-kanso-plus', {
          'maxRedemptionsPerMember': 'many',
        }),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('a member cannot redeem an offer aimed at another tier', () async {
      final repo = MockAppRepository();
      await partnerMode(repo);
      // Alex is tier-core; the Kanso offer targets tier-plus.
      await expectLater(
        redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: 'TIER-1',
          key: 'TK-1',
          tokenId: alexToken,
        ),
        rejectsWith('OFFER_TIER_NOT_ELIGIBLE'),
      );
      expect(repo.snapshot.benefitRedemptions, isEmpty);

      // A tier rejection is a business rule: the claim is retained, not deleted,
      // and it holds no completed result.
      final claim = repo.snapshot.idempotencyKeys.values.firstWhere(
        (r) => r.fingerprint.contains('TIER-1'),
      );
      expect(claim.status, IdempotencyStatus.CLAIMED);
      expect(claim.lastFailure, 'REJECTED');
      expect(claim.completedAt, isNull);
    });

    test('an eligible tier member can redeem the same offer', () async {
      final repo = MockAppRepository();
      await partnerMode(repo);
      // Maya is tier-plus, matching the offer.
      await redeem(
        repo,
        offerId: 'offer-kanso-plus',
        reference: 'TIER-2',
        key: 'TK-2',
      );
      expect(succeededRows(repo), 1);
    });

    test('the per-member allowance counts only rows in (businessId, memberId, offerId)', () async {
      final repo = MockAppRepository();
      await partnerMode(repo);
      // A successful row for the same member and offer at another business
      // must not consume Kanso's allowance. (Direct state setup mirrors the
      // existing membership-validity test: the scope predicate is the unit
      // under test, not the cross-business offer lookup.)
      repo.snapshot.benefitRedemptions.add(
        BenefitRedemption(
          id: 'redemption-foreign',
          businessId: 'biz-northstar',
          memberId: 'mem-maya',
          offerId: 'offer-kanso-plus',
          reference: 'FOREIGN-1',
          idempotencyKey: 'foreign-key',
          outcome: RedemptionOutcome.SUCCEEDED,
          createdAt: '2026-01-01T00:00:00Z',
        ),
      );
      await repo.updateOffer('offer-kanso-plus', {
        'maxRedemptionsPerMember': 1,
      });
      await redeem(
        repo,
        offerId: 'offer-kanso-plus',
        reference: 'BIZ-1',
        key: 'BIZK-1',
      );
      expect(succeededRows(repo), 2);
      // Kanso's single allowance is now consumed by the local row only.
      await expectLater(
        redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: 'BIZ-2',
          key: 'BIZK-2',
        ),
        rejectsWith('OFFER_REDEMPTION_LIMIT_REACHED'),
      );
      expect(succeededRows(repo), 2);
    });

    test(
      'maxRedemptionsPerMember null is an uncapped Gate 1 policy configuration',
      () async {
        // Gate 1 policy note: `null` means no per-member cap is configured in
        // this prototype's policy model. It is NOT an unconditional production
        // authorization. Gate 2 must implement durable atomic checks plus the
        // appropriate audit and abuse controls, and production policy must
        // independently decide whether uncapped offers are permissible at all.
        final repo = MockAppRepository();
        await partnerMode(repo);
        expect(
          repo.snapshot.memberOffers
              .firstWhere((o) => o.id == 'offer-kanso-plus')
              .maxRedemptionsPerMember,
          isNull,
        );
        for (var index = 1; index <= 3; index++) {
          await redeem(
            repo,
            offerId: 'offer-kanso-plus',
            reference: 'UNCAPPED-$index',
            key: 'UNCAPPEDK-$index',
          );
        }
        expect(succeededRows(repo), 3);
      },
    );

    test('same business and offer with the same reference are independent per member', () async {
      final repo = MockAppRepository();
      await partnerMode(repo);
      // Alex is tier-core; promote only his active membership to Plus so the
      // Kanso Plus offer is genuinely eligible for both members.
      promoteMembershipTier(repo, 'mem-alex', 'tier-plus');
      await redeem(
        repo,
        offerId: 'offer-kanso-plus',
        reference: 'MEM-SCOPE-1',
        key: 'MSK-1',
      );
      await redeem(
        repo,
        offerId: 'offer-kanso-plus',
        reference: 'MEM-SCOPE-1',
        key: 'MSK-2',
        tokenId: alexToken,
      );
      expect(succeededRows(repo), 2);
      expect(
        repo.snapshot.benefitRedemptions.map((r) => r.reference),
        everyElement('MEM-SCOPE-1'),
      );
      // The original member's scope still reserves that reference.
      await expectLater(
        redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: 'MEM-SCOPE-1',
          key: 'MSK-3',
        ),
        rejectsWith('REFERENCE_ALREADY_REDEEMED'),
      );
      expect(succeededRows(repo), 2);
    });

    test('a tier rejection retains the claim for an identical retry after eligibility changes', () async {
      final repo = MockAppRepository();
      await partnerMode(repo);
      const reference = 'TIER-RETRY-REF';
      const key = 'TIER-RETRY-KEY';
      // Alex is tier-core; the Kanso offer targets tier-plus.
      await expectLater(
        redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: reference,
          key: key,
          tokenId: alexToken,
        ),
        rejectsWith('OFFER_TIER_NOT_ELIGIBLE'),
      );
      expect(succeededRows(repo), 0);
      final claim = repo.snapshot.idempotencyKeys.values.firstWhere(
        (r) => r.namespace.contains(key),
      );
      final originalFingerprint = claim.fingerprint;
      expect(claim.status, IdempotencyStatus.CLAIMED);
      expect(claim.lastFailure, 'REJECTED');
      expect(claim.attempts, 1);
      expect(claim.completedAt, isNull);

      // Eligibility change: the active membership moves from Core to Plus.
      promoteMembershipTier(repo, 'mem-alex', 'tier-plus');
      final retried = await redeem(
        repo,
        offerId: 'offer-kanso-plus',
        reference: reference,
        key: key,
        tokenId: alexToken,
      );
      expect(retried, reference);
      expect(succeededRows(repo), 1);
      expect(repo.snapshot.benefitRedemptions.single.reference, reference);
      expect(claim.status, IdempotencyStatus.COMPLETED);
      expect(claim.fingerprint, originalFingerprint);
      expect(claim.attempts, 2);
      expect(claim.lastFailure, isNull);
      // A third identical call replays the completed result.
      expect(
        await redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: reference,
          key: key,
          tokenId: alexToken,
        ),
        reference,
      );
      expect(succeededRows(repo), 1);
    });

    test(
      'a nonblank redemption reference is stored and fingerprinted verbatim',
      () async {
        final repo = MockAppRepository();
        await partnerMode(repo);
        const reference = '  RECEIPT  42  ';
        final returned = await redeem(
          repo,
          offerId: 'offer-kanso-plus',
          reference: reference,
          key: 'REF-VERBATIM',
        );
        expect(returned, reference);
        expect(repo.snapshot.benefitRedemptions.single.reference, reference);
        final claim = repo.snapshot.idempotencyKeys.values.firstWhere(
          (r) => r.namespace.contains('REF-VERBATIM'),
        );
        expect(claim.fingerprint, contains(reference));
        // Whitespace-only references are still rejected without a claim.
        await expectLater(
          redeem(
            repo,
            offerId: 'offer-kanso-plus',
            reference: '   \t ',
            key: 'REF-BLANK',
          ),
          throwsA(isA<ArgumentError>()),
        );
        expect(
          repo.snapshot.idempotencyKeys.values.any(
            (r) => r.namespace.contains('REF-BLANK'),
          ),
          isFalse,
        );
        expect(succeededRows(repo), 1);
      },
    );
  });

  group('R-05 typed logging and closed allowlists', () {
    test('unknown currency codes are rejected by the logger', () {
      expect(() => LogFields().currency('ZZZ'), throwsA(isA<ArgumentError>()));
      expect(() => LogFields().currency(null), throwsA(isA<ArgumentError>()));
      expect(
        LogFields().currency(CurrencyCode.vnd).build()[LogField.currencyCode],
        'VND',
      );
    });

    test('values outside a closed allowlist are rejected', () {
      expect(
        () => LogFields().status('MADE_UP'),
        throwsA(isA<ArgumentError>()),
      );
      expect(() => LogFields().mode('MODE_3'), throwsA(isA<ArgumentError>()));
      expect(
        () => LogFields().operation('FREE TEXT'),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => LogFields().outcome('sort of worked'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('identifiers cannot be smuggled through a log field', () {
      for (final value in [
        'alex.morgan@example.demo',
        '+841234567890',
        'VC-000128',
        'vq_7f3a91c2d84e6b05e91a',
        '4111111111111111',
      ]) {
        expect(
          () => LogFields().business(value),
          throwsA(isA<ArgumentError>()),
          reason: 'businessId must stay an opaque slug',
        );
      }
    });

    test('a rejection is logged without free-form exception text', () async {
      final repo = MockAppRepository();
      await expectLater(
        checkout(repo, key: 'r05-fail', businessId: 'biz-harbor'),
        throwsA(isA<StateError>()),
      );
      RedactedLogger.info(
        DemoLogEvent.clientActionRejected,
        LogFields().operation('DEMO_CAPTURE').outcome('REJECTED'),
      );
      final rendered = RedactedLogger.renderedEntries();
      expect(rendered, contains('clientActionRejected'));
      expect(rendered, isNot(contains('Only approved partner')));
      expect(rendered, isNot(contains('StateError')));
      expect(rendered, isNot(contains('biz-harbor')));
    });

    test('capture logging records only allowlisted fields', () async {
      final repo = MockAppRepository();
      await checkout(repo, key: 'r05-log');
      final record = RedactedLogger.entries.last;
      expect(record.event, DemoLogEvent.transactionCaptured);
      expect(
        record.fields.keys,
        everyElement(isIn(LogField.values.map((f) => f.name))),
      );
      expect(record.fields['currencyCode'], 'VND');
      expect(record.fields['businessId'], 'biz-kanso');
      expect(record.fields, isNot(contains('memberId')));
    });
  });
}
