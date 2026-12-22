import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../app/model_nudge.dart';
import '../app/prefs.dart';
import '../app/share.dart' show ModelDownloadOpener, PlatformTextSharer;
import '../app/setup_actions.dart';
import 'capture_api.dart';
import 'capture_kv.dart';
import 'track_from.dart';
import 'track_from.dart' as track show savedTrackFrom;

/// First-run setup on the phone (device only). Whether it is done is one
/// setting, `Prefs.setupDone` (F5), next to Track-from. Decided from saved
/// state that never needs the ledger to open.

enum SetupState {
  /// Show the flow: a new install, or one that left it unfinished.
  show,

  /// Done (or an existing install, marked done without a word).
  done,

  /// Nothing to set up: this build has no capture (core), or no platform
  /// side, or the setting cannot be read. The app opens as before.
  notNeeded,
}

/// Whether to show first-run setup, saved before it returns:
/// - a saved setting decides (started but not finished → show again);
/// - else an install with a saved Track-from date or stored messages is an
///   existing one: marked done, no flow;
/// - else a new install: marked started (so a message that arrives while the
///   flow is open, or a Track-from saved by a job, does not skip the rest of
///   it on the next start), and shown.
///
/// Never strands the app: any failure means [SetupState.notNeeded], and
/// Settings does every step.
Future<SetupState> loadSetupState(CaptureApi api) async {
  try {
    final status = await api.capabilities();
    if (!status.supported) return SetupState.notNeeded;
    final prefs = prefsOf(api);
    final saved = await prefs.readAll();
    final flag = saved.get(Prefs.setupDone);
    if (flag != null) return flag ? SetupState.done : SetupState.show;
    final existing = saved.has(Prefs.trackFrom) || status.processed > 0 || status.pending > 0;
    await prefs.write(Prefs.setupDone, existing);
    return existing ? SetupState.done : SetupState.show;
  } on MissingPluginException {
    return SetupState.notNeeded;
  } on Object catch (e) {
    debugPrint('Setup state unknown: ${e.runtimeType}');
    return SetupState.notNeeded;
  }
}

/// The setup flow's actions on the phone: the same calls the Settings page
/// makes (permission, Track-from, import, model picker).
class DeviceSetup implements SetupActions {
  DeviceSetup(this.api, {this.now = DateTime.now});
  final CaptureApi api;
  final DateTime Function() now;

  @override
  Future<bool> smsGranted() async => (await api.capabilities()).smsGranted;

  @override
  Future<bool> requestSms() async {
    await requestSmsAndNotifications(api);
    // Notifications may be refused while SMS is allowed: ask what holds now.
    return smsGranted();
  }

  @override
  List<TrackChoice> get trackChoices => [
    for (final c in TrackFromChoice.values) TrackChoice(c.label, dayLabel(trackFromFor(c, now()))),
  ];

  @override
  Future<SavedTrackFrom?> savedTrackFrom() async {
    final at = await track.savedTrackFrom(api);
    return at == null ? null : SavedTrackFrom(dayLabel(at), choice: choiceOf(at, now())?.index);
  }

  @override
  Future<void> saveTrackFrom(int index) =>
      prefsOf(api).write(Prefs.trackFrom, trackFromFor(TrackFromChoice.values[index], now()));

  @override
  Future<SetupImport> importMessages({DateTime? since}) async {
    final r = await importTracked(api, now: now, since: since);
    return SetupImport(scanned: r.scanned, found: r.candidates, added: r.added);
  }

  @override
  Future<String?> importModel() async {
    final name = await api.llmImport();
    if (name != null) {
      // The new model reads what is stored (an auto read: a backlog waits
      // for the charger with the screen off).
      try {
        await api.aiJobStart('read');
      } on PlatformException catch (e) {
        debugPrint('Setup read not started: ${e.code}');
      }
    }
    return name;
  }

  @override
  Future<bool> hasModel() async => (await api.llmModels()).any((m) => m.active);

  @override
  Future<void> finish() => prefsOf(api).write(Prefs.setupDone, true);
}

/// The local model on the phone, for the model's sheet and card: none in a
/// core build (no capture, so nothing for it to read); the import is
/// setup's ([DeviceSetup.importModel]: it starts the read job).
class DeviceModel implements LocalModel {
  DeviceModel(this.api, {this.opener = const PlatformTextSharer()});
  final CaptureApi api;
  final ModelDownloadOpener opener;

  @override
  Future<ModelState> state() async {
    if (!(await api.capabilities()).supported) return ModelState.unavailable;
    return (await api.llmModels()).any((m) => m.active) ? ModelState.installed : ModelState.missing;
  }

  @override
  Future<void> openDownload() => opener.openModelDownload();

  @override
  Future<String?> importModel() => DeviceSetup(api).importModel();
}

/// The SMS permission dialog, which also asks for notifications (new
/// payments are part of capture). Notifications count as asked from then on
/// (`Prefs.notificationsAsked`), so a refusal here is not asked again.
Future<bool> requestSmsAndNotifications(CaptureApi api) async {
  final ok = await api.requestPermissions();
  await prefsOf(api).write(Prefs.notificationsAsked, true);
  return ok;
}
