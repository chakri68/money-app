import 'dart:convert';

import 'package:flutter/foundation.dart' hide Category;
import 'package:money_domain/money_domain.dart' show normaliseVpa;
import 'package:money_ingestion/money_ingestion.dart' show cleanOwnerNotes;

import 'pay_page.dart';

import 'insights.dart' show MonthlyBudget;
import 'kv.dart';
import 'nudges/nudge.dart';
import 'own_categories.dart' show CategorySettings;
import 'snapshot.dart' show Category;

/// Prefs (F5, ADR-005): the app's settings, typed, with defaults, in one
/// schema. Stored in the shared encrypted key-value store under `settings:`,
/// one key per setting (so the UI and a headless job writing different
/// settings never overwrite each other), so the job engines read what the
/// screens wrote. Nothing else reads or writes `settings:` keys.
///
/// Each setting is a [Pref]: its key, its default and how it is stored. A
/// value that is missing or unreadable reads as the default. Track-from and
/// the setup flag keep the exact keys and JSON they had before Prefs
/// (`{"at": millis}`, `{"done": bool}`), so existing installs read the same.
///
/// [version] is the schema's version, saved by [migrate] (UI start only).
/// Headless engines never migrate: a later schema that changes how a
/// setting is stored must keep decoding the old format too (or migrate in
/// every engine).
class Prefs extends ChangeNotifier {
  Prefs(this._store);
  final KeyValueStore _store;

  static const prefix = 'settings:';
  static const version = 1;

  // --- The schema -------------------------------------------------------

  /// Messages before this local midnight are kept but not read or counted.
  /// Null until one is chosen (or the first load saves this month's start).
  static final trackFrom = Pref<DateTime?>(
    'trackFrom',
    null,
    (v) => v == null ? null : {'at': v.millisecondsSinceEpoch},
    (j) => switch (j) {
      {'at': final int at} => DateTime.fromMillisecondsSinceEpoch(at),
      _ => null,
    },
  );

  /// First-run setup: null on a new install (not decided yet), false while
  /// it is open, true once done. An unreadable value counts as done.
  static final setupDone = Pref<bool?>(
    'setup',
    null,
    (v) => v == null ? null : {'done': v},
    (j) => j is Map ? j['done'] == true : true,
    unreadable: true,
  );

  /// The intro slides before setup were seen (or skipped): not shown again.
  static final introSeen = Pref.flag('setup.introSeen', false);

  /// The sheet offering the local model, once after setup, was shown.
  static final modelSheetShown = Pref.flag('model.sheetShown', false);

  /// Overview's card offering the local model was closed.
  static final modelCardClosed = Pref.flag('model.cardClosed', false);

  /// Whether a nudge of this kind may show at all.
  static Pref<bool> nudgeOn(NudgeKind kind) => _nudgeOn[kind]!;
  static final _nudgeOn = {for (final k in NudgeKind.values) k: Pref.flag('nudge.${k.name}', true)};

  /// Show the real title and text on the lock screen (else the kind's
  /// redacted line).
  static final lockScreenDetails = Pref.flag('nudges.lockScreenDetails', false);

  /// The notification permission was asked for once (it is asked in
  /// context, never at start, and not again after a refusal).
  static final notificationsAsked = Pref.flag('nudges.asked', false);

  static final quietHours = Pref<QuietHours>(
    'quietHours',
    const QuietHours(),
    (v) => {'on': v.on, 'start': v.startMinute, 'end': v.endMinute},
    (j) => switch (j) {
      {'on': final bool on, 'start': final int s, 'end': final int e} when _minute(s) && _minute(e) => QuietHours(
        on: on,
        startMinute: s,
        endMinute: e,
      ),
      _ => const QuietHours(),
    },
  );

  /// When the spending summary comes (T9).
  static final digest = Pref<DigestSchedule>(
    'digest',
    const DigestSchedule(),
    (v) => {'cadence': v.cadence.name, 'at': v.minute, 'weekday': v.weekday},
    (j) => switch (j) {
      {'cadence': final String c, 'at': final int at, 'weekday': final int wd}
          when _minute(at) && wd >= DateTime.monday && wd <= DateTime.sunday =>
        DigestSchedule(cadence: DigestCadence.values.asNameMap()[c] ?? DigestCadence.daily, minute: at, weekday: wd),
      _ => const DigestSchedule(),
    },
  );

  /// Monthly budgets (T8): none until the user sets one; at most one total
  /// (no category) and one per category key. Stored as
  /// `{"v": [{"category": null|key, "limit": paise}]}`; an entry that cannot
  /// be read (no positive whole limit) is skipped.
  static final budgets = Pref<List<MonthlyBudget>>(
    'budgets',
    const [],
    (v) => {
      'v': [
        for (final b in v) {'category': b.category, 'limit': b.limitMinor},
      ],
    },
    (j) => switch (j) {
      {'v': final List l} => [for (final b in l) ?_budgetOf(b)],
      _ => const [],
    },
  );

  static MonthlyBudget? _budgetOf(Object? j) => switch (j) {
    {'limit': final int limit} when limit > 0 => MonthlyBudget(
      category: switch ((j as Map)['category']) {
        final String c when c.isNotEmpty => c,
        _ => null,
      },
      limitMinor: limit,
    ),
    _ => null,
  };

  /// Budget alert thresholds in whole percents, ascending (T8).
  static final alertThresholds = Pref<List<int>>(
    'alertThresholds',
    const [80, 100],
    (v) => {'v': v},
    (j) => switch (j) {
      {'v': final List l} when l.isNotEmpty && l.every((t) => t is int && t > 0 && t <= 1000) => [
        for (final t in l) t as int,
      ]..sort(),
      _ => const [80, 100],
    },
  );

  /// Unusual charges (T17): a payment to a new payee alerts from this
  /// amount (paise; ₹2,000). Stored `{"v": paise}`; anything else, or not
  /// above zero, reads as the default. Whether they alert at all is the
  /// kind's toggle (`nudgeOn(NudgeKind.unusual)`).
  static final alertNewPayeeMin = Pref<int>(
    'alerts.newPayeeMin',
    200000,
    (v) => {'v': v},
    (j) => switch (j) {
      {'v': final int v} when v > 0 => v,
      _ => 200000,
    },
  );

  /// The amounts Settings offers for [alertNewPayeeMin].
  static const alertNewPayeeMins = [50000, 100000, 200000, 500000, 1000000];

  /// Unusual charges (T17): "far above usual" is at least this many times
  /// the payee's usual amount (and ₹1,000 over it). 2 to 10; default 3.
  static final alertMultiple = Pref<int>(
    'alerts.multiple',
    3,
    (v) => {'v': v},
    (j) => switch (j) {
      {'v': final int v} when v >= 2 && v <= 10 => v,
      _ => 3,
    },
  );

  /// The multiples Settings offers for [alertMultiple].
  static const alertMultiples = [2, 3, 5];

  /// Unusual charges (T17): a payment between 00:30 and 05:00 counts as
  /// unusual (unless the payee is usually paid then).
  static final alertOddHour = Pref.flag('alerts.oddHour', true);

  /// App lock (T15): off by default (nothing stored). A stored value that
  /// cannot be read counts as **on** (fails closed; the phone's own unlock
  /// still opens it). Kotlin's privacy tile reads `on` too (`LockSetting`;
  /// contract: `test/contracts/privacy_pref.tsv`).
  static final lock = Pref<LockPref>(
    'lock',
    const LockPref(),
    (v) => {'on': v.on, 'timeoutSeconds': v.timeout.inSeconds},
    (j) => switch (j) {
      {'on': final bool on, 'timeoutSeconds': final int s} when s >= 0 => LockPref(on: on, timeout: Duration(seconds: s)),
      _ => const LockPref(on: true),
    },
    unreadable: const LockPref(on: true),
  );

  /// Privacy mode (amounts hidden) remembered across starts (T15). The
  /// home-screen widget hides today's spend while it is on. Written by the
  /// app (the eye, Settings → Security) and by the quick-settings tile's
  /// Kotlin `PrivacyPref`, which mirrors this exact key and JSON
  /// (`{"v": bool}`; contract: `test/contracts/privacy_pref.tsv`).
  static final privacyMode = Pref.flag('privacyMode', false);

  /// Keep the app out of screenshots and blank in Recents at all times
  /// (`FLAG_SECURE`, T15). Off: only while locked.
  static final hideInRecents = Pref.flag('security.hideInRecents', false);

  /// The home-screen widget shows today's spend (T5); off: it hides the
  /// amount ("••••"; never payees either way).
  static final widgetShowsAmount = Pref.flag('widget.amount', true);

  /// The account the last payment entered by hand named (an
  /// `AccountChoice.id`; null: none yet, or "Other account"). The add sheet
  /// starts on it when the payee was never paid from a known account (T6).
  static final lastEntryAccount = Pref<String?>(
    'entry.lastAccount',
    null,
    (v) => v == null ? null : {'v': v},
    (j) => switch (j) {
      {'v': final String v} when v.isNotEmpty => v,
      _ => null,
    },
  );

  /// The owner's own UPI id (T12): what a split reminder's pay link pays,
  /// so a friend pays the owner. Null until the owner types it (asked once,
  /// the first time they remind someone; changed in Settings); never guessed.
  /// Stored normalised; a stored value that is not a UPI id reads as unset.
  /// Written through [setOwnerUpi], which refuses anything else.
  static final ownerUpiId = Pref<String?>(
    'me.upiId',
    null,
    (v) => v == null ? null : {'v': v},
    (j) => switch (j) {
      {'v': final String v} => normaliseVpa(v),
      _ => null,
    },
  );

  /// The name a pay link shows the payer (`pn`, T12); null: none given (the
  /// link then names the UPI id). At most [ownerNameMax] characters.
  static final ownerName = Pref<String?>(
    'me.name',
    null,
    (v) => v == null ? null : {'v': v},
    (j) => switch (j) {
      {'v': final String v} when v.trim().isNotEmpty => v.trim(),
      _ => null,
    },
  );

  static const ownerNameMax = 50;

  /// The pay-link hand-off page (F6, [PayPage]): an `https://` address;
  /// reminders then link to it with the payment in the fragment, so the
  /// link is tappable where `upi://` is not. Null (the default): off,
  /// reminders carry the `upi://` link. A stored value that is not a page
  /// address reads as off. Backed up like the owner's UPI id (the same
  /// owner's page on a new phone). Written through [setPayPage].
  static final payPage = Pref<String?>(
    'reminders.payPage',
    null,
    (v) => v == null ? null : {'v': v},
    (j) => switch (j) {
      {'v': final String v} => PayPage.normalise(v),
      _ => null,
    },
  );

  /// Auto-settle (T13): a friend's payment that matches one of their split
  /// parts exactly settles it (with Undo). Off: it is only suggested on
  /// their sheet.
  static final autoSettle = Pref.flag('splits.autoSettle', true);

  /// Back up every week to the place chosen (T16). On only while a
  /// passphrase is kept for it (wrapped by the Keystore); never carried in a
  /// backup (`settings:backup.` describes this phone).
  static final backupAuto = Pref.flag('backup.auto', false);

  /// Put the captured SMS texts in backups too (T16). Off: they stay on
  /// this phone; payments, people and settings are backed up.
  static final backupMessages = Pref.flag('backup.messages', false);

  /// Quick labels (T20): what a person-like UPI payment was, in one tap
  /// (on its notification and its sheet). Ordered as the owner arranged
  /// them; at most [QuickLabel.max]. Stored
  /// `{"v": [{"name", "category", "remember"}]}`; an entry that cannot be
  /// read (no name, too long, a category this build does not offer, a name
  /// already listed) is skipped. Whether the notification asks at all is
  /// the kind's toggle (`nudgeOn(NudgeKind.quickLabel)`).
  static final quickLabels = Pref<List<QuickLabel>>(
    'quickLabels',
    QuickLabel.defaults,
    (v) => {
      'v': [for (final l in v) l.toJson()],
    },
    (j) => switch (j) {
      {'v': final List l} => QuickLabel.cleaned([for (final x in l) ?QuickLabel.fromJson(x)]),
      _ => QuickLabel.defaults,
    },
  );

  /// Put the payments' receipts (photos, PDFs; T19) in backups. On by
  /// default; off makes backups smaller (a restore elsewhere then lists
  /// the receipts as not on that phone).
  static final backupReceipts = Pref.flag('backup.receipts', true);

  /// The owner's notes for the model (F3): how they like payees named and
  /// payments categorised ("Payments to Acme Mart are groceries"). Read by
  /// the model's notes pass for each new money reading (never the money
  /// fields). Owner content: never logged; carried by backups inside the
  /// encrypted container like every setting. Stored `{"v": [note, ...]}`,
  /// read back cleaned (`cleanOwnerNotes`: within the limits, nothing that
  /// could break the prompt); none: nothing stored.
  /// The owner's own categories and the built-ins they hid (owner
  /// 2026-12-20, `own_categories.dart`).
  static final categories = Pref<CategorySettings>(
    'categories',
    CategorySettings.none,
    (v) => v == CategorySettings.none ? null : v.toJson(),
    CategorySettings.fromJson,
  );

  static final modelNotes = Pref<List<String>>(
    'model.notes',
    const [],
    (v) => v.isEmpty ? null : {'v': v},
    (j) => switch (j) {
      {'v': final List l} => cleanOwnerNotes(l.whereType<String>()),
      _ => const [],
    },
  );

  /// Activity's one-time tip (how payments arrive, and that a tap shows
  /// the message to fix) was dismissed.
  static final activityTipSeen = Pref.flag('tips.activity', false);

  static final _version = Pref<int>('version', 0, (v) => {'v': v}, (j) => switch (j) {
    {'v': final int v} => v,
    _ => 0,
  });

  static bool _minute(int m) => m >= 0 && m < 24 * 60;

  // --- Reading and writing ----------------------------------------------

  Future<T> read<T>(Pref<T> pref) async {
    final key = pref.key;
    return pref.decode((await _store.read(key))[key]);
  }

  /// Every setting in one read (what Settings shows).
  Future<PrefValues> readAll() async => PrefValues(await _store.read(prefix));

  Future<void> write<T>(Pref<T> pref, T value) async {
    final json = pref.encode(value);
    if (json == null) {
      await _store.delete(pref.key);
    } else {
      await _store.write(pref.key, json);
    }
    notifyListeners();
  }

  /// Sets the monthly budget for [category] (null: the total) to
  /// [limitMinor] paise, or removes it when [limitMinor] is null. The other
  /// budgets stay. Only the UI writes budgets (one small write on a tap).
  Future<void> setBudget(String? category, int? limitMinor) async {
    if (limitMinor != null && limitMinor <= 0) throw ArgumentError.value(limitMinor, 'limitMinor', 'must be positive');
    final kept = [
      for (final b in await read(budgets))
        if (b.category != category) b,
    ];
    await write(budgets, [...kept, if (limitMinor != null) MonthlyBudget(category: category, limitMinor: limitMinor)]);
  }

  /// Saves the owner's UPI id [rawVpa] (as typed; stored normalised) and the
  /// name pay links show ([name]; blank: none). Throws [ArgumentError] when
  /// [rawVpa] is not a UPI id (`normaliseVpa`) or the name is longer than
  /// [ownerNameMax]; nothing is written then. Returns the id stored.
  Future<String> setOwnerUpi(String rawVpa, {String? name}) async {
    final vpa = normaliseVpa(rawVpa);
    if (vpa == null) throw ArgumentError.value(rawVpa, 'rawVpa', 'not a UPI id');
    final n = name?.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (n != null && n.runes.length > ownerNameMax) throw ArgumentError.value(n, 'name', 'too long');
    await write(ownerUpiId, vpa);
    await write(ownerName, n == null || n.isEmpty ? null : n);
    return vpa;
  }

  /// Saves the pay-link page's address [raw] ([payPage]); blank turns it
  /// off. Throws [ArgumentError] when it is not an `https://` page address
  /// ([PayPage.normalise]); nothing is written then. Returns what was
  /// stored (null: off).
  Future<String?> setPayPage(String raw) async {
    if (raw.trim().isEmpty) {
      await write(payPage, null);
      return null;
    }
    final page = PayPage.normalise(raw);
    if (page == null) throw ArgumentError.value(raw, 'raw', 'not an https page');
    await write(payPage, page);
    return page;
  }

  /// Saves the quick labels (T20) in [labels]' order. Throws
  /// [ArgumentError] for more than [QuickLabel.max] or two of one name
  /// (case aside); nothing is written then.
  Future<void> setQuickLabels(List<QuickLabel> labels) async {
    if (labels.length > QuickLabel.max) throw ArgumentError.value(labels.length, 'labels', 'too many');
    if (labels.map((l) => l.key).toSet().length != labels.length) {
      throw ArgumentError.value(labels, 'labels', 'two of one name');
    }
    await write(quickLabels, labels);
  }

  /// Saves the owner's notes for the model ([modelNotes]), cleaned; returns
  /// what was saved. An empty list removes them.
  Future<List<String>> setModelNotes(List<String> notes) async {
    final clean = cleanOwnerNotes(notes);
    await write(modelNotes, clean);
    return clean;
  }

  /// A setting was written outside this engine's [Prefs] (the privacy tile,
  /// in Kotlin): listeners read again.
  void changedElsewhere() => notifyListeners();

  /// Forgets the owner's UPI id and name (T12).
  Future<void> clearOwnerUpi() async {
    await write(ownerUpiId, null);
    await write(ownerName, null);
  }

  /// Saves the schema [version] (a new install, or one from before Prefs).
  /// Later schema changes move old values here, once.
  Future<void> migrate() async {
    final saved = await read(_version);
    if (saved < version) await write(_version, version);
  }
}

/// One setting: its key under `settings:`, its default, and its JSON.
class Pref<T> {
  Pref(String name, this.defaultValue, this._toJson, this._fromJson, {this._unreadable})
    : key = '${Prefs.prefix}$name';

  /// An on/off setting stored as `{"v": bool}`.
  static Pref<bool> flag(String name, bool defaultValue) =>
      Pref<bool>(name, defaultValue, (v) => {'v': v}, (j) => switch (j) {
        {'v': final bool v} => v,
        _ => defaultValue,
      });

  final String key;
  final T defaultValue;
  final Object? Function(T) _toJson;
  final T Function(Object? json) _fromJson;
  final T? _unreadable;

  /// The stored text, or null to store nothing (the value is "unset").
  String? encode(T value) {
    final j = _toJson(value);
    return j == null ? null : jsonEncode(j);
  }

  /// The value [stored] holds; the default when nothing is stored, and when
  /// it cannot be read (or [unreadable], for settings where that matters).
  T decode(String? stored) {
    if (stored == null) return defaultValue;
    try {
      return _fromJson(jsonDecode(stored));
    } on Object {
      return _unreadable ?? defaultValue;
    }
  }
}

/// Every stored setting, read at once.
class PrefValues {
  const PrefValues(this._stored);
  final Map<String, String> _stored;

  T get<T>(Pref<T> pref) => pref.decode(_stored[pref.key]);

  /// Whether anything is stored for [pref] (set, as opposed to defaulted).
  bool has(Pref<Object?> pref) => _stored.containsKey(pref.key);
}

/// A quick label (T20): a payment to a person's UPI id was [name] (a ride,
/// a tip, a small shop), in [category]. With [remember], labelling a
/// payment also names its UPI id so for every later payment to it (payee
/// memory); off by default, since each ride is a different driver.
@immutable
class QuickLabel {
  QuickLabel(String name, this.category, {this.remember = false}) : name = cleanName(name) {
    if (this.name.isEmpty || this.name.length > maxName) throw ArgumentError.value(name, 'name');
    if (!offered.contains(category)) throw ArgumentError.value(category, 'category');
  }

  /// A notification button's text is at most this long.
  static const maxName = 24;

  /// At most this many labels.
  static const max = 8;

  /// The categories a label may give: spending ones (never income, a card
  /// bill's transfers or other).
  static bool _labelled(Category c) => c != Category.income && c != Category.transfers && c != Category.other;

  static List<Category> get offered => [
    for (final c in Category.offered)
      if (c != Category.income && c != Category.transfers && c != Category.other) c,
  ];

  static final defaults = List<QuickLabel>.unmodifiable([
    QuickLabel('Rapido', Category.transport),
    QuickLabel('Uber', Category.transport),
    QuickLabel('Ola', Category.transport),
  ]);

  final String name;
  final Category category;
  final bool remember;

  /// [name] trimmed, inner spaces collapsed.
  static String cleanName(String name) => name.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// The key two labels' names are compared by (case aside).
  String get key => name.toLowerCase();

  QuickLabel copyWith({String? name, Category? category, bool? remember}) =>
      QuickLabel(name ?? this.name, category ?? this.category, remember: remember ?? this.remember);

  Map<String, Object?> toJson() => {'name': name, 'category': category.name, if (remember) 'remember': true};

  static QuickLabel? fromJson(Object? j) {
    if (j case {'name': final String name, 'category': final String c}) {
      final category = Category.byName(c);
      final clean = cleanName(name);
      // A hidden category's label is kept (not offered while it is hidden).
      if (category == null || !_labelled(category) || clean.isEmpty || clean.length > maxName) return null;
      return QuickLabel(clean, category, remember: (j as Map)['remember'] == true);
    }
    return null;
  }

  /// [labels] without a second label of the same name (the first is kept),
  /// at most [max].
  static List<QuickLabel> cleaned(Iterable<QuickLabel> labels) {
    final seen = <String>{};
    return List.unmodifiable([
      for (final l in labels)
        if (seen.add(l.key)) l,
    ].take(max));
  }

  @override
  bool operator ==(Object other) =>
      other is QuickLabel && other.name == name && other.category == category && other.remember == remember;
  @override
  int get hashCode => Object.hash(name, category, remember);
  @override
  String toString() => 'QuickLabel(${category.name})';
}

/// Hours when nudges wait (or, low priority, are dropped): from
/// [startMinute] to [endMinute] (minutes after local midnight), across
/// midnight when the start is later. Default 22:30–08:00.
@immutable
class QuietHours {
  const QuietHours({this.on = true, this.startMinute = 22 * 60 + 30, this.endMinute = 8 * 60});
  final bool on;
  final int startMinute;
  final int endMinute;

  /// Whether [at] (local) falls in quiet hours.
  bool contains(DateTime at) {
    if (!on || startMinute == endMinute) return false;
    final m = at.toLocal().hour * 60 + at.toLocal().minute;
    return startMinute < endMinute ? m >= startMinute && m < endMinute : m >= startMinute || m < endMinute;
  }

  /// When the quiet hours containing [at] end (local); [at] when it is not in them.
  DateTime endAfter(DateTime at) {
    if (!contains(at)) return at;
    final l = at.toLocal();
    final m = l.hour * 60 + l.minute;
    // Ends today, unless the end is earlier in the day than now (it is tomorrow's).
    final day = m < endMinute ? DateTime(l.year, l.month, l.day) : DateTime(l.year, l.month, l.day + 1);
    return DateTime(day.year, day.month, day.day, endMinute ~/ 60, endMinute % 60);
  }

  QuietHours copyWith({bool? on, int? startMinute, int? endMinute}) => QuietHours(
    on: on ?? this.on,
    startMinute: startMinute ?? this.startMinute,
    endMinute: endMinute ?? this.endMinute,
  );

  @override
  bool operator ==(Object other) =>
      other is QuietHours && other.on == on && other.startMinute == startMinute && other.endMinute == endMinute;
  @override
  int get hashCode => Object.hash(on, startMinute, endMinute);
}

enum DigestCadence { daily, weekly }

/// When the spending summary comes: [minute] after local midnight, every day
/// or on [weekday] (1 Monday … 7 Sunday). Default daily at 21:00.
@immutable
class DigestSchedule {
  const DigestSchedule({this.cadence = DigestCadence.daily, this.minute = 21 * 60, this.weekday = DateTime.sunday});
  final DigestCadence cadence;
  final int minute;
  final int weekday;

  DigestSchedule copyWith({DigestCadence? cadence, int? minute, int? weekday}) => DigestSchedule(
    cadence: cadence ?? this.cadence,
    minute: minute ?? this.minute,
    weekday: weekday ?? this.weekday,
  );

  @override
  bool operator ==(Object other) =>
      other is DigestSchedule && other.cadence == cadence && other.minute == minute && other.weekday == weekday;
  @override
  int get hashCode => Object.hash(cadence, minute, weekday);
}

/// App lock (T15): [on], and how long the app may be in the background
/// before it locks again. Default off, one minute.
@immutable
class LockPref {
  const LockPref({this.on = false, this.timeout = const Duration(minutes: 1)});
  final bool on;
  final Duration timeout;

  /// The timeouts Settings offers: immediately, 1, 5 and 15 minutes.
  static const timeouts = [Duration.zero, Duration(minutes: 1), Duration(minutes: 5), Duration(minutes: 15)];

  LockPref copyWith({bool? on, Duration? timeout}) => LockPref(on: on ?? this.on, timeout: timeout ?? this.timeout);

  @override
  bool operator ==(Object other) => other is LockPref && other.on == on && other.timeout == timeout;
  @override
  int get hashCode => Object.hash(on, timeout);
}
