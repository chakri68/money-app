/// Writes synthetic statements (made-up bank, account, narrations and
/// amounts) to a directory, for trying the import by hand:
///
///     dart run tool/synth_statement.dart <out dir>
///
/// No owner file is ever used or quoted; tests build the same statements
/// in memory (`test/support/synth.dart`).
library;

import 'dart:io';

import '../test/support/synth.dart';

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/synth_statement.dart <out dir>');
    exitCode = 64;
    return;
  }
  final dir = Directory(args.single)..createSync(recursive: true);
  final month = synthMonth();
  final files = {
    'two_columns.csv': synthCsv(month),
    'two_columns_newest_first.csv': synthCsv(month, newestFirst: true),
    'dr_cr_column.csv': synthCsv(month, shape: 'drcr', dateStyle: 'dd-mmm-yyyy'),
    'dr_cr_suffix.csv': synthCsv(month, shape: 'suffix', dateStyle: 'dd mmm yy'),
    'signed.tsv': synthCsv(month, shape: 'signed', dateStyle: 'yyyy-mm-dd', delimiter: '\t'),
    'no_balance.csv': synthCsv(month, balance: false),
  };
  files.forEach((name, text) => File('${dir.path}/$name').writeAsStringSync(text));
  stdout.writeln('${files.length} synthetic statements written');
}
