import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/links.dart';
import 'package:money_app/main.dart';

/// Counts how many times the app's home is built into the tree.
class _Home extends StatefulWidget {
  const _Home();
  static var made = 0;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  @override
  void initState() {
    super.initState();
    _Home.made++;
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('home'));
}

/// What FlutterActivity sends when its own deep linking is on.
Future<void> pushRoute(WidgetTester t, String link) async {
  await t.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/navigation',
    const JSONMethodCodec().encodeMethodCall(MethodCall('pushRouteInformation', {'location': link})),
    (_) {},
  );
  await t.pumpAndSettle();
}

void main() {
  test("the manifest turns Flutter's own deep linking off", () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final activity = RegExp(r'<activity[\s\S]*?</activity>').firstMatch(manifest)!.group(0)!;
    expect(activity, contains('android:name=".MainActivity"'));
    expect(
      RegExp(
        r'<meta-data\s+android:name="flutter_deeplinking_enabled"\s+android:value="false"',
      ).hasMatch(activity),
      isTrue,
    );
    expect(activity, contains('android:scheme="money"'));
  });

  group('a money:// link pushed to the Navigator', () {
    setUp(() => _Home.made = 0);
    tearDown(NavigatorLinkGuard.uninstall);

    testWidgets('without the guard: a second home, or an unknown route (the bug)', (t) async {
      await t.pumpWidget(const MaterialApp(home: _Home()));
      await pushRoute(t, 'money://activity');
      expect(_Home.made, 2);
      await pushRoute(t, 'money://txn/abc');
      expect(t.takeException(), isNotNull);
    });

    testWidgets('the app drops it: one home, no error', (t) async {
      await t.pumpWidget(const MoneyApp(home: _Home()));
      expect(_Home.made, 1);
      for (final link in ['money://activity', 'money://review', 'money://txn/abc', 'money://add?dir=out']) {
        await pushRoute(t, link);
      }
      expect(t.takeException(), isNull);
      expect(_Home.made, 1);
      expect(find.text('home'), findsOneWidget);
    });
  });
}
