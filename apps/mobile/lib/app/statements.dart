/// Statement import for the screens (F4f): the view models and the one
/// interface the screens use, [StatementActions]. On the phone it is
/// `DeviceStatements` (`lib/capture/statement_device.dart`, over the F4e
/// service and job); in the preview, `SampleStatements` (sample data only).
/// Nothing here imports storage, the statements package or capture code.
///
/// Privacy: the picked file's name and uri are never shown, logged or
/// stored; a workbook's password lives in the open sheet's text field and
/// one call only. Narrations show only where the payment sheet already
/// shows a message's text (the mapping screen's sample rows are the file
/// itself, on the owner's screen, while they map it).
library;

import 'package:flutter/foundation.dart';

/// What a column of the file holds (the mapping screen's chips). The names
/// are the statements package's `ColumnRole` names.
enum StatementRole {
  date('Date'),
  valueDate('Value date'),
  narration('Details'),
  reference('Reference'),
  moneyOut('Money out'),
  moneyIn('Money in'),
  amount('Amount'),
  drCr('Dr/Cr'),
  balance('Balance'),
  ignore('Ignore');

  const StatementRole(this.label);
  final String label;
}

/// The kind of account a statement is of. Its balance runs one way for a
/// bank account or a wallet (money in raises it) and the other way for a
/// card (a charge raises what is owed).
enum StatementAccountKind {
  bank('Bank account'),
  card('Credit card'),
  wallet('Wallet');

  const StatementAccountKind(this.label);
  final String label;

  /// A card's balance is what is owed.
  bool get owed => this == card;
}

/// A bank, card issuer or wallet the account is at (the institutions the
/// app knows).
@immutable
class StatementInstitution {
  const StatementInstitution(this.id, this.name);
  final String id;
  final String name;

  @override
  bool operator ==(Object other) => other is StatementInstitution && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

/// The account a statement is of: fixed per saved format (F4c R1).
@immutable
class StatementAccount {
  const StatementAccount({required this.institution, required this.last4, required this.kind});
  final StatementInstitution institution;
  final String last4;
  final StatementAccountKind kind;

  /// "HDFC Bank ••2222".
  String get label => '${institution.name} ••$last4';

  static bool validLast4(String s) => RegExp(r'^\d{4}$').hasMatch(s.trim());

  @override
  bool operator ==(Object other) =>
      other is StatementAccount && other.institution == institution && other.last4 == last4 && other.kind == kind;
  @override
  int get hashCode => Object.hash(institution, last4, kind);
}

/// One row of the file read with the current mapping, for the mapping
/// screen: its day (shown with the month's name, so a swapped day and
/// month is seen), whether money went out, the amount, and its details.
@immutable
class StatementSampleRow {
  const StatementSampleRow({required this.day, required this.out, required this.amountMinor, this.details = ''});
  final DateTime day;
  final bool out;
  final int amountMinor;
  final String details;
}

/// A file opened and mapped (one draft per import in progress). The
/// screens change it only through [StatementActions.update].
@immutable
class StatementDraft {
  const StatementDraft({
    required this.sheetNames,
    required this.sheet,
    required this.lines,
    this.headerRow,
    this.roles = const [],
    this.dayFirst = true,
    this.dateOrderAmbiguous = false,
    this.dateOrderChosen = false,
    this.datedByValue = false,
    this.owed = false,
    this.negativeIsOut = true,
    this.signed = false,
    this.directionNeedsConfirm = false,
    this.directionConfirmed = false,
    this.samples = const [],
    this.suggestedLast4,
    this.problem,
    this.totalsLabels = const {},
  });

  /// The workbook's sheets (one for CSV and HTML).
  final List<String> sheetNames;
  final int sheet;

  /// The first lines of the sheet, each cell as text.
  final List<List<String>> lines;

  /// The header line, when one was found or chosen.
  final int? headerRow;

  /// Per column of the header line.
  final List<StatementRole> roles;

  /// Dates are day first (5/12/26 is 5 December).
  final bool dayFirst;

  /// The dates read both ways: the owner chooses, seeing month names.
  final bool dateOrderAmbiguous;

  /// The owner chose the date order (needed when [dateOrderAmbiguous]:
  /// nothing is preselected, F4f review M1).
  final bool dateOrderChosen;

  /// Of two date columns, the one mapped as the date is the value date (as
  /// its header names it).
  final bool datedByValue;

  /// The balance is what is owed (a card).
  final bool owed;

  /// One signed amount column: a minus is money out (else money in).
  final bool negativeIsOut;

  /// The direction comes from one signed amount column.
  final bool signed;

  /// The directions rest on the balance convention alone: the owner
  /// confirms one row's direction before the import can be checked.
  final bool directionNeedsConfirm;
  final bool directionConfirmed;

  /// The first rows read with this mapping.
  final List<StatementSampleRow> samples;

  /// The account's last 4 the file's top lines suggest.
  final String? suggestedLast4;

  /// Why the mapping reads no rows yet ("Pick the date column").
  final String? problem;

  /// The printed totals' labels picked (`opening`, `closing`, `out`, `in`
  /// → the label cell's text), for a file without a balance column.
  final Map<String, String> totalsLabels;

  bool get multiSheet => sheetNames.length > 1;
  bool get hasBalance => roles.contains(StatementRole.balance);
  bool get hasTwoDates => roles.contains(StatementRole.date) && roles.contains(StatementRole.valueDate);
  bool get ready => problem == null && samples.isNotEmpty;

  /// The direction is the owner's: not resting on an unconfirmed
  /// convention (F4f review I1).
  bool get directionSettled => !directionNeedsConfirm || directionConfirmed;

  /// The date order is known: not ambiguous, or the owner chose.
  bool get dateOrderSettled => !dateOrderAmbiguous || dateOrderChosen;

  /// It can be checked and imported (with an account).
  bool get canImport => ready && directionSettled && dateOrderSettled;
}

/// What the checks said, before anything is staged (numbers only).
@immutable
class StatementChecksView {
  const StatementChecksView({
    required this.rows,
    required this.checked,
    this.continuity = 0,
    this.totals = 0,
    this.issues = 0,
    this.shapeProblems = 0,
    this.directionUnconfirmed = false,
    this.firstBadRow,
  });
  final int rows;

  /// It would import as checked (trusted rows).
  final bool checked;

  /// 1 the balances follow, -1 they do not, 0 not checked.
  final int continuity;
  final int totals;

  /// Lines that could not be read.
  final int issues;
  final int shapeProblems;
  final bool directionUnconfirmed;

  /// The row (1-based, as the file numbers it) where the balance first does
  /// not follow.
  final int? firstBadRow;

  /// A check that ran failed, or a direction the owner did not confirm:
  /// "Fix the mapping" or "Import as unchecked" (F4f review I1).
  bool get failed => continuity < 0 || totals < 0 || shapeProblems > 0 || directionUnconfirmed;
}

/// How a file differs from earlier imports of its account (counts only).
@immutable
class StatementOverlapView {
  const StatementOverlapView({
    required this.from,
    required this.to,
    this.added = 0,
    this.missing = 0,
    this.changed = 0,
    this.otherKeys = 0,
    this.dateColumnsDiffer = false,
  });
  final DateTime from;
  final DateTime to;
  final int added;
  final int missing;
  final int changed;
  final int otherKeys;
  final bool dateColumnsDiffer;
}

/// What staging gave.
sealed class StatementStageResult {
  const StatementStageResult();
}

/// Staged: the job decides the rows now.
final class StatementStaged extends StatementStageResult {
  const StatementStaged(this.importId);
  final int importId;
}

/// Stopped: the file differs from an earlier import ([overlap]).
final class StatementOverlaps extends StatementStageResult {
  const StatementOverlaps(this.overlap);
  final StatementOverlapView overlap;
}

/// Stopped: a check failed ([checks]); the owner fixes the mapping or
/// imports as unchecked.
final class StatementChecksFailedResult extends StatementStageResult {
  const StatementChecksFailedResult(this.checks);
  final StatementChecksView checks;
}

/// Opening a picked file.
sealed class StatementOpenResult {
  const StatementOpenResult();
}

final class StatementOpened extends StatementOpenResult {
  const StatementOpened(this.draft);
  final StatementDraft draft;
}

/// A protected workbook: ask for its password ([wrong]: the last one was not it).
final class StatementNeedsPassword extends StatementOpenResult {
  const StatementNeedsPassword({this.wrong = false});
  final bool wrong;
}

/// It cannot be read: [message] says why, in plain words.
final class StatementUnreadable extends StatementOpenResult {
  const StatementUnreadable(this.message);
  final String message;
}

enum StatementImportState { staged, deciding, done, undoing, undone, failed }

/// One import, for Settings → Statements and its result.
@immutable
class StatementImportView {
  const StatementImportView({
    required this.id,
    required this.account,
    required this.rows,
    required this.checked,
    required this.state,
    this.from,
    this.to,
    this.cursor = 0,
    this.matched = 0,
    this.added = 0,
    this.review = 0,
    this.checksFailed = false,
    this.notOnStatement = const [],
    this.coverage,
  });
  final int id;

  /// Payments the messages recorded on its account in its period that it
  /// does not have (F4g; insights' `statementCoverage`), oldest first.
  final List<StatementMissingView> notOnStatement;

  /// Of its rows, the share a message (SMS, email, notification) backs now
  /// (0..1; never another import or a hand entry: F4g review I3); null
  /// before it is done.
  final double? coverage;

  /// "HDFC Bank ••2222".
  final String account;
  final DateTime? from;
  final DateTime? to;
  final int rows;

  /// Balances or totals checked every amount.
  final bool checked;
  final StatementImportState state;

  /// Rows decided (or undone) so far.
  final int cursor;
  final int matched;
  final int added;
  final int review;

  /// A check failed, or a direction was not confirmed, and the owner
  /// imported it as unchecked: "Add all" says the directions are unchecked.
  final bool checksFailed;

  bool get running =>
      state == StatementImportState.staged ||
      state == StatementImportState.deciding ||
      state == StatementImportState.undoing;
}

/// A payment recorded on a statement's account in its period that the
/// statement does not have (F4g): its name, day and amount only.
@immutable
class StatementMissingView {
  const StatementMissingView({required this.title, required this.at, required this.amountMinor, this.credit = false});
  final String title;
  final DateTime at;
  final int amountMinor;
  final bool credit;
}

/// An account's balance from its latest statement (F4g; insights'
/// `balanceSince`): as printed at the end of [day] (owed for a card), and
/// what was recorded on it since. Never shown as today's balance.
@immutable
class StatementBalanceView {
  const StatementBalanceView({
    required this.account,
    required this.day,
    required this.balanceMinor,
    this.owed = false,
    this.checked = true,
    this.inSinceMinor = 0,
    this.outSinceMinor = 0,
  });

  /// "Acme Bank ••2222".
  final String account;
  final DateTime day;
  final int balanceMinor;
  final bool owed;

  /// From a file whose balances were checked; false: as printed by one
  /// whose checks failed or could not run (F4g review M4).
  final bool checked;
  final int inSinceMinor;
  final int outSinceMinor;
}

/// The owner settled a statement row that no longer waits (a late SMS or
/// another import recorded it): "Already recorded".
class StatementAlreadyRecorded implements Exception {
  const StatementAlreadyRecorded(this.txnId);
  final String? txnId;
}

/// Another import is being added or undone: try again when it finishes.
class StatementBusy implements Exception {
  const StatementBusy();
}

/// Everything the statement screens do. Notifies when imports change (a
/// stage, the job's progress, an undo).
abstract class StatementActions extends ChangeNotifier {
  /// Imports, newest first.
  List<StatementImportView> get imports;

  /// The institutions an account can be at, for the account picker.
  List<StatementInstitution> get institutions;

  /// The accounts statements were imported for before (newest first).
  List<StatementAccount> get recentAccounts;

  /// The Track-from date: rows before it are saved but not counted.
  DateTime? get trackFrom;

  /// Each account's balance from its latest statement (F4g).
  List<StatementBalanceView> get balances;

  /// Reloads [imports] (the job's progress).
  Future<void> refresh();

  /// The document picker; false when cancelled. The file is kept in memory
  /// for [open] only: its name is never shown.
  Future<bool> pick();

  /// Drops the picked file, its grid and mapping from memory: the owner
  /// left the flow without staging (F4f review M4). Staging drops it too.
  void discard();

  /// Opens the picked file (with [password] for a protected workbook, at
  /// [sheet] of a workbook), with the balance convention [owed].
  Future<StatementOpenResult> open({String? password, int? sheet, bool owed = false});

  /// [draft] with the owner's change applied, read again.
  Future<StatementDraft> update(
    StatementDraft draft, {
    int? headerRow,
    int? column,
    StatementRole? role,
    bool? dayFirst,
    bool? owed,
    bool? negativeIsOut,
    Map<String, String>? totalsLabels,
  });

  /// The owner confirmed that [sample]'s direction reads right, on exactly
  /// [draft]'s mapping (the only way a direction is confirmed).
  Future<StatementDraft> confirmDirection(StatementDraft draft, StatementSampleRow sample);

  /// The checks for [draft] as [account]'s statement, before staging.
  Future<StatementChecksView> check(StatementDraft draft, StatementAccount account);

  /// Stages [draft] as [account]'s statement. [unchecked]: the owner chose
  /// "Import as unchecked" after a failed check; [anyway]: after seeing
  /// the overlap.
  Future<StatementStageResult> stage(
    StatementDraft draft,
    StatementAccount account, {
    bool unchecked = false,
    bool anyway = false,
  });

  /// Undoes a whole import (a revision: what it added goes, what others
  /// back stays). Throws [StatementBusy] while another import runs.
  Future<void> undo(int importId);

  /// Pauses the import being added or undone; it goes on at the next start.
  Future<void> pause();

  /// "Add all as payments": the import's rows still waiting. Returns how many.
  Future<int> addAll(int importId);

  /// What [addAll] would post, by direction: shown before it posts.
  Future<({int moneyOut, int moneyIn})> addAllSummary(int importId);

  /// Counts from [day]: moves Track-from (the owner's tap only); returns a
  /// message for the screen.
  Future<String?> countFrom(DateTime day);

  /// Statement row [messageId] is its own payment, from the payment sheet
  /// ("Not the same payment").
  Future<void> separate(String messageId);

  /// Statement row [messageId] is payment [txnId] (Same as), and when
  /// [remember] the two accounts are one from now on (the D6e question).
  /// [separate]: from the payment sheet, moving a row the matcher attached
  /// elsewhere; from Review it is false (a row no longer waiting is refused:
  /// [StatementAlreadyRecorded]).
  Future<void> sameAs(String messageId, String txnId, {bool remember = false, bool separate = false});

  /// The link the "remember" choice would add for row [messageId] and
  /// payment [txnId] ("Card ••1111 is on account ••2222"), or null.
  Future<String?> rememberLabel(String messageId, String txnId);

  /// Corrects an account's type (the owner's word).
  Future<void> setAccountKind(String accountId, StatementAccountKind kind);
}

/// The app's statement actions while it runs, for the payment sheet's
/// statement-row actions (opened from many places: Activity, Overview,
/// links, Splits): set by the device shell and the preview, null in tests
/// that do not set it (then the sheet shows no statement actions).
StatementActions? activeStatements;

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "5 Dec 2026": a day with its month's name.
String statementDay(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// "1–30 Nov 2026", "28 Nov – 4 Dec 2026", "28 Dec 2026 – 3 Jan 2027".
String statementPeriod(DateTime? from, DateTime? to) {
  if (from == null || to == null) return '';
  if (from.year != to.year) return '${statementDay(from)} – ${statementDay(to)}';
  if (from.month != to.month) return '${from.day} ${_months[from.month - 1]} – ${statementDay(to)}';
  if (from.day == to.day) return statementDay(to);
  return '${from.day}–${statementDay(to)}';
}
