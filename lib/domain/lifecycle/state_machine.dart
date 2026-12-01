/// Explicit state transitions. loosely assigning a status string is not
/// permitted by the mock repository for financially meaningful changes.
const Map<String, Set<String>> _orderTransitions = {
  'DRAFT': {'AWAITING_PAYMENT', 'CANCELLED', 'EXPIRED'},
  'AWAITING_PAYMENT': {'PAID', 'CANCELLED', 'EXPIRED'},
  'PAID': {'PARTIALLY_REFUNDED', 'REFUNDED', 'DISPUTED'},
  'PARTIALLY_REFUNDED': {'PARTIALLY_REFUNDED', 'REFUNDED', 'DISPUTED'},
  'REFUNDED': {},
  'DISPUTED': {'PARTIALLY_REFUNDED', 'REFUNDED'},
  'CANCELLED': {},
  'EXPIRED': {},
};

const Map<String, Set<String>> _invoiceTransitions = {
  'ISSUED': {'ADJUSTED', 'PAID', 'CREDITED'},
  'ADJUSTED': {'ADJUSTED', 'PAID', 'CREDITED'},
  'CREDITED': {},
  'PAID': {},
};

const Map<String, Set<String>> _allocationTransitions = {
  'PENDING': {'PROCESSING', 'RECONCILIATION_REQUIRED', 'SETTLED'},
  'PROCESSING': {'SETTLED', 'RECONCILIATION_REQUIRED'},
  'RECONCILIATION_REQUIRED': {'SETTLED'},
  'SETTLED': {},
};

void assertOrderTransition(String from, String to) =>
    _assert(_orderTransitions, 'order', from, to);
void assertInvoiceTransition(String from, String to) =>
    _assert(_invoiceTransitions, 'invoice', from, to);
void assertAllocationTransition(String from, String to) =>
    _assert(_allocationTransitions, 'allocation', from, to);

void _assert(
  Map<String, Set<String>> table,
  String entity,
  String from,
  String to,
) {
  final allowed = table[from] ?? const <String>{};
  if (!allowed.contains(to)) {
    throw StateError('Invalid $entity transition: $from -> $to');
  }
}
