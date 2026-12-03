// Card bills on the ledger (T11). Every message, card and amount here is
// synthetic test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/insights.dart' show BillState;
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_actions.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/subscriptions.dart' show upcomingOf;
import 'package:money_app/capture/app_jobs.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/capture_kv.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';

class _Api extends CaptureApi {
  final kv = MemoryKeyValueStore({Prefs.trackFrom.key: Prefs.trackFrom.encode(DateTime(2026, 11))!});

  @override
  Future<Map<String, String>> aiGet(String prefix) => kv.read(prefix);
  @override
  Future<void> aiPut(String key, String json) => kv.write(key, json);
  @override
  Future<bool> aiUpdate(String key, String? expected, String json) => kv.update(key, expected, json);
  @override
  Future<void> aiDelete(String key) => kv.delete(key);
  @override
  Future<void> widgetRefresh() async {}
  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async => const [];
  @override
  Future<CaptureStatus> capabilities() async => const CaptureStatus(supported: true);
}

const _statement =
    'Acme Bank Credit Card XX2391: Total Amt Due Rs.12,340.00, Min Amt Due Rs.620.00, due by 15-12-26.';
const _bankDebit = 'Rs.12,340.00 debited from Acme Bank A/c XX1111 towards Credit Card XX2391 payment on 10-12-26.';
const _cardCredit = 'Payment of Rs.12,340.00 received towards your Acme Bank Credit Card XX2391. Thank you.';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  late _Api api;
  late MemoryJobScheduler jobs;
  late MemoryNudgeNotifier notifier;
  late NudgeCenter nudges;
  late DateTime now;

  setUp(() {
    store = LedgerStore.open(NativeDatabase.memory());
    api = _Api();
    jobs = MemoryJobScheduler();
    notifier = MemoryNudgeNotifier();
    now = DateTime(2026, 12, 12, 9, 0, 30);
    nudges = NudgeCenter(prefs: prefsOf(api), store: api.kv, notifier: notifier, jobs: jobs, now: () => now);
  });
  tearDown(() => store.close());

  /// Records [body] (sent at [at]) as the read job would: the model's
  /// answer [answer] resolved against the text, with the message's date.
  Future<void> read(int id, String body, DateTime at, Map<String, Object?> answer) async {
    final m = SourceMessage.sms(eventId: id, sender: 'AX-HDFCBK-S', sentAt: at, receivedAt: at, body: body);
    final o = resolveReading(body, RuleBook(), ai: FieldProposal.fromJson(answer), model: 'g', sentAt: at);
    await store.record(m, o.withMessage(m));
  }

  Future<void> spendOnCard() => read(1, 'Rs.2,000.00 spent on Acme Bank Credit Card XX2391 at ACME MART on 01-12-26.',
      DateTime(2026, 12, 1, 18), {'amount': '2,000.00', 'direction': 'debit', 'kind': 'transaction', 'account': 'XX2391'});
  Future<void> statement() => read(2, _statement, DateTime(2026, 11, 21, 10), {'amount': '12,340.00', 'kind': 'upcoming'});
  Future<void> bankDebit({String body = _bankDebit}) => read(3, body, DateTime(2026, 12, 10, 12),
      {'amount': '12,340.00', 'direction': 'debit', 'kind': 'transaction', 'account': 'XX1111'});
  Future<void> cardCredit() => read(4, _cardCredit, DateTime(2026, 12, 11, 9),
      {'amount': '12,340.00', 'direction': 'credit', 'kind': 'transaction', 'account': 'XX2391'});

  LedgerMoneySource source() => LedgerMoneySource(api, now: () => now, ledger: store, jobs: jobs, nudges: nudges);

  test('a bill: Upcoming shows it by its due date (not again as a reminder); a reminder 3 days before', () async {
    await spendOnCard();
    await statement();
    final s = await source().load();
    final bill = s.cardBills.single;
    expect((bill.card, bill.totalMinor, bill.minimumMinor, bill.dueOn), ('2391', 1234000, 62000, DateTime(2026, 12, 15)));
    expect(bill.title, 'HDFC card ••2391', reason: 'the sender\'s institution');
    expect(s.upcoming, isEmpty, reason: 'the bill\'s message is the bill, not a "Seen" reminder');
    final up = upcomingOf(s).single;
    expect((up.title, up.amountMinor, up.due, up.via), ('HDFC card ••2391', 1234000, DateTime(2026, 12, 15), 'Card bill'));

    await runAppJob(api, JobKind.reminders, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);
    expect(notifier.shown.single.title, 'Card bill ₹12,340 due in 3 days');
    expect(notifier.shown.single.lockScreen, 'Card bill due');
  });

  test('the bank debit and the card credit: one payment, not spend or income, and the bill is paid', () async {
    await spendOnCard();
    await statement();
    final before = await source().load();
    expect(before.spentMinor, 200000);

    await runAppJob(api, JobKind.reminders, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);
    final reminder = notifier.shown.single;
    await bankDebit();
    await cardCredit();
    final s = await source().load();
    final bill = [for (final t in s.txns) if (t.transfer) (t.amountMinor, t.credit, t.paysCard)];
    expect(bill, [(1234000, true, '2391'), (1234000, false, '2391')]);
    expect(s.spentMinor, 200000, reason: 'the card\'s purchase only: paying its bill is not spend');
    expect(s.incomeMinor, 0, reason: 'the card\'s "payment received" is not income');
    expect(s.cardBills.single.status.state, BillState.paid);
    expect(s.cardBills.single.status.paidMinor, 1234000, reason: 'counted once');
    expect(upcomingOf(s), isEmpty, reason: 'cleared when paid');

    // The insights job (chained after the payment posted) takes the
    // reminder back.
    await runAppJob(api, JobKind.insights, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);
    expect(notifier.cancelled, contains(reminder.id));
  });

  test('a payment towards a card the ledger does not know is spend, as before', () async {
    await spendOnCard();
    await statement();
    await bankDebit(body: _bankDebit.replaceAll('XX2391', 'XX9999'));
    final s = await source().load();
    expect(s.txns.where((t) => t.transfer), isEmpty);
    expect(s.spentMinor, 200000 + 1234000);
    expect(s.cardBills.single.settled, isFalse);
  });

  test('"Paid" from the notification marks it in payee memory; Undo from the app', () async {
    await spendOnCard();
    await statement();
    await runAppJob(api, JobKind.reminders, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);
    final shown = notifier.shown.single;
    final inbox = NudgeActionInbox(CaptureKeyValueStore(api));
    await inbox.add(NudgeKind.billDue, shown.tag!, 'paid', now);
    await runAppJob(api, JobKind.nudgeAction, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);
    final profile = await store.payeeProfile(PayeeKey(Direction.debit, 'card bill ••2391'));
    expect(profile!.fine.keys, ['billPaid:2026-12-15'], reason: 'payee memory\'s flags, no new table');
    expect(notifier.cancelled, contains(shown.id));
    var s = await source().load();
    expect(s.cardBills.single.markedPaid, isTrue);
    // Still under Upcoming until it is due (T11 review I2): its tile opens
    // the sheet with "Not paid yet".
    final tile = upcomingOf(s).single;
    expect((tile.bill?.card, tile.via), ('2391', 'Marked paid'));

    // A mistaken tap, undone from the sheet the next day.
    now = DateTime(2026, 12, 13, 9, 0, 30);
    await source().setBillPaid('2391', DateTime(2026, 12, 15), paid: false);
    s = await source().load();
    expect(s.cardBills.single.markedPaid, isFalse);
    expect(upcomingOf(s).single.via, 'Card bill');
    // The due-day reminder fires.
    now = DateTime(2026, 12, 15, 9, 0, 30);
    await runAppJob(api, JobKind.reminders, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);
    expect(notifier.shown.map((n) => n.title), ['Card bill ₹12,340 due in 3 days', 'Card bill ₹12,340 due today']);
    // Marked and left: gone from Upcoming after its due date.
    await source().setBillPaid('2391', DateTime(2026, 12, 15), paid: true);
    now = DateTime(2026, 12, 16, 9);
    expect(upcomingOf(await source().load()), isEmpty);
  });

  test('a reminder for a bill the model later disagrees with is taken back by the insights job', () async {
    await spendOnCard();
    await read(2, _statement, DateTime(2026, 11, 21, 10), const {});
    await runAppJob(api, JobKind.reminders, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);
    final shown = notifier.shown.single;
    expect(shown.title, 'Card bill ₹12,340 due in 3 days', reason: 'provisional bills remind too');
    // The model's answer arrives: "other". The bill is gone.
    await read(2, _statement, DateTime(2026, 11, 21, 10), {'amount': null, 'kind': 'other'});
    expect((await source().load()).cardBills, isEmpty);
    await runAppJob(api, JobKind.insights, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);
    expect(notifier.cancelled, contains(shown.id));
  });

  test('a bill read while the model\'s answer is unusable: provisional, "Not checked" (T11 review M3)', () async {
    await read(2, _statement, DateTime(2026, 11, 21, 10), const {});
    final s = await source().load();
    expect(s.cardBills.single.checked, isFalse);
    expect(upcomingOf(s).single.via, 'Not checked');
  });

  test('the own-card rule', () {
    PostedTxn posted(Direction d, String? mask, CardPayment? paid) => PostedTxn(
      txn: LedgerTxn(
        id: 't',
        amountMinor: 100,
        currency: 'INR',
        direction: d,
        occurredAt: DateTime(2026, 12, 1),
        state: TxnState.posted,
        verified: true,
      ),
      account: mask == null ? null : Account(id: 'a', mask: mask),
      cardPayment: paid,
    );
    const own = {'2391', '1111'};
    expect(ownCardPaid(posted(Direction.debit, '1111', const CardPayment(card: '2391')), own), '2391');
    expect(ownCardPaid(posted(Direction.debit, '1111', const CardPayment(card: '9999')), own), isNull);
    expect(ownCardPaid(posted(Direction.debit, '1111', const CardPayment()), own), isNull, reason: 'no card named');
    expect(ownCardPaid(posted(Direction.debit, '2391', const CardPayment(card: '2391')), own), isNull, reason: 'a debit on the card is a purchase');
    expect(ownCardPaid(posted(Direction.credit, '2391', const CardPayment()), own), '2391', reason: 'the card\'s own credit');
    expect(ownCardPaid(posted(Direction.debit, '1111', null), own), isNull);
    // T11 review I1: a debit from an account not known may be a purchase.
    expect(ownCardPaid(posted(Direction.debit, null, const CardPayment(card: '2391')), own), isNull);
    // T11 review M5: money into a bank account that names the card.
    expect(ownCardPaid(posted(Direction.credit, '1111', const CardPayment(card: '2391')), own), isNull);
    expect(ownCardPaid(posted(Direction.credit, null, const CardPayment(card: '2391')), own), '2391');
  });

  test('purchases on the card worded like a payment stay spend, with or without an account (T11 review I1)', () async {
    await spendOnCard();
    await statement();
    const upi = 'Rs.200.00 debited from your Acme RuPay Credit Card XX2391 towards UPI payment to shop@upi';
    const netflix = 'Rs.499.00 debited on your Credit Card XX2391 for NETFLIX. Payment successful.';
    var id = 10;
    for (final body in [upi, netflix]) {
      final amount = RegExp(r'Rs\.(\d+\.\d\d)').firstMatch(body)!.group(1)!;
      for (final account in [null, 'XX2391']) {
        await read(id++, body, DateTime(2026, 12, 2, 10 + id % 10),
            {'amount': amount, 'direction': 'debit', 'kind': 'transaction', 'account': ?account});
      }
    }
    final s = await source().load();
    expect(s.txns.where((t) => t.transfer), isEmpty);
    expect(s.spentMinor, 200000 + 2 * (20000 + 49900));
    expect(s.cardBills.single.status.paidMinor, 0);
  });
}
