import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import 'app/device_pages.dart';
import 'app/links.dart';
import 'app/theme.dart';
import 'capture/ai_read.dart';
import 'capture/capture_api.dart';
import 'capture/capture_kv.dart';
import 'capture/formats.dart';
import 'capture/process_queue.dart';

void main() {
  runApp(const MoneyApp());
}

/// Entry point for the headless engine started by the native
/// ProcessQueueWorker (capture flavor). No UI is created here.
@pragma('vm:entry-point')
Future<void> backgroundMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  const api = CaptureApi();
  try {
    final nudges = nudgesOf(api);
    await processPendingQueue(api, nudges: nudges);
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

/// Entry point for the headless engine of the native AiJobWorker: long
/// local-model jobs that must outlive the UI. [args] is the job kind, then
/// its mode (see AiJobWorker).
@pragma('vm:entry-point')
Future<void> aiJobMain(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  const api = CaptureApi();
  try {
    switch (args.firstOrNull) {
      case 'read':
        // args[1]: the run's mode from AiJobWorker ("now" = Read now).
        await runReadJob(api, now: args.elementAtOrNull(1) == 'now');
      case 'formats':
        await runFormatsJob(api);
      case 'selftest':
        await runSelfTestJob(api);
      case 'apply':
        await runApplyJob(api);
      case 'applyVerified':
        await runApplyJob(api, verifiedOnly: true);
    }
  } on Object catch (e) {
    debugPrint('MoneyLlm job failed: ${e.runtimeType}');
  } finally {
    await api.backgroundDone();
  }
}

class MoneyApp extends StatelessWidget {
  const MoneyApp({super.key, this.home = const DeviceShell()});

  /// The app's one screen stack (tests pass another).
  final Widget home;

  @override
  Widget build(BuildContext context) {
    // money:// links never reach the Navigator (see NavigatorLinkGuard).
    NavigatorLinkGuard.install();
    return MaterialApp(
      // Never the platform's initial route (a launching link): links go
      // through LinkSource.
      initialRoute: Navigator.defaultRouteName,
      title: 'Money',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      // Status and navigation bar icons readable on the page (no app bar on
      // the main screens sets them).
      builder: (context, child) =>
          AnnotatedRegion<SystemUiOverlayStyle>(value: AppColors.of(context).systemBars, child: child!),
      home: home,
    );
  }
}
