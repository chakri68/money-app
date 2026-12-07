import '../app/own_moves.dart';
import '../app/snapshot.dart';

/// Moves between the owner's accounts in the preview (F4h), all synthetic:
/// two questions for Review (`?review=moves`), and a paired transfer for
/// the payment sheet (`?open=move`).
List<ReviewItem> sampleMoveReview() => [
  ReviewItem(
    id: 'move:sample-1',
    kind: ReviewKind.check,
    title: 'Moved between your accounts?',
    detail:
        'Out of Acme Bank ••2222 · 3 Dec, and the same amount into another of your accounts. '
        'A move between your own accounts is neither spend nor income.',
    amountMinor: 2500000,
    canPost: false,
    moveDebitId: 'sample-move-d1',
    candidates: [
      ReviewCandidate(
        txnId: 'sample-move-c1',
        title: 'Money received',
        amountMinor: 2500000,
        at: DateTime(2026, 12, 4, 10, 12),
        credit: true,
        account: 'North Bank ••3333',
      ),
    ],
  ),
  ReviewItem(
    id: 'move:sample-2',
    kind: ReviewKind.check,
    title: 'Moved between your accounts?',
    detail:
        'Out of Acme Bank ••2222 · 1 Dec, and the same amount into 2 of your accounts. '
        'A move between your own accounts is neither spend nor income.',
    amountMinor: 500000,
    canPost: false,
    moveDebitId: 'sample-move-d2',
    candidates: [
      ReviewCandidate(
        txnId: 'sample-move-c2',
        title: 'Wallet top-up',
        amountMinor: 500000,
        at: DateTime(2026, 12, 1, 18, 40),
        credit: true,
        account: 'Pay Wallet ••0101',
      ),
      ReviewCandidate(
        txnId: 'sample-move-c3',
        title: 'Money received',
        amountMinor: 500000,
        at: DateTime(2026, 12, 2, 9, 5),
        credit: true,
        account: 'North Bank ••3333',
      ),
    ],
  ),
];

/// A transfer the rules paired: the bank leg of a move to the owner's
/// other account.
Txn sampleMovedTxn() => Txn(
  id: 'sample-move-d3',
  at: DateTime(2026, 12, 4, 10, 2),
  title: 'IMPS to A/c XX3333',
  amountMinor: 2500000,
  category: Category.transfers,
  account: 'Acme Bank ••2222',
  transfer: true,
  move: const TxnMove(otherTxnId: 'sample-move-c3', out: true, otherAccount: 'North Bank ••3333'),
);

/// A cash withdrawal (owner 2026-12-07): spend, in Cash (`?open=cash`).
Txn sampleCashTxn() => Txn(
  id: 'sample-cash-1',
  at: DateTime(2026, 12, 9, 9, 14),
  title: 'ATM SAMPLE CITY',
  amountMinor: 200000,
  category: Category.cash,
  account: 'Acme Bank ••2222',
  cash: true,
);
