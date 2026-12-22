import 'dart:async';

import '../app/updates/app_updates.dart';

/// The preview's Play (`?update=ready|downloading|downloaded`): a flexible
/// update at that stage. Update "downloads" in two seconds; Restart does
/// nothing (the preview has no Play).
class SampleUpdatePlatform implements UpdatePlatform {
  SampleUpdatePlatform(this.stage);

  /// `ready`, `downloading` or `downloaded`; anything else: no update.
  final String? stage;
  final _progress = StreamController<InstallProgress>.broadcast();
  static const _total = 48 << 20;

  @override
  Future<PlayUpdate?> check() async => switch (stage) {
    'ready' => const PlayUpdate(availability: PlayCodes.updateAvailable, flexible: true, immediate: true),
    'downloading' => const PlayUpdate(
      availability: PlayCodes.inProgress,
      status: PlayCodes.downloading,
      flexible: true,
      bytes: _total * 2 ~/ 5,
      total: _total,
    ),
    'downloaded' => const PlayUpdate(availability: PlayCodes.inProgress, status: PlayCodes.downloaded, flexible: true),
    _ => null,
  };

  @override
  Future<bool> startFlexible() async {
    for (var i = 1; i <= 4; i++) {
      Timer(Duration(milliseconds: 500 * i), () {
        _progress.add(
          InstallProgress(i == 4 ? PlayCodes.downloaded : PlayCodes.downloading, bytes: _total * i ~/ 4, total: _total),
        );
      });
    }
    return true;
  }

  @override
  Future<bool> startImmediate() async => false;

  @override
  Future<bool> complete() async => false;

  @override
  Stream<InstallProgress> get progress => _progress.stream;
}
