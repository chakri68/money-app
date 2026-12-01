import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'capture_api.dart';
import 'formats.dart';

/// UI-side view of the background local-model job and its saved results.
/// The job itself runs in AiJobWorker; this only starts, stops and watches it,
/// so leaving the screen or the app never loses work.
class AiJobs extends ChangeNotifier {
  AiJobs(this.api);
  final CaptureApi api;

  AiJobStatus status = const AiJobStatus();
  Map<String, FormatProposal> proposals = const {};
  Map<String, String> selfTests = const {};
  String? error;

  List<FormatCluster> _formats = const [];
  Timer? _timer;
  bool _disposed = false;

  bool get running => status.running;
  bool runningKind(String kind) => status.running && status.kind == kind;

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

  Future<void> start(String kind) async {
    try {
      await api.aiJobStart(kind);
    } on PlatformException catch (e) {
      error = e.message ?? e.code;
    }
    status = AiJobStatus(running: true, kind: kind);
    _notify();
    _watch();
  }

  Future<void> cancel() async {
    await api.aiJobCancel();
    await reload();
  }

  void _watch() {
    if (!status.running || _timer != null || _disposed) return;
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
    final finished = !next.running;
    final progressed = next.done != status.done;
    status = next;
    if (finished) {
      _timer?.cancel();
      _timer = null;
    }
    if (finished || progressed) {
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
    super.dispose();
  }
}
