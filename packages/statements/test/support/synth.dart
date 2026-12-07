/// Synthetic statements for tests and `tool/synth_statement.dart`. Every
/// name, account, narration and amount here is made up.
library;

import 'package:money_statements/money_statements.dart';

/// One synthetic payment line.
final class SynthLine {
  final Day day;

  /// Signed paise: money in positive, money out negative.
  final int signed;
  final String narration;
  final String ref;
  const SynthLine(this.day, this.signed, this.narration, [this.ref = '']);
}

/// A month of made-up payments on a made-up account, oldest first.
List<SynthLine> synthMonth({int year = 2026, int month = 11}) => [
      SynthLine(Day(year, month, 1), 5000000, 'NEFT CR-ACME CORP-SALARY NOV', 'AXN0000012345'),
      SynthLine(Day(year, month, 2), -45000, 'UPI-ACME STORE-acmestore@okbank-ABCD0000001-612345678901-UPI', '0000612345678901'),
      SynthLine(Day(year, month, 2), -45000, 'UPI-ACME STORE-acmestore@okbank-ABCD0000001-612345678902-UPI', '0000612345678902'),
      SynthLine(Day(year, month, 5), -1000000, 'ATW-512345XXXXXX1111-S1ACME01-SOMECITY', '0000000000000000'),
      SynthLine(Day(year, month, 7), -150000, 'ACH D- ACME MUTUAL FUND-ACMEMF00012345678', 'ACMEMF00012345678'),
      SynthLine(Day(year, month, 13), -2360, 'SMS CHARGES INCL GST', ''),
      SynthLine(Day(year, month, 20), 12345, 'INTEREST PAID TILL 20-NOV', ''),
      SynthLine(Day(year, month, 28), -3456789, 'CREDIT CARD BILL PAYMENT TO ACME CARD XX2391', 'CC0000002391'),
    ];

String _money(int paise, {bool indian = true}) {
  final abs = paise.abs();
  final s = formatPlainGrouped(abs, indian: indian);
  return s;
}

/// `1,23,456.78` (Indian) or `123,456.78` (western).
String formatPlainGrouped(int paise, {bool indian = true}) {
  final rupees = (paise ~/ 100).toString();
  final p = (paise % 100).toString().padLeft(2, '0');
  String grouped;
  if (rupees.length <= 3) {
    grouped = rupees;
  } else if (indian) {
    final last3 = rupees.substring(rupees.length - 3);
    var rest = rupees.substring(0, rupees.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    grouped = '${parts.join(',')},$last3';
  } else {
    final parts = <String>[];
    var rest = rupees;
    while (rest.length > 3) {
      parts.insert(0, rest.substring(rest.length - 3));
      rest = rest.substring(0, rest.length - 3);
    }
    parts.insert(0, rest);
    grouped = parts.join(',');
  }
  return '$grouped.$p';
}

String _dd(int n) => n.toString().padLeft(2, '0');

/// A date written the given way.
String writeDate(Day d, String style) => switch (style) {
      'dd/mm/yy' => '${_dd(d.day)}/${_dd(d.month)}/${_dd(d.year % 100)}',
      'dd/mm/yyyy' => '${_dd(d.day)}/${_dd(d.month)}/${d.year}',
      'dd-mm-yyyy' => '${_dd(d.day)}-${_dd(d.month)}-${d.year}',
      'dd.mm.yyyy' => '${_dd(d.day)}.${_dd(d.month)}.${d.year}',
      'mm/dd/yyyy' => '${_dd(d.month)}/${_dd(d.day)}/${d.year}',
      'dd-mmm-yyyy' => '${_dd(d.day)}-${_mon[d.month - 1]}-${d.year}',
      'dd mmm yy' => '${_dd(d.day)} ${_mon[d.month - 1]} ${_dd(d.year % 100)}',
      'yyyy-mm-dd' => d.iso,
      _ => throw ArgumentError(style),
    };

const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// A CSV statement of [lines] (oldest first), as a bank might export it.
/// [shape]: `two` (withdrawal / deposit columns), `drcr` (amount + Dr/Cr
/// column), `suffix` (amount with Dr/Cr), `signed`. [newestFirst] lists
/// the newest row first. [preamble] adds account lines above the header;
/// [footer] adds a summary below.
String synthCsv(
  List<SynthLine> lines, {
  int opening = 1000000,
  String shape = 'two',
  String dateStyle = 'dd/mm/yy',
  bool newestFirst = false,
  bool balance = true,
  bool preamble = true,
  bool footer = true,
  bool indian = true,
  String delimiter = ',',
  bool separatorRow = false,
  bool owed = false,
}) {
  final out = <List<String>>[];
  if (preamble) {
    out.add(['Acme Bank Ltd']);
    out.add(['Account No :', 'XXXXXXXX2222']);
    out.add(['Statement From :', '01/11/2026', 'To :', '30/11/2026']);
    out.add([]);
  }
  final header = switch (shape) {
    'two' => ['Date', 'Narration', 'Chq./Ref.No.', 'Value Dt', 'Withdrawal Amt.', 'Deposit Amt.', if (balance) 'Closing Balance'],
    'drcr' => ['Txn Date', 'Description', 'Ref No', 'Amount', 'Dr/Cr', if (balance) 'Balance'],
    'suffix' => ['Txn Date', 'Description', 'Ref No', 'Amount', if (balance) 'Balance'],
    'signed' => ['Date', 'Details', 'Reference', 'Amount (INR)', if (balance) 'Balance'],
    _ => throw ArgumentError(shape),
  };
  out.add(header);
  if (separatorRow) out.add(['********', '********', '********']);
  var bal = opening;
  final body = <List<String>>[];
  for (final l in lines) {
    bal += l.signed;
    final d = writeDate(l.day, dateStyle);
    final amt = _money(l.signed, indian: indian);
    // A card's balance is what is owed: the held balance negated.
    final b = owed
        ? '${-bal < 0 ? '-' : ''}${_money(-bal, indian: indian)}'
        : '${_money(bal, indian: indian)}${bal < 0 ? ' Dr' : ''}';
    body.add(switch (shape) {
      'two' => [d, l.narration, l.ref, d, l.signed < 0 ? amt : '', l.signed > 0 ? amt : '', if (balance) b],
      'drcr' => [d, l.narration, l.ref, amt, l.signed < 0 ? 'DR' : 'CR', if (balance) b],
      'suffix' => [d, l.narration, l.ref, '$amt ${l.signed < 0 ? 'Dr' : 'Cr'}', if (balance) b],
      'signed' => [d, l.narration, l.ref, l.signed < 0 ? '-$amt' : amt, if (balance) b],
      _ => throw ArgumentError(shape),
    });
  }
  out.addAll(newestFirst ? body.reversed : body);
  if (footer) {
    out.add([]);
    out.add(['STATEMENT SUMMARY :-']);
    out.add(['Opening Balance', 'Dr Count', 'Cr Count', 'Debits', 'Credits', 'Closing Bal']);
    final debits = lines.where((l) => l.signed < 0).fold(0, (s, l) => s - l.signed);
    final credits = lines.where((l) => l.signed > 0).fold(0, (s, l) => s + l.signed);
    out.add([
      _money(opening),
      '${lines.where((l) => l.signed < 0).length}',
      '${lines.where((l) => l.signed > 0).length}',
      _money(debits),
      _money(credits),
      _money(bal),
    ]);
  }
  return out.map((r) => r.map((c) => _quote(c, delimiter)).join(delimiter)).join('\r\n');
}

String _quote(String c, String d) =>
    c.contains(d) || c.contains('"') || c.contains('\n') ? '"${c.replaceAll('"', '""')}"' : c;
