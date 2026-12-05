/// How a payment moved, as its message's wording says (T20 quick labels):
/// read by code from the text, never by the model, like the mandate mark.
library;

/// The rail a message names.
enum PayRail {
  /// It says UPI, or names a UPI id.
  upi,

  /// It names another rail or instrument: an ATM, a card, POS, IMPS, NEFT
  /// or RTGS.
  other,

  /// None of those, but it names a bank account ("A/C", "account"): with a
  /// 12-digit reference and a payee's name, the "Sent Rs… From … A/C … To
  /// NAME … Ref <12 digits>" UPI shape.
  account,
}

final _upi = RegExp(r'\bUPI\b', caseSensitive: false);

/// A UPI id: a handle, `@`, a provider with no domain dot after it (so an
/// email address such as support@bank.com is not one).
final _vpa = RegExp(
  r'(?<![A-Za-z0-9.\-_])[A-Za-z0-9][A-Za-z0-9.\-_]*@[A-Za-z][A-Za-z0-9]*(?![A-Za-z0-9]|\.[A-Za-z0-9])',
);

final _other = RegExp(r'\b(ATM|cards?|POS|IMPS|NEFT|RTGS)\b', caseSensitive: false);

final _account = RegExp(r'\b(A/?c|Acct|account)\b', caseSensitive: false);

/// The rail [body] names ([PayRail]), or null when it names none.
PayRail? railIn(String body) {
  if (_upi.hasMatch(body) || _vpa.hasMatch(body)) return PayRail.upi;
  if (_other.hasMatch(body)) return PayRail.other;
  if (_account.hasMatch(body)) return PayRail.account;
  return null;
}
