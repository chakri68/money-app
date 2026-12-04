import 'dart:async';

import 'package:flutter/foundation.dart';

import '../prefs.dart';

/// Privacy mode (F9) as the shell's `PrivacyMode` notifier: one source of
/// truth, `Prefs.privacyMode`. Setting [value] (the eye on Overview, Settings
/// → Security) writes the setting; a write from anywhere else (the
/// quick-settings tile, through `Prefs.changedElsewhere`) shows here. The
/// home-screen widget follows the same setting (`HomeWidget.publish` on any
/// Prefs change in the UI engine).
class PrivacySwitch extends ValueNotifier<bool> {
  /// Starts hidden until the setting is read, so amounts never show for a
  /// frame on a phone where privacy mode is on.
  PrivacySwitch(this._prefs) : super(true) {
    _prefs.addListener(_load);
    _load();
  }

  final Prefs _prefs;

  /// Bumped by each change, so a read that started before it is dropped.
  var _generation = 0;
  var _disposed = false;

  @override
  set value(bool on) {
    if (on == super.value) return;
    _generation++;
    super.value = on;
    unawaited(_save(on));
  }

  Future<void> _save(bool on) async {
    try {
      await _prefs.write(Prefs.privacyMode, on);
    } on Object catch (e) {
      // No store (the core build): this session only.
      debugPrint('Privacy mode not saved: ${e.runtimeType}');
    }
  }

  Future<void> _load() async {
    final generation = _generation;
    try {
      final on = await _prefs.read(Prefs.privacyMode);
      if (!_disposed && generation == _generation) super.value = on;
    } on Object catch (e) {
      // No store (the core build): nothing saved, so the default (off).
      debugPrint('Privacy mode unreadable: ${e.runtimeType}');
      if (!_disposed && generation == _generation) super.value = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _prefs.removeListener(_load);
    super.dispose();
  }
}
