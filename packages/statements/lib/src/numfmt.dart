/// Which spreadsheet number formats show a date: a number cell in such a
/// format is a date serial (XLS `XF`/`FORMAT`, XLSX `styles.xml`).
library;

/// Built-in format ids that show a date: 14–17 (dates) and 22 (date and
/// time), and the East Asian date ids 27–31, 36 and 50–54. The time-only
/// ids (18–21, 45–47, and East Asian 32–35, 55–58) are not dates: a time
/// shown alone says nothing about the day.
bool _builtinDate(int id) =>
    (id >= 14 && id <= 17) || id == 22 || (id >= 27 && id <= 31) || id == 36 || (id >= 50 && id <= 54);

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
