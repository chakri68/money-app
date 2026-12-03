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
/// whole balance first, then each open part of a payment the owner made
/// (newest first), when there is more than one. None when they owe nothing.
List<ReminderFor> reminderChoices(PersonBalance balance) {
  if (balance.amountMinor <= 0) return const [];
  final open = [
    for (final s in balance.payments)
      if (!s.settled && !s.payment.orphaned && !s.payment.credit && s.amountMinor > 0) s,
  ];
  final about = switch (open.length) {
    0 => 'our splits',
    1 => open.single.payment.title,
    final n => '${open.first.payment.title} and ${n - 1} more',
  };
  return [
    ReminderFor(amountMinor: balance.amountMinor, about: about, whole: true),
    if (open.length > 1)
      for (final s in open)
        ReminderFor(amountMinor: s.amountMinor, about: s.payment.title, txnId: s.payment.txnId, whole: false),
  ];
}

/// A reminder ready to share: [text] with the pay [link] in it.
final class SplitReminder {
  const SplitReminder._(this.text, this.link);

  /// "Hi Asha, ₹1,240 for Dinner Place. Pay here: upi://pay?…": [to] by
  /// their first name, the amount exact (paise shown only when there are
  /// some), the link paying [payTo] exactly [what]'s amount with a note of
  /// at most [noteMax] characters.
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
    return SplitReminder._('$hi, ${rupees(what.amountMinor)} for ${what.about}. Pay here: $link', link);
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
  Future<PayTo> setPayTo(String rawVpa, {String? name}) async {
    final vpa = await prefs.setOwnerUpi(rawVpa, name: name);
    return PayTo(vpa, name: await prefs.read(Prefs.ownerName));
  }

  /// Hands [reminder] to WhatsApp at [person]'s phone ([whatsApp], when
  /// they have one) or the share sheet, then remembers when [person] was
  /// reminded. Returns where it went and when. Throws [ShareUnavailable]
  /// when nothing could be opened (nothing is remembered then).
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
    if (person != null) await log.mark(person.id, at);
    onSent?.call();
    return (via, at);
  }
}

/// "Reminded today", "Reminded yesterday", "Reminded 3 days ago", or
/// "Reminded on 2 Nov" after a month; by local calendar days from [now].
String remindedLabel(DateTime at, DateTime now) {
  final a = at.toLocal();
  final n = now.toLocal();
  // Calendar days as UTC dates: no zone or DST rule assumed.
  final d = DateTime.utc(n.year, n.month, n.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
  return switch (d) {
    <= 0 => 'Reminded today',
    1 => 'Reminded yesterday',
    < 31 => 'Reminded $d days ago',
    _ => 'Reminded on ${a.day} ${_months[a.month - 1]}',
  };
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
