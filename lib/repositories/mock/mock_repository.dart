import '../../domain/accounting/fee_policy.dart';
import '../../domain/accounting/journal.dart';
import '../../domain/commission/commission.dart';
import '../../domain/currency/currency.dart';
import '../../domain/entities/entities.dart';
import '../../domain/entities/intents.dart';
import '../../domain/entitlements/entitlement.dart';
import '../../domain/enums/enums.dart';
import '../../domain/financial_engine/refund.dart';
import '../../domain/lifecycle/invoice_eligibility.dart';
import '../../domain/lifecycle/state_machine.dart';
import '../../domain/validation/rate.dart';
import '../../services/logging/redacted_logger.dart';
import '../interfaces/app_repository.dart';
import '../interfaces/lifecycle_intents.dart';
import 'seed.dart';

/// Deterministic in-memory mock. It is intentionally explicit that no database
/// transaction, row lock, RLS policy or concurrency guarantee exists here.
class MockAppRepository
    implements
        AppRepository,
        ProviderEventRepository,
        SystemSettlementRepository,
        DemoLifecycleSimulator {
  MockAppRepository({AppState? initialState})
    : _state = initialState ?? createSeedState();

  AppState _state;
  int _tokenSequence = 0;
  final Set<String> _processedRoutingEvents = <String>{};
  final Set<String> _processedSettlementEvents = <String>{};
  final List<Map<String, dynamic>> _operationalEvents =
      <Map<String, dynamic>>[];

  List<Map<String, dynamic>> get operationalEvents =>
      List.unmodifiable(_operationalEvents);

  @override
  AppState get snapshot => _state;

  String _nextId<T>(Iterable<T> collection, String prefix) {
    var max = 0;
    for (final item in collection) {
      final id = (item as dynamic).id as String;
      final match = RegExp(r'-(\d+)$').firstMatch(id);
      if (match != null) {
        final value = int.tryParse(match.group(1)!) ?? 0;
        if (value > max) max = value;
      }
    }
    return '$prefix-${max + 1}';
  }

  T? _byId<T>(Iterable<T> collection, String id) {
    for (final item in collection) {
      if ((item as dynamic).id == id) return item;
    }
    return null;
  }

  String _now() => DateTime.now().toUtc().toIso8601String();

  Map<String, dynamic> _paymentMap(Payment payment) => {
    'originalRefundableMinor': payment.originalRefundableMinor,
    'cumulativeRefundedMinor': payment.cumulativeRefundedMinor,
    'remainingRefundableMinor': payment.remainingRefundableMinor,
  };

  Map<String, dynamic> _lineMap(AssessmentLine line) => {
    'id': line.id,
    'assessmentId': line.assessmentId,
    'commissionBaseMinor': line.commissionBaseMinor,
    'commissionMinor': line.commissionMinor,
    'merchantNetMinor': line.merchantNetMinor,
    'cumulativeRefundedCommissionBaseMinor':
        line.cumulativeRefundedCommissionBaseMinor,
    'remainingCommissionBaseRefundableMinor':
        line.remainingCommissionBaseRefundableMinor,
    'cumulativeCommissionReversedMinor': line.cumulativeCommissionReversedMinor,
  };

  List<AssessmentLine> _lines(String assessmentId) => _state
      .commissionAssessmentLines
      .where((l) => l.assessmentId == assessmentId)
      .toList();

  Map<String, String> _summary(CommissionAssessment? assessment) {
    if (assessment == null) {
      return {
        'original': '0',
        'reversed': '0',
        'remaining': '0',
        'fullyReversed': 'true',
      };
    }
    final lines = _lines(assessment.id);
    if (lines.isEmpty) {
      final original = assessment.commissionMinor;
      return {
        'original': original,
        'reversed': '0',
        'remaining': original,
        'fullyReversed': (toMinor(original) == BigInt.zero).toString(),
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

  LedgerJournal _makeJournal(
    String orderId,
    String memo,
    String debitAccount,
    String debitAmount,
    List<JournalCredit> credits, {
    List<JournalCredit>? extraDebits,
    _MutationTxn? txn,
  }) {
    final built = buildBalancedJournal(
      BalancedJournal(
        orderId: orderId,
        memo: memo,
        debitAccount: debitAccount,
        debitAmountMinor: debitAmount,
        creditPostings: credits,
        extraDebits: extraDebits,
      ),
    );
    final journal = LedgerJournal(
      id: _nextId(_state.ledgerJournals, 'journal'),
      orderId: orderId,
      memo: built['memo'] as String,
      createdAt: _now(),
      mark: built['mark'] as String,
      postings: (built['postings'] as List<Map<String, dynamic>>)
          .map(
            (p) => JournalPosting(
              account: p['account'] as String,
              side: p['side'] as String,
              amountMinor: p['amountMinor'] as String,
              currencyCode: p['currencyCode'] as String,
            ),
          )
          .toList(),
    );
    if (txn == null) {
      _state.ledgerJournals.add(journal);
    } else {
      txn.add(_state.ledgerJournals, journal);
    }
    return journal;
  }

  @override
  Future<void> resetDemoData() async {
    _state = createSeedState();
    _processedRoutingEvents.clear();
    _processedSettlementEvents.clear();
    _operationalEvents.clear();
    _tokenSequence = 0;
  }

  @override
  Future<Member> onboardMember({
    required String name,
    String email = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('Member name is required');
    final memberNumber =
        'VC-${(128 + _state.members.length).toString().padLeft(6, '0')}';
    final member = Member(
      id: _nextId(_state.members, 'mem'),
      memberNumber: memberNumber,
      name: cleanName,
      email: email.trim(),
      tierId: 'tier-core',
      status: 'ACTIVE',
      joinedAt: _now(),
      note: 'Newly onboarded demo member — default Core tier, no assumed pricing.',
    );
    final membership = Membership(
      id: _nextId(_state.memberships, 'membership'),
      memberId: member.id,
      tierId: 'tier-core',
      status: 'ACTIVE',
      validFrom: _now().substring(0, 10),
      validUntil: '2027-12-31',
    );
    final card = MembershipCard(
      id: _nextId(_state.membershipCards, 'card'),
      memberId: member.id,
      cardNumber: '$memberNumber-4417',
      status: 'ACTIVE',
      issuedAt: _now(),
    );
    final token = _newQrToken(card.id);
    _state.members.add(member);
    _state.memberships.add(membership);
    _state.membershipCards.add(card);
    _state.qrTokens.add(token);
    return member;
  }

  QrToken _newQrToken(String cardId) {
    _tokenSequence += 1;
    final suffix = _tokenSequence.toString().padLeft(12, '0');
    return QrToken(
      id: _nextId(_state.qrTokens, 'qr'),
      tokenId: 'vq_$suffix',
      cardId: cardId,
      status: 'ACTIVE',
      issuedAt: _now(),
    );
  }

  @override
  Future<QrToken> regenerateQrToken(String cardId) async {
    final card = _byId(_state.membershipCards, cardId);
    if (card == null) throw ArgumentError('Card not found');
    if (card.status != 'ACTIVE') {
      throw StateError('Cannot regenerate a QR token for a revoked card');
    }
    final now = _now();
    for (final token in _state.qrTokens.where(
      (t) => t.cardId == cardId && t.status == 'ACTIVE',
    )) {
      token.status = 'REVOKED';
      token.revokedAt = now;
    }
    final token = _newQrToken(cardId);
    _state.qrTokens.add(token);
    return token;
  }

  @override
  Future<MembershipCard> revokeCard(String cardId) async {
    final card = _byId(_state.membershipCards, cardId);
    if (card == null) throw ArgumentError('Card not found');
    final now = _now();
    card.status = 'REVOKED';
    card.revokedAt = now;
    for (final token in _state.qrTokens.where(
      (t) => t.cardId == cardId && t.status == 'ACTIVE',
    )) {
      token.status = 'REVOKED';
      token.revokedAt = now;
    }
    return card;
  }

  @override
  Future<MembershipCard> reactivateCard(String cardId) async {
    final card = _byId(_state.membershipCards, cardId);
    if (card == null) throw ArgumentError('Card not found');
    card.status = 'ACTIVE';
    card.revokedAt = null;
    await regenerateQrToken(cardId);
    return card;
  }

  @override
  Future<void> setMemberStatus(String memberId, String status) async {
    final member = _byId(_state.members, memberId);
    if (member == null) throw ArgumentError('Member not found');
    member.status = status;
  }

  @override
  Future<void> setMembershipStatus(String membershipId, String status) async {
    final membership = _byId(_state.memberships, membershipId);
    if (membership == null) throw ArgumentError('Membership not found');
    membership.status = status;
  }

  /// QR verification identifies a member only inside an active, approved
  /// partner business context. It never consumes a benefit.
  @override
  Future<QrVerificationResult> verifyQrToken({
    required String tokenId,
    String? operatorBusinessId,
  }) async {
    final businessId = operatorBusinessId ?? _state.activeBusinessId;
    final business = _byId(_state.businesses, businessId);
    if (_state.activeRole != DemoRole.partner ||
        business == null ||
        business.status != 'APPROVED') {
      throw StateError('Active approved partner business context required');
    }
    final token = _state.qrTokens.cast<QrToken?>().firstWhere(
      (t) => t?.tokenId == tokenId,
      orElse: () => null,
    );
    if (token == null) {
      return const QrVerificationResult(
        tokenValid: false,
        identityVerified: false,
        memberId: '',
        memberNumber: '',
        memberName: '',
        membershipStatus: '',
        cardStatus: '',
        offersEligible: false,
        reasons: ['QR token not found'],
      );
    }
    final expired =
        token.expiresAt != null && _now().compareTo(token.expiresAt!) >= 0;
    final tokenValid = token.status == 'ACTIVE' && !expired;
    final card = _byId(_state.membershipCards, token.cardId);
    final memberId = card?.memberId ?? '';
    final member = _byId(_state.members, memberId);
    final entitlement = verificationSnapshot(
      _state,
      memberId,
      now: DateTime.utc(
        DateTime.now().year,
        DateTime.now().month,
        DateTime.now().day,
      ),
    );
    RedactedLogger.info(
      DemoLogEvent.qrVerified,
      LogFields()
          .business(businessId)
          .outcome(tokenValid ? 'TOKEN_VALID' : 'TOKEN_INVALID'),
    );
    return QrVerificationResult(
      tokenValid: tokenValid,
      identityVerified: tokenValid && member != null,
      memberId: tokenValid ? memberId : '',
      memberNumber: tokenValid ? (member?.memberNumber ?? '') : '',
      memberName: tokenValid ? (member?.name ?? '') : '',
      membershipStatus: entitlement.membershipActive ? 'ACTIVE' : 'INACTIVE',
      cardStatus: entitlement.cardActive ? 'ACTIVE' : 'INACTIVE',
      offersEligible: tokenValid && entitlement.offersEligible,
      reasons: [
        if (!tokenValid) ...['QR token not active'],
        ...entitlement.reasons,
      ],
    );
  }

  /// Tier carried by the member's *active, in-date* membership — the same
  /// entitlement the QR verification just approved. Deliberately not
  /// `Member.tierId`: the membership is the authoritative entitlement record, and
  /// the denormalised member field could drift from it.
  String? _entitledTierId(String memberId) {
    for (final membership in _state.memberships) {
      if (membership.memberId == memberId &&
          membership.status == MembershipStatus.ACTIVE.name) {
        return membership.tierId;
      }
    }
    return null;
  }

  /// Member identity carried by a token, used only to fingerprint a redemption
  /// attempt. It is deliberately not an entitlement decision: token validity,
  /// membership status and offer eligibility are checked after the claim exists.
  String _tokenMemberIdForFingerprint(String tokenId) {
    final token = _state.qrTokens.cast<QrToken?>().firstWhere(
      (t) => t?.tokenId == tokenId,
      orElse: () => null,
    );
    if (token == null) return '';
    return _byId(_state.membershipCards, token.cardId)?.memberId ?? '';
  }

  /// Benefit redemption re-verifies the QR token and entitlement at the moment
  /// of redemption; a prior successful scan is never sufficient.
  ///
  /// Four independent rules apply:
  ///  * the offer must belong to the operating business;
  ///  * the offer's tier must match the member's entitled tier;
  ///  * a redemption reference may back at most one successful redemption within
  ///    `(businessId, memberId, offerId)` — the same reference at another
  ///    business, for another member or against another offer is a different
  ///    redemption, and a different idempotency key cannot widen that scope;
  ///  * an offer's `maxRedemptionsPerMember` caps successful redemptions within
  ///    `(businessId, memberId, offerId)` only.
  ///
  /// A nonblank reference is stored and fingerprinted exactly as supplied; only
  /// blank or whitespace-only references are rejected. There is no individual
  /// operator identity in Gate 1, so none is asserted here — see the namespace
  /// documentation on [_namespace] and in `domain/entities/intents.dart`.
  ///
  /// Only successful rows are written, so a rejected attempt leaves no financial
  /// or entitlement state; the rejection survives on the retained idempotency
  /// claim instead.
  @override
  Future<String?> redeemBenefit({
    required String tokenId,
    required String businessId,
    required String offerId,
    required String redemptionReference,
    required String idempotencyKey,
  }) async {
    // Structural validation: a malformed request never creates a claim. Only a
    // blank/whitespace-only reference is rejected; a nonblank reference is kept
    // verbatim for both storage and fingerprinting — no trimming or normalizing.
    if (redemptionReference.trim().isEmpty) {
      throw ArgumentError('A redemption reference is required');
    }
    final reference = redemptionReference;
    if (idempotencyKey.trim().isEmpty) {
      throw ArgumentError('An idempotency key is required');
    }

    // Resolve the token's member identity for the fingerprint without deciding
    // whether the attempt is allowed. Entitlement checks run after the claim,
    // so a business-rule rejection retains the claim instead of erasing it.
    final tokenMemberId = _tokenMemberIdForFingerprint(tokenId);
    final outcome = _beginOperation(
      operation: RequestOperation.benefitRedemption,
      businessId: businessId,
      idempotencyKey: idempotencyKey,
      payload: <String, Object?>{
        'tokenId': tokenId,
        'memberId': tokenMemberId,
        'offerId': offerId,
        'redemptionReference': reference,
      },
    );
    if (outcome.isReplay) {
      final resultId = outcome.completed!.resultRef;
      final row = resultId == null
          ? null
          : _byId(_state.benefitRedemptions, resultId);
      return row?.reference ?? reference;
    }
    final claim = outcome.claim!;
    final txn = _MutationTxn();

    try {
      final verification = await verifyQrToken(
        tokenId: tokenId,
        operatorBusinessId: businessId,
      );
      if (!verification.identityVerified) {
        throw StateError(
          'QR verification failed: ${verification.reasons.join(', ')}',
        );
      }
      final entitlement = verificationSnapshot(
        _state,
        verification.memberId,
        now: DateTime.utc(
          DateTime.now().year,
          DateTime.now().month,
          DateTime.now().day,
        ),
      );
      if (!entitlement.offersEligible) {
        throw StateError(
          'Perk eligibility denied: ${entitlement.reasons.join(', ')}',
        );
      }
      final memberId = verification.memberId;
      final offer = _byId(_state.memberOffers, offerId);
      if (offer == null || offer.businessId != businessId) {
        throw StateError('Offer is not authorized for this context');
      }
      final entitledTier = _entitledTierId(memberId);
      if (entitledTier == null || offer.tierId != entitledTier) {
        throw StateError('OFFER_TIER_NOT_ELIGIBLE');
      }

      final alreadyRedeemed = _state.benefitRedemptions.any(
        (r) =>
            r.outcome == RedemptionOutcome.SUCCEEDED &&
            r.reference == reference &&
            r.businessId == businessId &&
            r.memberId == memberId &&
            r.offerId == offerId,
      );
      if (alreadyRedeemed) {
        throw StateError('REFERENCE_ALREADY_REDEEMED');
      }

      // A successful count is scoped to exactly (businessId, memberId, offerId).
      // Omitting the business would let a row from another business consume this
      // offer's allowance for this member.
      final used = _state.benefitRedemptions
          .where(
            (r) =>
                r.outcome == RedemptionOutcome.SUCCEEDED &&
                r.businessId == businessId &&
                r.memberId == memberId &&
                r.offerId == offerId,
          )
          .length;
      final limit = offer.maxRedemptionsPerMember;
      if (limit != null && used >= limit) {
        throw StateError('OFFER_REDEMPTION_LIMIT_REACHED');
      }

      final redemption = BenefitRedemption(
        id: _nextId(_state.benefitRedemptions, 'redemption'),
        businessId: businessId,
        memberId: memberId,
        offerId: offerId,
        reference: reference,
        idempotencyKey: claim.namespace,
        outcome: RedemptionOutcome.SUCCEEDED,
        createdAt: _now(),
      );
      txn.add(_state.benefitRedemptions, redemption);
      _completeClaim(
        claim,
        orderId: null,
        paymentId: null,
        assessmentId: null,
        resultRef: redemption.id,
      );
      txn.commit();
      RedactedLogger.info(
        DemoLogEvent.benefitRedeemed,
        LogFields()
            .business(businessId)
            .operation('DEMO_REDEMPTION')
            .outcome('REDEEMED'),
      );
      return reference;
    } catch (error) {
      txn.rollback();
      _failClaim(claim, error);
      rethrow;
    }
  }

  @override
  Future<void> expireQrToken(String tokenId) async {
    final token = _state.qrTokens.cast<QrToken?>().firstWhere(
      (t) => t?.tokenId == tokenId,
      orElse: () => null,
    );
    if (token == null) throw ArgumentError('QR token not found');
    token.status = 'EXPIRED';
    token.expiresAt = _now();
  }

  @override
  Future<void> setGlobalDefaultRate(Object rateBps) async {
    _state.config.globalDefaultRateBps = assertRateBps(
      rateBps,
      'global default rate',
    ).toString();
  }

  @override
  Future<void> setGlobalFeeBearerPolicy(String policy) async {
    _state.config.globalFeeBearerPolicy = resolveFeeBearerPolicy(
      globalFeeBearerPolicy: policy,
    );
  }

  @override
  Future<void> updateCommissionCategory(
    String categoryId,
    Object? rateBps,
  ) async {
    final category = _byId(_state.commissionCategories, categoryId);
    if (category == null) throw ArgumentError('Commission category not found');
    category.defaultCommissionRateBps = (rateBps == null || rateBps == '')
        ? null
        : assertRateBps(rateBps, 'category rate').toString();
  }

  @override
  Future<void> updateBusiness(
    String businessId,
    Map<String, dynamic> patch,
  ) async {
    final business = _byId(_state.businesses, businessId);
    if (business == null) throw ArgumentError('Business not found');
    if (patch.containsKey('customCommissionRateBps') &&
        patch['customCommissionRateBps'] != null &&
        patch['customCommissionRateBps'] != '') {
      assertRateBps(patch['customCommissionRateBps']!, 'partner override');
    }
    // Status changes go through reviewBusiness, not a generic patch.
    final allowed = Map<String, dynamic>.from(patch)..remove('status');
    if (allowed['customCommissionRateBps'] != null) {
      business.customCommissionRateBps = allowed['customCommissionRateBps']
          ?.toString();
    }
    if (allowed.containsKey('partnerFeeBearerPolicy')) {
      business.partnerFeeBearerPolicy = resolveFeeBearerPolicy(
        partnerFeeBearerPolicy: allowed['partnerFeeBearerPolicy']?.toString(),
        globalFeeBearerPolicy: _state.config.globalFeeBearerPolicy,
      );
    }
  }

  @override
  Future<void> updateOffer(String offerId, Map<String, dynamic> patch) async {
    final offer = _byId(_state.memberOffers, offerId);
    if (offer == null) throw ArgumentError('Offer not found');
    final nextType = patch['discountType'] ?? offer.discountType;
    final nextBps = patch['discountBps'] ?? offer.discountBps;
    if (nextType == 'PERCENT') assertRateBps(nextBps, 'percentage discount');
    if (patch['discountType'] != null) {
      offer.discountType = patch['discountType'] as String;
    }
    if (patch['discountBps'] != null) {
      offer.discountBps = patch['discountBps'].toString();
    }
    if (patch['discountValueMinor'] != null) {
      offer.discountValueMinor = patch['discountValueMinor'].toString();
    }
    // Offer-scoped redemption allowance. `null` clears the limit (unlimited);
    // a limit already consumed by successful redemptions is not re-evaluated
    // here, it is enforced at redemption time.
    if (patch.containsKey('maxRedemptionsPerMember')) {
      final raw = patch['maxRedemptionsPerMember'];
      if (raw == null) {
        offer.maxRedemptionsPerMember = null;
      } else {
        final parsed = int.tryParse(raw.toString());
        if (parsed == null || parsed < 0) {
          throw ArgumentError(
            'maxRedemptionsPerMember must be a non-negative integer or null',
          );
        }
        offer.maxRedemptionsPerMember = parsed;
      }
    }
  }

  @override
  Future<void> reviewBusiness(String businessId, String decision) async {
    final business = _byId(_state.businesses, businessId);
    if (business == null) throw ArgumentError('Business not found');
    if (!['APPROVED', 'REJECTED'].contains(decision)) {
      throw ArgumentError('Invalid decision');
    }
    business.status = decision;
    business.reviewedAt = _now();
  }

  @override
  Future<void> addToCart(String catalogItemId, {int quantity = 1}) async {
    final item = _byId(_state.catalogItems, catalogItemId);
    final business = item == null
        ? null
        : _byId(_state.businesses, item.businessId);
    if (item == null || business?.status != 'APPROVED') {
      throw StateError('Item is not available');
    }
    if (_state.cart.isNotEmpty &&
        _state.cart.first.businessId != item.businessId) {
      _state.cart = <CartEntry>[];
    }
    final existing = _state.cart.cast<CartEntry?>().firstWhere(
      (c) => c?.catalogItemId == item.id,
      orElse: () => null,
    );
    if (existing != null) {
      existing.quantity = (toMinor(existing.quantity) + BigInt.from(quantity))
          .toString();
    } else {
      _state.cart.add(
        CartEntry(
          id: _nextId(_state.cart, 'cart'),
          businessId: item.businessId,
          catalogItemId: item.id,
          itemNameSnapshot: item.name,
          quantity: quantity.toString(),
          unitPriceMinor: item.priceMinor,
          lineDiscountMinor: '0',
          currencyCode: item.currencyCode,
        ),
      );
    }
  }

  @override
  Future<void> updateCartQuantity(String cartId, int quantity) async {
    final entry = _byId(_state.cart, cartId);
    if (entry == null) return;
    if (quantity <= 0) {
      _state.cart.removeWhere((c) => c.id == cartId);
    } else {
      entry.quantity = quantity.toString();
    }
  }

  @override
  Future<void> clearCart() async => _state.cart = <CartEntry>[];

  /// Canonical idempotency namespace: exactly
  /// `(businessId, operation, idempotencyKey)`.
  ///
  /// It is deliberately *not* scoped by actor. The member context the prototype
  /// actually models (caller-supplied member IDs and the token-derived member ID
  /// on a redemption) is a fingerprint field, so two different members using the
  /// same key, business and operation produce a fingerprint conflict — not two
  /// independent operations.
  ///
  /// Individual operator identity is not modeled in Gate 1: `operatorBusinessId`
  /// is a business selector, not a person, and `DemoRole` is a demo session
  /// selector. No synthetic operator value is inserted into this namespace or its
  /// fingerprint, so operator identity is NOT covered by the current fingerprint.
  /// Production operator identity and authorization belong to Gate 2 (`auth.uid()`
  /// and the business-operator authorization model).
  String _namespace({
    required RequestOperation operation,
    required String businessId,
    required String idempotencyKey,
  }) => canonicalFingerprint(<String, Object?>{
    'businessId': businessId,
    'operation': operation.name,
    'key': idempotencyKey,
  });

  /// Resolves the claim for this namespace.
  ///
  /// - No record: a fresh `CLAIMED` record is created.
  /// - Completed record, same fingerprint: replayable result.
  /// - Completed record, different fingerprint: conflict.
  /// - Claimed record, different fingerprint: conflict.
  /// - Claimed record, same fingerprint: the same attempt is re-evaluated. A
  ///   rejected or failed attempt must be retryable, so a retained claim is not
  ///   an in-progress lock here.
  ///
  /// Concurrency note: this mock has no in-flight state beyond the claim record,
  /// because a capture runs synchronously between claim and completion inside a
  /// single isolate. A real backend must distinguish "claimed by a live worker"
  /// from "claimed by a failed attempt" (Gate 2).
  _IdempotencyOutcome _beginOperation({
    required RequestOperation operation,
    required String businessId,
    required String idempotencyKey,
    required Map<String, Object?> payload,
  }) {
    final namespace = _namespace(
      operation: operation,
      businessId: businessId,
      idempotencyKey: idempotencyKey,
    );
    final fingerprint = intentFingerprint(payload);
    final existing = _state.idempotencyKeys[namespace];
    if (existing == null) {
      final claim = IdempotencyRecord(
        namespace: namespace,
        operation: operation.name,
        status: IdempotencyStatus.CLAIMED,
        fingerprint: fingerprint,
        createdAt: _now(),
      );
      _state.idempotencyKeys[namespace] = claim;
      return _IdempotencyOutcome.claimed(claim);
    }
    if (existing.fingerprint != fingerprint) {
      throw StateError('IDEMPOTENCY_CONFLICT');
    }
    if (existing.status == IdempotencyStatus.COMPLETED) {
      return _IdempotencyOutcome.replay(existing);
    }
    existing
      ..attempts += 1
      ..lastFailure = null;
    return _IdempotencyOutcome.claimed(existing);
  }

  /// Promotes a claim to a completed result. Only completed records are
  /// replayable and only completed records carry identifiers.
  void _completeClaim(
    IdempotencyRecord claim, {
    required String? orderId,
    required String? paymentId,
    required String? assessmentId,
    String? resultRef,
  }) {
    claim
      ..status = IdempotencyStatus.COMPLETED
      ..orderId = orderId
      ..paymentId = paymentId
      ..assessmentId = assessmentId
      ..resultRef = resultRef
      ..lastFailure = null
      ..completedAt = _now();
  }

  /// Records that an attempt ended without a completed result.
  ///
  /// The claim is retained deliberately. Deleting it would let a changed payload
  /// silently reuse the key, and would lose the evidence that the attempt was
  /// rejected. An identical retry re-evaluates the retained claim; a changed
  /// payload conflicts.
  void _failClaim(IdempotencyRecord claim, Object error) {
    if (claim.status != IdempotencyStatus.CLAIMED) return;
    claim.lastFailure = _failureCode(error);
  }

  /// Coarse, typed failure classification. Deliberately not the exception text:
  /// error messages can carry caller data and must not be persisted verbatim.
  String _failureCode(Object error) {
    if (error is StateError) return 'REJECTED';
    if (error is ArgumentError || error is RangeError) return 'INVALID';
    return 'FAILED';
  }

  TransactionResult _replayResult(IdempotencyRecord completed) =>
      TransactionResult(
        ok: true,
        reused: true,
        order: completed.orderId == null
            ? null
            : _byId(_state.orders, completed.orderId!),
        payment: completed.paymentId == null
            ? null
            : _byId(_state.payments, completed.paymentId!),
        assessment: completed.assessmentId == null
            ? null
            : _byId(_state.commissionAssessments, completed.assessmentId!),
      );

  Map<String, dynamic> _offerMap(MemberOffer offer) => {
    'id': offer.id,
    'businessId': offer.businessId,
    'catalogItemId': offer.catalogItemId,
    'tierId': offer.tierId,
    'discountType': offer.discountType,
    'discountBps': offer.discountBps,
    'discountValueMinor': offer.discountValueMinor,
    'quickChargeEligible': offer.quickChargeEligible,
  };

  List<QuoteLineInput> _resolveCatalogLines(
    CatalogCheckoutIntent intent,
    Business business,
    Member? member,
  ) {
    if (intent.lines.isEmpty) {
      throw ArgumentError('At least one catalog line is required');
    }
    // Duplicate references are rejected rather than merged: two lines for the
    // same item would make the authoritative quote order-dependent and let one
    // basket be fingerprinted two ways.
    final seenItems = <String>{};
    for (final line in intent.lines) {
      if (!seenItems.add(line.catalogItemId)) {
        throw ArgumentError(
          'Duplicate catalog item in intent: ${line.catalogItemId}',
        );
      }
    }
    final tierId = member?.tierId;
    MemberOffer? offer;
    if (intent.offerId != null) {
      offer = _byId(_state.memberOffers, intent.offerId!);
      if (offer == null ||
          offer.businessId != business.id ||
          (tierId != null && offer.tierId != tierId)) {
        throw StateError('Offer is not authorized for this context');
      }
    }
    final resolved = <QuoteLineInput>[];
    for (final line in intent.lines) {
      final item = _byId(_state.catalogItems, line.catalogItemId);
      if (item == null || item.businessId != business.id) {
        throw StateError('Catalog item is not available for this business');
      }
      if (line.quantity <= 0) {
        throw RangeError('Quantity must be positive');
      }
      final subtotal = toMinor(item.priceMinor) * BigInt.from(line.quantity);
      var discount = BigInt.zero;
      if (offer != null &&
          (offer.catalogItemId == null || offer.catalogItemId == item.id) &&
          tierId != null) {
        discount = toMinor(
          resolveOfferDiscount(
            offer: _offerMap(offer),
            tierId: tierId,
            context: 'CART',
            amountMinor: subtotal.toString(),
            catalogItemId: item.id,
          ),
        );
      }
      final rate = resolveCommissionRate(
        partnerOverrideBps: business.customCommissionRateBps,
        categoryRateBps: item.commissionCategoryId == null
            ? null
            : _byId(
                _state.commissionCategories,
                item.commissionCategoryId!,
              )?.defaultCommissionRateBps,
        globalDefaultBps: _state.config.globalDefaultRateBps,
      );
      resolved.add(
        QuoteLineInput(
          catalogItemId: item.id,
          itemNameSnapshot: item.name,
          quantity: line.quantity.toString(),
          unitPriceMinor: item.priceMinor,
          lineDiscountMinor: discount.toString(),
          rateBpsSnapshot: rate.rateBps,
          rateSourceSnapshot: rate.rateSource,
          commissionCategoryIdSnapshot: item.commissionCategoryId,
          currencyCode: business.currencyCode,
        ),
      );
    }
    return resolved;
  }

  /// Materialises an authoritative capture for an already-claimed key.
  ///
  /// Deliberately synchronous: there is no `await` between the caller's claim
  /// and [_completeClaim], so two captures cannot interleave inside this
  /// isolate. This is a mock-level property only — it is NOT a concurrency
  /// guarantee and does not replace a database transaction (Gate 2).
  ///
  /// Every append and every in-place field write goes through [_MutationTxn], so
  /// a failure part-way through (an unbalanced journal, a malformed assessment
  /// line) rolls the whole capture back instead of leaving an order without a
  /// payment, or a payment without its allocation. Validation that can reject
  /// the request already happened in the caller.
  TransactionResult _captureAuthoritative({
    required IdempotencyRecord claim,
    required Business business,
    required String? memberId,
    required String mode,
    required String description,
    required List<QuoteLineInput> authoritativeLines,
    Order? existingOrder,
  }) {
    final txn = _MutationTxn();
    try {
      return _materialiseCapture(
        txn: txn,
        claim: claim,
        business: business,
        memberId: memberId,
        mode: mode,
        description: description,
        authoritativeLines: authoritativeLines,
        existingOrder: existingOrder,
      );
    } catch (error) {
      txn.rollback();
      _failClaim(claim, error);
      rethrow;
    }
  }

  TransactionResult _materialiseCapture({
    required _MutationTxn txn,
    required IdempotencyRecord claim,
    required Business business,
    required String? memberId,
    required String mode,
    required String description,
    required List<QuoteLineInput> authoritativeLines,
    Order? existingOrder,
  }) {
    final quote = quoteCart(authoritativeLines);
    final now = _now();
    final order =
        existingOrder ??
        Order(
          id: _nextId(_state.orders, 'order'),
          displayId:
              'VC-${(241 + _state.orders.length).toString().padLeft(6, '0')}',
          orderKind: mode == 'MODE_2_DIRECT' ? 'QUICK_CHARGE' : 'CART',
          memberId: memberId,
          businessId: business.id,
          subtotalMinor: quote.subtotalMinor,
          memberDiscountMinor: quote.memberDiscountMinor,
          commissionBaseMinor: quote.commissionBaseMinor,
          customerPayableMinor: quote.customerPayableMinor,
          orderStatus: 'PAID',
          createdAt: now,
          idempotencyKey: claim.namespace,
          description: description,
          quoteLines: authoritativeLines,
          currencyCode: business.currencyCode,
        );
    if (existingOrder == null) {
      txn.add(_state.orders, order);
      for (var index = 0; index < quote.lines.length; index++) {
        final quoted = quote.lines[index];
        txn.add(
          _state.orderItems,
          OrderItem(
            id: '${order.id}-oi-$index',
            orderId: order.id,
            catalogItemId: quoted.catalogItemId,
            itemNameSnapshot: quoted.itemNameSnapshot,
            quantity: quoted.quantity,
            unitPriceMinor: quoted.unitPriceMinor,
            lineSubtotalMinor: quoted.lineSubtotalMinor,
            lineDiscountMinor: quoted.lineDiscountMinor,
            lineCommissionBaseMinor: quoted.lineCommissionBaseMinor,
            currencyCode: business.currencyCode,
          ),
        );
      }
    }
    final previousOrderStatus = order.orderStatus;
    txn.mutate(
      () => order.orderStatus = 'PAID',
      () => order.orderStatus = previousOrderStatus,
    );

    final payment = Payment(
      id: _nextId(_state.payments, 'pay'),
      orderId: order.id,
      paymentMode: mode,
      amountMinor: quote.customerPayableMinor,
      providerFeeMinor: '0',
      providerFeeBearer: resolveFeeBearerPolicy(
        partnerFeeBearerPolicy: business.partnerFeeBearerPolicy,
        globalFeeBearerPolicy: _state.config.globalFeeBearerPolicy,
      ),
      // No payment provider exists in Gate 1. Mode 1 records what actually
      // happened (a local simulation), not a provider verification it never
      // received. Mode 2 is genuinely merchant-attested by the operator.
      verificationLevel: mode == 'MODE_1_SPLIT'
          ? 'DEMO_SIMULATED'
          : 'MERCHANT_CONFIRMED',
      captureSource: CaptureSource.DEMO_SIMULATED,
      paymentStatus: 'SUCCEEDED',
      originalRefundableMinor: quote.customerPayableMinor,
      cumulativeRefundedMinor: '0',
      remainingRefundableMinor: quote.customerPayableMinor,
      createdAt: now,
      currencyCode: business.currencyCode,
    );
    txn.add(_state.payments, payment);
    txn.add(
      _state.paymentAttempts,
      PaymentAttempt(
        id: _nextId(_state.paymentAttempts, 'attempt'),
        orderId: order.id,
        outcome: 'SUCCEEDED',
        paymentId: payment.id,
        paymentMode: mode,
        idempotencyKey: claim.namespace,
        createdAt: now,
        reason: null,
      ),
    );

    if (mode == 'MODE_1_SPLIT') {
      // Approved lifecycle: capture does NOT settle either beneficiary.
      txn.add(
        _state.paymentAllocations,
        PaymentAllocation(
          id: '${payment.id}-alloc-void',
          paymentId: payment.id,
          beneficiaryType: 'VOID',
          expectedAmountMinor: quote.commissionMinor,
          actualAmountMinor: '0',
          allocationStatus: 'PENDING',
          failureReason: null,
          updatedAt: now,
          currencyCode: business.currencyCode,
        ),
      );
      txn.add(
        _state.paymentAllocations,
        PaymentAllocation(
          id: '${payment.id}-alloc-merchant',
          paymentId: payment.id,
          beneficiaryType: 'MERCHANT',
          expectedAmountMinor: quote.merchantNetMinor,
          actualAmountMinor: '0',
          allocationStatus: 'PENDING',
          failureReason: null,
          updatedAt: now,
          currencyCode: business.currencyCode,
        ),
      );
      _makeJournal(
        order.id,
        'Mode 1 capture — simulated funds held, no settlement recognized',
        'Payment Clearing (simulated)',
        quote.customerPayableMinor,
        [
          JournalCredit(
            'Customer Funds Held (simulated)',
            quote.customerPayableMinor,
          ),
        ],
        txn: txn,
      );
    } else {
      _makeJournal(
        order.id,
        'Mode 2 direct — merchant confirmation, commission receivable only',
        'Merchant Commission Receivable',
        quote.commissionMinor,
        [JournalCredit('Void Commission Revenue', quote.commissionMinor)],
        txn: txn,
      );
    }

    final assessment = CommissionAssessment(
      id: _nextId(_state.commissionAssessments, 'assessment'),
      orderId: order.id,
      paymentId: payment.id,
      businessId: business.id,
      commissionBaseMinor: quote.commissionBaseMinor,
      commissionMinor: quote.commissionMinor,
      merchantNetMinor: quote.merchantNetMinor,
      commissionStatus: 'ACCRUED',
      createdAt: now,
      currencyCode: business.currencyCode,
    );
    txn.add(_state.commissionAssessments, assessment);

    for (var index = 0; index < quote.lines.length; index++) {
      final quoted = quote.lines[index];
      txn.add(
        _state.commissionAssessmentLines,
        assessmentLineFromMap(
          buildAssessmentLine(
            id: '${assessment.id}-line-$index',
            assessmentId: assessment.id,
            orderItemId: '${order.id}-oi-$index',
            commissionCategoryIdSnapshot: quoted.commissionCategoryIdSnapshot,
            rateBpsSnapshot: quoted.rateBpsSnapshot,
            rateSource: quoted.rateSourceSnapshot,
            commissionBaseMinor: quoted.lineCommissionBaseMinor,
            currencyCode: business.currencyCode,
          ),
        ),
      );
    }

    _completeClaim(
      claim,
      orderId: order.id,
      paymentId: payment.id,
      assessmentId: assessment.id,
    );
    txn.commit();
    RedactedLogger.info(
      DemoLogEvent.transactionCaptured,
      LogFields()
          .status('SUCCEEDED')
          .mode(mode)
          .currency(business.currencyCode)
          .business(business.id),
    );
    return TransactionResult(
      ok: true,
      reused: false,
      order: order,
      payment: payment,
      assessment: assessment,
    );
  }

  @override
  Future<TransactionResult> submitCatalogCheckout(
    CatalogCheckoutIntent intent,
  ) async {
    // 1. Structural validation first: a malformed request never creates a claim.
    //    The member context actually modeled here is a payload/fingerprint field,
    //    not a namespace component; no individual operator identity exists here.
    final payload = <String, Object?>{
      'memberId': intent.memberId,
      'lines': catalogIntentLines(intent),
      'offerId': intent.offerId,
      'currencyAssertion': intent.currencyCode,
      'orderKind': intent.orderKind,
      'existingOrderId': intent.existingOrderId,
    };
    if (intent.idempotencyKey.trim().isEmpty) {
      throw ArgumentError('An idempotency key is required');
    }

    // 2. Claim the namespace, or replay a completed result for it.
    final outcome = _beginOperation(
      operation: RequestOperation.catalogCheckout,
      businessId: intent.businessId,
      idempotencyKey: intent.idempotencyKey,
      payload: payload,
    );
    if (outcome.isReplay) return _replayResult(outcome.completed!);
    final claim = outcome.claim!;

    // 3. Business validation and materialisation. Every rejection below is a
    //    property of the claimed attempt: it retains the claim without a
    //    completed result, and an identical retry re-evaluates it. Cross-process
    //    durability remains a Gate 2 obligation.
    late Business business;
    Order? existingOrder;
    Payment? existingCapture;
    late List<QuoteLineInput> authoritativeLines;
    try {
      final foundBusiness = _byId(_state.businesses, intent.businessId);
      if (foundBusiness == null || foundBusiness.status != 'APPROVED') {
        throw StateError('Only approved partner businesses can transact');
      }
      business = foundBusiness;
      if (intent.currencyCode != null &&
          intent.currencyCode != business.currencyCode) {
        throw StateError('Client currency override is not permitted');
      }
      if (!CurrencyConfig.isEnabled(business.currencyCode)) {
        throw StateError('Unsupported currency for transactions');
      }
      final member = intent.memberId == null
          ? null
          : _byId(_state.members, intent.memberId!);
      if (intent.existingOrderId != null) {
        existingOrder = _byId(_state.orders, intent.existingOrderId!);
        if (existingOrder == null) {
          throw ArgumentError('Draft order not found');
        }
        if (existingOrder.businessId != intent.businessId ||
            existingOrder.memberId != intent.memberId) {
          throw StateError(
            'Retry business/member does not match the existing draft order',
          );
        }
        authoritativeLines = existingOrder.quoteLines;
        // The frozen quote is authoritative; a retry may never re-price it.
        final frozen = quoteCart(authoritativeLines);
        if (toMinor(frozen.customerPayableMinor) !=
            toMinor(existingOrder.customerPayableMinor)) {
          throw StateError(
            'Retry cannot change the frozen customer payable amount',
          );
        }
        existingCapture = _state.payments.cast<Payment?>().firstWhere(
          (p) =>
              p?.orderId == existingOrder!.id &&
              p?.paymentStatus == 'SUCCEEDED',
          orElse: () => null,
        );
      } else {
        authoritativeLines = _resolveCatalogLines(intent, business, member);
      }

      if (existingCapture != null) {
        final assessment = _state.commissionAssessments
            .cast<CommissionAssessment?>()
            .firstWhere(
              (a) => a?.paymentId == existingCapture!.id,
              orElse: () => null,
            );
        _completeClaim(
          claim,
          orderId: existingOrder!.id,
          paymentId: existingCapture.id,
          assessmentId: assessment?.id,
        );
        return TransactionResult(
          ok: true,
          reused: true,
          order: existingOrder,
          payment: existingCapture,
          assessment: assessment,
        );
      }
      return _captureAuthoritative(
        claim: claim,
        business: business,
        memberId: intent.memberId,
        mode: 'MODE_1_SPLIT',
        description: 'Catalog checkout (demo)',
        authoritativeLines: authoritativeLines,
        existingOrder: existingOrder,
      );
    } catch (error) {
      _failClaim(claim, error);
      rethrow;
    }
  }

  @override
  Future<TransactionResult> submitMerchantAttestedSale(
    MerchantAttestedSaleIntent intent,
  ) async {
    // Structural validation first: a malformed request never creates a claim.
    final payload = <String, Object?>{
      'memberId': intent.memberId,
      'amountMinor': intent.amountMinor,
      'reference': intent.reference,
      'currencyAssertion': intent.currencyCode,
    };
    if (intent.idempotencyKey.trim().isEmpty) {
      throw ArgumentError('An idempotency key is required');
    }

    // An unparseable amount is malformed input, not a business decision, so it
    // is rejected before any claim exists. A non-positive amount is evaluated
    // after the claim like the other business rules.
    final amount = toMinor(intent.amountMinor);

    final outcome = _beginOperation(
      operation: RequestOperation.merchantAttestedSale,
      businessId: intent.businessId,
      idempotencyKey: intent.idempotencyKey,
      payload: payload,
    );
    if (outcome.isReplay) return _replayResult(outcome.completed!);
    final claim = outcome.claim!;

    late Business business;
    late List<QuoteLineInput> authoritativeLines;
    try {
      final foundBusiness = _byId(_state.businesses, intent.businessId);
      if (foundBusiness == null || foundBusiness.status != 'APPROVED') {
        throw StateError('Only approved partner businesses can transact');
      }
      business = foundBusiness;
      if (intent.currencyCode != null &&
          intent.currencyCode != business.currencyCode) {
        throw StateError('Client currency override is not permitted');
      }
      if (!CurrencyConfig.isEnabled(business.currencyCode)) {
        throw StateError('Unsupported currency for transactions');
      }
      if (amount <= BigInt.zero) {
        throw RangeError('Attested amount must be greater than zero');
      }
      final rate = resolveCommissionRate(
        partnerOverrideBps: business.customCommissionRateBps,
        globalDefaultBps: _state.config.globalDefaultRateBps,
      );
      authoritativeLines = [
        QuoteLineInput(
          itemNameSnapshot: 'Quick Charge (ad-hoc)',
          quantity: '1',
          unitPriceMinor: amount.toString(),
          lineDiscountMinor: '0',
          rateBpsSnapshot: rate.rateBps,
          rateSourceSnapshot: rate.rateSource,
          currencyCode: business.currencyCode,
        ),
      ];

      return _captureAuthoritative(
        claim: claim,
        business: business,
        memberId: intent.memberId,
        mode: 'MODE_2_DIRECT',
        description: intent.reference.isEmpty
            ? 'Quick Charge (ad-hoc)'
            : intent.reference,
        authoritativeLines: authoritativeLines,
      );
    } catch (error) {
      _failClaim(claim, error);
      rethrow;
    }
  }

  @override
  Future<Order> createDraftOrder(CatalogCheckoutIntent intent) async {
    final business = _byId(_state.businesses, intent.businessId);
    if (business == null || business.status != 'APPROVED') {
      throw StateError('Only approved partner businesses can transact');
    }
    if (intent.currencyCode != null &&
        intent.currencyCode != business.currencyCode) {
      throw StateError('Client currency override is not permitted');
    }
    final member = intent.memberId == null
        ? null
        : _byId(_state.members, intent.memberId!);
    final authoritativeLines = _resolveCatalogLines(intent, business, member);
    final quote = quoteCart(authoritativeLines);
    final order = Order(
      id: _nextId(_state.orders, 'order'),
      displayId:
          'VC-${(241 + _state.orders.length).toString().padLeft(6, '0')}',
      orderKind: 'CART',
      memberId: intent.memberId,
      businessId: business.id,
      subtotalMinor: quote.subtotalMinor,
      memberDiscountMinor: quote.memberDiscountMinor,
      commissionBaseMinor: quote.commissionBaseMinor,
      customerPayableMinor: quote.customerPayableMinor,
      orderStatus: 'AWAITING_PAYMENT',
      createdAt: _now(),
      idempotencyKey: null,
      description: 'Draft retry (demo)',
      quoteLines: authoritativeLines,
      currencyCode: business.currencyCode,
    );
    _state.orders.add(order);
    for (var index = 0; index < quote.lines.length; index++) {
      final quoted = quote.lines[index];
      _state.orderItems.add(
        OrderItem(
          id: '${order.id}-oi-$index',
          orderId: order.id,
          catalogItemId: quoted.catalogItemId,
          itemNameSnapshot: quoted.itemNameSnapshot,
          quantity: quoted.quantity,
          unitPriceMinor: quoted.unitPriceMinor,
          lineSubtotalMinor: quoted.lineSubtotalMinor,
          lineDiscountMinor: quoted.lineDiscountMinor,
          lineCommissionBaseMinor: quoted.lineCommissionBaseMinor,
          currencyCode: business.currencyCode,
        ),
      );
    }
    return order;
  }

  @override
  Future<Payment> recordFailedAttempt(
    String orderId, {
    String reason = 'Simulated provider decline',
  }) async {
    final order = _byId(_state.orders, orderId);
    if (order == null) throw ArgumentError('Order not found');
    final successful = _state.payments.any(
      (p) => p.orderId == orderId && p.paymentStatus == 'SUCCEEDED',
    );
    if (successful) {
      throw StateError('Order already has a successful payment capture');
    }
    final payment = Payment(
      id: _nextId(_state.payments, 'pay'),
      orderId: orderId,
      paymentMode: 'MODE_1_SPLIT',
      amountMinor: order.customerPayableMinor,
      providerFeeMinor: '0',
      providerFeeBearer: 'UNSPECIFIED',
      verificationLevel: 'UNVERIFIED',
      // A declined attempt captured nothing. It is a local simulation record,
      // never a provider event.
      captureSource: CaptureSource.DEMO_SIMULATED,
      paymentStatus: 'FAILED',
      originalRefundableMinor: '0',
      cumulativeRefundedMinor: '0',
      remainingRefundableMinor: '0',
      createdAt: _now(),
      failureReason: reason,
    );
    _state.payments.add(payment);
    _state.paymentAttempts.add(
      PaymentAttempt(
        id: _nextId(_state.paymentAttempts, 'attempt'),
        orderId: orderId,
        outcome: 'FAILED',
        paymentId: payment.id,
        paymentMode: 'MODE_1_SPLIT',
        idempotencyKey: createIdempotencyKey('failed-attempt'),
        createdAt: _now(),
        reason: reason,
      ),
    );
    return payment;
  }

  /// Legacy mock reconciliation helper used only by the historical seed test.
  /// Not part of the user-facing repository contract.
  Future<PaymentAllocation> reconcileAllocation(
    String allocationId,
    Object confirmedActualMinor,
  ) async {
    final allocation = _byId(_state.paymentAllocations, allocationId);
    if (allocation == null) throw ArgumentError('Allocation not found');
    if (allocation.allocationStatus != 'RECONCILIATION_REQUIRED') {
      throw StateError(
        'Only allocations requiring reconciliation can be resolved',
      );
    }
    final actual = toMinor(confirmedActualMinor);
    final expected = toMinor(allocation.expectedAmountMinor);
    if (actual < BigInt.zero) {
      throw ArgumentError('Confirmed amount must not be negative');
    }
    if (actual > expected) {
      throw ArgumentError(
        'Confirmed amount exceeds the expected allocation amount',
      );
    }
    if (actual != expected) {
      throw StateError(
        'Allocation can only be SETTLED when actual equals expected ($expected); received $actual',
      );
    }
    assertAllocationTransition(allocation.allocationStatus, 'SETTLED');
    allocation.allocationStatus = 'SETTLED';
    allocation.actualAmountMinor = actual.toString();
    allocation.failureReason = null;
    allocation.updatedAt = _now();
    return allocation;
  }

  @override
  Future<Order> flagDispute(String orderId) async {
    final order = _byId(_state.orders, orderId);
    if (order == null) throw ArgumentError('Order not found');
    assertOrderTransition(order.orderStatus, 'DISPUTED');
    order.orderStatus = 'DISPUTED';
    final payment = _state.payments.cast<Payment?>().firstWhere(
      (p) => p?.orderId == orderId,
      orElse: () => null,
    );
    if (payment != null && payment.paymentStatus != 'REFUNDED') {
      payment.paymentStatus = 'DISPUTED';
    }
    return order;
  }

  /// Demo stand-in for a provider capture webhook.
  ///
  /// No provider is connected, so this cannot verify anything: it records that a
  /// *simulated* provider event was observed and upgrades provenance from
  /// `DEMO_SIMULATED` to `DEMO_PROVIDER_EVENT`. Historical seed rows are
  /// immutable and are refused rather than re-labelled.
  @override
  Future<Payment> recordProviderCapture(String orderId) async {
    final payment = _state.payments.cast<Payment?>().firstWhere(
      (p) => p?.orderId == orderId,
      orElse: () => null,
    );
    if (payment == null) throw ArgumentError('Payment not found');
    if (payment.captureSource == CaptureSource.LEGACY_SEED) {
      throw StateError('Historical seed provenance cannot be rewritten');
    }
    if (payment.paymentStatus != 'SUCCEEDED') {
      throw StateError('Only a captured payment can record a provider event');
    }
    payment.captureSource = CaptureSource.DEMO_PROVIDER_EVENT;
    payment.verificationLevel = 'DEMO_PROVIDER_EVENT';
    RedactedLogger.info(
      DemoLogEvent.transactionCaptured,
      LogFields()
          .status('PROVIDER_EVENT_RECORDED')
          .mode(payment.paymentMode)
          .currency(payment.currencyCode),
    );
    return payment;
  }

  @override
  Future<PaymentAllocation> recordProviderRoutingAcknowledgement(
    String allocationId, {
    required String eventId,
  }) async {
    if (_processedRoutingEvents.contains(eventId)) {
      throw StateError('Routing event already processed');
    }
    final allocation = _byId(_state.paymentAllocations, allocationId);
    if (allocation == null) throw ArgumentError('Allocation not found');
    assertAllocationTransition(allocation.allocationStatus, 'PROCESSING');
    _processedRoutingEvents.add(eventId);
    final requiresReconciliation = eventId.startsWith('route-fail-');
    final nextStatus = requiresReconciliation
        ? 'RECONCILIATION_REQUIRED'
        : 'PROCESSING';
    if (requiresReconciliation) {
      assertAllocationTransition(allocation.allocationStatus, nextStatus);
    }
    allocation.allocationStatus = nextStatus;
    allocation.failureReason = requiresReconciliation
        ? 'Provider routing acknowledgement reported a failure'
        : null;
    allocation.updatedAt = _now();
    // Operational event only: no journal is created for routing.
    _operationalEvents.add({
      'type': 'ROUTING_ACKNOWLEDGEMENT',
      'allocationId': allocationId,
      'eventId': eventId,
      'noFinancialJournal': true,
    });
    RedactedLogger.info(
      DemoLogEvent.routingAcknowledged,
      LogFields().status(nextStatus).operation('PROVIDER_ROUTING'),
    );
    return allocation;
  }

  Future<PaymentAllocation> _settleAllocation({
    required String allocationId,
    required String currencyCode,
    required String eventId,
    required String evidenceRef,
    required String actualAmountMinor,
    required String beneficiaryType,
  }) async {
    if (_processedSettlementEvents.contains(eventId)) {
      throw StateError('Settlement event already processed');
    }
    if (evidenceRef.trim().isEmpty) {
      throw ArgumentError('Settlement evidence reference is required');
    }
    final allocation = _byId(_state.paymentAllocations, allocationId);
    if (allocation == null) throw ArgumentError('Allocation not found');
    if (allocation.beneficiaryType != beneficiaryType) {
      throw StateError('Wrong beneficiary for settlement event');
    }
    if (allocation.currencyCode != currencyCode) {
      throw StateError('Settlement currency does not match allocation');
    }
    if (![
      'PROCESSING',
      'RECONCILIATION_REQUIRED',
    ].contains(allocation.allocationStatus)) {
      throw StateError('Routing acknowledgement is required before settlement');
    }
    final actual = toMinor(actualAmountMinor);
    final expected = toMinor(allocation.expectedAmountMinor);
    if (actual != expected) {
      throw StateError(
        'Settlement actual $actual must equal expected $expected',
      );
    }
    assertAllocationTransition(allocation.allocationStatus, 'SETTLED');
    _processedSettlementEvents.add(eventId);
    allocation.allocationStatus = 'SETTLED';
    allocation.actualAmountMinor = actual.toString();
    allocation.failureReason = null;
    allocation.updatedAt = _now();
    _operationalEvents.add({
      'type': 'SETTLEMENT_EVENT',
      'allocationId': allocationId,
      'eventId': eventId,
      'evidenceRef': evidenceRef,
    });

    if (beneficiaryType == 'VOID') {
      final payment = _byId(_state.payments, allocation.paymentId);
      final assessment = payment == null
          ? null
          : _state.commissionAssessments
                .cast<CommissionAssessment?>()
                .firstWhere(
                  (a) => a?.paymentId == payment.id,
                  orElse: () => null,
                );
      if (assessment != null) assessment.commissionStatus = 'PAID';
      _makeJournal(
        payment?.orderId ?? allocation.paymentId,
        'Mode 1 Void settlement — commission revenue recognized',
        'Customer Funds Held (simulated)',
        actual.toString(),
        [JournalCredit('Void Commission Revenue', actual.toString())],
      );
      RedactedLogger.info(
        DemoLogEvent.voidSettled,
        LogFields()
            .status('SETTLED')
            .operation('SYSTEM_SETTLEMENT')
            .currency(currencyCode),
      );
    } else {
      final payment = _byId(_state.payments, allocation.paymentId);
      _makeJournal(
        payment?.orderId ?? allocation.paymentId,
        'Mode 1 merchant settlement — simulated payable release',
        'Customer Funds Held (simulated)',
        actual.toString(),
        [JournalCredit('Merchant Payable', actual.toString())],
      );
      RedactedLogger.info(
        DemoLogEvent.merchantSettled,
        LogFields()
            .status('SETTLED')
            .operation('SYSTEM_SETTLEMENT')
            .currency(currencyCode),
      );
    }
    return allocation;
  }

  @override
  Future<PaymentAllocation> settleVoidAllocation({
    required String allocationId,
    required String currencyCode,
    required String eventId,
    required String evidenceRef,
    required String actualAmountMinor,
  }) => _settleAllocation(
    allocationId: allocationId,
    currencyCode: currencyCode,
    eventId: eventId,
    evidenceRef: evidenceRef,
    actualAmountMinor: actualAmountMinor,
    beneficiaryType: 'VOID',
  );

  @override
  Future<PaymentAllocation> settleMerchantAllocation({
    required String allocationId,
    required String currencyCode,
    required String eventId,
    required String evidenceRef,
    required String actualAmountMinor,
  }) => _settleAllocation(
    allocationId: allocationId,
    currencyCode: currencyCode,
    eventId: eventId,
    evidenceRef: evidenceRef,
    actualAmountMinor: actualAmountMinor,
    beneficiaryType: 'MERCHANT',
  );

  List<PaymentAllocation> _allocationsForPayment(String paymentId) =>
      _state.paymentAllocations.where((a) => a.paymentId == paymentId).toList();

  @override
  Future<TransactionResultWithIds> simulateMode1Capture() async {
    final business =
        _byId(_state.businesses, _state.activeBusinessId) ??
        _state.businesses.firstWhere((b) => b.status == 'APPROVED');
    final item = _state.catalogItems.firstWhere(
      (i) => i.businessId == business.id && i.priceMinor != '0',
    );
    _tokenSequence += 1;
    final result = await submitCatalogCheckout(
      CatalogCheckoutIntent(
        idempotencyKey: 'demo-mode1-$_tokenSequence',
        businessId: business.id,
        memberId: _state.activeMemberId,
        lines: [CatalogLineIntent(catalogItemId: item.id, quantity: 1)],
      ),
    );
    return TransactionResultWithIds(
      orderId: result.order!.id,
      paymentId: result.payment!.id,
      assessmentId: result.assessment!.id,
      paymentStatus: result.payment!.paymentStatus,
      allocationStatuses: _allocationsForPayment(result.payment!.id)
          .map((a) => a.allocationStatus)
          .toList(),
      assessmentStatus: result.assessment!.commissionStatus,
    );
  }

  @override
  Future<List<PaymentAllocation>> simulateRoutingAcknowledgement(
    String paymentId,
  ) async {
    final allocations = _allocationsForPayment(paymentId);
    for (final allocation in allocations) {
      await recordProviderRoutingAcknowledgement(
        allocation.id,
        eventId: 'route-ok-${allocation.id}',
      );
    }
    return allocations;
  }

  @override
  Future<PaymentAllocation> simulateVoidSettlement(String paymentId) async {
    final allocation = _allocationsForPayment(paymentId)
        .firstWhere((a) => a.beneficiaryType == 'VOID');
    return settleVoidAllocation(
      allocationId: allocation.id,
      currencyCode: allocation.currencyCode,
      eventId: 'settle-void-${allocation.id}',
      evidenceRef: 'demo-void-evidence-$paymentId',
      actualAmountMinor: allocation.expectedAmountMinor,
    );
  }

  @override
  Future<PaymentAllocation> simulateMerchantSettlement(String paymentId) async {
    final allocation = _allocationsForPayment(paymentId)
        .firstWhere((a) => a.beneficiaryType == 'MERCHANT');
    return settleMerchantAllocation(
      allocationId: allocation.id,
      currencyCode: allocation.currencyCode,
      eventId: 'settle-merchant-${allocation.id}',
      evidenceRef: 'demo-merchant-evidence-$paymentId',
      actualAmountMinor: allocation.expectedAmountMinor,
    );
  }

  MerchantCreditNote? _addCreditNote({
    required String businessId,
    required String invoiceId,
    required String assessmentId,
    required String refundId,
    required Object amountMinor,
    required String reason,
    required String currencyCode,
  }) {
    final amount = toMinor(amountMinor);
    if (amount <= BigInt.zero) return null;
    final note = MerchantCreditNote(
      id: _nextId(_state.merchantCreditNotes, 'credit'),
      businessId: businessId,
      invoiceId: invoiceId,
      assessmentId: assessmentId,
      refundId: refundId,
      amountMinor: amount.toString(),
      remainingAmountMinor: amount.toString(),
      appliedMinor: '0',
      status: 'OPEN',
      reason: reason,
      createdAt: _now(),
      currencyCode: currencyCode,
    );
    _state.merchantCreditNotes.add(note);
    final journal = _makeJournal(
      note.id,
      'Merchant commission credit note — simulated credit balance',
      'Void Commission Revenue (reversal)',
      amount.toString(),
      [JournalCredit('Merchant Credit Balance (simulated)', amount.toString())],
    );
    note.journalId = journal.id;
    return note;
  }

  BigInt _applyMerchantCredits(MerchantInvoice invoice, Object amountMinor) {
    var remaining = toMinor(amountMinor);
    if (remaining <= BigInt.zero) return BigInt.zero;
    final notes = _state.merchantCreditNotes
        .where(
          (n) =>
              n.businessId == invoice.businessId &&
              n.currencyCode == invoice.currencyCode &&
              n.status == 'OPEN',
        )
        .toList();
    var applied = BigInt.zero;
    for (final note in notes) {
      if (remaining <= BigInt.zero) break;
      final available = toMinor(note.remainingAmountMinor);
      if (available <= BigInt.zero) {
        note.status = 'APPLIED';
        continue;
      }
      final used = available < remaining ? available : remaining;
      note.remainingAmountMinor = (available - used).toString();
      note.appliedMinor = (toMinor(note.appliedMinor) + used).toString();
      note.appliedToInvoiceId = invoice.id;
      if (toMinor(note.remainingAmountMinor) == BigInt.zero) {
        note.status = 'APPLIED';
      }
      applied += used;
      remaining -= used;
    }
    if (applied > BigInt.zero) {
      _makeJournal(
        invoice.id,
        'Merchant credit applied to Mode 2 invoice — simulated',
        'Merchant Credit Balance (simulated)',
        applied.toString(),
        [JournalCredit('Merchant Commission Receivable', applied.toString())],
      );
    }
    return applied;
  }

  ({InvoiceAdjustment? adjustment, MerchantCreditNote? creditNote})
  _recordInvoiceRefundAdjustment({
    required CommissionAssessment assessment,
    required MerchantInvoice invoice,
    required Object reversedMinor,
    required String refundId,
  }) {
    final reversed = toMinor(reversedMinor);
    if (reversed <= BigInt.zero) return (adjustment: null, creditNote: null);
    if (invoice.invoiceStatus == 'PAID') {
      final note = _addCreditNote(
        businessId: assessment.businessId,
        invoiceId: invoice.id,
        assessmentId: assessment.id,
        refundId: refundId,
        amountMinor: reversed,
        reason: 'Commission reversed after invoice payment',
        currencyCode: assessment.currencyCode,
      );
      return (adjustment: null, creditNote: note);
    }
    final due = toMinor(invoice.amountDueMinor);
    final adjustmentAmount = reversed < due ? reversed : due;
    InvoiceAdjustment? adjustment;
    if (adjustmentAmount > BigInt.zero) {
      assertInvoiceTransition(invoice.invoiceStatus, 'ADJUSTED');
      invoice.adjustmentsMinor =
          (toMinor(invoice.adjustmentsMinor) + adjustmentAmount).toString();
      invoice.amountDueMinor = (due - adjustmentAmount).toString();
      invoice.invoiceStatus = 'ADJUSTED';
      adjustment = InvoiceAdjustment(
        id: _nextId(_state.invoiceAdjustments, 'adj'),
        invoiceId: invoice.id,
        assessmentId: assessment.id,
        refundId: refundId,
        amountMinor: adjustmentAmount.toString(),
        reason: 'Commission reversed after invoice issue',
        createdAt: _now(),
        currencyCode: assessment.currencyCode,
      );
      _state.invoiceAdjustments.add(adjustment);
    }
    final excess = reversed - adjustmentAmount;
    final note = excess > BigInt.zero
        ? _addCreditNote(
            businessId: assessment.businessId,
            invoiceId: invoice.id,
            assessmentId: assessment.id,
            refundId: refundId,
            amountMinor: excess,
            reason: 'Commission reversal exceeded invoice amount due',
            currencyCode: assessment.currencyCode,
          )
        : null;
    return (adjustment: adjustment, creditNote: note);
  }

  @override
  Future<RefundResult> executeRefund({
    required String paymentId,
    required Object cashRefundMinor,
    required List<RefundSelection> lineSelections,
    String note = '',
  }) async {
    final payment = _byId(_state.payments, paymentId);
    if (payment == null) throw ArgumentError('Payment not found');
    final order = _byId(_state.orders, payment.orderId);
    if (order == null) throw ArgumentError('Order not found for this payment');
    final assessment = _state.commissionAssessments
        .cast<CommissionAssessment?>()
        .firstWhere((a) => a?.orderId == payment.orderId, orElse: () => null);
    if (assessment == null) {
      throw StateError('No commission assessment found for this payment');
    }
    final lines = _lines(assessment.id);
    final plan = planRefund(
      payment: _paymentMap(payment),
      lines: lines.map(_lineMap),
      cashRefundMinor: cashRefundMinor,
      lineSelections: lineSelections,
    );
    final isMode2 = payment.paymentMode == 'MODE_2_DIRECT';
    final refund = Refund(
      id: _nextId(_state.refunds, 'refund'),
      paymentId: paymentId,
      orderId: payment.orderId,
      cashRefundMinor: plan.cash.refundMinor,
      originalRefundableMinor: plan.cash.originalRefundableMinor,
      cumulativeRefundedMinor: plan.cash.newCumulativeRefundedMinor,
      remainingRefundableMinor: plan.cash.newRemainingRefundableMinor,
      totalCommissionReversedMinor: plan.totalCommissionReversedMinor,
      refundChannel: isMode2
          ? 'MERCHANT_OFF_PLATFORM'
          : 'VOID_SIMULATED_CLEARING',
      refundSettlement: isMode2 ? 'MERCHANT_CONFIRMED' : 'SIMULATED_PROVIDER',
      note: note,
      createdAt: _now(),
      currencyCode: payment.currencyCode,
    );
    _state.refunds.add(refund);

    for (final update in plan.lineUpdates) {
      final target = _byId(
        _state.commissionAssessmentLines,
        update.commissionAssessmentLineId,
      )!;
      target.cumulativeRefundedCommissionBaseMinor =
          update.newCumulativeRefundedBaseMinor;
      target.remainingCommissionBaseRefundableMinor =
          update.newRemainingCommissionBaseRefundableMinor;
      target.cumulativeCommissionReversedMinor =
          update.newCumulativeCommissionReversedMinor;
      target.remainingCommissionMinor = update.newRemainingCommissionMinor;
      _state.refundLineAllocations.add(
        RefundLineAllocation(
          id: _nextId(_state.refundLineAllocations, 'refa'),
          refundId: refund.id,
          commissionAssessmentLineId: target.id,
          cashRefundMinor: update.cashRefundMinor,
          commissionableBaseRefundMinor: update.commissionableBaseRefundMinor,
          incrementalCommissionReversedMinor:
              update.incrementalCommissionReversedMinor,
          currencyCode: payment.currencyCode,
        ),
      );
    }

    payment.cumulativeRefundedMinor = plan.cash.newCumulativeRefundedMinor;
    payment.remainingRefundableMinor = plan.cash.newRemainingRefundableMinor;
    payment.paymentStatus = plan.cash.fullyRefunded
        ? 'REFUNDED'
        : 'PARTIALLY_REFUNDED';
    final nextOrderStatus = plan.cash.fullyRefunded
        ? 'REFUNDED'
        : 'PARTIALLY_REFUNDED';
    assertOrderTransition(order.orderStatus, nextOrderStatus);
    order.orderStatus = nextOrderStatus;

    final updatedLines = _lines(assessment.id);
    final totals = aggregateAssessment(updatedLines.map(_lineMap));
    assessment.commissionBaseMinor = totals['commissionBaseMinor']!;
    assessment.commissionMinor = totals['commissionMinor']!;
    assessment.merchantNetMinor = totals['merchantNetMinor']!;
    assessment.commissionStatus = deriveCommissionStatus(
      updatedLines.map(_lineMap),
      assessment.commissionStatus,
    );

    MerchantInvoice? invoice;
    InvoiceAdjustment? adjustment;
    MerchantCreditNote? creditNote;
    if (assessment.invoiceId != null) {
      invoice = _byId(_state.merchantInvoices, assessment.invoiceId!);
      if (invoice != null) {
        final result = _recordInvoiceRefundAdjustment(
          assessment: assessment,
          invoice: invoice,
          reversedMinor: plan.totalCommissionReversedMinor,
          refundId: refund.id,
        );
        adjustment = result.adjustment;
        creditNote = result.creditNote;
      }
    }

    LedgerJournal? refundJournal;
    final reversed = toMinor(plan.totalCommissionReversedMinor);
    if (payment.paymentMode == 'MODE_1_SPLIT') {
      refundJournal = _makeJournal(
        order.id,
        'Simulated provider refund and commission reversal',
        'Refund Payable (simulated)',
        plan.cash.refundMinor,
        [
          JournalCredit('Payment Clearing (simulated)', plan.cash.refundMinor),
          JournalCredit(
            'Void Commission Accrued (reversal)',
            plan.totalCommissionReversedMinor,
          ),
        ],
        extraDebits: [
          JournalCredit(
            'Void Commission Income (reversal)',
            plan.totalCommissionReversedMinor,
          ),
        ],
      );
    } else if (invoice?.invoiceStatus == 'PAID') {
      refundJournal = creditNote?.journalId == null
          ? null
          : _byId(_state.ledgerJournals, creditNote!.journalId!);
    } else {
      final receivableReversal = invoice == null
          ? reversed
          : toMinor(adjustment?.amountMinor ?? '0');
      if (receivableReversal > BigInt.zero) {
        refundJournal = _makeJournal(
          order.id,
          'Mode 2 merchant-confirmed refund — commission reversal only (customer cash settled off-platform)',
          'Void Commission Revenue (reversal)',
          receivableReversal.toString(),
          [
            JournalCredit(
              'Merchant Commission Receivable',
              receivableReversal.toString(),
            ),
          ],
        );
        adjustment?.journalId = refundJournal.id;
      } else if (creditNote?.journalId != null) {
        refundJournal = _byId(_state.ledgerJournals, creditNote!.journalId!);
      }
    }
    if (refundJournal != null) refundJournal.refundId = refund.id;
    refund.journalId = refundJournal?.id;
    refund.invoiceAdjustmentId = adjustment?.id;
    refund.creditNoteId = creditNote?.id;

    return RefundResult(
      refund: refund,
      plan: plan,
      invoiceAdjustment: adjustment,
      creditNote: creditNote,
      journal: refundJournal,
    );
  }

  @override
  Future<MerchantInvoice> generateInvoice(
    String businessId,
    List<String> assessmentIds,
  ) async {
    if (assessmentIds.isEmpty) {
      throw ArgumentError('Select at least one assessment');
    }
    if (assessmentIds.toSet().length != assessmentIds.length) {
      throw ArgumentError('Duplicate assessment selected for invoice');
    }
    final assessments = assessmentIds
        .map((id) => _byId(_state.commissionAssessments, id))
        .toList();
    if (assessments.any((a) => a == null)) {
      throw ArgumentError('Unknown assessment selected');
    }
    final typed = assessments.cast<CommissionAssessment>();
    if (typed.any((a) => a.businessId != businessId)) {
      throw ArgumentError('Assessment belongs to a different business');
    }
    final invalid = typed.firstWhere(
      (a) => !isAssessmentInvoiceable(_state, a, businessId: businessId),
      orElse: () => typed.first,
    );
    if (!isAssessmentInvoiceable(_state, invalid, businessId: businessId)) {
      final payment = _byId(_state.payments, invalid.paymentId);
      if (payment?.paymentMode != 'MODE_2_DIRECT') {
        throw StateError(
          'Mode 1 split assessments cannot be invoiced as merchant receivables',
        );
      }
      if (invalid.invoiceId != null) {
        throw StateError('Assessment has already been invoiced');
      }
      if (_summary(invalid)['fullyReversed'] == 'true') {
        throw StateError('Fully reversed assessments cannot be invoiced');
      }
      throw StateError(
        'Only accrued or partially reversed assessments can be invoiced (found ${invalid.commissionStatus})',
      );
    }

    final total = sumMinor(typed.map((a) => _summary(a)['remaining']!));
    final invoice = MerchantInvoice(
      id: _nextId(_state.merchantInvoices, 'invoice'),
      businessId: businessId,
      invoiceNumber:
          'INV-${(_state.merchantInvoices.length + 1).toString().padLeft(5, '0')}',
      assessmentIds: List<String>.from(assessmentIds),
      totalCommissionMinor: total,
      adjustmentsMinor: '0',
      creditAppliedMinor: '0',
      amountDueMinor: total,
      invoiceStatus: 'ISSUED',
      createdAt: _now(),
      currencyCode: typed.first.currencyCode,
    );
    _state.merchantInvoices.add(invoice);
    final applied = _applyMerchantCredits(invoice, total);
    if (applied > BigInt.zero) {
      invoice.creditAppliedMinor = applied.toString();
      invoice.amountDueMinor = (toMinor(total) - applied).toString();
      if (toMinor(invoice.amountDueMinor) == BigInt.zero) {
        invoice.invoiceStatus = 'CREDITED';
      }
    }
    for (final assessment in typed) {
      assessment.invoiceId = invoice.id;
      assessment.commissionStatus = 'INVOICED';
    }
    return invoice;
  }

  @override
  Future<MerchantInvoice> markInvoicePaid(String invoiceId) async {
    final invoice = _byId(_state.merchantInvoices, invoiceId);
    if (invoice == null) throw ArgumentError('Invoice not found');
    if (invoice.invoiceStatus == 'PAID') {
      throw StateError(
        'Invoice is already PAID; duplicate payment posting prevented',
      );
    }
    if (invoice.invoiceStatus == 'CREDITED') {
      throw StateError('Invoice has no amount due after credit application');
    }
    final due = toMinor(invoice.amountDueMinor);
    if (due <= BigInt.zero) {
      throw StateError(
        'Invoice has no amount due after adjustments; original gross cannot be collected',
      );
    }
    final alreadyPosted = _state.ledgerJournals.any(
      (j) => j.orderId == invoice.id && j.memo.contains('invoice payment'),
    );
    if (alreadyPosted) {
      throw StateError(
        'Invoice payment journal already posted; duplicate prevented',
      );
    }
    assertInvoiceTransition(invoice.invoiceStatus, 'PAID');
    invoice.invoiceStatus = 'PAID';
    invoice.paidAt = _now();
    invoice.paidAmountMinor = due.toString();
    for (final id in invoice.assessmentIds) {
      final assessment = _byId(_state.commissionAssessments, id);
      if (assessment != null &&
          [
            'INVOICED',
            'ACCRUED',
            'PARTIALLY_REVERSED',
          ].contains(assessment.commissionStatus)) {
        assessment.commissionStatus = 'PAID';
      }
    }
    final journal = _makeJournal(
      invoice.id,
      'Mode 2 invoice payment — simulated bank receipt',
      'Simulated Bank / Cash',
      due.toString(),
      [JournalCredit('Merchant Commission Receivable', due.toString())],
    );
    invoice.paymentJournalId = journal.id;
    return invoice;
  }

  @override
  Future<void> setActiveRole(DemoRole role) async => _state.activeRole = role;

  @override
  Future<void> setActiveMember(String memberId) async =>
      _state.activeMemberId = memberId;

  @override
  Future<void> setActiveBusiness(String businessId) async =>
      _state.activeBusinessId = businessId;
}

/// Result of beginning an idempotent operation: either a completed record to
/// replay, or a claim the caller must complete or fail.
class _IdempotencyOutcome {
  _IdempotencyOutcome.replay(IdempotencyRecord record)
    : completed = record,
      claim = null;

  _IdempotencyOutcome.claimed(IdempotencyRecord claimed)
    : claim = claimed,
      completed = null;

  final IdempotencyRecord? completed;
  final IdempotencyRecord? claim;

  bool get isReplay => completed != null;
}

/// Minimal in-memory transaction for one repository operation.
///
/// Mutations are applied immediately and an inverse is recorded, so code inside
/// the transaction keeps reading its own writes (staging a list append would hide
/// the row from the very next query). [rollback] replays the inverses in reverse
/// order, which restores every list and every mutated field.
///
/// This makes a single mock operation atomic against exceptions. It is NOT a
/// database transaction: it offers no isolation between concurrent operations and
/// no durability. Those remain Gate 2 obligations.
class _MutationTxn {
  final List<void Function()> _undo = <void Function()>[];

  /// Appends [value] and records its removal as the inverse. Entities do not
  /// override `==`, so removal is by identity and cannot delete a lookalike row.
  void add<T>(List<T> list, T value) {
    list.add(value);
    _undo.add(() => list.remove(value));
  }

  /// Applies a field write and records the previous value as the inverse.
  void mutate(void Function() apply, void Function() revert) {
    apply();
    _undo.add(revert);
  }

  /// Accepts every recorded mutation.
  void commit() => _undo.clear();

  /// Reverts every recorded mutation, most recent first.
  void rollback() {
    for (var index = _undo.length - 1; index >= 0; index--) {
      _undo[index]();
    }
    _undo.clear();
  }
}
