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

  /// [raw] as a page address: trimmed, `https://` with a host name (letters,
  /// digits, `.` and `-`, with a dot), no user, query or fragment, no
  /// spaces, at most [maxLength]; null when it is not one. Returned as
  /// `Uri` writes it (the host in lower case).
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
    return uri.toString();
  }

  /// The page link paying as [link] does: [page] (a [normalise]d address)
  /// with `link`'s fields as the fragment. Null when the page could not
  /// read it (no amount, an amount over [maxMinor], a name or note over
  /// [maxText]); the caller then sends the `upi://` link itself.
  static String? link(String page, UpiLink link) {
    final amount = link.amountMinor;
    if (amount == null || amount > maxMinor) return null;
    if ((link.payeeName?.runes.length ?? 0) > maxText || (link.note?.runes.length ?? 0) > maxText) return null;
    const prefix = 'upi://pay?';
    final upi = link.toString();
    assert(upi.startsWith(prefix));
    return '$page#${upi.substring(prefix.length)}';
  }
}
