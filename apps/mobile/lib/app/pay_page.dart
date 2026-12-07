/// Tappable pay links (F6). WhatsApp and SMS apps show `upi://` as plain
/// text, so a reminder can link to a small static web page instead
/// (`web/pay/index.html` in the repo, hosted where the owner chooses): the
/// link is `<page>#pa=…&pn=…&am=…&tn=…&cu=INR`, the same fields and escaping
/// as F7's `UpiLink`, in the fragment, which a browser never sends to the
/// server. The page checks the fields and hands a `upi://pay` link to a
/// UPI app; it never pays or sends anything itself.
///
/// Off until the owner gives the page's address (`Prefs.payPage`); then
/// reminders carry the page link, and the UPI id as text as before.
library;

import 'package:money_domain/money_domain.dart' show UpiLink;

/// The hand-off page's address and the links to it.
abstract final class PayPage {
  /// Longest page address accepted.
  static const maxLength = 200;

  /// Longest pay-link name or note the page accepts (code points).
  static const maxText = 100;

  /// Largest amount the page accepts, in paise (₹99,99,999.99).
  static const maxMinor = 999999999;

  /// Longest fragment (with its `#`) the page reads.
  static const maxHash = 2048;

  /// [raw] as a page address: trimmed, `https://` with a host name (letters,
  /// digits, `.` and `-`, with a dot), no user, query or fragment, no
  /// spaces, at most [maxLength]; null when it is not one. Returned as
  /// `Uri` writes it (the host in lower case), with `/` for an empty path:
  /// a linkifier stops a bare `https://host#…` at the host (F6 review I3),
  /// which would cut the payment off.
  static String? normalise(String raw) {
    final s = raw.trim();
    if (s.isEmpty || s.length > maxLength) return null;
    if (s.contains(RegExp(r'[\s#?\\]')) || s.runes.any((r) => r < 0x21 || r > 0x7e)) return null;
    final uri = Uri.tryParse(s);
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      return null;
    }
    final host = uri.host;
    if (!RegExp(r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$').hasMatch(host)) return null;
    return (uri.path.isEmpty ? uri.replace(path: '/') : uri).toString();
  }

  /// Invisible, control, direction and filler characters the page drops
  /// from a name or note (its `INVISIBLE`, tag characters included).
  static final _invisible = RegExp(
    r'[\u0000-\u001F\u007F-\u009F\u00AD\u061C\u115F\u1160\u17B4\u17B5\u180E\u200B\u200E\u200F'
    r'\u2028-\u202E\u2060-\u206F\u2800\u3164\uFEFF\uFFA0\uFFF9-\uFFFB\u{E0000}-\u{E007F}]',
    unicode: true,
  );
  static final _letterOrMark = RegExp(r'^[\p{L}\p{M}]$', unicode: true);

  /// What the page writes for a name or note (its `clean`): invisible
  /// characters dropped, a zero-width (non-)joiner kept only right after a
  /// letter or mark (Indic conjuncts, as F3's note cleaner), trimmed.
  static String clean(String s) {
    final runes = s.replaceAll(_invisible, '').runes.toList();
    final out = StringBuffer();
    for (var i = 0; i < runes.length; i++) {
      final r = runes[i];
      if ((r == 0x200C || r == 0x200D) && !(i > 0 && _letterOrMark.hasMatch(String.fromCharCode(runes[i - 1])))) {
        continue;
      }
      out.writeCharCode(r);
    }
    return out.toString().trim();
  }

  static final _vpaLike = RegExp(r'^[a-zA-Z0-9.\-_]{2,256}@[a-zA-Z][a-zA-Z0-9.\-]{1,64}$');

  /// Whether the page shows [name] for a link paying [vpa]: a name that
  /// looks like a UPI ID or web address (`@`, `://`, `www.`), other than
  /// the UPI ID paid itself, is refused there (F6 review I1: a link must not
  /// name someone other than whom it pays).
  static bool nameAllowed(String name, String vpa) =>
      name.toLowerCase() == vpa.toLowerCase() ||
      !(name.contains('@') || name.contains('://') || name.toLowerCase().contains('www.') || _vpaLike.hasMatch(name));

  /// Whether the page writes [s] back unchanged ([clean], within [maxText]).
  static bool _kept(String? s) => s == null || (clean(s) == s && s.isNotEmpty && s.runes.length <= maxText);

  /// The page link paying as [link] does: [page] (a [normalise]d address)
  /// with `link`'s fields as the fragment. Null when the page would not
  /// build exactly `link` from it (no amount, an amount over [maxMinor], a
  /// name or note it would change ([clean]) or that is over [maxText], a
  /// name it refuses ([nameAllowed]), a fragment over [maxHash]); the caller
  /// then sends the `upi://` link itself.
  static String? link(String page, UpiLink link) {
    final amount = link.amountMinor;
    if (amount == null || amount > maxMinor) return null;
    if (!_kept(link.payeeName) || !_kept(link.note)) return null;
    if (link.payeeName case final n? when !nameAllowed(n, link.payee)) return null;
    const prefix = 'upi://pay?';
    final upi = link.toString();
    assert(upi.startsWith(prefix));
    final hash = '#${upi.substring(prefix.length)}';
    if (hash.length > maxHash) return null;
    return '$page$hash';
  }
}
