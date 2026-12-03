/// A small string key-value store: on the phone the capture queue's
/// encrypted `ai_store` (`CaptureKeyValueStore`, device only), shared by the
/// UI and the headless job engines; in the preview and tests a map. Keys are
/// plain text on disk (letters, digits, `:` `.` `_` `-`, at most 128): never
/// put a payee, amount or message text in a key, only in the value, which is
/// encrypted. Values are JSON, under 20 000 characters.
///
/// Only the foundations use it directly: settings through `Prefs` (F5,
/// `settings:`), the nudge log through `NudgeCenter` (F3, `nudge:`).
abstract interface class KeyValueStore {
  /// Every entry whose key starts with [prefix].
  Future<Map<String, String>> read(String prefix);
  Future<void> write(String key, String json);
  Future<void> delete(String key);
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
}
