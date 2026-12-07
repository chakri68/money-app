/// Which spreadsheet number formats show a date: a number cell in such a
/// format is a date serial (XLS `XF`/`FORMAT`, XLSX `styles.xml`).
library;

/// Built-in format ids that are dates: 14–22 and 45–47, and the East Asian
/// date ids 27–36 and 50–58.
bool _builtinDate(int id) =>
    (id >= 14 && id <= 22) || (id >= 45 && id <= 47) || (id >= 27 && id <= 36) || (id >= 50 && id <= 58);

final _quoted = RegExp(r'"[^"]*"');
final _escaped = RegExp(r'\\.');
final _bracketed = RegExp(r'\[[^\]]*\]');

/// Whether the number format [id] (with its custom [code], if any) shows
/// a date. A custom code is a date when, once quoted text, escapes and
/// bracketed parts (colours, locales) are removed, it has a day or year
/// token (`d`, `y`); `m` alone may be minutes, so it does not count.
bool isDateFormat(int id, String? code) {
  if (_builtinDate(id)) return true;
  if (code == null) return false;
  final c = code.replaceAll(_quoted, '').replaceAll(_escaped, '').replaceAll(_bracketed, '').toLowerCase();
  if (c.contains('general')) return false;
  return c.contains('d') || c.contains('y');
}
