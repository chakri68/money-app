import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'capture_api.dart';
import 'formats.dart';

/// UI-side view of the background local-model job and its saved results.
/// The job itself runs in AiJobWorker; this only starts, stops and watches it,
/// so leaving the screen or the app never loses work.
class AiJobs extends ChangeNotifier {
  AiJobs(this.api, {this.onFinished});
  final CaptureApi api;

  /// Called with the kind of each job that finished (or was stopped).
  final void Function(String kind)? onFinished;

  AiJobStatus status = const AiJobStatus();
  Map<String, FormatProposal> proposals = const {};
  Map<String, String> selfTests = const {};
  String? error;

  List<FormatCluster> _formats = const [];
  Timer? _timer;
  bool _disposed = false;

  /// A model job (read, formats, selftest, Ask's question, a receipt being
  /// read, notes being tried) is running: model files must not change. A read waiting for charging and screen off is not busy: other
  /// model jobs go first and the read is queued again after them (Kotlin).
  bool get modelBusy =>
      (status.running('read') && !status.waiting('read')) ||
      status.running('formats') ||
      status.running('selftest') ||
      status.running('question') ||
      status.running('receipt') ||
      status.running('notesTry');
  bool runningKind(String kind) => status.running(kind);
  bool waitingKind(String kind) => status.waiting(kind);
  JobProgress? progress(String kind) => status[kind];

  Future<void> setFormats(List<FormatCluster> formats) async {
    _formats = formats;
    await reload();
  }

  /// Re-reads job status and saved results.
  Future<void> reload() async {
    try {
      status = await api.aiJobStatus();
      proposals = await loadProposals(api, _formats);
      selfTests = await loadSelfTests(api);
      error = null;
    } on PlatformException catch (e) {
      error = e.message ?? e.code;
    } on MissingPluginException {
      return;
    }
    _notify();
    _watch();
  }

  /// Returns false when a job of the same lane is already running (or the
  /// platform refused the start). [now]: "Read now", a read that ignores the
  /// backlog rules for this run.
  Future<bool> start(String kind, {bool now = false}) async => await _start(kind, now: now) == _Start.started;

  Future<_Start> _start(String kind, {bool now = false}) async {
    var result = _Start.busy;
    try {
      if (await api.aiJobStart(kind, now: now)) result = _Start.started;
    } on PlatformException catch (e) {
      error = e.message ?? e.code;
      result = _Start.failed;
    }
    if (result == _Start.started) status = AiJobStatus({...status.jobs, kind: JobProgress(kind, 0, 0)});
    _notify();
    _watch();
    return result;
  }

  bool _applyQueued = false;
  Timer? _applyRetry;

  /// Re-parses stored messages against the saved rules. If the rules lane is
  /// busy, runs again as soon as the current job ends (so no change is missed).
  /// If the start itself failed (the platform refused it), tries once more
  /// after [retryAfter] rather than waiting for some job to end (PERF-1: the
  /// activity no longer starts its own apply at launch); after that, as
  /// before.
  Future<void> requestApply({Duration retryAfter = const Duration(seconds: 2)}) =>
      _requestApply(retryAfter, retry: true);

  Future<void> _requestApply(Duration retryAfter, {required bool retry}) async {
    final result = await _start('apply');
    if (result == _Start.started) return;
    if (result == _Start.failed && retry && !_disposed) {
      _applyRetry?.cancel();
      _applyRetry = Timer(retryAfter, () {
        _applyRetry = null;
        if (!_disposed) unawaited(_requestApply(retryAfter, retry: false));
      });
      return;
    }
    _applyQueued = true;
  }

  Future<void> cancel(String kind) async {
    await api.aiJobCancel(kind);
    await reload();
  }

  void _watch() {
    if (!status.any || _timer != null || _disposed) return;
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
  }

  Future<void> _poll() async {
    final AiJobStatus next;
    try {
      next = await api.aiJobStatus();
    } on PlatformException {
      return;
    }
    if (_disposed || next == status) return;
    // A read that stopped to wait for charging is done for now, too.
    final ended =
        status.jobs.keys.where((k) => !next.running(k) || (next.waiting(k) && !status.waiting(k))).toList();
    final progressed = next.jobs.entries.any((e) => status[e.key]?.done != e.value.done);
    status = next;
    if (!next.any) {
      _timer?.cancel();
      _timer = null;
    }
    for (final k in ended) {
      onFinished?.call(k);
    }
    if (_applyQueued && !next.running('apply') && !next.running('applyVerified')) {
      _applyQueued = false;
      unawaited(requestApply());
    }
    if (ended.isNotEmpty || progressed) {
      proposals = await loadProposals(api, _formats);
      selfTests = await loadSelfTests(api);
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _applyRetry?.cancel();
    super.dispose();
  }
}

/// How a job start went: started, its lane busy, or refused by the platform.
enum _Start { started, busy, failed }
