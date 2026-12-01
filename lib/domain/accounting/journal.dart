import '../currency/currency.dart';

const String simulatedMark = 'SIMULATED_DEMO_ONLY';

/// A journal is only valid as a complete transaction. Individual postings are
/// never authoritative and cannot be created independently through the mock
/// repository interface.
class BalancedJournal {
  const BalancedJournal({
    required this.orderId,
    required this.memo,
    required this.debitAccount,
    required this.debitAmountMinor,
    required this.creditPostings,
    this.extraDebits,
    this.currencyCode = 'VND',
  });

  final String orderId;
  final String memo;
  final String debitAccount;
  final String debitAmountMinor;
  final List<JournalCredit> creditPostings;
  final List<JournalCredit>? extraDebits;
  final String currencyCode;
}

class JournalCredit {
  const JournalCredit(this.account, this.amountMinor);
  final String account;
  final String amountMinor;
}

/// Validate that the complete journal balances before it can be recorded.
Map<String, dynamic> buildBalancedJournal(BalancedJournal request) {
  final debit = toMinor(request.debitAmountMinor, 'debitAmountMinor');
  if (debit <= BigInt.zero) {
    throw ArgumentError('Journal debit must be greater than zero');
  }
  var debitTotal = debit;
  var creditTotal = BigInt.zero;
  final postings = <Map<String, dynamic>>[
    {
      'account': request.debitAccount,
      'side': 'DEBIT',
      'amountMinor': debit.toString(),
      'currencyCode': request.currencyCode,
    },
  ];
  for (final extra in request.extraDebits ?? const <JournalCredit>[]) {
    final amount = toMinor(extra.amountMinor, 'extraDebitAmountMinor');
    if (amount <= BigInt.zero) {
      throw ArgumentError('Journal debit must be greater than zero');
    }
    debitTotal += amount;
    postings.add({
      'account': extra.account,
      'side': 'DEBIT',
      'amountMinor': amount.toString(),
      'currencyCode': request.currencyCode,
    });
  }
  for (final credit in request.creditPostings) {
    final amount = toMinor(credit.amountMinor, 'creditAmountMinor');
    if (amount <= BigInt.zero) {
      throw ArgumentError('Journal credit must be greater than zero');
    }
    creditTotal += amount;
    postings.add({
      'account': credit.account,
      'side': 'CREDIT',
      'amountMinor': amount.toString(),
      'currencyCode': request.currencyCode,
    });
  }
  if (debitTotal != creditTotal) {
    throw StateError(
      'Unbalanced journal: debit $debitTotal does not equal credits $creditTotal',
    );
  }
  return {
    'memo': request.memo,
    'mark': simulatedMark,
    'postings': postings,
    'currencyCode': request.currencyCode,
  };
}

/// Invariant helpers used by accounting tests and mock state checks.
BigInt sideTotal(Iterable<Map<String, dynamic>> postings, String side) =>
    toMinor(
      sumMinor(
        postings
            .where((p) => p['side'] == side)
            .map((p) => p['amountMinor'] as Object),
      ),
    );
