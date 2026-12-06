import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show ModalBottomSheetRoute, NavigatorObserver, PopupRoute, Route, WidgetsBinding;

/// Frame telemetry for the device check (PERF-1): build and raster times per
/// screen, startup marks and snapshot load times, each as one logcat line
/// under the tag `MoneyPerf` (`adb logcat -s MoneyPerf`). On in profile
/// builds (or with `--dart-define=MONEY_PERF=true`), off in release, debug
/// and tests.
///
/// Privacy: a line carries only timings, counts and a screen name from a
/// fixed set ([perfNames]); never an amount, payee, message or any owner
/// value. Kotlin checks each line's characters again before logging it.
class PerfLog {
  PerfLog({required this.enabled, PerfSink? sink, this.window = const Duration(seconds: 5)})
    : _sink = sink ?? _channelSink;

  /// The app's telemetry.
  static final instance = PerfLog(enabled: kProfileMode || const bool.fromEnvironment('MONEY_PERF'));

  final bool enabled;
  final PerfSink _sink;

  /// How often a screen's frames are summarised (a line only when frames
  /// were drawn: an idle app logs nothing).
  final Duration window;

  final _main = Stopwatch();
  final _frames = FrameWindow();
  Timer? _timer;
  var _started = false;
  final _marked = <String>{};

  var _tab = 'start';
  final _overlays = <String>[];

  /// The screen frames are counted for: the tab, then what is open over it.
  String get screen => [_tab, ..._overlays].join('/');

  /// From `main()`: starts the clock for the startup marks and the frame
  /// summaries, and marks the first frame.
  void start() {
    if (!enabled || _started) return;
    _started = true;
    _main.start();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _timer = Timer.periodic(window, (_) => _flush());
    unawaited(WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) => mark('first_frame')));
  }

  /// The tab on screen ([perfNames]; anything else counts as "other").
  set tab(String name) {
    final next = perfScreenName(name);
    if (next == _tab) return;
    _flush();
    _tab = next;
  }

  void _push(String kind) {
    _flush();
    _overlays.add(kind);
  }

  void _pop() {
    if (_overlays.isEmpty) return;
    _flush();
    _overlays.removeLast();
  }

  /// Counts sheets, dialogs and pages over the tabs for [screen].
  late final NavigatorObserver routes = _PerfRoutes(this);

  /// A startup mark, once per name: ms since `main()` and since the process
  /// started (asked of Kotlin as the mark is logged).
  void mark(String name) {
    if (!enabled || !_marked.add(name)) return;
    final sinceMain = _main.elapsedMilliseconds;
    unawaited(() async {
      int? sinceProcess;
      try {
        sinceProcess = await _channel.invokeMethod<int>('processMs');
      } on Object {
        sinceProcess = null;
      }
      _sink(startupLine(perfScreenName(name), sinceMainMs: sinceMain, sinceProcessMs: sinceProcess));
    }());
  }

  /// One snapshot load: how long, how many payments, where it ran.
  void snapshot(int ms, {required int txns, required bool worker}) {
    if (!enabled) return;
    _sink(snapshotLine(ms, txns: txns, worker: worker));
    mark('snapshot');
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      _frames.add(t.buildDuration.inMicroseconds, t.rasterDuration.inMicroseconds);
    }
  }

  void _flush() {
    if (!enabled || _frames.isEmpty) return;
    _sink(frameLine(screen, _frames));
    _frames.clear();
  }

  @visibleForTesting
  void dispose() {
    _timer?.cancel();
    if (_started) SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }
}

/// Where a line goes (Kotlin's `Log.i("MoneyPerf", …)` on the phone).
typedef PerfSink = void Function(String line);

const _channel = MethodChannel('money/perf');

void _channelSink(String line) {
  unawaited(
    _channel.invokeMethod<void>('log', line).catchError((Object _) {
      // No platform side (core build without it, tests): nothing logged.
    }),
  );
}

/// The names a line may carry: the tabs, what is open over them, and the
/// startup marks.
const perfNames = {
  'start',
  'overview',
  'activity',
  'spaces',
  'review',
  'sheet',
  'dialog',
  'page',
  'first_frame',
  'snapshot',
  'other',
};

/// [name] lower-cased when it is one of [perfNames], else "other": a name
/// from anywhere else (a route's own name, a title) never reaches a line.
String perfScreenName(String name) {
  final n = name.toLowerCase();
  return perfNames.contains(n) ? n : 'other';
}

/// Build and raster times of the frames drawn in one window (µs).
class FrameWindow {
  final _build = <int>[];
  final _raster = <int>[];

  bool get isEmpty => _build.isEmpty;
  int get length => _build.length;

  void add(int buildUs, int rasterUs) {
    _build.add(buildUs);
    _raster.add(rasterUs);
  }

  void clear() {
    _build.clear();
    _raster.clear();
  }

  List<int> get build => List.unmodifiable(_build);
  List<int> get raster => List.unmodifiable(_raster);
}

/// One window's summary: `screen=activity frames=120 build_p50=2.1
/// build_p90=4.0 build_max=18.0 raster_p50=… raster_p90=5.2 raster_max=…
/// jank8=… jank16=3 jank33=1` (ms; jankN: frames whose build or raster took
/// over N ms: 8 is a 120 Hz frame, 16 a 60 Hz one).
String frameLine(String screen, FrameWindow w) {
  final build = [...w.build]..sort();
  final raster = [...w.raster]..sort();
  int over(double ms) {
    var n = 0;
    for (var i = 0; i < w.length; i++) {
      if (w._build[i] > ms * 1000 || w._raster[i] > ms * 1000) n++;
    }
    return n;
  }

  final safeScreen = [for (final p in screen.split('/')) perfScreenName(p)].join('/');
  return [
    'screen=$safeScreen',
    'frames=${w.length}',
    'build_p50=${_ms(_pct(build, 50))}',
    'build_p90=${_ms(_pct(build, 90))}',
    'build_max=${_ms(build.last)}',
    'raster_p50=${_ms(_pct(raster, 50))}',
    'raster_p90=${_ms(_pct(raster, 90))}',
    'raster_max=${_ms(raster.last)}',
    'jank8=${over(8.3)}',
    'jank16=${over(16.7)}',
    'jank33=${over(33.4)}',
  ].join(' ');
}

/// `startup mark=first_frame main_ms=420 process_ms=910` (process_ms: as
/// Kotlin answered, a few ms after the mark; "na" when it could not).
String startupLine(String mark, {required int sinceMainMs, int? sinceProcessMs}) =>
    'startup mark=${perfScreenName(mark)} main_ms=$sinceMainMs process_ms=${sinceProcessMs ?? 'na'}';

/// `snapshot load_ms=230 txns=2000 worker=1`.
String snapshotLine(int ms, {required int txns, required bool worker}) =>
    'snapshot load_ms=$ms txns=$txns worker=${worker ? 1 : 0}';

int _pct(List<int> sorted, int p) => sorted[((sorted.length - 1) * p / 100).round()];

String _ms(int us) => (us / 1000).toStringAsFixed(1);

class _PerfRoutes extends NavigatorObserver {
  _PerfRoutes(this._log);
  final PerfLog _log;

  static String _kind(Route<dynamic> route) => switch (route) {
    ModalBottomSheetRoute() => 'sheet',
    PopupRoute() => 'dialog',
    _ => 'page',
  };

  // The first route (the tabs) is not an overlay.
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) _log._push(_kind(route));
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) _log._pop();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) _log._pop();
  }
}
