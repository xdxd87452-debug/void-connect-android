import '../../domain/accounting/journal.dart';
import '../../domain/commission/commission.dart';
import '../../domain/currency/currency.dart';
import '../../domain/entities/entities.dart';
import '../../domain/entitlements/entitlement.dart';
import '../../domain/enums/enums.dart';
import '../../domain/financial_engine/refund.dart';
import '../../domain/lifecycle/state_machine.dart';
import '../../domain/validation/rate.dart';
import '../interfaces/app_repository.dart';
import 'seed.dart';

/// Deterministic in-memory mock. It is intentionally explicit that no database
/// transaction, row lock, RLS policy or concurrency guarantee exists here.
class MockAppRepository implements AppRepository {
  MockAppRepository({AppState? initialState})
    : _state = initialState ?? createSeedState();

  AppState _state;
  int _tokenSequence = 0;
  final Set<String> _redemptionReferences = <String>{};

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
    _state.ledgerJournals.add(journal);
    return journal;
  }

  @override
  Future<void> resetDemoData() async {
    _state = createSeedState();
    _redemptionReferences.clear();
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

  EntitlementSnapshot _entitlement(String memberId, {bool requirePos = false}) {
    final member = _byId(_state.members, memberId);
    final membership = _state.memberships.cast<Membership?>().firstWhere(
      (m) => m?.memberId == memberId,
      orElse: () => null,
    );
    final card = _state.membershipCards.cast<MembershipCard?>().firstWhere(
      (c) => c?.memberId == memberId,
      orElse: () => null,
    );
    final token = card == null
        ? null
        : _state.qrTokens.cast<QrToken?>().firstWhere(
            (t) => t?.cardId == card.id && t?.status == 'ACTIVE',
            orElse: () => null,
          );
    return evaluateEntitlement(
      memberExists: member != null,
      memberStatus: member?.status,
      membershipStatus: membership?.status,
      validFrom: membership?.validFrom,
      validUntil: membership?.validUntil,
      cardStatus: card?.status,
      tokenStatus: token?.status,
      requirePosVerification: requirePos,
    );
  }

  /// Benefit redemption is a separate operation with a unique reference. A
  /// verification scan alone never consumes the benefit.
  @override
  Future<String?> redeemBenefit({
    required String memberId,
    required String businessId,
    required String redemptionReference,
  }) async {
    final entitlement = _entitlement(memberId, requirePos: true);
    if (!entitlement.offersEligible) {
      throw StateError(
        'Perk eligibility denied: ${entitlement.reasons.join(', ')}',
      );
    }
    if (_redemptionReferences.contains(redemptionReference)) {
      throw StateError('Duplicate benefit redemption reference');
    }
    _redemptionReferences.add(redemptionReference);
    return redemptionReference;
  }

  @override
  Future<void> setGlobalDefaultRate(Object rateBps) async {
    _state.config.globalDefaultRateBps = assertRateBps(
      rateBps,
      'global default rate',
    ).toString();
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

  @override
  Future<TransactionResult> submitTransaction({
    String? intentKey,
    String? existingOrderId,
    String orderKind = 'CART',
    String? memberId,
    required String businessId,
    String mode = 'MODE_1_SPLIT',
    List<QuoteLineInput> lines = const [],
    String description = '',
    Object providerFeeMinor = '0',
    String providerFeeBearer = 'UNSPECIFIED',
    bool simulateMerchantAllocationFailure = false,
  }) async {
    final key = intentKey ?? createIdempotencyKey('intent');
    final previous = _state.idempotencyKeys[key];
    if (previous != null) {
      return TransactionResult(
        ok: true,
        reused: true,
        order: _byId(_state.orders, previous.orderId),
        payment: previous.paymentId == null
            ? null
            : _byId(_state.payments, previous.paymentId!),
        assessment: null,
      );
    }
    if (lines.isEmpty) throw ArgumentError('At least one line is required');
    final business = _byId(_state.businesses, businessId);
    if (business == null || business.status != 'APPROVED') {
      throw StateError('Only approved partner businesses can transact');
    }
    if (lines.any((l) => l.currencyCode != business.currencyCode)) {
      throw StateError('Mixed-currency carts are not supported in Gate 1');
    }

    var order = existingOrderId == null
        ? null
        : _byId(_state.orders, existingOrderId);
    final successful = order == null
        ? null
        : _state.payments.cast<Payment?>().firstWhere(
            (p) => p?.orderId == order?.id && p?.paymentStatus == 'SUCCEEDED',
            orElse: () => null,
          );
    if (successful != null) {
      return TransactionResult(
        ok: true,
        reused: true,
        order: order,
        payment: successful,
        assessment: null,
      );
    }

    var effectiveLines = lines;
    if (order != null) {
      if (businessId != order.businessId || memberId != order.memberId) {
        throw StateError(
          'Retry business/member does not match the existing draft order; start a new transaction',
        );
      }
      effectiveLines = order.quoteLines;
    }
    final quote = quoteCart(effectiveLines);
    if (order != null &&
        toMinor(quote.customerPayableMinor) !=
            toMinor(order.customerPayableMinor)) {
      throw StateError(
        'Retry cannot change the frozen customer payable amount; start a new transaction',
      );
    }
    final now = _now();
    if (order == null) {
      order = Order(
        id: _nextId(_state.orders, 'order'),
        displayId:
            'VC-${(241 + _state.orders.length).toString().padLeft(6, '0')}',
        orderKind: orderKind,
        memberId: memberId,
        businessId: businessId,
        subtotalMinor: quote.subtotalMinor,
        memberDiscountMinor: quote.memberDiscountMinor,
        commissionBaseMinor: quote.commissionBaseMinor,
        customerPayableMinor: quote.customerPayableMinor,
        orderStatus: 'AWAITING_PAYMENT',
        createdAt: now,
        idempotencyKey: key,
        description: description,
        quoteLines: lines,
        currencyCode: business.currencyCode,
      );
      _state.orders.add(order);
    }

    final activeOrder = order;
    if (_state.orderItems.where((i) => i.orderId == activeOrder.id).isEmpty) {
      for (var index = 0; index < quote.lines.length; index++) {
        final quoted = quote.lines[index];
        _state.orderItems.add(
          OrderItem(
            id: '${activeOrder.id}-oi-$index',
            orderId: activeOrder.id,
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
    final storedItems = _state.orderItems
        .where((i) => i.orderId == activeOrder.id)
        .toList();

    final level = mode == 'MODE_1_SPLIT'
        ? 'PROVIDER_VERIFIED'
        : 'MERCHANT_CONFIRMED';
    final payment = Payment(
      id: _nextId(_state.payments, 'pay'),
      orderId: activeOrder.id,
      paymentMode: mode,
      amountMinor: quote.customerPayableMinor,
      providerFeeMinor: toMinor(providerFeeMinor).toString(),
      providerFeeBearer: providerFeeBearer,
      verificationLevel: level,
      paymentStatus: 'SUCCEEDED',
      originalRefundableMinor: quote.customerPayableMinor,
      cumulativeRefundedMinor: '0',
      remainingRefundableMinor: quote.customerPayableMinor,
      createdAt: now,
      currencyCode: business.currencyCode,
    );
    _state.payments.add(payment);
    _state.paymentAttempts.add(
      PaymentAttempt(
        id: _nextId(_state.paymentAttempts, 'attempt'),
        orderId: activeOrder.id,
        outcome: 'SUCCEEDED',
        paymentId: payment.id,
        paymentMode: mode,
        idempotencyKey: key,
        createdAt: now,
        reason: null,
      ),
    );

    var voidAllocationStatus = 'ACCRUED';
    if (mode == 'MODE_1_SPLIT') {
      _state.paymentAllocations.add(
        PaymentAllocation(
          id: '${payment.id}-alloc-void',
          paymentId: payment.id,
          beneficiaryType: 'VOID',
          expectedAmountMinor: quote.commissionMinor,
          actualAmountMinor: quote.commissionMinor,
          allocationStatus: 'SETTLED',
          failureReason: null,
          updatedAt: now,
          currencyCode: business.currencyCode,
        ),
      );
      _state.paymentAllocations.add(
        PaymentAllocation(
          id: '${payment.id}-alloc-merchant',
          paymentId: payment.id,
          beneficiaryType: 'MERCHANT',
          expectedAmountMinor: quote.merchantNetMinor,
          actualAmountMinor: '0',
          allocationStatus: simulateMerchantAllocationFailure
              ? 'RECONCILIATION_REQUIRED'
              : 'SETTLED',
          failureReason: simulateMerchantAllocationFailure
              ? 'Provider failed to complete merchant allocation'
              : null,
          updatedAt: now,
          currencyCode: business.currencyCode,
        ),
      );
      voidAllocationStatus = 'PAID';
    }

    final assessment = CommissionAssessment(
      id: _nextId(_state.commissionAssessments, 'assessment'),
      orderId: activeOrder.id,
      paymentId: payment.id,
      businessId: businessId,
      commissionBaseMinor: quote.commissionBaseMinor,
      commissionMinor: quote.commissionMinor,
      merchantNetMinor: quote.merchantNetMinor,
      commissionStatus: mode == 'MODE_2_DIRECT'
          ? 'ACCRUED'
          : voidAllocationStatus,
      createdAt: now,
      currencyCode: business.currencyCode,
    );
    _state.commissionAssessments.add(assessment);

    for (var index = 0; index < quote.lines.length; index++) {
      final quoted = quote.lines[index];
      _state.commissionAssessmentLines.add(
        assessmentLineFromMap(
          buildAssessmentLine(
            id: '${assessment.id}-line-$index',
            assessmentId: assessment.id,
            orderItemId: storedItems[index].id,
            commissionCategoryIdSnapshot: quoted.commissionCategoryIdSnapshot,
            rateBpsSnapshot: quoted.rateBpsSnapshot,
            rateSource: quoted.rateSourceSnapshot,
            commissionBaseMinor: quoted.lineCommissionBaseMinor,
            currencyCode: business.currencyCode,
          ),
        ),
      );
    }

    if (mode == 'MODE_1_SPLIT') {
      _makeJournal(
        activeOrder.id,
        'Mode 1 split capture — simulated clearing',
        'Payment Clearing (simulated)',
        quote.customerPayableMinor,
        [
          JournalCredit('Void Commission Income', quote.commissionMinor),
          JournalCredit('Merchant Payable', quote.merchantNetMinor),
        ],
      );
    } else {
      _makeJournal(
        activeOrder.id,
        'Mode 2 direct — merchant confirmation, commission receivable only',
        'Merchant Commission Receivable',
        quote.commissionMinor,
        [JournalCredit('Void Commission Revenue', quote.commissionMinor)],
      );
    }

    assertOrderTransition('AWAITING_PAYMENT', 'PAID');
    activeOrder.orderStatus = 'PAID';
    _state.idempotencyKeys[key] = IdempotencyRecord(
      status: 'SUCCEEDED',
      orderId: activeOrder.id,
      paymentId: payment.id,
      createdAt: now,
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
  Future<Order> createDraftOrder({
    required String orderKind,
    required String memberId,
    required String businessId,
    required List<QuoteLineInput> lines,
    required String description,
  }) async {
    final quote = quoteCart(lines);
    final order = Order(
      id: _nextId(_state.orders, 'order'),
      displayId:
          'VC-${(241 + _state.orders.length).toString().padLeft(6, '0')}',
      orderKind: orderKind,
      memberId: memberId,
      businessId: businessId,
      subtotalMinor: quote.subtotalMinor,
      memberDiscountMinor: quote.memberDiscountMinor,
      commissionBaseMinor: quote.commissionBaseMinor,
      customerPayableMinor: quote.customerPayableMinor,
      orderStatus: 'AWAITING_PAYMENT',
      createdAt: _now(),
      idempotencyKey: null,
      description: description,
      quoteLines: lines,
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

  @override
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

  bool _isInvoiceable(CommissionAssessment? assessment, String? businessId) {
    if (assessment == null) return false;
    if (assessment.invoiceId != null) return false;
    if (businessId != null && assessment.businessId != businessId) return false;
    final payment = _byId(_state.payments, assessment.paymentId);
    if (payment?.paymentMode != 'MODE_2_DIRECT') return false;
    if (![
      'ACCRUED',
      'PARTIALLY_REVERSED',
    ].contains(assessment.commissionStatus)) {
      return false;
    }
    final summary = _summary(assessment);
    if (summary['fullyReversed'] == 'true') return false;
    if (toMinor(summary['remaining']!) <= BigInt.zero) return false;
    return true;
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
      (a) => !_isInvoiceable(a, businessId),
      orElse: () => typed.first,
    );
    if (!_isInvoiceable(invalid, businessId)) {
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
