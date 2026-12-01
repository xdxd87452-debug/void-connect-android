/// Allowlisted structured diagnostics for the untrusted Flutter client.
///
/// Gate 1 logs are local, non-authoritative diagnostics. They are NOT a durable
/// or tamper-evident audit system. Only enumerated event types and constrained
/// metadata fields are accepted; arbitrary messages and raw exception text are
/// rejected before anything is emitted.
enum DemoLogEvent {
  appStart,
  transactionCaptured,
  routingAcknowledged,
  voidSettled,
  merchantSettled,
  invoiceIssued,
  invoicePaid,
  refundExecuted,
  creditApplied,
  qrVerified,
  benefitRedeemed,
  demoReset,
}

class StructuredLogRecord {
  const StructuredLogRecord({
    required this.event,
    required this.fields,
    required this.emittedAt,
  });
  final DemoLogEvent event;
  final Map<String, String> fields;
  final String emittedAt;

  Map<String, dynamic> toJson() => {
    'event': event.name,
    'fields': fields,
    'emittedAt': emittedAt,
  };

  String get rendered =>
      '${event.name}:${fields.entries.map((e) => '${e.key}=${e.value}').join(',')}';
}

class RedactedLogger {
  RedactedLogger._();

  static const Set<String> _allowedFields = {
    'status',
    'mode',
    'reasonCode',
    'currencyCode',
    'businessId',
    'operation',
    'kind',
    'outcome',
  };

  static final List<StructuredLogRecord> entries = <StructuredLogRecord>[];

  static void info(
    DemoLogEvent event, {
    Map<String, Object?> fields = const {},
  }) {
    final normalized = <String, String>{};
    for (final entry in fields.entries) {
      if (!_allowedFields.contains(entry.key)) {
        throw ArgumentError('Rejected log field: ${entry.key}');
      }
      final value = entry.value;
      if (value == null) continue;
      final text = value.toString();
      final pattern = entry.key == 'currencyCode'
          ? RegExp(r'^[A-Z]{3}$')
          : entry.key == 'businessId'
          ? RegExp(r'^[a-z0-9-]{1,40}$')
          : RegExp(r'^(?=.*[A-Z])[A-Z0-9_]{1,40}$');
      if (!pattern.hasMatch(text)) {
        throw ArgumentError('Rejected log value for ${entry.key}');
      }
      normalized[entry.key] = text;
    }
    entries.add(
      StructuredLogRecord(
        event: event,
        fields: Map.unmodifiable(normalized),
        emittedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );
    if (entries.length > 200) entries.removeAt(0);
  }

  static String renderedEntries() =>
      entries.map((record) => record.rendered).join('\n');
}
