import 'package:flutter_test/flutter_test.dart';

import 'package:void_connect/domain/entities/entities.dart';
import 'package:void_connect/domain/entities/intents.dart';
import 'package:void_connect/repositories/interfaces/app_repository.dart';
import 'package:void_connect/repositories/mock/mock_repository.dart';
import 'package:void_connect/repositories/mock/seed.dart';

/// Evidence for item-ID canonicalization in the R-03 fingerprint: three
/// logically identical baskets, differing only in submitted line order, must
/// produce identical financial results and per-item snapshots. Each run uses a
/// fresh equivalent repository and a distinct idempotency key, so a completed
/// result cannot be replayed from another permutation.
void main() {
  const fixtureItemId = 'item-kanso-small';
  const latteId = 'item-kanso-latte';
  const pourId = 'item-kanso-pour';
  const quantities = <String, int>{latteId: 1, pourId: 1, fixtureItemId: 2};

  AppState freshFixtureState() {
    final state = createSeedState();
    // One extra Kanso item with no configured category rate exercises the
    // GLOBAL_DEFAULT branch alongside the two cc-beverages CATEGORY_RATE lines.
    state.catalogItems.add(
      CatalogItem(
        id: fixtureItemId,
        businessId: 'biz-kanso',
        commissionCategoryId: 'cc-unconfigured',
        itemKind: 'PRODUCT',
        name: 'Small add-on (order-parity fixture)',
        priceMinor: '10001',
        description: 'Non-divisible VND minor units for floor-rounding parity.',
      ),
    );
    return state;
  }

  CatalogLineIntent line(String id) =>
      CatalogLineIntent(catalogItemId: id, quantity: quantities[id]!);

  Future<_CheckoutRun> checkout(List<String> submitted, String key) async {
    final repo = MockAppRepository(initialState: freshFixtureState());
    final result = await repo.submitCatalogCheckout(
      CatalogCheckoutIntent(
        idempotencyKey: key,
        businessId: 'biz-kanso',
        memberId: 'mem-maya',
        offerId: 'offer-kanso-plus',
        lines: [for (final id in submitted) line(id)],
      ),
    );
    return _CheckoutRun(repo, result, submitted);
  }

  List<String> presentedOrderItems(_CheckoutRun run) => run
      .repo
      .snapshot
      .orderItems
      .where((item) => item.orderId == run.result.order!.id)
      .map((item) => item.catalogItemId!)
      .toList();

  Map<String, Object?> orderLevel(_CheckoutRun run) {
    final order = run.result.order!;
    final payment = run.result.payment!;
    final assessment = run.result.assessment!;
    final allocations =
        run.repo.snapshot.paymentAllocations
            .where((a) => a.paymentId == payment.id)
            .map(
              (a) => <String, Object?>{
                'beneficiaryType': a.beneficiaryType,
                'expectedAmountMinor': a.expectedAmountMinor,
                'actualAmountMinor': a.actualAmountMinor,
                'allocationStatus': a.allocationStatus,
                'currencyCode': a.currencyCode,
              },
            )
            .toList()
          ..sort(
            (a, b) => (a['beneficiaryType'] as String).compareTo(
              b['beneficiaryType'] as String,
            ),
          );
    final journals = run.repo.snapshot.ledgerJournals
        .where((j) => j.orderId == order.id)
        .map(
          (j) => <String, Object?>{
            'mark': j.mark,
            'memo': j.memo,
            'postings': [
              for (final p in j.postings)
                <String, Object?>{
                  'account': p.account,
                  'side': p.side,
                  'amountMinor': p.amountMinor,
                  'currencyCode': p.currencyCode,
                },
            ],
          },
        )
        .toList();
    return <String, Object?>{
      'order.currencyCode': order.currencyCode,
      'order.subtotalMinor': order.subtotalMinor,
      'order.memberDiscountMinor': order.memberDiscountMinor,
      'order.commissionBaseMinor': order.commissionBaseMinor,
      'order.customerPayableMinor': order.customerPayableMinor,
      'payment.amountMinor': payment.amountMinor,
      'payment.providerFeeMinor': payment.providerFeeMinor,
      'payment.providerFeeBearer': payment.providerFeeBearer,
      'payment.verificationLevel': payment.verificationLevel,
      'payment.captureSource': payment.captureSource.name,
      'payment.currencyCode': payment.currencyCode,
      'payment.originalRefundableMinor': payment.originalRefundableMinor,
      'payment.cumulativeRefundedMinor': payment.cumulativeRefundedMinor,
      'payment.remainingRefundableMinor': payment.remainingRefundableMinor,
      'assessment.commissionBaseMinor': assessment.commissionBaseMinor,
      'assessment.commissionMinor': assessment.commissionMinor,
      'assessment.merchantNetMinor': assessment.merchantNetMinor,
      'assessment.currencyCode': assessment.currencyCode,
      'allocations': allocations,
      'journals': journals,
    };
  }

  Map<String, Map<String, Object?>> perItem(_CheckoutRun run) {
    final order = run.result.order!;
    final assessment = run.result.assessment!;
    final items = run.repo.snapshot.orderItems
        .where((item) => item.orderId == order.id)
        .toList();
    final itemById = <String, OrderItem>{
      for (final item in items) item.id: item,
    };
    final lines = run.repo.snapshot.commissionAssessmentLines
        .where((line) => line.assessmentId == assessment.id)
        .toList();
    final normalized = <String, Map<String, Object?>>{};
    for (final line in lines) {
      final item = itemById[line.orderItemId];
      if (item == null) {
        throw StateError(
          'Assessment line ${line.id} has no persisted order item',
        );
      }
      final id = item.catalogItemId!;
      if (normalized.containsKey(id)) {
        throw StateError('Duplicate catalog item in snapshot: $id');
      }
      normalized[id] = <String, Object?>{
        'catalogItemId': id,
        'quantity': item.quantity,
        'unitPriceMinor': item.unitPriceMinor,
        'grossLineAmountMinor': item.lineSubtotalMinor,
        'allocatedDiscountMinor': item.lineDiscountMinor,
        'commissionableBaseMinor': item.lineCommissionBaseMinor,
        'orderItemCurrencyCode': item.currencyCode,
        'commissionCategoryIdSnapshot': line.commissionCategoryIdSnapshot,
        'rateBpsSnapshot': line.rateBpsSnapshot,
        'rateSource': line.rateSource,
        'assessmentCommissionBaseMinor': line.commissionBaseMinor,
        'commissionMinor': line.commissionMinor,
        'merchantAllocationMinor': line.merchantNetMinor,
        'originalCommissionBaseMinor': line.originalCommissionBaseMinor,
        'originalCommissionMinor': line.originalCommissionMinor,
        'assessmentCurrencyCode': line.currencyCode,
      };
    }
    return normalized;
  }

  test('catalog line order is financially immaterial and presentation-stable', () async {
    const permutations = <(String, List<String>)>[
      ('order-parity-submitted', <String>[latteId, pourId, fixtureItemId]),
      ('order-parity-reversed', <String>[fixtureItemId, pourId, latteId]),
      ('order-parity-mixed', <String>[pourId, fixtureItemId, latteId]),
    ];

    final runs = <_CheckoutRun>[];
    for (final (key, submitted) in permutations) {
      final run = await checkout(submitted, key);
      expect(
        run.result.reused,
        isFalse,
        reason: 'a distinct key must recalculate',
      );
      expect(run.result.order, isNotNull);
      expect(run.result.payment, isNotNull);
      expect(run.result.assessment, isNotNull);
      expect(
        run.repo.snapshot.idempotencyKeys.keys.any((k) => k.contains(key)),
        isTrue,
      );
      // Presentation contract: persisted quote lines and order items keep the
      // caller's submitted sequence; normalization applies only to the fingerprint.
      expect(
        run.result.order!.quoteLines.map((l) => l.catalogItemId).toList(),
        submitted,
      );
      expect(presentedOrderItems(run), submitted);
      runs.add(run);
    }

    // Distinct keys and fresh equivalent state: each run recalculated. IDs are
    // deterministic from identical seed state, so they match across repos.
    for (final run in runs) {
      expect(run.repo.snapshot.idempotencyKeys.length, 6);
    }
    expect(runs.map((r) => r.result.order!.id).toSet(), hasLength(1));
    expect(runs.map((r) => r.result.payment!.id).toSet(), hasLength(1));
    expect(runs.map((r) => r.result.assessment!.id).toSet(), hasLength(1));

    final baselineOrder = orderLevel(runs.first);
    for (final run in runs.skip(1)) {
      expect(orderLevel(run), equals(baselineOrder));
    }

    final baselineItems = perItem(runs.first);
    expect(baselineItems.keys.toSet(), <String>{
      latteId,
      pourId,
      fixtureItemId,
    });
    for (final run in runs.skip(1)) {
      expect(perItem(run), equals(baselineItems));
    }

    // Exact VND integer-minor-unit expectations, including per-line floors.
    expect(baselineOrder['order.currencyCode'], 'VND');
    expect(baselineOrder['order.subtotalMinor'], '205002');
    expect(baselineOrder['order.memberDiscountMinor'], '20500');
    expect(baselineOrder['order.commissionBaseMinor'], '184502');
    expect(baselineOrder['order.customerPayableMinor'], '184502');
    expect(baselineOrder['payment.amountMinor'], '184502');
    expect(baselineOrder['payment.providerFeeMinor'], '0');
    expect(baselineOrder['assessment.commissionMinor'], '21780');
    expect(baselineOrder['assessment.merchantNetMinor'], '162722');

    expect(
      baselineItems[latteId],
      equals(<String, Object?>{
        'catalogItemId': latteId,
        'quantity': '1',
        'unitPriceMinor': '65000',
        'grossLineAmountMinor': '65000',
        'allocatedDiscountMinor': '6500',
        'commissionableBaseMinor': '58500',
        'orderItemCurrencyCode': 'VND',
        'commissionCategoryIdSnapshot': 'cc-beverages',
        'rateBpsSnapshot': '1200',
        'rateSource': 'CATEGORY_RATE',
        'assessmentCommissionBaseMinor': '58500',
        'commissionMinor': '7020',
        'merchantAllocationMinor': '51480',
        'originalCommissionBaseMinor': '58500',
        'originalCommissionMinor': '7020',
        'assessmentCurrencyCode': 'VND',
      }),
    );
    expect(
      baselineItems[pourId],
      equals(<String, Object?>{
        'catalogItemId': pourId,
        'quantity': '1',
        'unitPriceMinor': '120000',
        'grossLineAmountMinor': '120000',
        'allocatedDiscountMinor': '12000',
        'commissionableBaseMinor': '108000',
        'orderItemCurrencyCode': 'VND',
        'commissionCategoryIdSnapshot': 'cc-beverages',
        'rateBpsSnapshot': '1200',
        'rateSource': 'CATEGORY_RATE',
        'assessmentCommissionBaseMinor': '108000',
        'commissionMinor': '12960',
        'merchantAllocationMinor': '95040',
        'originalCommissionBaseMinor': '108000',
        'originalCommissionMinor': '12960',
        'assessmentCurrencyCode': 'VND',
      }),
    );
    expect(
      baselineItems[fixtureItemId],
      equals(<String, Object?>{
        'catalogItemId': fixtureItemId,
        'quantity': '2',
        'unitPriceMinor': '10001',
        'grossLineAmountMinor': '20002',
        'allocatedDiscountMinor': '2000',
        'commissionableBaseMinor': '18002',
        'orderItemCurrencyCode': 'VND',
        'commissionCategoryIdSnapshot': 'cc-unconfigured',
        'rateBpsSnapshot': '1000',
        'rateSource': 'GLOBAL_DEFAULT',
        'assessmentCommissionBaseMinor': '18002',
        'commissionMinor': '1800',
        'merchantAllocationMinor': '16202',
        'originalCommissionBaseMinor': '18002',
        'originalCommissionMinor': '1800',
        'assessmentCurrencyCode': 'VND',
      }),
    );
  });
}

class _CheckoutRun {
  const _CheckoutRun(this.repo, this.result, this.submitted);

  final MockAppRepository repo;
  final TransactionResult result;
  final List<String> submitted;
}
