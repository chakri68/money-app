import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  final history = [
    pay('1', DateTime(2026, 11, 1, 12), 20000, payee: 'grocer'),
    pay('2', DateTime(2026, 11, 8, 12), 22000, payee: 'grocer'),
    pay('3', DateTime(2026, 11, 15, 12), 18000, payee: 'grocer'),
    pay('4', DateTime(2026, 11, 22, 12), 21000, payee: 'grocer'),
  ];

  test('new payee', () {
    final a = scoreAnomaly(pay('n', DateTime(2026, 12, 1, 12), 100, payee: 'stranger'), history);
    expect(a.reasons, [AnomalyReason.newPayee]);
    expect(a.usualMinor, isNull);
  });

  test('no payee key: never "new"', () {
    expect(scoreAnomaly(pay('n', DateTime(2026, 12, 1, 12), 100), history).unusual, isFalse);
  });

  test('far above the usual (median and MAD)', () {
    final ok = scoreAnomaly(pay('n', DateTime(2026, 12, 1, 12), 25000, payee: 'grocer'), history);
    expect(ok.reasons, isEmpty);
    expect(ok.usualMinor, 20500);
    final far = scoreAnomaly(pay('n', DateTime(2026, 12, 1, 12), 90000, payee: 'grocer'), history);
    expect(far.reasons, [AnomalyReason.farAboveUsual]);
    expect(far.history, 4);
    expect(far.percentOfUsual, 439);
    expect(far.spreadsAbove, 16, reason: '(90000 - 20500) / max(1.5 x 1500, 20500 / 5)');
    expect(ok.spreadsAbove, 1);
  });

  test('a steady series (MAD 0) does not flag a small rise', () {
    final steady = [for (var i = 0; i < 4; i++) pay('s$i', DateTime(2026, 8 + i, 5, 12), 14900, payee: 'stream')];
    expect(scoreAnomaly(pay('n', DateTime(2026, 12, 5, 12), 19900, payee: 'stream'), steady).unusual, isFalse);
    expect(scoreAnomaly(pay('n', DateTime(2026, 12, 5, 12), 49900, payee: 'stream'), steady).reasons, [
      AnomalyReason.farAboveUsual,
    ]);
  });

  test('needs enough history; later payments are not history', () {
    final later = scoreAnomaly(pay('n', DateTime(2026, 10, 1, 12), 90000, payee: 'grocer'), history);
    expect(later.reasons, [AnomalyReason.newPayee]);
    final two = scoreAnomaly(pay('n', DateTime(2026, 12, 1, 12), 90000, payee: 'grocer'), history.take(2));
    expect(two.reasons, isEmpty);
  });

  test('no odd hour when only the date is known; UTC times are read as local', () {
    final dateOnly = Payment(
      id: 'n',
      at: DateTime(2026, 12, 1),
      amountMinor: 21000,
      flow: MoneyFlow.spend,
      category: 'food',
      payeeKey: 'grocer',
      timeKnown: false,
    );
    expect(scoreAnomaly(dateOnly, history).reasons, isEmpty);
    expect(scoreAnomaly(pay('n', DateTime(2026, 12, 1, 9).toUtc(), 21000, payee: 'grocer'), history).reasons, isEmpty);
    expect(scoreAnomaly(pay('n', DateTime(2026, 12, 1, 3).toUtc(), 21000, payee: 'grocer'), history).reasons, [
      AnomalyReason.oddHour,
    ]);
  });

  test('odd hour, with wrap-around', () {
    expect(scoreAnomaly(pay('n', DateTime(2026, 12, 1, 3), 21000, payee: 'grocer'), history).reasons, [
      AnomalyReason.oddHour,
    ]);
    expect(scoreAnomaly(pay('n', DateTime(2026, 12, 1, 5), 21000, payee: 'grocer'), history).reasons, isEmpty);
    final wrap = scoreAnomaly(pay('n', DateTime(2026, 12, 1, 23), 21000, payee: 'grocer'), history, oddHours: (22, 5));
    expect(wrap.reasons, [AnomalyReason.oddHour]);
  });
}
