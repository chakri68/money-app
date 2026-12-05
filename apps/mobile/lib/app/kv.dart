/// A small string key-value store: on the phone the capture queue's
/// encrypted `ai_store` (`CaptureKeyValueStore`, device only), shared by the
/// UI and the headless job engines; in the preview and tests a map. Keys are
/// plain text on disk (letters, digits, `:` `.` `_` `-`, at most 128): never
/// put a payee, amount or message text in a key, only in the value, which is
/// encrypted. Values are JSON, under 20 000 characters.
///
/// Only the foundations use it directly: settings through `Prefs` (F5,
/// `settings:`; outside Dart, only Kotlin's privacy tile writes one,
/// `settings:privacyMode`, and reads `settings:lock`, and the widget reads
/// `settings:privacyMode`, in the format a shared contract file fixes), the nudge log through `NudgeCenter` (F3, `nudge:`), job
/// runs through `JobLog` (F6, `job:`), the home-screen widget's figure
/// through `HomeWidget` (`widget:today`, from saved insights), taps on
/// notification buttons through `NudgeActionInbox` (`nudgeAction:`, written
/// by Kotlin's receiver), when each person was last reminded through
/// `ReminderLog` (`reminded:<person id>`, T12), what auto-settle decided per
/// credit through `PaybackLog` (`payback:<credit txn id>`, T13), and
/// backups through `BackupLog` (`backup:place`, `backup:last`, `backup:run`,
/// `restore:run`, T16), and Ask's last question and recent ones through
/// `AskLog` (`ask:run`, `ask:recent`, T18), and the payments labelled with
/// a quick label through `PaymentLabels` (`label:<txn id>`, T20). What a
/// backup carries is `BackupScope`'s list: a new prefix must be classified
/// there.
abstract interface class KeyValueStore {
  /// Every entry whose key starts with [prefix].
  Future<Map<String, String>> read(String prefix);
  Future<void> write(String key, String json);
  Future<void> delete(String key);

  /// Compare-and-set: writes [json] under [key] only if its value is still
  /// [expected] (null: no entry), atomically across engines (one SQLite
  /// transaction on the phone). False when another writer changed it first:
  /// read again and retry. For values several engines read, change and
  /// write back (the nudge log).
  Future<bool> update(String key, String? expected, String json);
}

/// [KeyValueStore] in memory (the preview, tests).
class MemoryKeyValueStore implements KeyValueStore {
  MemoryKeyValueStore([Map<String, String>? entries]) : entries = entries ?? {};
  final Map<String, String> entries;

  @override
  Future<Map<String, String>> read(String prefix) async => {
    for (final e in entries.entries)
      if (e.key.startsWith(prefix)) e.key: e.value,
  };

  @override
  Future<void> write(String key, String json) async => entries[key] = json;

  @override
  Future<void> delete(String key) async => entries.remove(key);

  @override
  Future<bool> update(String key, String? expected, String json) async {
    if (entries[key] != expected) return false;
    entries[key] = json;
    return true;
  }
}
