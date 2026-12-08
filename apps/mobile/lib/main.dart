import 'dart:async' show unawaited;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import 'app/device_pages.dart';
import 'app/fonts.dart';
import 'app/jobs/job_kind.dart';
import 'app/links.dart';
import 'app/perf/perf_log.dart';
import 'app/security/app_lock.dart';
import 'app/security/lock_screen.dart';
import 'app/security/platform_security.dart';
import 'app/theme.dart';
import 'capture/ai_read.dart';
import 'capture/ask_job.dart';
import 'capture/app_jobs.dart';
import 'capture/capture_api.dart';
import 'capture/capture_kv.dart';
import 'capture/formats.dart';
import 'capture/model_notes_job.dart';
import 'capture/process_queue.dart';
import 'capture/receipt_read_job.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Frame telemetry and startup marks, profile builds only (PERF-1).
  PerfLog.instance.start();
  registerFontLicences();
  // The app lock (T15) over the UI engine's settings; a setting the privacy
  // tile writes in Kotlin reaches the screens through the same Prefs.
  final prefs = prefsOf(const CaptureApi());
  final lock = AppLock(prefs: prefs, platform: PlatformSecurity(onPrefsChanged: prefs.changedElsewhere));
  unawaited(lock.start());
  runApp(MoneyApp(lock: lock));
}

/// Entry point for the headless engine started by the native
/// ProcessQueueWorker (capture flavor). No UI is created here.
@pragma('vm:entry-point')
Future<void> backgroundMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  const api = CaptureApi();
  try {
    final nudges = nudgesOf(api);
    if (await processPendingQueue(api, nudges: nudges) > 0) await ledgerChanged(api);
    // Nudges held for quiet hours that have ended show now.
    try {
      await nudges.flush();
    } on Object catch (e) {
      debugPrint('Nudge flush failed: ${e.runtimeType}');
    }
  } finally {
    await api.backgroundDone();
  }
}

/// Entry point for the headless engine of the native AiJobWorker: the jobs
/// that must outlive the UI, long (the model and rules lanes) and light
/// (F6: insights, digest, reminders, nudgeFlush). [args] is the job kind,
/// then its mode (see AiJobWorker). A pass that changed the ledger chains
/// the insights job.
@pragma('vm:entry-point')
Future<void> aiJobMain(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  const api = CaptureApi();
  try {
    final kind = args.firstOrNull;
    final changed = switch (kind) {
      // args[1]: the run's mode from AiJobWorker ("now" = Read now).
      'read' => await runReadJob(api, now: args.elementAtOrNull(1) == 'now'),
      'apply' => await runApplyJob(api),
      'applyVerified' => await runApplyJob(api, verifiedOnly: true),
      _ => false,
    };
    if (changed) await ledgerChanged(api);
    switch (kind) {
      case 'formats':
        await runFormatsJob(api);
      case 'selftest':
        await runSelfTestJob(api);
      case questionJob:
        await runQuestionJob(api);
      case receiptReadJob:
        await runReceiptReadJob(api);
      case notesTryJob:
        await runNotesTryJob(api);
      case final String k:
        if (JobKind.values.asNameMap()[k] case final light?) await runAppJob(api, light);
    }
  } on Object catch (e) {
    debugPrint('MoneyLlm job failed: ${e.runtimeType}');
  } finally {
    await api.backgroundDone();
  }
}

class MoneyApp extends StatelessWidget {
  const MoneyApp({super.key, this.home = const DeviceShell(), this.lock});

  /// The app's one screen stack (tests pass another).
  final Widget home;

  /// The app lock over everything (pages, sheets, dialogs); null: none (tests).
  final AppLock? lock;

  @override
  Widget build(BuildContext context) {
    // money:// links never reach the Navigator (see NavigatorLinkGuard).
    NavigatorLinkGuard.install();
    return MaterialApp(
      // Never the platform's initial route (a launching link): links go
      // through LinkSource.
      initialRoute: Navigator.defaultRouteName,
      title: 'The Money App',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      // Which screen frames are counted for (profile builds only).
      navigatorObservers: [if (PerfLog.instance.enabled) PerfLog.instance.routes],
      // Status and navigation bar icons readable on the page (no app bar on
      // the main screens sets them).
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppColors.of(context).systemBars,
        child: switch (lock) {
          final lock? => LockGate(lock: lock, child: child!),
          null => child!,
        },
      ),
      home: home,
    );
  }
}
