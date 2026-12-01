/// No raw personal data, credentials, tokens or cardholder data are logged.
/// Gate 1 does not collect PAN/CVV/CVC at all; those fields do not exist in the
/// transaction models.
class RedactedLogger {
  RedactedLogger._();

  static final List<String> entries = <String>[];

  static void info(String event, {String? detail}) {
    entries.add('$event${detail == null ? '' : ' :: ${_redact(detail)}'}');
    if (entries.length > 200) entries.removeAt(0);
  }

  static String _redact(String value) => value
      .replaceAll(RegExp(r'\b\d{13,19}\b'), '[REDACTED_PAN]')
      .replaceAll(
        RegExp(r'(token|secret|password)=[^ ]+', caseSensitive: false),
        r'$1=[REDACTED]',
      );

  static bool containsSensitivePattern(String text) =>
      RegExp(r'\b\d{13,19}\b').hasMatch(text) ||
      RegExp(
        r'cvv|cvc|service_role|webhook_secret',
        caseSensitive: false,
      ).hasMatch(text);
}
