// F4h moves between the owner's accounts. Synthetic legs only.
import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

final t0 = DateTime(2026, 12, 5, 10);

MoveLeg leg(
  String id,
  bool out,
  String account, {
  int amount = 500000,
  int hours = 0,
  String? ref,
  String? text,
  String? mask,
  String? paysCard,
  bool transferLike = false,
  bool hasPayee = false,
  String? vpa,
}) =>
    MoveLeg(
      id: id,
      at: t0.add(Duration(hours: hours)),
      amountMinor: amount,
      out: out,
      account: account,
      accountMask: mask ?? account.split(':').last,
      reference: ref,
      text: text,
      paysCard: paysCard,
      transferLike: transferLike,
      hasPayee: hasPayee || text != null || vpa != null,
      vpa: vpa,
    );

void main() {
  test('a clear pair is a move: same reference, a text naming the other account, or a card bill', () {
    expect(
      pairOwnMoves([leg('d', true, 'acct:a:2222', ref: '612345678901'), leg('c', false, 'acct:b:3333', ref: '612345678901', hours: 30)]).moves,
      [const OwnMove(debitId: 'd', creditId: 'c', confirmed: false)],
    );
    expect(
      pairOwnMoves([leg('d', true, 'acct:a:2222', text: 'IMPS to A/c XX3333', transferLike: true), leg('c', false, 'acct:b:3333')]).moves,
      hasLength(1),
    );
    expect(
      pairOwnMoves([leg('d', true, 'acct:a:2222', paysCard: '2391', transferLike: true), leg('c', false, 'acct:o:2391')]).moves,
      hasLength(1),
      reason: 'a card bill: the bank leg and the card leg',
    );
  });

  test('a unique pair that does not say so is a question, not a move', () {
    final r = pairOwnMoves([leg('d', true, 'acct:a:2222'), leg('c', false, 'acct:b:3333', hours: 5)]);
    expect(r.moves, isEmpty);
    expect(r.questions, [const MoveQuestion(debitId: 'd', creditIds: ['c'])]);
  });

  test('two candidates: a question even with a naming text; same account, other amount or too far: nothing', () {
    final r = pairOwnMoves([
      leg('d', true, 'acct:a:2222', text: 'to A/c XX3333', transferLike: true),
      leg('c1', false, 'acct:b:3333', hours: 1),
      leg('c2', false, 'acct:w:9999', hours: 2),
    ]);
    expect(r.moves, isEmpty);
    expect(r.questions.single.creditIds, ['c1', 'c2']);
    expect(pairOwnMoves([leg('d', true, 'acct:a:2222'), leg('c', false, 'acct:a:2222')]).questions, isEmpty);
    expect(pairOwnMoves([leg('d', true, 'acct:a:2222'), leg('c', false, 'acct:b:3333', amount: 1)]).questions, isEmpty);
    expect(pairOwnMoves([leg('d', true, 'acct:a:2222'), leg('c', false, 'acct:b:3333', hours: 73)]).questions, isEmpty);
  });

  test('the owner decides: a confirmed pair is a move; one said apart is never asked or paired again', () {
    final legs = [leg('d', true, 'acct:a:2222', ref: 'R1'), leg('c', false, 'acct:b:3333', ref: 'R1')];
    expect(
      pairOwnMoves(legs, decisions: [const MoveDecision(debitId: 'd', creditId: 'c', paired: false)]),
      isA<OwnMoves>().having((r) => (r.moves.length, r.questions.length), 'found', (0, 0)),
    );
    final q = [leg('d', true, 'acct:a:2222'), leg('c1', false, 'acct:b:3333'), leg('c2', false, 'acct:w:9999')];
    final confirmed = pairOwnMoves(q, decisions: [const MoveDecision(debitId: 'd', creditId: 'c2', paired: true)]);
    expect(confirmed.moves, [const OwnMove(debitId: 'd', creditId: 'c2', confirmed: true)]);
    expect(confirmed.questions, isEmpty, reason: 'the debit is taken');
    expect(confirmed.legs, {'d', 'c2'});
  });

  test('property: any order gives the same moves and questions; a leg is in one move at most', () {
    final r = Random(5);
    for (var round = 0; round < 200; round++) {
      final legs = [
        for (var i = 0; i < 12; i++)
          leg(
            'l$i',
            r.nextBool(),
            'acct:${['a', 'b', 'c'][r.nextInt(3)]}:${1000 + r.nextInt(3)}',
            amount: [500000, 120000][r.nextInt(2)],
            hours: r.nextInt(120),
            ref: r.nextInt(4) == 0 ? 'R${r.nextInt(2)}' : null,
          ),
      ];
      final decisions = [
        if (r.nextBool()) MoveDecision(debitId: 'l${r.nextInt(12)}', creditId: 'l${r.nextInt(12)}', paired: r.nextBool()),
      ];
      final a = pairOwnMoves(legs, decisions: decisions);
      final b = pairOwnMoves(legs.toList()..shuffle(r), decisions: decisions);
      expect(b.moves, a.moves, reason: 'round $round');
      expect(b.questions, a.questions, reason: 'round $round');
      final ids = [for (final m in a.moves) ...[m.debitId, m.creditId]];
      expect(ids.toSet(), hasLength(ids.length), reason: 'round $round');
      final byId = {for (final l in legs) l.id: l};
      for (final m in a.moves) {
        expect(byId[m.debitId]!.out && !byId[m.creditId]!.out, isTrue);
        expect(byId[m.debitId]!.amountMinor, byId[m.creditId]!.amountMinor);
      }
    }
  });

  test('namesAccount: the digits after a mask or an account word, never inside a longer number', () {
    expect(namesAccount('NEFT to A/c XX3333 SAMPLE', '3333'), isTrue);
    expect(namesAccount('TRF TO ACCT NO. 3333', '3333'), isTrue);
    expect(namesAccount('xxxxxx3333', '3333'), isTrue);
    expect(namesAccount('Ref 612333334', '3333'), isFalse);
    expect(namesAccount('Rs.3333 paid', '3333'), isFalse);
    expect(namesAccount('XX33331', '3333'), isFalse);
  });

  test('I3: legs that name payees and are not worded as transfers are never asked about', () {
    // A card purchase and a same-amount credit with a payee: nothing.
    expect(
      pairOwnMoves([leg('d', true, 'acct:o:2391', text: 'SAMPLE MART'), leg('c', false, 'acct:a:2222', text: 'ACME CORP')]).questions,
      isEmpty,
    );
    // One leg worded as a transfer: asked.
    expect(
      pairOwnMoves([leg('d', true, 'acct:a:2222', text: 'NEFT DR', transferLike: true), leg('c', false, 'acct:b:3333', text: 'X')]).questions,
      hasLength(1),
    );
    // Neither names a payee: asked.
    expect(pairOwnMoves([leg('d', true, 'acct:a:2222'), leg('c', false, 'acct:b:3333')]).questions, hasLength(1));
  });

  test('M1: a card number in a POS narration does not make a clear pair', () {
    // The credit is worded as a transfer, so the pair is a candidate; the
    // debit's POS narration names the card ••1111 it was paid with.
    final r = pairOwnMoves([
      leg('d', true, 'acct:a:2222', text: 'POS 512345XXXXXX1111 SAMPLE MART'),
      leg('c', false, 'acct:o:1111', hours: 20, text: 'NEFT CR', transferLike: true),
    ]);
    expect(r.moves, isEmpty, reason: 'not clear: a question at most');
    expect(r.questions, hasLength(1));
  });

  test('F4h re-review: a UPI self-transfer (the same UPI id out of one account and into another) is asked', () {
    final same = pairOwnMoves([
      leg('d', true, 'acct:a:2222', text: 'me@okotherbank', vpa: 'me@okotherbank'),
      leg('c', false, 'acct:b:3333', hours: 1, text: 'me@okotherbank', vpa: 'me@okotherbank'),
    ]);
    expect(same.moves, isEmpty, reason: 'not clear: asked');
    expect(same.questions.single.creditIds, ['c']);
    // With the same reference (one UPI transfer), it is clear.
    expect(
      pairOwnMoves([
        leg('d', true, 'acct:a:2222', vpa: 'me@okotherbank', ref: '612345678901'),
        leg('c', false, 'acct:b:3333', vpa: 'me@okotherbank', ref: '612345678901'),
      ]).moves,
      hasLength(1),
    );
    // Another UPI id on either side: never.
    expect(
      pairOwnMoves([
        leg('d', true, 'acct:a:2222', vpa: 'shop@okbank'),
        leg('c', false, 'acct:b:3333', vpa: 'asha@okbank'),
      ]).questions,
      isEmpty,
    );
    expect(
      pairOwnMoves([leg('d', true, 'acct:a:2222', vpa: 'shop@okbank'), leg('c', false, 'acct:b:3333', transferLike: true)]).questions,
      isEmpty,
    );
  });
}
