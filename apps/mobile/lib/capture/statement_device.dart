/// Statement import on the phone for the screens (F4f): [DeviceStatements]
/// implements the app's [StatementActions] over the F4e service
/// (`StatementImportService`) and the statements package. The picked
/// file's bytes and its read grid live in this object's memory for one
/// import; the uri and name are never kept, shown or logged; a password
/// is used for one `open` call and dropped. Logs error types only.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:money_ingestion/money_ingestion.dart' as ingestion show InstitutionType, institutions;
import 'package:money_ingestion/money_ingestion.dart' show Direction;
import 'package:money_insights/money_insights.dart'
    show AccountBalance, MoneyFlow, Payment, balanceSince, statementCoverage;
import 'package:money_reconciliation/money_reconciliation.dart' show AccountType, ItsPayment, SameAs, isStatementReader;
import 'package:money_statements/money_statements.dart';
import 'package:money_storage/money_storage.dart' as store;

import '../app/statements.dart' hide StatementStaged;
import '../app/payee.dart' show displayPayee;
import '../app/statements.dart' as app show StatementStaged;
import 'capture_api.dart';
import 'ledger.dart';
import 'statement_import.dart';
import 'statement_figures.dart';
import 'statement_prepare.dart' show previewedFileHash;
import 'track_from.dart';

class DeviceStatements extends StatementActions {
  DeviceStatements(this.api, {StatementImportService? service, DateTime Function()? clock})
    : service = service ?? StatementImportService(api),
      _clock = clock ?? DateTime.now;

  final CaptureApi api;
  final StatementImportService service;
  final DateTime Function() _clock;

  // The import in progress (memory only).
  Uint8List? _bytes;
  String? _readError;
  PreviewedFile? _file;
  StatementMapping? _mapping;
  StatementDraft? _current;
  var _ambiguous = false;
  var _dateOrderChosen = false;

  var _imports = <StatementImportView>[];
  var _balances = <StatementBalanceView>[];

  /// The figures (balances, payments not on a statement) are computed when
  /// the imports change state, not on every progress poll.
  String? _figuresFor;
  final _missing = <int, List<StatementMissingView>>{};
  var _recent = <StatementAccount>[];
  DateTime? _trackFrom;
  final _formats = <int, store.StatementFormatRecord?>{};

  @override
  List<StatementImportView> get imports => _imports;

  @override
  List<StatementBalanceView> get balances => _balances;

  @override
  List<StatementInstitution> get institutions => [
    for (final i in _known)
      if (i.type != ingestion.InstitutionType.merchant) StatementInstitution(i.id, i.name),
  ];

  static const _known = ingestion.institutions;

  @override
  List<StatementAccount> get recentAccounts => _recent;

  @override
  DateTime? get trackFrom => _trackFrom;

  StatementInstitution _institution(String? id) => StatementInstitution(
    id ?? '?',
    _known.where((i) => i.id == id).firstOrNull?.name ?? 'Unknown bank',
  );

  @override
  Future<void> refresh() async {
    try {
      final records = await service.imports();
      final signature = [for (final r in records) '${r.id}:${r.state.name}'].join(',');
      if (signature != _figuresFor && !records.any((r) => r.state == store.StatementImportState.deciding ||
          r.state == store.StatementImportState.undoing || r.state == store.StatementImportState.staged)) {
        await _figures(records);
        _figuresFor = signature;
      }
      final views = <StatementImportView>[];
      final recent = <StatementAccount>[];
      for (final r in records) {
        final f = _formats[r.formatId] ??= await _format(r.formatId);
        final inst = _institution(f?.institutionId);
        final mask = f?.accountMask ?? r.accountId.split(':').last;
        views.add(
          StatementImportView(
            id: r.id,
            account: '${inst.name} ••$mask',
            from: _day(r.periodFrom),
            to: _day(r.periodTo),
            rows: r.rows,
            checked: r.mode == store.StatementImportMode.checked,
            state: StatementImportState.values.byName(r.state.name),
            cursor: r.cursor,
            matched: r.counts?.matched ?? 0,
            added: r.counts?.added ?? 0,
            review: r.counts?.review ?? 0,
            checksFailed: r.checksFailed,
            notOnStatement: _missing[r.id] ?? const [],
          ),
        );
        if (f != null) {
          final a = StatementAccount(
            institution: inst,
            last4: f.accountMask,
            kind: StatementAccountKind.values.asNameMap()[f.accountType.name] ?? StatementAccountKind.bank,
          );
          if (!recent.contains(a)) recent.add(a);
        }
      }
      _imports = views;
      _recent = recent;
      _trackFrom = await loadTrackFrom(api);
    } on Object catch (e) {
      debugPrint('Statement imports not read: ${e.runtimeType}');
    }
    notifyListeners();
  }

  /// Balances and the payments not on each statement, from insights
  /// (`balanceSince`, `statementCoverage`) over the ledger's payments.
  Future<void> _figures(List<store.StatementImportRecord> records) async {
    final labels = <String, String>{};
    for (final r in records) {
      final f = _formats[r.formatId] ??= await _format(r.formatId);
      labels[r.accountId] = '${_institution(f?.institutionId).name} ••${f?.accountMask ?? r.accountId.split(':').last}';
    }
    await withLedger(api, service.ledger, (s) async {
      if (s == null) return;
      final posted = await s.postedBetween();
      final payments = <Payment>[];
      final onStatement = <String>{};
      final shown = <String, (String, bool)>{};
      for (final p in posted) {
        final t = p.txn;
        final credit = t.direction == Direction.credit;
        payments.add(
          Payment(
            id: t.id,
            at: t.occurredAt,
            amountMinor: t.amountMinor,
            flow: credit ? MoneyFlow.income : MoneyFlow.spend,
            category: 'other',
            account: p.account?.id ?? t.accountId,
          ),
        );
        if (p.readers.any(isStatementReader)) onStatement.add(t.id);
        shown[t.id] = (displayPayee(t.counterparty, merchant: p.merchant) ?? (credit ? 'Money received' : 'Payment'), credit);
      }
      _missing.clear();
      for (final r in records) {
        final period = statementPeriodOf(r);
        if (period == null) continue;
        _missing[r.id] = [
          for (final p in statementCoverage(period, payments, onStatement).notOnStatement)
            StatementMissingView(title: shown[p.id]!.$1, at: p.at, amountMinor: p.amountMinor, credit: shown[p.id]!.$2),
        ];
      }
      final types = {for (final a in await s.accounts()) a.id: a.type};
      _balances = [
        for (final b in await s.latestStatementBalances())
          if (DateTime.tryParse(b.day) case final day?)
            () {
              final since = balanceSince(
                AccountBalance(
                  account: b.accountId,
                  day: day,
                  balanceMinor: b.balanceMinor,
                  owed: types[b.accountId] == AccountType.card,
                ),
                payments,
              );
              return StatementBalanceView(
                account: labels[b.accountId] ?? '••${b.accountId.split(':').last}',
                day: since.balance.day,
                balanceMinor: b.balanceMinor,
                owed: since.balance.owed,
                inSinceMinor: since.inMinor,
                outSinceMinor: since.outMinor,
              );
            }(),
      ];
    });
  }

  Future<store.StatementFormatRecord?> _format(int id) =>
      withLedger(api, service.ledger, (s) async => s?.statementFormat(id));

  static DateTime? _day(String? iso) => iso == null ? null : DateTime.tryParse(iso);

  @override
  Future<bool> pick() async {
    _clear();
    final p = await service.pick();
    if (p == null) return false;
    try {
      _bytes = await service.read(p.uri, size: p.size);
    } on PlatformException catch (e) {
      _readError = e.message == 'too large'
          ? 'This file is over 20 MB. Download a shorter period.'
          : "Couldn't read the file.";
    }
    return true;
  }

  void _clear() {
    _bytes = null;
    _readError = null;
    _file = null;
    _mapping = null;
    _current = null;
    _ambiguous = false;
    _dateOrderChosen = false;
    _header = null;
  }

  /// Whether a file is held in memory (tests: [discard] and staging drop it).
  @visibleForTesting
  bool get holdsFile => _bytes != null || _file != null || _mapping != null || _current != null;

  @override
  void discard() => _clear();

  @override
  Future<StatementOpenResult> open({String? password, int? sheet, bool owed = false}) async {
    if (_readError case final e?) return StatementUnreadable(e);
    final bytes = _bytes;
    if (bytes == null) return const StatementUnreadable("Couldn't read the file.");
    try {
      final p = await service.preview(
        bytes,
        password: password,
        sheet: sheet,
        convention: owed ? BalanceConvention.owed : BalanceConvention.held,
      );
      final file = p.file;
      if (file == null) return const StatementUnreadable("Couldn't read the file.");
      _file = file;
      _ambiguous = p.dateOrderAmbiguous;
      _dateOrderChosen = false;
      _mapping = p.mappingJson == null
          ? null
          : StatementMapping.fromJson(jsonDecode(p.mappingJson!) as Map<String, Object?>);
      return StatementOpened(_draft(p.headerRow, sheetNames: p.sheetNames, suggestedLast4: p.suggestedLast4));
    } on StatementReadFailed catch (e) {
      return switch (e.error) {
        'passwordRequired' => const StatementNeedsPassword(),
        'wrongPassword' => const StatementNeedsPassword(wrong: true),
        'unsupportedEncryption' => const StatementUnreadable(
          "This file's password protection isn't supported. Download it as CSV, or save an unprotected copy.",
        ),
        'unsupportedFormat' => const StatementUnreadable(
          "This kind of file can't be read yet. Download the statement as CSV or Excel.",
        ),
        'tooLarge' => const StatementUnreadable('This file is too large. Download a shorter period.'),
        _ => const StatementUnreadable("This file couldn't be read as a statement."),
      };
    }
  }

  List<String> _sheetNames = const [''];
  String? _suggestedLast4;
  int? _header;

  /// The draft for the current file, header line and mapping.
  StatementDraft _draft(int? header, {List<String>? sheetNames, String? suggestedLast4}) {
    if (sheetNames != null) _sheetNames = sheetNames;
    if (suggestedLast4 != null) _suggestedLast4 = suggestedLast4;
    _header = header;
    final file = _file!;
    final grid = file.grid;
    final lines = [for (var r = 0; r < grid.length && r < 30; r++) [for (final c in grid.rows[r]) c.text]];
    var m = _mapping;
    if (m == null && header != null && header < grid.length) {
      final roles = suggestRoles(grid.rows[header]);
      m = StatementMapping(roles: roles, shape: _shapeOf(roles, null), balance: BalanceConvention.held);
      _mapping = m;
    }
    final samples = <StatementSampleRow>[];
    String? problem;
    var needsConfirm = false;
    if (m == null || header == null) {
      problem = 'Pick the header line: the one that names the columns.';
    } else if (!m.isValid) {
      problem = 'Pick the date column and the money columns (money out and in, or an amount).';
    } else {
      // The first rows only: a slice of the sheet, read on this isolate.
      final end = header + 60 < grid.length ? header + 60 : grid.length;
      final slice = Grid(grid.kind, grid.rows.sublist(0, end), date1904: grid.date1904);
      try {
        final table = readRows(slice, header, m);
        for (final r in table.rows.take(6)) {
          samples.add(
            StatementSampleRow(
              day: DateTime(r.day.year, r.day.month, r.day.day),
              out: r.direction.name == 'debit',
              amountMinor: r.amountMinor,
              details: r.narration,
            ),
          );
        }
        needsConfirm = m.needsDirectionConfirm(bareSigns: table.bareSignRows > 0, moneyFromHeaders: table.moneyFromHeaders);
        if (samples.isEmpty) problem = 'No rows read this way. Check the header line and the columns.';
      } on StatementException catch (e) {
        problem = "The columns don't read as a statement (${e.error.name}).";
      }
    }
    final d = StatementDraft(
      sheetNames: _sheetNames,
      sheet: file.sheet,
      lines: lines,
      headerRow: header,
      roles: [for (final r in m?.roles ?? const <ColumnRole>[]) StatementRole.values.byName(r.name)],
      dayFirst: (m?.dateOrder ?? DateOrder.dayFirst) == DateOrder.dayFirst,
      dateOrderAmbiguous: _ambiguous,
      dateOrderChosen: _dateOrderChosen,
      datedByValue: _datedByValue(m, header),
      owed: m?.balance == BalanceConvention.owed,
      negativeIsOut: m?.negativeIsOut ?? true,
      signed: m?.shape == DirectionShape.signed,
      directionNeedsConfirm: needsConfirm,
      directionConfirmed: m?.directionConfirmed ?? false,
      samples: samples,
      suggestedLast4: _suggestedLast4,
      problem: problem,
      totalsLabels: {'opening': ?m?.totals?.opening, 'closing': ?m?.totals?.closing},
    );
    _current = d;
    return d;
  }

  /// The column mapped as the date is the one its header calls a value
  /// date (as F4e's `readForImport` decides `dateColumn`).
  bool _datedByValue(StatementMapping? m, int? header) {
    final grid = _file?.grid;
    if (m == null || header == null || grid == null || header >= grid.length) return false;
    final col = m.columnOf(ColumnRole.date);
    final named = suggestRoles(grid.rows[header]);
    return col != null && col < named.length && named[col] == ColumnRole.valueDate;
  }

  /// The direction shape the roles call for ([keep] when they still fit).
  static DirectionShape _shapeOf(List<ColumnRole> roles, DirectionShape? keep) {
    if (roles.contains(ColumnRole.moneyOut) || roles.contains(ColumnRole.moneyIn)) return DirectionShape.twoColumns;
    if (roles.contains(ColumnRole.drCr)) return DirectionShape.amountWithDrCrColumn;
    if (keep == DirectionShape.amountWithSuffix || keep == DirectionShape.signed) return keep!;
    return DirectionShape.signed;
  }

  @override
  Future<StatementDraft> update(
    StatementDraft draft, {
    int? headerRow,
    int? column,
    StatementRole? role,
    bool? dayFirst,
    bool? owed,
    bool? negativeIsOut,
    Map<String, String>? totalsLabels,
  }) async {
    final file = _file;
    if (file == null) throw StateError('no file open');
    if (headerRow != null && headerRow != _header) {
      _mapping = null;
      final d = _draft(headerRow);
      return d;
    }
    var m = _mapping;
    if (m == null) return _draft(_header);
    if (column != null && role != null) {
      final roles = [...m.roles];
      while (roles.length <= column) {
        roles.add(ColumnRole.ignore);
      }
      // One column per role (but ignore).
      final next = ColumnRole.values.byName(role.name);
      if (next != ColumnRole.ignore) {
        for (var i = 0; i < roles.length; i++) {
          if (roles[i] == next) roles[i] = ColumnRole.ignore;
        }
      }
      roles[column] = next;
      m = m.copyWith(roles: roles, shape: _shapeOf(roles, m.shape));
    }
    if (dayFirst != null) {
      m = m.copyWith(dateOrder: dayFirst ? DateOrder.dayFirst : DateOrder.monthFirst);
      _dateOrderChosen = true;
    }
    if (owed != null) m = m.copyWith(balance: owed ? BalanceConvention.owed : BalanceConvention.held);
    if (negativeIsOut != null) m = m.copyWith(negativeIsOut: negativeIsOut);
    if (totalsLabels != null) {
      m = m.copyWith(totals: TotalsLabels(opening: totalsLabels['opening'], closing: totalsLabels['closing']));
    }
    _mapping = m;
    return _draft(_header);
  }

  @override
  Future<StatementDraft> confirmDirection(StatementDraft draft, StatementSampleRow sample) async {
    // Only from the preview action that showed [sample] read with exactly
    // this mapping (F4a re-review: `confirmDirection` is blind otherwise).
    final m = _mapping;
    if (m == null || !identical(draft, _current) || !draft.samples.contains(sample)) {
      throw StateError('the mapping changed');
    }
    _mapping = m.confirmDirection();
    return _draft(_header);
  }

  StatementImportRequest _request(StatementAccount account, {bool unchecked = false, bool anyway = false}) {
    final file = _file;
    final m = _mapping;
    final header = _header;
    if (file == null || m == null || header == null) throw StateError('nothing to import');
    return StatementImportRequest(
      file: file,
      headerRow: header,
      mappingJson: jsonEncode(m.toJson()),
      institutionId: account.institution.id,
      accountMask: account.last4,
      accountType: account.kind.name,
      formatName: '${account.institution.name} ${account.kind.label.toLowerCase()}',
      asMatchOnly: unchecked,
      importAnyway: anyway,
    );
  }

  StatementChecksView _checks(StatementCheck k) => StatementChecksView(
    rows: k.rows,
    checked: k.mode == store.StatementImportMode.checked,
    continuity: k.continuity,
    totals: k.totals,
    issues: k.issues,
    shapeProblems: k.shapeProblems,
    directionUnconfirmed: k.directionUnconfirmed,
    firstBadRow: k.firstBadLine == null ? null : (_file?.grid.sheetRowOf(k.firstBadLine!) ?? k.firstBadLine!) + 1,
  );

  /// [draft] is the one last shown: checks and staging run on exactly the
  /// mapping the owner saw (and confirmed).
  void _shown(StatementDraft draft) {
    if (!identical(draft, _current)) throw StateError('the mapping changed');
  }

  @override
  Future<StatementChecksView> check(StatementDraft draft, StatementAccount account) async {
    _shown(draft);
    return _checks(await service.check(_request(account)));
  }

  @override
  Future<StatementStageResult> stage(
    StatementDraft draft,
    StatementAccount account, {
    bool unchecked = false,
    bool anyway = false,
  }) async {
    _shown(draft);
    // The previewed grid is still the picked file's (F4e follow-up nit:
    // `fileHash` checked where both are present).
    final bytes = _bytes;
    final file = _file;
    if (bytes != null && file != null && await compute(_hashOf, (bytes, file.sheet)) != file.fileHash) {
      throw StateError('the file changed');
    }
    try {
      final out = await service.stage(_request(account, unchecked: unchecked, anyway: anyway));
      if (out.overlap case final o? when !out.staged) {
        return StatementOverlaps(
          StatementOverlapView(
            from: DateTime.parse(o.from),
            to: DateTime.parse(o.to),
            added: o.added,
            missing: o.missing,
            changed: o.changed,
            otherKeys: o.otherKeys,
            dateColumnsDiffer: o.dateColumnsDiffer,
          ),
        );
      }
      _clear();
      unawaited(refresh());
      return app.StatementStaged(out.importId!);
    } on StatementChecksFailed catch (e) {
      return StatementChecksFailedResult(_checks(e.check));
    }
  }

  Future<T> _busy<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on store.StatementLaneBusy {
      throw const StatementBusy();
    } on store.StatementRowNotWaiting catch (e) {
      throw StatementAlreadyRecorded(e.txnId);
    } finally {
      unawaited(refresh());
    }
  }

  @override
  Future<void> undo(int importId) => _busy(() => service.undo(importId));

  @override
  Future<void> pause() => _busy(service.cancel);

  @override
  Future<int> addAll(int importId) => _busy(() => service.addAll(importId));

  @override
  Future<({int moneyOut, int moneyIn})> addAllSummary(int importId) => service.addAllSummary(importId);

  @override
  Future<String?> countFrom(DateTime day) async {
    await changeTrackFrom(api, day, now: _clock);
    await refresh();
    return 'Counting from ${statementDay(day)}.';
  }

  @override
  Future<void> separate(String messageId) =>
      _busy(() => service.settle(messageId, const ItsPayment(), separate: true));

  @override
  Future<void> sameAs(String messageId, String txnId, {bool remember = false, bool separate = false}) =>
      _busy(() async {
        await service.settle(messageId, SameAs(txnId), separate: separate);
        if (!remember) return;
        final link = await service.proposedLink(messageId, txnId);
        if (link != null) await service.addLink(link);
      });

  @override
  Future<String?> rememberLabel(String messageId, String txnId) async {
    try {
      final link = await service.proposedLink(messageId, txnId);
      if (link == null) return null;
      String mask(String id) => id.split(':').last;
      return 'Remember that ••${mask(link.alias)} is on account ••${mask(link.account)}';
    } on Object catch (e) {
      debugPrint('Account link not read: ${e.runtimeType}');
      return null;
    }
  }

  @override
  Future<void> setAccountKind(String accountId, StatementAccountKind kind) =>
      _busy(() => service.setAccountType(accountId, AccountType.values.byName(kind.name)));
}

String _hashOf((Uint8List, int) f) => previewedFileHash(f.$1, f.$2);
