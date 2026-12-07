/// Split reminders (T12): ask a friend for what they owe with a UPI pay
/// link to the owner. A thin layer over the foundations: the balance and
/// open parts come from insights (through the snapshot's [PersonBalance]),
/// the link is F7's `UpiLink` (exact amount, escaping), the owner's UPI id is
/// a setting (F5 `Prefs.ownerUpiId`), the person and their phone are F7's
/// people, and the text goes out through [TextSharer]: the user sends it
/// from WhatsApp or another app, never the app itself. When each person
/// was last reminded is kept in [ReminderLog].
///
/// F6: with a pay page set (`Prefs.payPage`, [PayPage]) the link is a
/// tappable `https://` page link instead of `upi://`; a group's members are
/// reminded in one message ([GroupReminder]); an equal split can be handed
/// to WhatsApp's own split ([whatsAppSplitText]).
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:money_domain/money_domain.dart' show SplitMethod, UpiLink, formatInr;

import 'kv.dart';
import 'pay_page.dart';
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
  const SplitReminder._(this.text, this.link, this.tapLink);

  /// Three lines: "Hi Asha, ₹1,240 for Dinner Place.", "UPI: me@okexample
  /// (Sam) · ₹1,240" (works where a link is not tappable: any UPI app pays
  /// a typed UPI id), "Tap to pay: upi://pay?…". [to] by their first name,
  /// the amount exact (paise shown only when there are some), the link
  /// paying [payTo] exactly [what]'s amount with a note of at most
  /// [noteMax] characters. With a pay [page] (F6, a `PayPage.normalise`d
  /// address) the last line is the page's link ([PayPage.link]) instead.
  factory SplitReminder.build({
    required String to,
    required ReminderFor what,
    required PayTo payTo,
    String? page,
  }) {
    final link = payLinkFor(payTo, what);
    final first = to.trim().split(RegExp(r'\s+')).first;
    final hi = first.isEmpty ? 'Hi' : 'Hi $first';
    final amount = rupees(what.amountMinor);
    final tap = tapLinkFor(link, page);
    return SplitReminder._('$hi, $amount for ${what.about}.\nUPI: ${upiText(payTo)} · $amount\nTap to pay: $tap', link, tap);
  }

  final String text;
  final UpiLink link;

  /// The link in [text]: the page's (F6) or [link] itself.
  final String tapLink;

  /// The link paying [payTo] exactly [what]'s amount, the note cut from
  /// its about text.
  static UpiLink payLinkFor(PayTo payTo, ReminderFor what) => UpiLink(
    payee: payTo.vpa,
    // Always a name (some UPI apps refuse a link without one): the
    // owner's, else their UPI id.
    payeeName: payTo.name ?? payTo.vpa,
    amountMinor: what.amountMinor,
    note: shortNote(what.about),
  );

  /// [link] as the text carries it: through the pay [page] when there is
  /// one and it can carry it, else the `upi://` link.
  static String tapLinkFor(UpiLink link, String? page) =>
      (page == null ? null : PayPage.link(page, link)) ?? link.toString();

  /// "me@okexample (Sam)": the UPI id a friend can type, and the name.
  static String upiText(PayTo payTo) => [payTo.vpa, if (payTo.name case final n?) '($n)'].join(' ');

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

/// One member a group reminder asks ([GroupReminder]).
final class GroupAsk {
  const GroupAsk({required this.personId, required this.name, required this.what});
  final int personId;
  final String name;
  final ReminderFor what;
}

/// One message reminding everyone in a group who owes the owner (F6), to
/// send in the group's chat: each member's own amount and their own pay
/// link ([SplitReminder.payLinkFor], through the pay page when set), then
/// the owner's UPI id as text.
///
///     Goa trip: settling up. Tap your link to pay me.
///     Neha, ₹800: https://…
///     Zoya, ₹376.62: https://…
///     Or pay to UPI ID me@okexample (Sam).
///
/// Only members asked for their group line itself are in it. A member
/// whose ask is netted against other dealings with the owner ([netAbout]:
/// the owner owes them elsewhere) is left out ([apart]): the group would
/// learn of those dealings (F6 review I4, the owner-default privacy
/// choice). They are reminded on their own instead.
final class GroupReminder {
  const GroupReminder._(this.text, this.asks, this.links);

  /// Longest message handed to another app (Kotlin `Share.MAX_TEXT`).
  static const maxText = 4000;

  /// The members of [asks] left out of the group message: their amount is
  /// netted against other dealings with the owner.
  static List<GroupAsk> apart(List<GroupAsk> asks) => [
    for (final a in asks)
      if (a.what.about == netAbout) a,
  ];

  /// Null when nobody in [asks] goes in the message.
  static GroupReminder? build({
    required String group,
    required List<GroupAsk> asks,
    required PayTo payTo,
    String? page,
  }) {
    final inMessage = [
      for (final a in asks)
        if (a.what.about != netAbout) a,
    ];
    if (inMessage.isEmpty) return null;
    final links = <UpiLink>[];
    final lines = <String>['${group.trim()}: settling up. Tap your link to pay me.'];
    for (final a in inMessage) {
      final link = SplitReminder.payLinkFor(payTo, a.what);
      links.add(link);
      final about = a.what.about == group ? '' : ' (${a.what.about})';
      lines.add('${a.name.trim()}, ${SplitReminder.rupees(a.what.amountMinor)}$about: ${SplitReminder.tapLinkFor(link, page)}');
    }
    lines.add('Or pay to UPI ID ${SplitReminder.upiText(payTo)}.');
    return GroupReminder._(lines.join('\n'), List.unmodifiable(inMessage), List.unmodifiable(links));
  }

  final String text;

  /// Who it asks, in order.
  final List<GroupAsk> asks;

  /// Each member's pay link, in [asks]' order.
  final List<UpiLink> links;

  /// Over [maxText] (UTF-16 units, as Kotlin counts): too long to hand
  /// over in one message (a very large group, or names in scripts whose
  /// letters each take nine characters in a link).
  bool get tooLong => text.length > maxText;
}

/// Whether [txn]'s split can go to WhatsApp's own split (F6): a payment the
/// owner made (not money received, not a move), split equally, nobody
/// having paid any of it back yet: WhatsApp splits the whole total again,
/// so after a payback it would ask that person twice (F6 review M5).
/// Uneven splits (by items, amounts or shares) are reminded instead:
/// WhatsApp splits evenly.
bool offersWhatsAppSplit(Txn txn) {
  final split = txn.split;
  return split != null &&
      split.method == SplitMethod.equal &&
      !txn.credit &&
      !txn.transfer &&
      split.shares.isNotEmpty &&
      split.shares.every((x) => x.paidMinor == 0);
}

/// What "Split on WhatsApp" copies (F6): "`<note> ₹<total>`", the payment's
/// note (F5), else its name, and the amount split, exact. Pasted in
/// WhatsApp's Payments → Split.
String whatsAppSplitText(Txn txn) {
  final note = txn.note?.trim().replaceAll(RegExp(r'\s+'), ' ');
  final about = note == null || note.isEmpty ? txn.title : note;
  return '$about ${SplitReminder.rupees(txn.split?.totalMinor ?? txn.amountMinor)}';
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

  /// The pay-link page (F6, `Prefs.payPage`); null: off (`upi://` links).
  Future<String?> payPage() => prefs.read(Prefs.payPage);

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

  /// Hands [reminder] to WhatsApp's chat picker ([whatsApp]: the owner
  /// picks the group's chat) or the share sheet, then remembers each member
  /// as reminded (F6), as [send] does for one person. Throws
  /// [ShareUnavailable] when nothing could be opened (nothing remembered).
  Future<(SharedVia, DateTime)> sendGroup(GroupReminder reminder, {bool whatsApp = false}) async {
    // The screen says so first; never handed over to fail as "no app".
    if (reminder.tooLong) throw ArgumentError.value(reminder.text.length, 'reminder', 'too long for one message');
    final SharedVia via;
    if (whatsApp) {
      via = await sharer.whatsAppChats(reminder.text);
    } else {
      await sharer.share(reminder.text);
      via = SharedVia.shareSheet;
    }
    final at = now();
    for (final a in reminder.asks) {
      try {
        await log.mark(a.personId, at);
      } on Object catch (e) {
        debugPrint('Reminder not remembered: ${e.runtimeType}');
      }
    }
    onSent?.call();
    return (via, at);
  }

  /// Opens WhatsApp (F6: "Split on WhatsApp", after the text is copied);
  /// false when it is not installed.
  Future<bool> openWhatsApp() => sharer.openWhatsApp();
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
