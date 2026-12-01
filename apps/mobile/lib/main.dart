import 'package:material_ui/material_ui.dart';

import 'app/shell.dart';
import 'app/theme.dart';
import 'capture/capture_api.dart';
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
    await processPendingQueue(api, notify: true);
  } finally {
    await api.backgroundDone();
  }
}

class MoneyApp extends StatelessWidget {
  const MoneyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Money',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: const AppShell(),
    );
  }
}
