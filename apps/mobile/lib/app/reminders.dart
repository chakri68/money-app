/// Split reminders (T12): ask a friend for what they owe with a UPI pay
/// link to the owner. A thin layer over the foundations: the balance and
/// open parts come from insights (through the snapshot's [PersonBalance]),
/// the link is F7's `UpiLink` (exact amount, escaping), the owner's UPI id is
/// a setting (F5 `Prefs.ownerUpiId`), the person and their phone are F7's
/// people, and the text goes out through [TextSharer]: the user sends it
/// from WhatsApp or another app, never the app itself. When each person
/// was last reminded is kept in [ReminderLog].
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:money_domain/money_domain.dart' show UpiLink, formatInr;

import 'kv.dart';
import 'people.dart';
import 'prefs.dart';
import 'share.dart';
import 'snapshot.dart';

/// Whom a reminder's link pays: the owner's own UPI id and the name the
/// payer's app shows.
final class PayTo {
  const PayTo(this.vpa, {this.name});
  final String vpa;
  final String? name;

  @override
  bool operator ==(Object other) => other is PayTo && other.vpa == vpa && other.name == name;
  @override
  int get hashCode => Object.hash(vpa, name);
}

/// What a reminder asks for: [amountMinor] paise, for [about] (a payee, or
/// a few payments; the pay link's note is cut from it).
final class ReminderFor {
  const ReminderFor({required this.amountMinor, required this.about, this.txnId, required this.whole});
  final int amountMinor;
  final String about;

  /// The payment, when this is one split's part.
  final String? txnId;

  /// The whole balance.
  final bool whole;

  @override
  bool operator ==(Object other) =>
      other is ReminderFor &&
      other.amountMinor == amountMinor &&
      other.about == about &&
      other.txnId == txnId &&
      other.whole == whole;
  @override
  int get hashCode => Object.hash(amountMinor, about, txnId, whole);
}

/// What can be asked of [balance]'s person, when they owe the owner: the
/// whole balance (insights' net) first, then each open part of a payment the
/// owner made in no group (what is still owed of it; newest first) and
/// each group line they pay (T14, named by the group), when there is more
/// than one. A group counts by its settle-up line. When the owner also owes them (an open part of money
/// received and split, or a group line the owner pays), only the net is
/// offered, described as such: a single part could ask for more than they
/// owe. None when they owe nothing.
List<ReminderFor> reminderChoices(PersonBalance balance) {
  if (balance.amountMinor <= 0) return const [];
  bool open(PersonShare s) => !s.payment.orphaned && s.openMinor > 0;
  final loose = balance.loosePayments;
  final theirs = [
    for (final s in loose)
      if (open(s) && !s.payment.credit) s,
  ];
  if (loose.any((s) => open(s) && s.payment.credit) || balance.groups.any((g) => g.amountMinor < 0)) {
    return [ReminderFor(amountMinor: balance.amountMinor, about: netAbout, whole: true)];
  }
  final titles = [
    for (final s in theirs) s.payment.title,
    for (final g in balance.groups)
      if (g.amountMinor > 0) g.name,
  ];
  final about = switch (titles) {
    [] => 'our splits',
    [final a] => a,
    [final a, final b] => '$a and $b',
    [final a, final b, ...final rest] => '$a, $b and ${rest.length} more',
  };
  return [
    ReminderFor(amountMinor: balance.amountMinor, about: about, whole: true),
    if (titles.length > 1) ...[
      for (final s in theirs)
        ReminderFor(amountMinor: s.openMinor, about: s.payment.title, txnId: s.payment.txnId, whole: false),
      // Each group by its line (T14).
      for (final g in balance.groups)
        if (g.amountMinor > 0) ReminderFor(amountMinor: g.amountMinor, about: g.name, whole: false),
    ],
  ];
}

/// What a net balance is for, when the owner owes them some of it back.
const netAbout = 'our splits, after what I owe you';

/// A reminder ready to share: [text] with the pay [link] in it.
final class SplitReminder {
  const SplitReminder._(this.text, this.link);

  /// Three lines: "Hi Asha, ₹1,240 for Dinner Place.", "UPI: me@okexample
  /// (Sam) · ₹1,240" (works where a link is not tappable: any UPI app pays
  /// a typed UPI id), "Tap to pay: upi://pay?…". [to] by their first name,
  /// the amount exact (paise shown only when there are some), the link
  /// paying [payTo] exactly [what]'s amount with a note of at most
  /// [noteMax] characters.
  factory SplitReminder.build({required String to, required ReminderFor what, required PayTo payTo}) {
    final link = UpiLink(
      payee: payTo.vpa,
      // Always a name (some UPI apps refuse a link without one): the
      // owner's, else their UPI id.
      payeeName: payTo.name ?? payTo.vpa,
      amountMinor: what.amountMinor,
      note: shortNote(what.about),
    );
    final first = to.trim().split(RegExp(r'\s+')).first;
    final hi = first.isEmpty ? 'Hi' : 'Hi $first';
    final amount = rupees(what.amountMinor);
    final upi = [payTo.vpa, if (payTo.name case final n?) '($n)'].join(' ');
    return SplitReminder._('$hi, $amount for ${what.about}.\nUPI: $upi · $amount\nTap to pay: $link', link);
  }

  final String text;
  final UpiLink link;

  /// Longest pay-link note (`tn`): UPI apps cut or refuse long notes.
  static const noteMax = 50;

  /// [about] cut to [noteMax] characters (whole code points, then trimmed).
  static String shortNote(String about) {
    final t = about.trim().replaceAll(RegExp(r'\s+'), ' ');
    final runes = t.runes.toList();
    return runes.length <= noteMax ? t : String.fromCharCodes(runes.take(noteMax)).trim();
  }

  /// "₹1,240" or "₹1,240.50": exact, without ".00".
  static String rupees(int minor) => formatInr(minor).replaceFirst(RegExp(r'\.00$'), '');
}

/// When each person was last reminded, by person id: one entry per person
/// in the shared encrypted store (`reminded:<id>`, `{"at": millis}`). The
/// key holds only the id. Written by the UI on a share; read with the
/// snapshot.
class ReminderLog {
  ReminderLog(this._store);
  final KeyValueStore _store;

  static const prefix = 'reminded:';

  Future<Map<int, DateTime>> all() async {
    final out = <int, DateTime>{};
    for (final MapEntry(:key, :value) in (await _store.read(prefix)).entries) {
      final id = int.tryParse(key.substring(prefix.length));
      if (id == null) continue;
      try {
        if (jsonDecode(value) case {'at': final int at}) out[id] = DateTime.fromMillisecondsSinceEpoch(at);
      } on FormatException {
        // Unreadable: as if never reminded.
      }
    }
    return out;
  }

  Future<void> mark(int personId, DateTime at) =>
      _store.write('$prefix$personId', jsonEncode({'at': at.millisecondsSinceEpoch}));
}

/// The reminders feature as a screen gets it.
final class Reminders {
  Reminders({required this.prefs, required this.log, required this.sharer, DateTime Function()? now, this.onSent})
    : now = now ?? DateTime.now;
  final Prefs prefs;
  final ReminderLog log;
  final TextSharer sharer;
  final DateTime Function() now;

  /// After a reminder is shared (the screens reload: the row says so).
  final void Function()? onSent;

  /// The owner's UPI id and name; null until they give it.
  Future<PayTo?> payTo() async {
    final vpa = await prefs.read(Prefs.ownerUpiId);
    return vpa == null ? null : PayTo(vpa, name: await prefs.read(Prefs.ownerName));
  }

  /// Saves the owner's UPI id (as typed) and name. Throws [ArgumentError]
  /// when it is not a UPI id ([Prefs.setOwnerUpi]).
  Future<PayTo> setPayTo(String rawVpa, {String? name}) => savePayTo(prefs, rawVpa, name: name);

  /// The one way the owner's UPI id is saved (the remind sheet, Settings):
  /// [Prefs.setOwnerUpi], then what was stored.
  static Future<PayTo> savePayTo(Prefs prefs, String rawVpa, {String? name}) async {
    final vpa = await prefs.setOwnerUpi(rawVpa, name: name);
    return PayTo(vpa, name: await prefs.read(Prefs.ownerName));
  }

  /// Forgets the owner's UPI id and name (Settings → Remove): the next
  /// reminder asks again.
  static Future<void> clearPayTo(Prefs prefs) => prefs.clearOwnerUpi();

  /// Hands [reminder] to WhatsApp at [person]'s phone ([whatsApp], when
  /// they have one) or the share sheet, then remembers when [person] was
  /// reminded. Returns where it went and when. Throws [ShareUnavailable]
  /// when nothing could be opened (nothing is remembered then). Once the
  /// text is handed over it counts as sent, even if remembering fails (a
  /// retry would send it twice).
  Future<(SharedVia, DateTime)> send(SplitReminder reminder, {required KnownPerson? person, bool whatsApp = false}) async {
    final phone = person?.phone;
    final SharedVia via;
    if (whatsApp && phone != null) {
      via = await sharer.whatsApp(phone, reminder.text);
    } else {
      await sharer.share(reminder.text);
      via = SharedVia.shareSheet;
    }
    final at = now();
    if (person != null) {
      try {
        await log.mark(person.id, at);
      } on Object catch (e) {
        debugPrint('Reminder not remembered: ${e.runtimeType}');
      }
    }
    onSent?.call();
    return (via, at);
  }
}

/// "Reminded today", "Reminded yesterday", "Reminded 3 days ago", or
/// "Reminded on 2 Nov" after a month ("on 2 Nov 2025" in another year); by
/// local calendar days from [now].
String remindedLabel(DateTime at, DateTime now) {
  final a = at.toLocal();
  final n = now.toLocal();
  // Calendar days as UTC dates: no zone or DST rule assumed.
  final d = DateTime.utc(n.year, n.month, n.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
  return switch (d) {
    <= 0 => 'Reminded today',
    1 => 'Reminded yesterday',
    < 31 => 'Reminded $d days ago',
    _ => 'Reminded on ${a.day} ${_months[a.month - 1]}${a.year == n.year ? '' : ' ${a.year}'}',
  };
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
