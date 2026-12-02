import 'package:flutter_test/flutter_test.dart';

import 'package:void_connect/domain/accounting/fee_policy.dart';
import 'package:void_connect/domain/entities/intents.dart';
import 'package:void_connect/domain/enums/enums.dart';
import 'package:void_connect/repositories/interfaces/app_repository.dart';
import 'package:void_connect/repositories/mock/mock_repository.dart';
import 'package:void_connect/services/logging/redacted_logger.dart';
import 'package:void_connect/state/view_models/metrics.dart';

void main() {
  setUp(() => RedactedLogger.entries.clear());

  test('forged catalog price cannot influence authoritative capture', () async {
    final repo = MockAppRepository();
    // The intent has no price field. A caller cannot supply one even via a map
    // cast because the constructor type exposes references only.
    final result = await repo.submitCatalogCheckout(
      CatalogCheckoutIntent(
        idempotencyKey: 'forged-price',
        businessId: 'biz-kanso',
        memberId: 'mem-alex',
        lines: const [
          CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 1),
        ],
      ),
    );
    expect(result.payment!.amountMinor, '65000');
    expect(
      findById(
        repo.snapshot.orderItems,
        '${result.order!.id}-oi-0',
      )!.unitPriceMinor,
      '65000',
    );
  });

  test(
    'forged commission rate cannot influence authoritative snapshot',
    () async {
      final repo = MockAppRepository();
      final result = await repo.submitCatalogCheckout(
        CatalogCheckoutIntent(
          idempotencyKey: 'forged-rate',
          businessId: 'biz-kanso',
          memberId: 'mem-alex',
          lines: const [
            CatalogLineIntent(catalogItemId: 'item-kanso-latte', quantity: 1),
          ],
        ),
      );
      final line = repo.snapshot.commissionAssessmentLines.firstWhere(
        (l) => l.assessmentId == result.assessment!.id,
      );
      expect(
        line.rateBpsSnapshot,
        '1200',
        reason: 'cc-beverages category rate is authoritative for Kanso',
      );
      expect(result.assessment!.commissionMinor, '7800');
    },
  );

  test('provider fee bearer cannot be supplied by client intent', () async {
    final repo = MockAppRepository();
    await repo.setGlobalFeeBearerPolicy('PLATFORM');
    final result = await repo.submitMerchantAttestedSale(
      MerchantAttestedSaleIntent(
        idempotencyKey: 'forged-fee',
        businessId: 'biz-kanso',
        memberId: 'mem-alex',
        amountMinor: '100000',
        reference: 'fee policy test',
      ),
    );
    expect(
      findById(repo.snapshot.payments, result.payment!.id)!.providerFeeBearer,
      'PLATFORM',
    );
    expect(
      findById(repo.snapshot.payments, result.payment!.id)!.providerFeeMinor,
      '0',
      reason: 'estimated fee is never presented as settled provider data',
    );
  });

  test(
    'same idempotency key with identical intent returns original outcome',
    () async {
      final repo = MockAppRepository();
      final intent = MerchantAttestedSaleIntent(
        idempotencyKey: 'idem-same',
        businessId: 'biz-kanso',
        memberId: 'mem-alex',
        amountMinor: '100000',
        reference: 'same intent',
      );
      final first = await repo.submitMerchantAttestedSale(intent);
      final second = await repo.submitMerchantAttestedSale(intent);
      expect(second.reused, isTrue);
      expect(second.order!.id, first.order!.id);
      expect(second.payment!.id, first.payment!.id);
      expect(repo.snapshot.orders.length, 6);
    },
  );

  test('same idempotency key with different intent is rejected', () async {
    final repo = MockAppRepository();
    await repo.submitMerchantAttestedSale(
      MerchantAttestedSaleIntent(
        idempotencyKey: 'idem-conflict',
        businessId: 'biz-kanso',
        memberId: 'mem-alex',
        amountMinor: '100000',
        reference: 'first intent',
      ),
    );
    await expectLater(
      repo.submitMerchantAttestedSale(
        MerchantAttestedSaleIntent(
          idempotencyKey: 'idem-conflict',
          businessId: 'biz-kanso',
          memberId: 'mem-alex',
          amountMinor: '200000',
          reference: 'different intent',
        ),
      ),
      throwsA(
        predicate<Object?>(
          (e) => e.toString().contains('IDEMPOTENCY_CONFLICT'),
        ),
      ),
    );
  });

  test('idempotency namespaces isolate business and operation, not actor', () async {
    final repo = MockAppRepository();
    final ordersBefore = repo.snapshot.orders.length;
    Future<TransactionResult> sell(String businessId, String memberId) =>
        repo.submitMerchantAttestedSale(
          MerchantAttestedSaleIntent(
            idempotencyKey: 'shared-key',
            businessId: businessId,
            memberId: memberId,
            amountMinor: '100000',
            reference: 'shared reference',
          ),
        );

    final alexKanso = await sell('biz-kanso', 'mem-alex');
    // Same key, different business: a different namespace, so an independent
    // sale. One business can never pre-claim another business's key.
    final alexNorthstar = await sell('biz-northstar', 'mem-alex');
    expect(alexKanso.order!.id, isNot(alexNorthstar.order!.id));
    expect(repo.snapshot.orders.length, ordersBefore + 2);

    // Same key, same business, different member: the namespace is identical
    // because the actor is NOT part of it. The member lives in the fingerprint,
    // so this is a changed payload for the same attempt — a conflict.
    await expectLater(
      sell('biz-kanso', 'mem-maya'),
      throwsA(
        predicate<Object?>(
          (e) => e.toString().contains('IDEMPOTENCY_CONFLICT'),
        ),
      ),
    );
    expect(repo.snapshot.orders.length, ordersBefore + 2);

    // Within a single namespace the same key and payload still replays.
    final replay = await sell('biz-kanso', 'mem-alex');
    expect(replay.reused, isTrue);
    expect(replay.order!.id, alexKanso.order!.id);
    expect(repo.snapshot.orders.length, ordersBefore + 2);
  });

  test('unauthorized and duplicate settlement events are rejected', () async {
    final repo = MockAppRepository();
    final capture = await repo.simulateMode1Capture();
    final voidAllocation = repo.snapshot.paymentAllocations.firstWhere(
      (a) => a.paymentId == capture.paymentId && a.beneficiaryType == 'VOID',
    );

    await expectLater(
      repo.settleVoidAllocation(
        allocationId: voidAllocation.id,
        currencyCode: voidAllocation.currencyCode,
        eventId: 'early-void',
        evidenceRef: 'evidence',
        actualAmountMinor: voidAllocation.expectedAmountMinor,
      ),
      throwsA(isA<StateError>()),
    );
    await repo.simulateRoutingAcknowledgement(capture.paymentId);
    await repo.simulateVoidSettlement(capture.paymentId);
    await expectLater(
      repo.settleVoidAllocation(
        allocationId: voidAllocation.id,
        currencyCode: voidAllocation.currencyCode,
        eventId: 'settle-void-${voidAllocation.id}',
        evidenceRef: 'evidence',
        actualAmountMinor: voidAllocation.expectedAmountMinor,
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      repo.settleVoidAllocation(
        allocationId: voidAllocation.id,
        currencyCode: 'USD',
        eventId: 'wrong-currency',
        evidenceRef: 'evidence',
        actualAmountMinor: voidAllocation.expectedAmountMinor,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('structured logger rejects sensitive free-form input', () async {
    final sensitive = [
      'alice@example.demo',
      '+841234567890',
      'VC-000128',
      'vq_7f3a91c2d84e6b05e91a',
      'gho_supersecrettoken',
      '4111111111111111',
    ];
    for (final value in sensitive) {
      expect(
        () => RedactedLogger.info(
          DemoLogEvent.qrVerified,
          LogFields().reasonCode(value),
        ),
        throwsA(isA<ArgumentError>()),
      );
    }
    RedactedLogger.info(
      DemoLogEvent.qrVerified,
      LogFields().reasonCode('MEMBERSHIP_EXPIRED').currency('VND'),
    );
    final rendered = RedactedLogger.renderedEntries();
    for (final value in sensitive) {
      expect(rendered, isNot(contains(value)));
    }
    expect(RedactedLogger.entries.length, 1);
  });

  test('fee policy precedence is partner over global over unspecified', () {
    expect(
      resolveFeeBearerPolicy(
        partnerFeeBearerPolicy: 'MERCHANT',
        globalFeeBearerPolicy: 'PLATFORM',
      ),
      'MERCHANT',
    );
    expect(
      resolveFeeBearerPolicy(globalFeeBearerPolicy: 'PLATFORM'),
      'PLATFORM',
    );
    expect(resolveFeeBearerPolicy(), 'UNSPECIFIED');
    expect(
      () => resolveFeeBearerPolicy(globalFeeBearerPolicy: 'FORGED'),
      throwsA(isA<ArgumentError>()),
    );
  });

  test(
    'QR token expiration, revocation and regeneration are distinguished',
    () async {
      final repo = MockAppRepository();
      await repo.setActiveRole(DemoRole.partner);
      const token = 'vq_7f3a91c2d84e6b05e91a';
      final valid = await repo.verifyQrToken(
        tokenId: token,
        operatorBusinessId: 'biz-kanso',
      );
      expect(valid.identityVerified, isTrue);
      await repo.expireQrToken(token);
      final expired = await repo.verifyQrToken(
        tokenId: token,
        operatorBusinessId: 'biz-kanso',
      );
      expect(expired.tokenValid, isFalse);
      expect(expired.identityVerified, isFalse);
      final regenerated = await repo.regenerateQrToken('card-alex');
      final fresh = await repo.verifyQrToken(
        tokenId: regenerated.tokenId,
        operatorBusinessId: 'biz-kanso',
      );
      expect(fresh.tokenValid, isTrue);
      await repo.revokeCard('card-alex');
      final revoked = await repo.verifyQrToken(
        tokenId: regenerated.tokenId,
        operatorBusinessId: 'biz-kanso',
      );
      expect(revoked.tokenValid, isFalse);
    },
  );

  test('verification without partner business context is rejected', () async {
    final repo = MockAppRepository();
    await expectLater(
      repo.verifyQrToken(tokenId: 'vq_7f3a91c2d84e6b05e91a'),
      throwsA(isA<StateError>()),
    );
  });

  test('benefit redemption revalidates token state between verification and redemption', () async {
    final repo = MockAppRepository();
    await repo.setActiveRole(DemoRole.partner);
    await repo.expireQrToken('vq_7f3a91c2d84e6b05e91a');
    await expectLater(
      repo.redeemBenefit(
        tokenId: 'vq_7f3a91c2d84e6b05e91a',
        businessId: 'biz-kanso',
        offerId: 'offer-kanso-plus',
        redemptionReference: 'stale-verification',
        idempotencyKey: 'stale-verification-key',
      ),
      throwsA(isA<StateError>()),
    );
  });
}
