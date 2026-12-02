import '../../domain/currency/currency.dart';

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
  clientActionRejected,
}

/// The complete set of loggable metadata fields. This enum is the allowlist:
/// because [LogFields] is the only way to build field values, a caller cannot
/// invent a field name at runtime, and a field removed here stops compiling.
enum LogField {
  status,
  mode,
  reasonCode,
  currencyCode,
  businessId,
  operation,
  kind,
  outcome,
}

/// Closed value allowlists per field. Values outside these sets are rejected
/// rather than logged, so no free-form string can reach a log record.
const Set<String> _statuses = {
  'SUCCEEDED',
  'FAILED',
  'PENDING',
  'PROCESSING',
  'SETTLED',
  'RECONCILIATION_REQUIRED',
  'PROVIDER_EVENT_RECORDED',
  'REDEEMED',
  'REJECTED',
  'ACCEPTED',
  'REPLAYED',
  'CONFLICT',
  'PAID',
  'ISSUED',
  'ADJUSTED',
  'CREDITED',
  'DISPUTED',
  'REFUNDED',
  'PARTIALLY_REFUNDED',
};

const Set<String> _modes = {'MODE_1_SPLIT', 'MODE_2_DIRECT'};

const Set<String> _operations = {
  'APP_START',
  'DEMO_CAPTURE',
  'DEMO_MERCHANT_ATTESTED',
  'DEMO_REDEMPTION',
  'PROVIDER_ROUTING',
  'SYSTEM_SETTLEMENT',
  'ADMIN_REPORT',
};

const Set<String> _outcomes = {
  'ACCEPTED',
  'REJECTED',
  'REDEEMED',
  'REPLAYED',
  'CONFLICT',
  'LIMIT_REACHED',
  'REFERENCE_REUSED',
  'TOKEN_VALID',
  'TOKEN_INVALID',
};

const Set<String> _kinds = {'CART', 'QUICK_CHARGE'};

final RegExp _reasonCodePattern = RegExp(r'^[A-Z][A-Z0-9_]{2,39}$');
// A business id is a lowercase slug that must contain at least one letter. The
// letter requirement is deliberate: a bare digit string (a card number, a phone
// number) must not be loggable through this field.
final RegExp _businessIdPattern = RegExp(
  r'^(?=.*[a-z])[a-z0-9][a-z0-9-]{1,39}$',
);

/// Typed builder for structured log metadata.
///
/// Every setter validates immediately and throws [ArgumentError] on a value
/// outside its closed allowlist. There is no generic `field(name, value)` entry
/// point, so unknown keys and free-form text are unrepresentable.
class LogFields {
  final Map<LogField, String> _values = <LogField, String>{};

  Map<LogField, String> build() => Map.unmodifiable(_values);

  LogFields _closed(LogField field, String value, Set<String> allowed) {
    if (!allowed.contains(value)) {
      throw ArgumentError('Rejected log value for ${field.name}');
    }
    _values[field] = value;
    return this;
  }

  LogFields status(String value) => _closed(LogField.status, value, _statuses);

  LogFields mode(String value) => _closed(LogField.mode, value, _modes);

  LogFields operation(String value) =>
      _closed(LogField.operation, value, _operations);

  LogFields outcome(String value) =>
      _closed(LogField.outcome, value, _outcomes);

  LogFields kind(String value) => _closed(LogField.kind, value, _kinds);

  /// Upper-snake reason codes only. This deliberately cannot carry an email,
  /// phone number, member number, token or card number.
  LogFields reasonCode(String value) {
    if (!_reasonCodePattern.hasMatch(value)) {
      throw ArgumentError('Rejected log value for reasonCode');
    }
    _values[LogField.reasonCode] = value;
    return this;
  }

  LogFields business(String value) {
    if (!_businessIdPattern.hasMatch(value)) {
      throw ArgumentError('Rejected log value for businessId');
    }
    _values[LogField.businessId] = value;
    return this;
  }

  /// Currency is validated against the central registry, so only configured
  /// codes can be logged and an arbitrary three-letter string is rejected.
  LogFields currency(Object? value) {
    final code = CurrencyCode.tryOf(value);
    if (code == null) {
      throw ArgumentError('Rejected log value for currencyCode');
    }
    _values[LogField.currencyCode] = code.code;
    return this;
  }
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

  static const int maxEntries = 200;

  static final List<StructuredLogRecord> entries = <StructuredLogRecord>[];

  /// Emits one structured record. The only inputs are an enumerated event and
  /// already-validated typed fields, so nothing here can log caller text.
  static void info(DemoLogEvent event, [LogFields? fields]) {
    final typed = fields?.build() ?? const <LogField, String>{};
    final normalized = <String, String>{
      for (final entry in typed.entries) entry.key.name: entry.value,
    };
    entries.add(
      StructuredLogRecord(
        event: event,
        fields: Map.unmodifiable(normalized),
        emittedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );
    if (entries.length > maxEntries) entries.removeAt(0);
  }

  static String renderedEntries() =>
      entries.map((record) => record.rendered).join('\n');
}
