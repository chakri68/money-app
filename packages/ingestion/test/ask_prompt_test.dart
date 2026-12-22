// All names in this file are synthetic test data.
import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

void main() {
  const categories = [
    'food',
    'groceries',
    'transport',
    'shopping',
    'bills',
    'subscriptions',
    'investments',
    'transfers',
    'income',
    'other',
  ];

  test('the longest message stays far below the SMS prompt cap', () {
    final payees = [for (var i = 0; i < 60; i++) 'Shop $i Synthetic Merchant With A Long Name Tail'];
    final notes = [for (var i = 0; i < 30; i++) 'Synthetic note $i that runs on for a good while longer'];
    final message = askMessage(
      'x' * 500,
      today: DateTime(2026, 12, 4),
      categories: categories,
      payees: payees,
      notes: notes,
    );
    final length = askSystemPrompt.length + message.length;
    expect(length, lessThanOrEqualTo(askPromptMaxChars), reason: '$length');
    expect(askPromptMaxChars, lessThan(smsExtractPromptMaxChars * 2 ~/ 3));
    expect(RegExp(r'Payees: (.*)').firstMatch(message)![1]!.split(', '), hasLength(askPromptMaxPayees));
    expect(RegExp(r'Notes: (.*)').firstMatch(message)![1]!.split('; '), hasLength(askPromptMaxNotes));
  });

  test('notes: cleaned, each once, and no Notes line without any', () {
    final m = askMessage(
      'the trip',
      today: DateTime(2027, 1, 1),
      categories: const ['food'],
      payees: const ['Acme'],
      notes: const ['Goa trip', 'Goa trip', 'rent; march', '  '],
    );
    expect(m, contains('Notes: Goa trip; rent  march\n'.replaceAll('  ', ' ')));
    expect(askMessage('x', today: DateTime(2027), categories: const [], payees: const []), isNot(contains('Notes:')));
  });

  test('the message: date and weekday, categories, payees cleaned, the question', () {
    final m = askMessage(
      ' how much on\nAcme this month ',
      today: DateTime(2027, 1, 1),
      categories: const ['food', 'bills'],
      payees: const ['Acme, Foods', 'Acme, Foods', 'Cafe\nDel'],
    );
    expect(
      m,
      'Today: 2027-01-01 (Friday)\nCategories: food, bills\nPayees: Acme Foods, Cafe Del\nQ: how much on Acme this month',
    );
  });

  test('the examples in the prompt are queries the app reads (parseModelJson)', () {
    final lines = askSystemPrompt.split('\n').where((l) => l.startsWith('{'));
    expect(lines, hasLength(5));
    for (final l in lines) {
      expect(parseModelJson(l), isNotNull, reason: l);
    }
  });
}
