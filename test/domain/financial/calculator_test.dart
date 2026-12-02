import 'package:flutter_test/flutter_test.dart';

import 'package:void_connect/domain/commission/commission.dart';
import 'package:void_connect/domain/currency/currency.dart';
import 'package:void_connect/domain/entities/entities.dart';
import 'package:void_connect/domain/enums/enums.dart';
import 'package:void_connect/domain/financial_engine/refund.dart';
import 'package:void_connect/domain/validation/rate.dart';

/// Reference: tests/calculator.test.js (13 tests). Names mirror the JS test
/// names so the traceability table in README.md maps one-to-one.
void main() {
  test('100000 at 10% → 10000 commission / 90000 merchant', () {
    final result = calculateCommission('100000', '1000');
    expect(result.commissionMinor, '10000');
    expect(result.merchantNetMinor, '90000');
    expect(
      toMinor(result.commissionMinor) + toMinor(result.merchantNetMinor),
      BigInt.from(100000),
    );
  });

  test('33333 at 10% → 3333 commission / 30000 merchant', () {
    final result = calculateCommission('33333', '1000');
    expect(result.commissionMinor, '3333');
    expect(result.merchantNetMinor, '30000');
  });

  test('99999 at 10% → 9999 commission / 90000 merchant', () {
    final result = calculateCommission('99999', '1000');
    expect(result.commissionMinor, '9999');
    expect(result.merchantNetMinor, '90000');
  });

  test('125500 at 10% → 12550 commission / 112950 merchant', () {
    final result = calculateCommission('125500', '1000');
    expect(result.commissionMinor, '12550');
    expect(result.merchantNetMinor, '112950');
  });

  test('values above Number.MAX_SAFE_INTEGER stay exact BigInt strings', () {
    const huge = '900719925474099300';
    expect(toMinor(huge) > BigInt.from(9007199254740991), isTrue);
    final result = calculateCommission(huge, '1000');
    expect(result.commissionMinor, '90071992547409930');
    expect(result.merchantNetMinor, '810647932926689370');

    final formatted = formatMoney(huge, CurrencyConfig.vnd);
    expect(formatted, '₫900,719,925,474,099,300');
    expect(formatted, isNot(contains('e')));
    expect(formatted, isNot(contains('+')));
    expect(
      formatMoney(result.merchantNetMinor, CurrencyConfig.vnd),
      '₫810,647,932,926,689,370',
    );
    expect(sumMinor([huge, '1']), '900719925474099301');
  });

  test(
    'rate precedence: partner override > category rate > global default',
    () {
      final override = resolveCommissionRate(
        partnerOverrideBps: '1500',
        categoryRateBps: '1200',
        globalDefaultBps: '1000',
      );
      expect(override.rateBps, '1500');
      expect(override.rateSource, RateSource.PARTNER_OVERRIDE.name);
      final category = resolveCommissionRate(
        partnerOverrideBps: null,
        categoryRateBps: '1200',
        globalDefaultBps: '1000',
      );
      expect(category.rateBps, '1200');
      expect(category.rateSource, RateSource.CATEGORY_RATE.name);
      final fallback = resolveCommissionRate(
        partnerOverrideBps: '',
        categoryRateBps: null,
        globalDefaultBps: globalDefaultRateBps,
      );
      expect(fallback.rateBps, '1000');
      expect(fallback.rateSource, RateSource.GLOBAL_DEFAULT.name);
    },
  );

  test('mixed-category cart aggregates per-line floored commissions', () {
    final quote = quoteCart([
      QuoteLineInput(
        id: 'l1',
        catalogItemId: 'item-a',
        itemNameSnapshot: 'A',
        quantity: '2',
        unitPriceMinor: '33333',
        lineDiscountMinor: '0',
        rateBps: '1000',
        rateSource: 'CATEGORY_RATE',
        commissionCategoryIdSnapshot: 'cc-a',
      ),
      QuoteLineInput(
        id: 'l2',
        catalogItemId: 'item-b',
        itemNameSnapshot: 'B',
        quantity: '1',
        unitPriceMinor: '100000',
        lineDiscountMinor: '5000',
        rateBps: '1500',
        rateSource: 'PARTNER_OVERRIDE',
        commissionCategoryIdSnapshot: 'cc-b',
      ),
    ]);
    expect(quote.subtotalMinor, '166666');
    expect(quote.memberDiscountMinor, '5000');
    expect(quote.commissionBaseMinor, '161666');
    expect(quote.customerPayableMinor, '161666');
    expect(quote.lines[0].lineCommissionMinor, '6666');
    expect(quote.lines[1].lineCommissionMinor, '14250');
    expect(quote.commissionMinor, '20916');
    expect(quote.merchantNetMinor, '140750');
    expect(
      toMinor(quote.commissionMinor) + toMinor(quote.merchantNetMinor),
      toMinor(quote.commissionBaseMinor),
    );

    final lines = quote.lines.asMap().entries.map(
      (entry) => buildAssessmentLine(
        id: 'line-${entry.key}',
        assessmentId: 'assessment-1',
        commissionBaseMinor: entry.value.lineCommissionBaseMinor,
        rateBpsSnapshot: entry.value.rateBpsSnapshot,
        rateSource: entry.value.rateSourceSnapshot,
        commissionCategoryIdSnapshot: entry.value.commissionCategoryIdSnapshot,
      ),
    );
    final aggregate = aggregateAssessment(lines);
    expect(aggregate['commissionMinor'], quote.commissionMinor);
    expect(aggregate['merchantNetMinor'], quote.merchantNetMinor);
  });

  test(
    'quickChargeEligible gates Quick Charge perks; product offers never leak',
    () {
      final businessOffer = <String, dynamic>{
        'id': 'offer-1',
        'businessId': 'biz-1',
        'catalogItemId': null,
        'tierId': 'tier-plus',
        'discountType': 'FIXED',
        'discountValueMinor': '50000',
        'quickChargeEligible': true,
      };
      final productOffer = <String, dynamic>{
        ...businessOffer,
        'id': 'offer-2',
        'catalogItemId': 'item-1',
      };
      expect(
        resolveOfferDiscount(
          offer: businessOffer,
          tierId: 'tier-plus',
          context: 'QUICK_CHARGE',
          quickChargePerkSelected: true,
          amountMinor: '500000',
        ),
        '50000',
      );
      expect(
        resolveOfferDiscount(
          offer: businessOffer,
          tierId: 'tier-plus',
          context: 'QUICK_CHARGE',
          quickChargePerkSelected: false,
          amountMinor: '500000',
        ),
        '0',
      );
      expect(
        resolveOfferDiscount(
          offer: productOffer,
          tierId: 'tier-plus',
          context: 'QUICK_CHARGE',
          quickChargePerkSelected: true,
          amountMinor: '500000',
        ),
        '0',
      );
      expect(
        resolveOfferDiscount(
          offer: businessOffer,
          tierId: 'tier-core',
          context: 'QUICK_CHARGE',
          quickChargePerkSelected: true,
          amountMinor: '500000',
        ),
        '0',
      );
      expect(
        resolveOfferDiscount(
          offer: productOffer,
          tierId: 'tier-plus',
          context: 'CART',
          catalogItemId: 'item-2',
          amountMinor: '500000',
        ),
        '0',
      );
      expect(
        resolveOfferDiscount(
          offer: productOffer,
          tierId: 'tier-plus',
          context: 'CART',
          catalogItemId: 'item-1',
          amountMinor: '500000',
        ),
        '50000',
      );
      expect(
        findApplicableOffer(
          offers: [productOffer, businessOffer],
          businessId: 'biz-1',
          tierId: 'tier-plus',
          catalogItemId: 'item-1',
        )?['id'],
        'offer-2',
      );
      expect(
        findApplicableOffer(
          offers: [productOffer, businessOffer],
          businessId: 'biz-1',
          tierId: 'tier-core',
        ),
        isNull,
      );
    },
  );

  test('Quick Charge uses resolved rate and optional eligible discount', () {
    final quote = quoteQuickCharge(
      amountMinor: '33333',
      discountMinor: '0',
      rateBps: '1000',
      rateSource: 'MERCHANT_CONFIRMED_DEMO',
    );
    expect(quote.commissionMinor, '3333');
    expect(quote.merchantNetMinor, '30000');
    expect(quote.customerPayableMinor, '33333');
  });

  test('multi-step partial refunds track cash and per-line base, absorbing final rounding remainder', () {
    final line = buildAssessmentLine(
      id: 'line-1',
      assessmentId: 'a1',
      commissionBaseMinor: '100000',
      rateBpsSnapshot: '3333',
      rateSource: RateSource.PARTNER_OVERRIDE.name,
    );
    expect(line['commissionMinor'], '33330');

    Map<String, dynamic> payment = {
      'originalRefundableMinor': '100000',
      'cumulativeRefundedMinor': '0',
      'remainingRefundableMinor': '100000',
    };

    RefundSelection selection(String cash) => RefundSelection(
      commissionAssessmentLineId: 'line-1',
      cashRefundMinor: cash,
      commissionableBaseRefundMinor: cash,
    );

    final step1 = planRefund(
      payment: payment,
      lines: [line],
      cashRefundMinor: '33333',
      lineSelections: [selection('33333')],
    );
    expect(step1.lineUpdates[0].incrementalCommissionReversedMinor, '11109');
    expect(step1.cash.newRemainingRefundableMinor, '66667');

    Map<String, dynamic> after1 = {...line};
    void applyUpdate(Map<String, dynamic> target, RefundLineUpdate u) {
      target['cumulativeRefundedCommissionBaseMinor'] =
          u.newCumulativeRefundedBaseMinor;
      target['remainingCommissionBaseRefundableMinor'] =
          u.newRemainingCommissionBaseRefundableMinor;
      target['cumulativeCommissionReversedMinor'] =
          u.newCumulativeCommissionReversedMinor;
      target['remainingCommissionMinor'] = u.newRemainingCommissionMinor;
    }

    applyUpdate(after1, step1.lineUpdates[0]);
    payment = {
      'originalRefundableMinor': step1.cash.originalRefundableMinor,
      'cumulativeRefundedMinor': step1.cash.newCumulativeRefundedMinor,
      'remainingRefundableMinor': step1.cash.newRemainingRefundableMinor,
    };

    final step2 = planRefund(
      payment: payment,
      lines: [after1],
      cashRefundMinor: '33333',
      lineSelections: [selection('33333')],
    );
    expect(step2.lineUpdates[0].incrementalCommissionReversedMinor, '11110');
    expect(step2.cash.newRemainingRefundableMinor, '33334');

    final after2 = <String, dynamic>{...after1};
    applyUpdate(after2, step2.lineUpdates[0]);
    payment = {
      'originalRefundableMinor': step1.cash.originalRefundableMinor,
      'cumulativeRefundedMinor': step2.cash.newCumulativeRefundedMinor,
      'remainingRefundableMinor': step2.cash.newRemainingRefundableMinor,
    };

    final step3 = planRefund(
      payment: payment,
      lines: [after2],
      cashRefundMinor: '33334',
      lineSelections: [selection('33334')],
    );
    expect(step3.lineUpdates[0].newCumulativeCommissionReversedMinor, '33330');
    expect(step3.lineUpdates[0].newRemainingCommissionBaseRefundableMinor, '0');
    expect(step3.lineUpdates[0].newRemainingCommissionMinor, '0');
    expect(step3.cash.newRemainingRefundableMinor, '0');
    expect(step3.cash.fullyRefunded, isTrue);
    final statusLine = <String, dynamic>{...after2};
    statusLine['cumulativeCommissionReversedMinor'] = '33330';
    statusLine['remainingCommissionBaseRefundableMinor'] = '0';
    expect(deriveCommissionStatus([statusLine]), 'REVERSED');
  });

  test('refund validation rejects invalid cash and per-line base amounts', () {
    final line = buildAssessmentLine(
      id: 'line-1',
      assessmentId: 'a1',
      commissionBaseMinor: '500000',
      rateBpsSnapshot: '1000',
    );
    final payment = <String, dynamic>{
      'originalRefundableMinor': '500000',
      'cumulativeRefundedMinor': '0',
      'remainingRefundableMinor': '500000',
    };
    RefundPlan run({required String cash, List<RefundSelection>? selections}) =>
        planRefund(
          payment: payment,
          lines: [line],
          cashRefundMinor: cash,
          lineSelections:
              selections ??
              [
                RefundSelection(
                  commissionAssessmentLineId: 'line-1',
                  cashRefundMinor: cash,
                  commissionableBaseRefundMinor: cash,
                ),
              ],
        );

    Matcher throwsMessage(String text) => throwsA(
      isA<RangeError>().having(
        (error) => error.toString(),
        'message',
        contains(text),
      ),
    );
    expect(() => run(cash: '0'), throwsMessage('greater than zero'));
    expect(() => run(cash: '-1'), throwsMessage('greater than zero'));
    expect(
      () => run(cash: '500001'),
      throwsMessage('exceeds remaining refundable'),
    );
    expect(
      () => run(
        cash: '100000',
        selections: [
          const RefundSelection(
            commissionAssessmentLineId: 'line-1',
            cashRefundMinor: '99999',
            commissionableBaseRefundMinor: '100000',
          ),
        ],
      ),
      throwsMessage('must reconcile'),
    );
    expect(
      () => run(
        cash: '100000',
        selections: [
          const RefundSelection(
            commissionAssessmentLineId: 'line-1',
            cashRefundMinor: '100000',
            commissionableBaseRefundMinor: '500001',
          ),
        ],
      ),
      throwsMessage('exceeds remaining refundable base'),
    );
  });

  test('refunds can target different assessment lines independently', () {
    final lines = [
      buildAssessmentLine(
        id: 'l1',
        assessmentId: 'a1',
        commissionBaseMinor: '200000',
        rateBpsSnapshot: '1000',
      ),
      buildAssessmentLine(
        id: 'l2',
        assessmentId: 'a1',
        commissionBaseMinor: '300000',
        rateBpsSnapshot: '1500',
      ),
    ];
    final plan = planRefund(
      payment: {
        'originalRefundableMinor': '500000',
        'cumulativeRefundedMinor': '0',
        'remainingRefundableMinor': '500000',
      },
      lines: lines,
      cashRefundMinor: '200000',
      lineSelections: const [
        RefundSelection(
          commissionAssessmentLineId: 'l1',
          cashRefundMinor: '100000',
          commissionableBaseRefundMinor: '100000',
        ),
        RefundSelection(
          commissionAssessmentLineId: 'l2',
          cashRefundMinor: '100000',
          commissionableBaseRefundMinor: '100000',
        ),
      ],
    );
    expect(plan.lineUpdates.length, 2);
    expect(plan.lineUpdates[0].incrementalCommissionReversedMinor, '10000');
    expect(plan.lineUpdates[1].incrementalCommissionReversedMinor, '15000');
    expect(plan.totalCommissionReversedMinor, '25000');
  });

  test('idempotency keys are unique per intent', () {
    final a = createIdempotencyKey('checkout');
    final b = createIdempotencyKey('quick-charge');
    expect(a, isNot(b));
    expect(a.startsWith('checkout-'), isTrue);
    expect(b.startsWith('quick-charge-'), isTrue);
  });
}
