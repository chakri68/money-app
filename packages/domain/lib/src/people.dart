/// People and UPI (foundation F7, ADR-005): phone numbers, UPI ids (VPAs)
/// and `upi://pay` links, as pure functions. Storage keeps people with a
/// phone and VPAs; the app makes pay links; nothing else parses or builds
/// these.
library;

import 'dart:convert' show utf8;

import 'money.dart';

/// [raw] as an E.164 number (`+<country><number>`), or null when it is not a
/// phone number. Spaces, dashes, dots, brackets and invisible format marks
/// (the direction marks numbers copied from chats carry) are dropped, and a
/// pause, wait or extension suffix (`p`, `w`, `,`, `;`, `x`, `#`, `ext`)
/// is cut off. Indian numbers are the default (India first): ten digits, or
/// eleven with a leading 0 (trunk prefix), or twelve starting 91, become
/// `+91` and the ten digits; `+91` (or `0091`) is followed by ten digits,
/// a trunk 0 between them allowed. A number written with `+` or `00` keeps
/// its own country code (foreign numbers are kept, 8 to 15 digits).
String? normalisePhone(String raw) {
  var s = raw.replaceAll(RegExp(r'\p{Cf}', unicode: true), '');
  final cut = RegExp(r'[pPwWxX,;#]|ext', caseSensitive: false).firstMatch(s);
  if (cut != null) s = s.substring(0, cut.start);
  s = s.trim().replaceAll(RegExp(r'[\s\-.()\u00a0]'), '');
  if (s.isEmpty) return null;
  var international = false;
  if (s.startsWith('+')) {
    international = true;
    s = s.substring(1);
  } else if (s.startsWith('00')) {
    international = true;
    s = s.substring(2);
  }
  if (!RegExp(r'^\d+$').hasMatch(s)) return null;
  if (international) {
    if (s.startsWith('91')) {
      final rest = s.substring(2);
      if (rest.length == 11 && rest.startsWith('0') && rest[1] != '0') return '+91${rest.substring(1)}';
      return rest.length == 10 && !rest.startsWith('0') ? '+$s' : null;
    }
    return s.length >= 8 && s.length <= 15 ? '+$s' : null;
  }
  return switch (s.length) {
    10 when !s.startsWith('0') => '+91$s',
    11 when s.startsWith('0') && s[1] != '0' => '+91${s.substring(1)}',
    12 when s.startsWith('91') && s[2] != '0' => '+$s',
    _ => null,
  };
}

/// The ten-digit national number of an Indian E.164 [phone] (`+91…`), else
/// null.
String? indianNationalNumber(String phone) => RegExp(r'^\+91(\d{10})$').firstMatch(phone)?.group(1);

final _vpa = RegExp(r'^[a-z0-9][a-z0-9.\-_]{1,255}@[a-z][a-z0-9]{1,63}$');

/// [raw] as a UPI id (VPA): trimmed, lower case, `<name>@<handle>`; null
/// when it is not one. The handle is letters and digits only (`okaxis`,
/// `ybl`): an email address (`a@b.com`) is not a VPA.
String? normaliseVpa(String raw) {
  final s = raw.trim().toLowerCase();
  return _vpa.hasMatch(s) ? s : null;
}

/// Whether [raw] is a UPI id ([normaliseVpa]).
bool isVpa(String raw) => normaliseVpa(raw) != null;

/// The UPI ids written in a payment's counterparty text ("VPA
/// asha.r@okaxis", "UPI/9876543210@ybl/..."), normalised, in order. In a
/// bank narration fields are joined by `-` ("UPI-ASHA RAO-9876543210@YBL-
/// SBIN0001234-…"): a match whose name part has a `-` also gives the part
/// after its last `-` (`9876543210@ybl`) when that alone is a UPI id.
List<String> vpasIn(String counterparty) {
  final out = <String>[];
  for (final m in RegExp(
    r'(?<![A-Za-z0-9.\-_])[A-Za-z0-9][A-Za-z0-9.\-_]*@[A-Za-z][A-Za-z0-9]*(?![A-Za-z0-9]|\.[A-Za-z0-9])',
  ).allMatches(counterparty)) {
    final whole = normaliseVpa(m.group(0)!);
    if (whole == null) continue;
    final at = whole.indexOf('@');
    final dash = whole.lastIndexOf('-', at);
    if (dash >= 0) {
      if (normaliseVpa(whole.substring(dash + 1)) case final tail? when !out.contains(tail)) out.add(tail);
    }
    if (!out.contains(whole)) out.add(whole);
  }
  return out;
}

/// What VPA memory needs of a person: their id, phone (E.164), VPAs
/// (normalised) and the UPI ids the user said are not theirs ([notTheirs]:
/// never matched to them by phone again).
final class PersonHandles {
  const PersonHandles(this.id, {this.phone, this.vpas = const {}, this.notTheirs = const {}});
  final int id;
  final String? phone;
  final Set<String> vpas;
  final Set<String> notTheirs;
}

/// The person [vpa] belongs to: the one it is already on, else the one whose
/// Indian phone is its name (`9876543210@ybl` is +919876543210's), unless
/// the user said it is not theirs. Null when none, or [vpa] is not a UPI id.
int? personForVpa(String vpa, Iterable<PersonHandles> people) {
  final v = normaliseVpa(vpa);
  if (v == null) return null;
  for (final p in people) {
    if (p.vpas.contains(v)) return p.id;
  }
  final local = v.substring(0, v.indexOf('@'));
  if (!RegExp(r'^\d{10}$').hasMatch(local)) return null;
  for (final p in people) {
    if (p.phone case final phone? when indianNationalNumber(phone) == local && !p.notTheirs.contains(v)) return p.id;
  }
  return null;
}

/// VPA memory: the UPI ids in [counterparties] (the payments' counterparty
/// texts) that belong to a person by phone ([personForVpa]) but are not on
/// them yet, with that person's id. Deterministic: each VPA once, in first
/// seen order.
Map<String, int> vpasToRemember(Iterable<String> counterparties, Iterable<PersonHandles> people) {
  final all = people.toList();
  final known = {for (final p in all) ...p.vpas};
  final out = <String, int>{};
  for (final c in counterparties) {
    for (final v in vpasIn(c)) {
      if (known.contains(v) || out.containsKey(v)) continue;
      if (personForVpa(v, all) case final id?) out[v] = id;
    }
  }
  return out;
}

/// A `upi://pay` link (NPCI's UPI linking spec): pay [payee] ([payeeName]
/// shown to the payer), optionally [amountMinor] paise with a [note]; the
/// currency is always INR. [toString] builds it; [UpiLink.parse] reads one.
///
/// Escaping: every byte outside `A-Z a-z 0-9 - . _ ~ @` is percent-encoded
/// as UTF-8 (`%20` for a space, never `+`), so `&`, `=`, `#`, `%`, `+` and
/// any script in a name or note survive. The amount is rupees from paise
/// exactly (`12550` → `125.50`), never through floating point.
final class UpiLink {
  UpiLink({required String payee, String? payeeName, this.amountMinor, String? note})
    : payee = _checkedVpa(payee),
      payeeName = _text(payeeName),
      note = _text(note) {
    if (amountMinor case final a? when a <= 0 || a > maxAbsMinor) {
      throw ArgumentError.value(a, 'amountMinor', 'must be above zero');
    }
  }

  /// The UPI id paid (normalised).
  final String payee;

  /// Trimmed, null when blank (so is [note]).
  final String? payeeName;
  final int? amountMinor;
  final String? note;

  /// Trimmed; null when blank (left out of the link).
  static String? _text(String? s) => s == null || s.trim().isEmpty ? null : s.trim();

  static String _checkedVpa(String raw) =>
      normaliseVpa(raw) ?? (throw ArgumentError.value(raw, 'payee', 'not a UPI id'));

  /// The amount as the link writes it: rupees with two decimals.
  String? get amount => switch (amountMinor) {
    final a? => formatPlain(a),
    null => null,
  };

  @override
  String toString() {
    final params = [
      ('pa', payee),
      if (payeeName case final n?) ('pn', n),
      if (amount case final a?) ('am', a),
      if (note case final n?) ('tn', n),
      ('cu', 'INR'),
    ];
    return 'upi://pay?${[for (final (k, v) in params) '$k=${_encode(v)}'].join('&')}';
  }

  /// Reads a `upi://pay` link. Throws [FormatException] when it is not one,
  /// its payee is not a UPI id, its currency is not INR or its amount is not
  /// rupees with at most two decimals.
  static UpiLink parse(String link) {
    const prefix = 'upi://pay?';
    if (!link.toLowerCase().startsWith(prefix)) throw FormatException('Not a UPI pay link', link);
    final fields = <String, String>{};
    for (final part in link.substring(prefix.length).split('&')) {
      if (part.isEmpty) continue;
      final eq = part.indexOf('=');
      final key = eq < 0 ? part : part.substring(0, eq);
      fields[key.toLowerCase()] = eq < 0 ? '' : _decode(part.substring(eq + 1), link);
    }
    final pa = fields['pa'];
    if (pa == null || !isVpa(pa)) throw FormatException('No UPI id to pay', link);
    if ((fields['cu'] ?? 'INR').toUpperCase() != 'INR') throw FormatException('Not in rupees', link);
    int? minor;
    if (fields['am'] case final am?) {
      if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(am)) throw FormatException('Not an amount', link);
      try {
        minor = Money.parse(am, 'INR').minor;
      } on AmountOutOfRange {
        throw FormatException('Amount too large', link);
      }
      if (minor <= 0) throw FormatException('Amount must be above zero', link);
    }
    return UpiLink(payee: pa, payeeName: fields['pn'], amountMinor: minor, note: fields['tn']);
  }

  @override
  bool operator ==(Object o) =>
      o is UpiLink && o.payee == payee && o.payeeName == payeeName && o.amountMinor == amountMinor && o.note == note;
  @override
  int get hashCode => Object.hash(payee, payeeName, amountMinor, note);
}

const _hex = '0123456789ABCDEF';

String _encode(String s) {
  final out = StringBuffer();
  for (final b in utf8.encode(s)) {
    final keep =
        (b >= 0x30 && b <= 0x39) || // 0-9
        (b >= 0x41 && b <= 0x5A) || // A-Z
        (b >= 0x61 && b <= 0x7A) || // a-z
        b == 0x2D ||
        b == 0x2E ||
        b == 0x5F ||
        b == 0x7E ||
        b == 0x40; // - . _ ~ @
    if (keep) {
      out.writeCharCode(b);
    } else {
      out
        ..write('%')
        ..write(_hex[b >> 4])
        ..write(_hex[b & 0xF]);
    }
  }
  return out.toString();
}

/// Percent-decoding; `+` is a plus (links built here never use it for a
/// space).
String _decode(String s, String link) {
  final bytes = <int>[];
  final runes = s.runes.toList();
  for (var i = 0; i < runes.length; i++) {
    if (runes[i] == 0x25) {
      final hex = i + 2 < runes.length ? String.fromCharCodes(runes, i + 1, i + 3) : '';
      if (!RegExp(r'^[0-9A-Fa-f]{2}$').hasMatch(hex)) throw FormatException('Bad escape', link);
      bytes.add(int.parse(hex, radix: 16));
      i += 2;
    } else {
      bytes.addAll(utf8.encode(String.fromCharCode(runes[i])));
    }
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    throw FormatException('Bad text', link);
  }
}
