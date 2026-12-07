/// Ledger model: accounts, transactions, the evidence linking messages to
/// transactions, upcoming items, and [MemoryLedger], the reference
/// implementation of "decide + apply" that persistent stores must reproduce.
library;

import 'package:money_ingestion/money_ingestion.dart';

import 'decide.dart';
import 'statement.dart';

// `accountIdFor` (the stable account id for an institution and mask) lives
// in money_ingestion, beside the reading's account fields, so statements
// can make the same id without depending on reconciliation; re-exported
// here for existing callers.
export 'package:money_ingestion/money_ingestion.dart' show accountIdFor;

enum AccountType { bank, card, wallet, unknown }

final class Account {
  final String id;
  final String? institutionId;

  /// Last 4 digits of the account or card.
  final String? mask;
  final AccountType type;

  const Account({required this.id, this.institutionId, this.mask, this.type = AccountType.unknown});
}

/// The account an observation names, or null when it names none.
Account? accountOf(Observation o) {
  final mask = o.accountLast4?.trim();
  if (mask == null || mask.isEmpty) return null;
  return Account(id: accountIdFor(o.institutionId, mask), institutionId: o.institutionId, mask: mask);
}

enum TxnState { posted, void_ }

/// One real payment. Fields come from its most trusted live evidence.
final class LedgerTxn {
  final String id;
  final int amountMinor;
  final String currency;
  final Direction direction;
  final DateTime occurredAt;
  final String? accountId;
  final String? counterparty;
  final String? reference;
  final TxnState state;

  /// Some live evidence is a confirmed rule or a validated model reading.
  final bool verified;

  const LedgerTxn({
    required this.id,
    required this.amountMinor,
    this.currency = 'INR',
    required this.direction,
    required this.occurredAt,
    this.accountId,
    this.counterparty,
    this.reference,
    this.state = TxnState.posted,
    this.verified = false,
  });

  LedgerTxn voided() => LedgerTxn(
    id: id,
    amountMinor: amountMinor,
    currency: currency,
    direction: direction,
    occurredAt: occurredAt,
    accountId: accountId,
    counterparty: counterparty,
    reference: reference,
    state: TxnState.void_,
    verified: false,
  );
}

enum EvidenceBy { auto, user }

/// A message's reading linked to a transaction. At most one live (not
/// removed) evidence per message.
final class Evidence {
  final String messageId;
  final MessageSource source;
  final String txnId;

  /// Who read the message: `rule:<id>`, `ai:<model>` or the generic parser.
  final String reader;
  final EvidenceBy createdBy;
  final DateTime? removedAt;

  /// Snapshot of the reading this evidence was decided from, stored with the
  /// evidence (not a join to the message's current observation): txn fields
  /// are derived from it, and a re-read by the same reader with a different
  /// reading is detected by comparing against it.
  final Observation observation;

  const Evidence({
    required this.messageId,
    required this.source,
    required this.txnId,
    required this.reader,
    this.createdBy = EvidenceBy.auto,
    this.removedAt,
    required this.observation,
  });

  bool get isLive => removedAt == null;

  Evidence removed(DateTime at) => Evidence(
    messageId: messageId,
    source: source,
    txnId: txnId,
    reader: reader,
    createdBy: createdBy,
    removedAt: at,
    observation: observation,
  );
}

/// Money that will move (mandate, reminder, bill due), from a `parsed`
/// `upcoming` reading. Never posted.
final class UpcomingItem {
  final String messageId;
  final int amountMinor;
  final DateTime? occurredAt;
  final String? counterparty;
  final String? institutionId;

  const UpcomingItem({
    required this.messageId,
    required this.amountMinor,
    this.occurredAt,
    this.counterparty,
    this.institutionId,
  });

  /// The item for [o], or null when [o] has no amount.
  static UpcomingItem? of(String messageId, Observation o) {
    final amount = o.amountMinor;
    if (amount == null) return null;
    return UpcomingItem(
      messageId: messageId,
      amountMinor: amount,
      occurredAt: o.occurredAt,
      counterparty: o.counterparty,
      institutionId: o.institutionId,
    );
  }
}

/// What [decide] needs to read from a ledger.
abstract interface class LedgerView {
  /// The message's live evidence, if it is linked.
  Evidence? liveEvidenceFor(String messageId);

  LedgerTxn? txn(String id);

  /// Posted txns with live evidence whose reference, normalised with
  /// [normalizeReference], equals [reference] (already normalised).
  Iterable<LedgerTxn> postedByReference(String reference);

  /// Posted txns with this amount and direction that have live evidence
  /// dated within [from]..[to] (inclusive). A superset is fine: [decide]
  /// checks each candidate's evidence times itself.
  Iterable<LedgerTxn> postedNear({
    required int amountMinor,
    required Direction direction,
    required DateTime from,
    required DateTime to,
  });

  Iterable<Evidence> liveEvidenceOf(String txnId);

  Account? account(String id);

  /// What the user decided [messageId] is, if they settled it.
  UserDecision? userDecision(String messageId);

  /// The owner said accounts [a] and [b] are one ("Card ••1111 is a card on
  /// account ••2222", remembered from a settled statement review, D6e), in
  /// either order. None exist before statement import (F4), so matching
  /// between messages is unchanged until the owner adds one.
  bool accountsLinked(String a, String b);
}

/// In-memory ledger: the reference behaviour of "decide + apply".
///
/// A persistent store reuses it as a working set: [load] the part of the
/// ledger [decide] can read for one message, [record], then write back what
/// changed (see `LedgerStore` in `packages/storage`).
final class MemoryLedger implements LedgerView {
  /// [newTxnId] names new transactions (default `txn:1`, `txn:2`, ...).
  ///
  /// With [redecideRows] (the reference behaviour), statement rows are
  /// decided again at once when evidence around them changes: when a
  /// message leaves a transaction (a [Detach]), the rows still on it (a
  /// match-only row left alone is unlinked and goes to review: D3, review
  /// I4); and when a transaction is voided, the rows waiting in review with
  /// it as a candidate (as the store does for hand entries and rows); and
  /// when a payment posts or gains evidence, the rows waiting in review
  /// with its amount and direction within 3 days (F4d review C1). The
  /// store (`LedgerStore`) keeps it on in its working set and also
  /// re-decides those rows from their own observation rows, so each row's
  /// stored decision is written.
  MemoryLedger({DateTime Function()? clock, String Function()? newTxnId, this.redecideRows = true})
    : _clock = clock ?? DateTime.now,
      _newTxnId = newTxnId;

  /// See the constructor.
  final bool redecideRows;
  final DateTime Function() _clock;
  final String Function()? _newTxnId;
  final _txns = <String, LedgerTxn>{};
  final _evidence = <Evidence>[];
  final _accounts = <String, Account>{};
  final _upcoming = <String, UpcomingItem>{};
  final _reviews = <String, Review>{};
  final _userDecisions = <String, UserDecision>{};
  final _links = <AccountLink>{};

  /// Each statement row's kept reading and reader
  /// ([statementReadingToKeep]).
  final _rowReadings = <String, ({Observation reading, String reader})>{};
  var _nextTxn = 1;

  /// Seeds existing state. [evidence] keeps its order: entries recorded later
  /// replace them in place (refresh, removal) or are appended (new links).
  void load({
    Iterable<LedgerTxn> txns = const [],
    Iterable<Evidence> evidence = const [],
    Iterable<Account> accounts = const [],
    Map<String, UserDecision> userDecisions = const {},
    Iterable<AccountLink> accountLinks = const [],
  }) {
    _userDecisions.addAll(userDecisions);
    _links.addAll(accountLinks);
    for (final t in txns) {
      _txns[t.id] = t;
    }
    _evidence.addAll(evidence);
    for (final a in accounts) {
      _accounts[a.id] = a;
    }
  }

  /// Remembers that [link]'s two accounts are one (D6e). Messages already
  /// decided are not decided again here: the store re-decides the reviews
  /// the link may settle.
  void linkAccounts(AccountLink link) => _links.add(link);

  /// Forgets [link] (undo).
  void unlinkAccounts(AccountLink link) => _links.remove(link);

  /// The owner's account links.
  Set<AccountLink> get accountLinks => Set.unmodifiable(_links);

  @override
  bool accountsLinked(String a, String b) =>
      _links.contains((alias: a, account: b)) || _links.contains((alias: b, account: a));

  /// Decides [o] (the current reading of [messageId]) and applies the decision.
  Decision record(String messageId, Observation o, {required String reader}) => _record(messageId, o, reader);

  Decision _record(String messageId, Observation o, String reader, {bool decisionChanged = false}) {
    if (sourceOf(messageId, o) == MessageSource.statement) {
      final had = _rowReadings[messageId];
      final kept = statementReadingToKeep(stored: had?.reading, storedReader: had?.reader, o: o, reader: reader);
      _rowReadings[messageId] = kept;
      o = kept.reading;
      reader = kept.reader;
    }
    final rowReviews = redecideRows && _reviews.keys.any((id) => id.startsWith(statementMessagePrefix));
    final postedBefore = rowReviews
        ? {
            for (final t in _txns.values)
              if (t.state == TxnState.posted) t.id,
          }
        : const <String>{};
    final d = decide(messageId, o, this, reader: reader, decisionChanged: decisionChanged);
    _upcoming.remove(messageId);
    _reviews.remove(messageId);
    _apply(messageId, o, reader, d);
    if (redecideRows) {
      for (Decision x = d; x is Detach; x = x.next) {
        _redecideRowsOn(x.txnId, messageId);
      }
      final voided = {
        for (final id in postedBefore)
          if (_txns[id]?.state == TxnState.void_) id,
      };
      if (voided.isNotEmpty) _redecideRowReviews(voided);
      if (_finalOf(d) is NewTxn || _finalOf(d) is Attach) _redecideNearbyRowReviews(messageId, o, reader);
    }
    return d;
  }

  static Decision _finalOf(Decision d) => d is Detach ? _finalOf(d.next) : d;

  /// Statement rows waiting in review with [o]'s amount and direction, at
  /// most [statementWindowDays] calendar days from it, decided again: a
  /// payment just posted or gained evidence there may be theirs (F4d review
  /// C1: a late SMS, or a checked import of the same movement, must not
  /// leave a stale "add it?" question that would post it twice).
  ///
  /// A waiting row read by [reader] itself (a row of the same import) can
  /// never share that payment, so it is left alone; at most
  /// [nearbyRowReviewsCap] are decided again per payment (oldest first; the
  /// reconcile pass catches up with the rest).
  void _redecideNearbyRowReviews(String except, Observation o, String reader) {
    final amount = o.amountMinor;
    final at = o.occurredAt;
    if (amount == null || at == null) return;
    final rowTrigger = sourceOf(except, o) == MessageSource.statement;
    final waiting = [
      for (final id in _reviews.keys)
        if (id != except && id.startsWith(statementMessagePrefix))
          if (_rowReadings[id] case final kept?)
            if (kept.reading case final r)
              if ((!rowTrigger || kept.reader != reader) &&
                  r.amountMinor == amount &&
                  r.direction == o.direction &&
                  r.occurredAt != null &&
                  _calendarDays(at, r.occurredAt!) <= statementWindowDays)
                id,
    ];
    // Oldest first, then by id, as the store does.
    waiting.sort((a, b) {
      final c = _rowReadings[a]!.reading.occurredAt!.compareTo(_rowReadings[b]!.reading.occurredAt!);
      return c != 0 ? c : a.compareTo(b);
    });
    if (waiting.length > nearbyRowReviewsCap) waiting.removeRange(nearbyRowReviewsCap, waiting.length);
    for (final id in waiting) {
      final kept = _rowReadings[id];
      if (kept == null || !_reviews.containsKey(id)) continue;
      _record(id, kept.reading, kept.reader);
    }
  }

  static int _calendarDays(DateTime a, DateTime b) {
    final x = a.toLocal();
    final y = b.toLocal();
    return DateTime.utc(x.year, x.month, x.day).difference(DateTime.utc(y.year, y.month, y.day)).inDays.abs();
  }

  /// Statement rows waiting in review with a candidate in [voided], decided
  /// again from their kept reading.
  void _redecideRowReviews(Set<String> voided) {
    final waiting = [
      for (final MapEntry(:key, :value) in _reviews.entries)
        if (key.startsWith(statementMessagePrefix) && value.candidateTxnIds.any(voided.contains)) key,
    ]..sort();
    for (final id in waiting) {
      final kept = _rowReadings[id];
      if (kept == null || !_reviews.containsKey(id)) continue;
      _record(id, kept.reading, kept.reader);
    }
  }

  /// Statement rows still live on [txnId], other than [except], decided
  /// again from their own stored reading and reader.
  void _redecideRowsOn(String txnId, String except) {
    // In message id order, as the store does.
    for (final e in liveEvidenceOf(txnId).toList()..sort((a, b) => a.messageId.compareTo(b.messageId))) {
      if (e.messageId == except || e.source != MessageSource.statement) continue;
      // Still linked there (an earlier re-decide may have moved it).
      if (liveEvidenceFor(e.messageId)?.txnId != txnId) continue;
      _record(e.messageId, e.observation, e.reader);
    }
  }

  /// Stores the user's decision [user] about [messageId] (null removes it:
  /// undo), then decides [o], the message's current reading, again.
  /// A link made under an earlier, different decision is dropped first.
  Decision settle(String messageId, UserDecision? user, Observation o, {required String reader}) {
    final changed = _userDecisions[messageId] != user;
    if (user == null) {
      _userDecisions.remove(messageId);
    } else {
      _userDecisions[messageId] = user;
    }
    return _record(messageId, o, reader, decisionChanged: changed);
  }

  void _apply(String messageId, Observation o, String reader, Decision d) {
    switch (d) {
      case Skip():
        break;
      case Upcoming():
        final item = UpcomingItem.of(messageId, o);
        if (item != null) _upcoming[messageId] = item;
      case Review():
        _reviews[messageId] = d;
      case NewTxn():
        final id = _newTxnId?.call() ?? 'txn:${_nextTxn++}';
        _link(messageId, o, reader, id);
      case Attach(:final txnId):
        _link(messageId, o, reader, txnId);
      case KeepAndRefresh(:final txnId):
        final i = _evidence.indexWhere((e) => e.isLive && e.messageId == messageId);
        final old = _evidence[i];
        _evidence[i] = Evidence(
          messageId: messageId,
          source: old.source,
          txnId: txnId,
          reader: reader,
          createdBy: old.createdBy,
          observation: o,
        );
        _noteAccount(o);
        _refresh(txnId);
      case Detach(:final txnId, :final next):
        final i = _evidence.indexWhere((e) => e.isLive && e.messageId == messageId);
        _evidence[i] = _evidence[i].removed(_clock());
        _refresh(txnId);
        _apply(messageId, o, reader, next);
    }
  }

  void _link(String messageId, Observation o, String reader, String txnId) {
    _evidence.add(
      Evidence(
        messageId: messageId,
        source: sourceOf(messageId, o),
        txnId: txnId,
        reader: reader,
        // A link made under the user's decision lives only while it stands.
        createdBy: _userDecisions.containsKey(messageId) ? EvidenceBy.user : EvidenceBy.auto,
        observation: o,
      ),
    );
    _noteAccount(o);
    _refresh(txnId);
  }

  void _noteAccount(Observation o) {
    final a = accountOf(o);
    if (a != null) _accounts.putIfAbsent(a.id, () => a);
  }

  void _refresh(String txnId) {
    final t = deriveTxn(txnId, liveEvidenceOf(txnId), previous: _txns[txnId]);
    if (t != null) _txns[txnId] = t;
  }

  /// Posted transactions, in creation order.
  List<LedgerTxn> get posted => [
    for (final t in _txns.values)
      if (t.state == TxnState.posted) t,
  ];

  /// All transactions, void ones included.
  List<LedgerTxn> get txns => List.unmodifiable(_txns.values);
  List<UpcomingItem> get upcoming => List.unmodifiable(_upcoming.values);

  /// Messages waiting for review, by message id.
  Map<String, Review> get reviews => Map.unmodifiable(_reviews);
  List<Account> get accounts => List.unmodifiable(_accounts.values);

  /// All evidence, removed included.
  List<Evidence> get evidence => List.unmodifiable(_evidence);

  /// The user's decisions, by message id.
  Map<String, UserDecision> get userDecisions => Map.unmodifiable(_userDecisions);

  @override
  UserDecision? userDecision(String messageId) => _userDecisions[messageId];

  @override
  Evidence? liveEvidenceFor(String messageId) {
    for (final e in _evidence) {
      if (e.isLive && e.messageId == messageId) return e;
    }
    return null;
  }

  @override
  LedgerTxn? txn(String id) => _txns[id];

  @override
  Iterable<LedgerTxn> postedByReference(String reference) =>
      posted.where((t) => liveEvidenceOf(t.id).any((e) => normalizeReference(e.observation.reference) == reference));

  @override
  Iterable<LedgerTxn> postedNear({
    required int amountMinor,
    required Direction direction,
    required DateTime from,
    required DateTime to,
  }) => posted.where(
    (t) =>
        t.amountMinor == amountMinor &&
        t.direction == direction &&
        liveEvidenceOf(t.id).any((e) {
          final at = e.observation.occurredAt;
          return at != null && !at.isBefore(from) && !at.isAfter(to);
        }),
  );

  @override
  Iterable<Evidence> liveEvidenceOf(String txnId) => _evidence.where((e) => e.isLive && e.txnId == txnId);

  @override
  Account? account(String id) => _accounts[id];
}
