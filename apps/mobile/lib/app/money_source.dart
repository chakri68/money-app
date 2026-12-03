import 'package:material_ui/material_ui.dart';

import 'snapshot.dart';

/// Where the screens' [MoneySnapshot] comes from: the ledger on the phone
/// (`LedgerMoneySource`, device-only), sample data in the web preview
/// (`SampleMoneySource`). Shared code knows only this interface, so it never
/// imports storage (dart:ffi). A source notifies its listeners when its data
/// may have changed (a job finished, the app came back); [load] then reads
/// saved state again (ADR-002: screens never do long work).
abstract interface class MoneySource implements Listenable {
  /// Throws [MoneyUnavailable] when there is no data to read (e.g. the core
  /// build has no ledger).
  Future<MoneySnapshot> load();
}

/// No money data can be read; shown to the user as [title] and [detail].
class MoneyUnavailable implements Exception {
  const MoneyUnavailable(this.title, this.detail, {this.canRetry = true});
  final String title;
  final String detail;
  final bool canRetry;

  @override
  String toString() => 'MoneyUnavailable($title)';
}

/// The latest snapshot of a [MoneySource], loaded once for all screens and
/// again whenever the source changes. Loads never overlap: a change during a
/// load runs one more load after it.
class MoneyModel extends ChangeNotifier {
  MoneyModel(this.source) {
    source.addListener(_changed);
    refresh();
  }

  final MoneySource source;
  MoneySnapshot? snapshot;

  /// The last load's error (null after a good load). With a [snapshot] from
  /// an earlier load the screens keep showing it.
  Object? error;
  bool get loading => _loading != null;

  Future<void>? _loading;
  var _again = false;
  var _disposed = false;

  void _changed() => refresh();

  /// Loads the snapshot again (completes when it is loaded).
  Future<void> refresh() {
    if (_loading != null) {
      _again = true;
      return _loading!;
    }
    return _loading = _run();
  }

  Future<void> _run() async {
    do {
      _again = false;
      try {
        final s = await source.load();
        snapshot = s;
        error = null;
      } on Object catch (e) {
        // No content in logs: the type only.
        if (e is! MoneyUnavailable) debugPrint('Money load failed: ${e.runtimeType}');
        error = e;
        if (e is MoneyUnavailable) snapshot = null;
      }
      if (_disposed) return;
      notifyListeners();
    } while (_again && !_disposed);
    _loading = null;
  }

  @override
  void dispose() {
    _disposed = true;
    source.removeListener(_changed);
    super.dispose();
  }
}
