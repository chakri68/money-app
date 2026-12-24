// The intro slides before setup and the local model's sheet and card
// (tester feedback 2026-12-22). Nothing here is real data.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/model_nudge.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/share.dart' show ShareUnavailable;
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/setup/first_run_page.dart';
import 'package:money_app/features/setup/intro_carousel.dart';
import 'package:money_app/features/setup/model_nudge_sheet.dart';
import 'package:money_app/main_preview.dart';
import 'package:money_app/preview/sample_setup.dart';

/// A model source with a switch for each answer.
class _Model implements LocalModel {
  _Model({this.state_ = ModelState.missing});
  ModelState state_;
  var opened = 0;
  var browser = true;
  String? file = 'chosen.litertlm';

  @override
  Future<ModelState> state() async => state_;

  @override
  Future<void> openDownload() async {
    if (!browser) throw const ShareUnavailable();
    opened++;
  }

  @override
  Future<String?> importModel() async {
    if (file != null) state_ = ModelState.installed;
    return file;
  }
}

void main() {
  testWidgets('an app set up before the intro shows it once, with Done; then never again', (t) async {
    final prefs = Prefs(MemoryKeyValueStore());
    Future<void> open() async {
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Builder(
            builder: (context) => TextButton(onPressed: () => showIntroOnce(context, prefs), child: const Text('app')),
          ),
        ),
      );
      await t.tap(find.text('app'));
      await t.pumpAndSettle();
    }

    await open();
    expect(find.byType(IntroCarousel), findsOneWidget);
    expect(await prefs.read(Prefs.introSeen), isTrue, reason: 'seen when it opens');
    for (var i = 0; i < 3; i++) {
      await t.tap(find.text('Next'));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(find.byType(IntroCarousel), findsNothing);
    await open();
    expect(find.byType(IntroCarousel), findsNothing);
  });

  void phone(WidgetTester t, {double width = 412}) {
    t.view.physicalSize = Size(width * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  group('intro', () {
    Future<Prefs> firstRun(WidgetTester t, {Prefs? prefs, bool reduce = false, double text = 1}) async {
      final p = prefs ?? Prefs(MemoryKeyValueStore());
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(412, 915),
              disableAnimations: reduce,
              textScaler: TextScaler.linear(text),
            ),
            child: FirstRunPage(actions: SampleSetup(pause: Duration.zero), prefs: p, onDone: () {}),
          ),
        ),
      );
      await t.pumpAndSettle();
      return p;
    }

    testWidgets('four slides, Next then Get started, then setup; shown once', (t) async {
      phone(t);
      final prefs = await firstRun(t);
      expect(find.byType(IntroCarousel), findsOneWidget);
      for (final title in [
        'Your spending, from your bank SMS',
        'Everything stays on your phone',
        'Split bills and track trips',
      ]) {
        expect(find.text(title), findsOneWidget);
        expect(find.text('Skip'), findsOneWidget, reason: 'Skip on every slide');
        await t.tap(find.text('Next'));
        await t.pumpAndSettle();
      }
      expect(find.text('An optional AI model'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      await t.tap(find.text('Get started'));
      await t.pumpAndSettle();
      // Setup's first step, with its SMS disclosure, right before the prompt.
      expect(find.byType(IntroCarousel), findsNothing);
      expect(find.text('Read your bank messages'), findsOneWidget);
      expect(find.text('Allow SMS access'), findsOneWidget);
      expect(await prefs.read(Prefs.introSeen), isTrue);

      // Next time: straight to setup.
      await t.pumpWidget(const SizedBox());
      await firstRun(t, prefs: prefs);
      expect(find.byType(IntroCarousel), findsNothing);
      expect(find.text('Read your bank messages'), findsOneWidget);
    });

    testWidgets('Skip from any slide; swipe and back move between slides', (t) async {
      phone(t);
      final prefs = await firstRun(t);
      await t.drag(find.byType(PageView), const Offset(-300, 0));
      await t.pumpAndSettle();
      expect(find.text('Everything stays on your phone'), findsOneWidget);
      // The system back goes a slide back, not out.
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Your spending, from your bank SMS'), findsOneWidget);
      await t.tap(find.text('Next'));
      await t.pumpAndSettle();
      await t.tap(find.text('Skip'));
      await t.pumpAndSettle();
      expect(find.text('Read your bank messages'), findsOneWidget);
      expect(await prefs.read(Prefs.introSeen), isTrue);
    });

    testWidgets('reduced motion: Next jumps; large text at 360 px fits', (t) async {
      phone(t, width: 360);
      await firstRun(t, reduce: true, text: 2);
      await t.tap(find.text('Next'));
      await t.pump();
      expect(find.text('Everything stays on your phone'), findsOneWidget, reason: 'no animation to wait for');
      expect(t.takeException(), isNull);
      await t.tap(find.text('Next'));
      await t.pump();
      await t.tap(find.text('Next'));
      await t.pump();
      expect(find.text('Get started'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('no prefs (tests, as before): no intro', (t) async {
      phone(t);
      await t.pumpWidget(
        MaterialApp(home: FirstRunPage(actions: SampleSetup(pause: Duration.zero), onDone: () {})),
      );
      await t.pumpAndSettle();
      expect(find.byType(IntroCarousel), findsNothing);
      expect(find.text('Read your bank messages'), findsOneWidget);
    });
  });

  group('model nudge', () {
    test('the sheet once after setup, only when a model could be used and is missing', () async {
      final prefs = Prefs(MemoryKeyValueStore());
      final model = _Model();
      final nudge = ModelNudge(prefs: prefs, model: model);
      expect(await nudge.takeAfterSetup(), isTrue);
      expect(await nudge.takeAfterSetup(), isFalse, reason: 'once');
      expect(nudge.showCard, isTrue);

      final installed = ModelNudge(prefs: Prefs(MemoryKeyValueStore()), model: _Model(state_: ModelState.installed));
      expect(await installed.takeAfterSetup(), isFalse);
      expect(installed.showCard, isFalse);

      final core = ModelNudge(prefs: Prefs(MemoryKeyValueStore()), model: _Model(state_: ModelState.unavailable));
      expect(await core.takeAfterSetup(), isFalse);
      expect(core.showCard, isFalse);
    });

    test('closing the card is saved; importing hides it', () async {
      final prefs = Prefs(MemoryKeyValueStore());
      final nudge = ModelNudge(prefs: prefs, model: _Model());
      await nudge.refresh();
      expect(nudge.showCard, isTrue);
      await nudge.closeCard();
      expect(nudge.showCard, isFalse);
      final again = ModelNudge(prefs: prefs, model: _Model());
      await again.refresh();
      expect(again.showCard, isFalse);

      final other = ModelNudge(prefs: Prefs(MemoryKeyValueStore()), model: _Model());
      await other.refresh();
      expect(await other.importModel(), 'chosen.litertlm');
      expect(other.showCard, isFalse);
      expect(other.state, ModelState.installed);
    });

    Future<ModelNudge> sheet(WidgetTester t, _Model model, {Brightness b = Brightness.dark}) async {
      final nudge = ModelNudge(prefs: Prefs(MemoryKeyValueStore()), model: model);
      await nudge.refresh();
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(b),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModelNudgeSheet(context, nudge: nudge),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      return nudge;
    }

    testWidgets('the sheet: what it does, Download opens the browser, Not now closes', (t) async {
      phone(t);
      final model = _Model();
      await sheet(t, model);
      expect(find.text('Add the AI model?'), findsOneWidget);
      expect(find.textContaining('about 2.5 GB. Use Wi-Fi'), findsOneWidget);
      expect(find.textContaining('Runs on this phone, offline'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('model-download')));
      await t.pumpAndSettle();
      expect(model.opened, 1);
      expect(find.text('Add the AI model?'), findsOneWidget, reason: 'stays open to import after');

      // No browser: said.
      model.browser = false;
      await t.tap(find.byKey(const ValueKey('model-download')));
      await t.pumpAndSettle();
      expect(find.text('No browser to open huggingface.co'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('model-not-now')));
      await t.pumpAndSettle();
      expect(find.text('Add the AI model?'), findsNothing);
    });

    testWidgets('the sheet: Import runs the import and closes; no file keeps it open', (t) async {
      phone(t);
      final model = _Model()..file = null;
      await sheet(t, model, b: Brightness.light);
      await t.tap(find.byKey(const ValueKey('model-import')));
      await t.pumpAndSettle();
      expect(find.text('No file chosen.'), findsOneWidget);
      expect(find.text('Add the AI model?'), findsOneWidget);
      model.file = 'chosen.litertlm';
      await t.tap(find.byKey(const ValueKey('model-import')));
      await t.pumpAndSettle();
      expect(find.text('Add the AI model?'), findsNothing);
      expect(find.textContaining('Model added.'), findsOneWidget);
    });

    testWidgets('the card: both actions, close hides it for good; nothing once installed', (t) async {
      phone(t, width: 360);
      final model = _Model();
      final prefs = Prefs(MemoryKeyValueStore());
      final nudge = ModelNudge(prefs: prefs, model: model);
      await nudge.refresh();
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(size: Size(360, 915), textScaler: TextScaler.linear(2)),
              child: ListView(children: [ModelNudgeCard(nudge: nudge)]),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: 'fits at large text, 360 px');
      expect(find.byKey(const ValueKey('model-nudge-card')), findsOneWidget);
      expect(t.getSize(find.byKey(const ValueKey('model-card-close'))).height, greaterThanOrEqualTo(48));
      await t.tap(find.byKey(const ValueKey('model-card-download')));
      await t.pumpAndSettle();
      expect(model.opened, 1);
      await t.tap(find.byKey(const ValueKey('model-card-close')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('model-nudge-card')), findsNothing);
      expect(await prefs.read(Prefs.modelCardClosed), isTrue);

      // Another install: Import hides it.
      final other = ModelNudge(prefs: Prefs(MemoryKeyValueStore()), model: _Model());
      await other.refresh();
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: ListView(children: [ModelNudgeCard(nudge: other)])),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('model-card-import')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('model-nudge-card')), findsNothing);
    });

    testWidgets('the preview: slides, setup with no model, then the sheet once', (t) async {
      phone(t);
      await t.pumpWidget(const PreviewApp(firstRun: true));
      await t.pumpAndSettle();
      expect(find.byType(IntroCarousel), findsOneWidget);
      await t.tap(find.text('Skip'));
      await t.pumpAndSettle();
      for (final step in ['Allow SMS access', 'Continue', 'Import', 'Continue', 'Skip']) {
        await t.tap(find.text(step));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('Start'));
      await t.pumpAndSettle();
      expect(find.text('Spent this month'), findsOneWidget);
      expect(find.text('Add the AI model?'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('model-not-now')));
      await t.pumpAndSettle();
      // The card stays until a model is installed or it is closed.
      expect(find.byKey(const ValueKey('model-nudge-card')), findsOneWidget);
    });
  });
}
