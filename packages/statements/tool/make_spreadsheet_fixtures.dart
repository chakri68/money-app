/// Writes the synthetic spreadsheet fixtures in `test/fixtures/` (F4b):
/// one made-up statement month (`test/support/synth.dart`) saved by
/// LibreOffice as `.xls`, `.xlsx` and HTML (an independent writer, so the
/// readers are tested against files they did not make), with dates as
/// date cells and as text; a password-protected `.xlsx` LibreOffice saves
/// with its standard (CryptoAPI) encryption; and an agile-encrypted
/// `.xlsx` made by `test/support/agile_writer.dart`, which LibreOffice is
/// then asked to open with the password (so the encryptor, and with it the
/// decryptor's reading of the spec, is checked by another implementation).
///
///     dart run tool/make_spreadsheet_fixtures.dart
///
/// Needs `soffice` and LibreOffice's Python (`import uno`). Synthetic data
/// only: no owner file is ever used. The password is synthetic too.
library;

import 'dart:io';

import '../test/support/agile_writer.dart';
import '../test/support/synth.dart';

const fixturePassword = 'synthetic-pass-1';

Future<void> main() async {
  final out = Directory('test/fixtures')..createSync(recursive: true);
  final work = Directory.systemTemp.createTempSync('stmt-fixtures');
  try {
    final month = synthMonth();
    File('${work.path}/month_lo.csv').writeAsStringSync(synthCsv(month, dateStyle: 'yyyy-mm-dd', indian: false));
    File('${work.path}/month_lo_textdates.csv').writeAsStringSync(synthCsv(month, dateStyle: 'dd/mm/yy', indian: false));

    Future<void> convert(String csv, String to, String filter) async {
      final r = await Process.run('soffice', [
        '--headless',
        '-env:UserInstallation=file://${work.path}/profile',
        '--infilter=$filter',
        '--convert-to',
        to,
        '--outdir',
        work.path,
        '${work.path}/$csv',
      ]);
      if (r.exitCode != 0) throw StateError('soffice failed: ${r.stderr}');
    }

    // Dates as date cells (ISO in the CSV, read as dates in any locale).
    const asDates = 'CSV:44,34,76,1,,1033';
    // Columns 1 and 4 (date, value date) as text.
    const asText = 'CSV:44,34,76,1,1/2/4/2,1033';
    for (final to in ['xls', 'xlsx', 'html']) {
      await convert('month_lo.csv', to, asDates);
    }
    await convert('month_lo_textdates.csv', 'xls', asText);
    await convert('month_lo_textdates.csv', 'xlsx', asText);
    for (final name in ['month_lo.xls', 'month_lo.xlsx', 'month_lo.html', 'month_lo_textdates.xls', 'month_lo_textdates.xlsx']) {
      File('${work.path}/$name').copySync('${out.path}/$name');
    }

    // Standard encryption, as LibreOffice saves a protected .xlsx.
    // Not uno.py: that name would hide LibreOffice's own uno module.
    final uno = '${work.path}/lo_helper.py';
    File(uno).writeAsStringSync(_unoScript);
    var r = await Process.run('python3', [uno, 'save', '${work.path}/month_lo.xlsx', '${out.path}/month_standard_encrypted.xlsx', fixturePassword]);
    if (r.exitCode != 0) throw StateError('save failed: ${r.stderr}');

    // Agile encryption by our writer; LibreOffice must open it.
    final agile = agileEncrypt(File('${work.path}/month_lo.xlsx').readAsBytesSync(), fixturePassword, spinCount: 100000);
    File('${out.path}/month_agile.xlsx').writeAsBytesSync(agile);
    r = await Process.run('python3', [uno, 'open', '${out.path}/month_agile.xlsx', '${work.path}/agile_check.csv', fixturePassword]);
    if (r.exitCode != 0 || !File('${work.path}/agile_check.csv').existsSync()) {
      throw StateError('LibreOffice could not open the agile fixture: ${r.stdout} ${r.stderr}');
    }
    if (!File('${work.path}/agile_check.csv').readAsStringSync().contains('NEFT CR-ACME CORP-SALARY NOV')) {
      throw StateError('LibreOffice opened the agile fixture but its content differs');
    }
    stdout.writeln('fixtures written; LibreOffice opened the agile fixture');
  } finally {
    work.deleteSync(recursive: true);
  }
}

const _unoScript = r'''
import sys, time, subprocess, uno, os
from com.sun.star.beans import PropertyValue
def prop(n, v):
    p = PropertyValue(); p.Name = n; p.Value = v; return p
mode, src, dst, pw = sys.argv[1], os.path.abspath(sys.argv[2]), os.path.abspath(sys.argv[3]), sys.argv[4]
port = 2397
work = os.path.dirname(os.path.abspath(__file__))
proc = subprocess.Popen(['soffice', '--headless', '--invisible', '--norestore',
    f'-env:UserInstallation=file://{work}/uno-profile', f'--accept=socket,host=localhost,port={port};urp;'])
local = uno.getComponentContext()
resolver = local.ServiceManager.createInstanceWithContext('com.sun.star.bridge.UnoUrlResolver', local)
ctx = None
for _ in range(120):
    try:
        ctx = resolver.resolve(f'uno:socket,host=localhost,port={port};urp;StarOffice.ComponentContext'); break
    except Exception:
        time.sleep(0.5)
desktop = ctx.ServiceManager.createInstanceWithContext('com.sun.star.frame.Desktop', ctx)
if mode == 'save':
    doc = desktop.loadComponentFromURL(uno.systemPathToFileUrl(src), '_blank', 0, (prop('Hidden', True),))
    doc.storeToURL(uno.systemPathToFileUrl(dst), (prop('FilterName', 'Calc MS Excel 2007 XML'), prop('Password', pw)))
else:
    doc = desktop.loadComponentFromURL(uno.systemPathToFileUrl(src), '_blank', 0, (prop('Hidden', True), prop('Password', pw)))
    if doc is not None:
        doc.storeToURL(uno.systemPathToFileUrl(dst), (prop('FilterName', 'Text - txt - csv (StarCalc)'),))
if doc is not None:
    doc.close(True)
try:
    desktop.terminate()
except Exception:
    pass
proc.wait(timeout=60)
''';
