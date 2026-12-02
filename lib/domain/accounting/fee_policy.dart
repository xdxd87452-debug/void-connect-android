const List<String> allowedFeeBearerPolicies = [
  'PLATFORM',
  'MERCHANT',
  'CUSTOMER',
  'SHARED',
  'UNSPECIFIED',
];

/// PARTNER_FEE_POLICY > GLOBAL_FEE_POLICY > UNSPECIFIED.
/// This resolves who *would* bear a provider fee. It does not assert that any
/// fee was actually charged or settled.
String resolveFeeBearerPolicy({
  String? partnerFeeBearerPolicy,
  String? globalFeeBearerPolicy,
}) {
  final resolved =
      partnerFeeBearerPolicy ?? globalFeeBearerPolicy ?? 'UNSPECIFIED';
  if (!allowedFeeBearerPolicies.contains(resolved)) {
    throw ArgumentError('Unsupported fee bearer policy: $resolved');
  }
  return resolved;
}
