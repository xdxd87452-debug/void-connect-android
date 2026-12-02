import '../entities/entities.dart';
import '../enums/enums.dart';

/// Repository/domain-level verification snapshot over seeded state. This is the
/// Gate 1 equivalent of the reference `verificationSnapshot` selector.
EntitlementSnapshot verificationSnapshot(
  AppState state,
  String memberId, {
  bool requirePosVerification = true,
  DateTime? now,
}) {
  final member = byId(state.members, memberId);
  Membership? membership;
  for (final m in state.memberships) {
    if (m.memberId == memberId) {
      membership = m;
      break;
    }
  }
  MembershipCard? card;
  for (final c in state.membershipCards) {
    if (c.memberId == memberId) {
      card = c;
      break;
    }
  }
  QrToken? token;
  if (card != null) {
    for (final t in state.qrTokens) {
      if (t.cardId == card.id &&
          t.status == 'ACTIVE' &&
          (t.expiresAt == null ||
              (now ?? DateTime.now()).toUtc().toIso8601String().compareTo(
                    t.expiresAt!,
                  ) <
                  0)) {
        token = t;
        break;
      }
    }
  }
  return evaluateEntitlement(
    memberExists: member != null,
    memberStatus: member?.status,
    membershipStatus: membership?.status,
    validFrom: membership?.validFrom,
    validUntil: membership?.validUntil,
    cardStatus: card?.status,
    tokenStatus: token?.status ?? (card == null ? null : 'REVOKED'),
    requirePosVerification: requirePosVerification,
    now: now,
  );
}

/// Five independent checks. A successful identity scan never consumes a perk.
class EntitlementSnapshot {
  const EntitlementSnapshot({
    required this.identityVerified,
    required this.qrValid,
    required this.membershipActive,
    required this.cardActive,
    required this.offersEligible,
    required this.posVerificationActive,
    required this.reasons,
  });
  final bool identityVerified;
  final bool qrValid;
  final bool membershipActive;
  final bool cardActive;
  final bool offersEligible;
  final bool posVerificationActive;
  final List<String> reasons;
}

EntitlementSnapshot evaluateEntitlement({
  required bool memberExists,
  required String? memberStatus,
  required String? membershipStatus,
  required String? validFrom,
  required String? validUntil,
  required String? cardStatus,
  required String? tokenStatus,
  bool requirePosVerification = false,
  DateTime? now,
}) {
  final today = (now ?? DateTime.now()).toUtc().toIso8601String().substring(
    0,
    10,
  );
  final identityVerified = memberExists;
  final memberActive = memberStatus == MemberStatus.ACTIVE.name;
  final membershipActive = membershipStatus == MembershipStatus.ACTIVE.name;
  final dateValid =
      (validFrom == null || today.compareTo(validFrom) >= 0) &&
      (validUntil == null || today.compareTo(validUntil) <= 0);
  final qrValid = tokenStatus == TokenStatus.ACTIVE.name;
  final cardActive = cardStatus == CardStatus.ACTIVE.name;
  final entitlementActive = memberActive && membershipActive && dateValid;
  final pos = entitlementActive && cardActive && qrValid;
  final reasons = <String>[
    if (!identityVerified) 'member not found',
    if (!memberActive) 'member not active',
    if (!membershipActive) 'membership not active',
    if (!dateValid) 'membership not valid on current date',
    if (requirePosVerification && !cardActive) 'card not active',
    if (requirePosVerification && !qrValid) 'QR token not active',
  ];
  return EntitlementSnapshot(
    identityVerified: identityVerified,
    qrValid: qrValid,
    membershipActive: membershipActive,
    cardActive: cardActive,
    offersEligible: requirePosVerification ? pos : entitlementActive,
    posVerificationActive: pos,
    reasons: reasons,
  );
}
