/// Explicit trust-boundary labels. These are statements of fact about Gate 1,
/// not claims of production security controls.
class DemoBoundary {
  static const String label = 'DEMO / PROTOTYPE ONLY';
  static const String moneyNotice =
      'Simulated transactions do not move real money. No payment provider, '
      'bank settlement, or authoritative backend is connected.';
  static const String roleNotice =
      'Role switching is a demo navigation aid. It is NOT authentication or '
      'authorization.';
  static const String qrNotice =
      'Demo QR tokens are local placeholders, not live credentials.';
  static const String journalNotice =
      'Journals are illustrative, balanced, and marked SIMULATED_DEMO_ONLY.';
  static const String entitlementNotice =
      'Entitlement decisions are local mock evaluations. Offline perk '
      'redemption is not supported.';

  static const List<String> all = [
    label,
    moneyNotice,
    roleNotice,
    qrNotice,
    journalNotice,
    entitlementNotice,
  ];
}
