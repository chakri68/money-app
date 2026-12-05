import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/controls.dart';
import 'package:money_app/app/surfaces.dart';
import 'package:money_app/app/theme.dart';

/// The shared surfaces and controls (UI-3a) in both themes: their fills on a
/// page and on a sheet, their states and their sizes.
void main() {
  Future<void> pump(
    WidgetTester t,
    Widget child, {
    Brightness b = Brightness.light,
    bool sheet = false,
    double text = 1,
  }) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    Widget body = Padding(padding: const EdgeInsets.all(Space.lg), child: child);
    if (sheet) {
      body = Align(
        alignment: Alignment.bottomCenter,
        child: SheetFrame(child: body),
      );
    }
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(b),
        home: MediaQuery(
          data: MediaQueryData(size: const Size(412, 915), textScaler: TextScaler.linear(text)),
          child: Scaffold(body: body),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final b in Brightness.values) {
    final c = b == Brightness.dark ? AppColors.dark : AppColors.light;

    group('${b.name}:', () {
      testWidgets('a card has no border; on a sheet it is raised, not card on card', (t) async {
        await pump(
          t,
          const Surface(key: ValueKey('page'), child: Text('x')),
          b: b,
        );
        Material fill(String key) =>
            t.widget<Material>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Material)).first);
        expect(fill('page').color, c.card);
        expect((fill('page').shape! as RoundedRectangleBorder).side, BorderSide.none);

        await pump(
          t,
          const Surface(key: ValueKey('sheet'), child: Text('x')),
          b: b,
          sheet: true,
        );
        expect(fill('sheet').color, c.raised);
        expect((fill('sheet').shape! as RoundedRectangleBorder).side, BorderSide.none);
      });

      testWidgets('primary: accent pill at least 48 tall; disabled is raised with faint text', (t) async {
        await pump(
          t,
          Column(
            children: [
              FilledButton(key: const ValueKey('on'), onPressed: () {}, child: const Text('Save')),
              const FilledButton(key: ValueKey('off'), onPressed: null, child: Text('Save')),
            ],
          ),
          b: b,
        );
        Material fill(String key) =>
            t.widget<Material>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Material)));
        expect(fill('on').color, c.accent);
        expect(fill('on').shape, isA<StadiumBorder>());
        expect(fill('off').color, c.raised);
        expect(t.getSize(find.byKey(const ValueKey('on'))).height, greaterThanOrEqualTo(Sizes.target));
        final ink = t.widget<RichText>(
          find.descendant(of: find.byKey(const ValueKey('off')), matching: find.byType(RichText)),
        );
        expect(ink.text.style?.color, c.faint);
      });

      testWidgets('tonal: raised fill, text colour, at least 48 tall, full width when expanded', (t) async {
        var taps = 0;
        await pump(
          t,
          Column(
            children: [
              TonalButton(
                key: const ValueKey('tonal'),
                label: 'Edit',
                icon: Icons.edit_outlined,
                onPressed: () => taps++,
              ),
              const TonalButton(key: ValueKey('wide'), label: 'Not paid yet', expand: true),
            ],
          ),
          b: b,
          sheet: true,
        );
        final m = t.widget<Material>(
          find.descendant(of: find.byKey(const ValueKey('tonal')), matching: find.byType(Material)),
        );
        expect(m.color, c.raised);
        expect(t.getSize(find.byKey(const ValueKey('tonal'))).height, greaterThanOrEqualTo(Sizes.target));
        expect(t.getSize(find.byKey(const ValueKey('wide'))).width, 412 - 2 * Space.lg);
        await t.tap(find.text('Edit'));
        expect(taps, 1);
        expect(t.widget<FilledButton>(find.byType(FilledButton).last).onPressed, isNull, reason: 'disabled');
      });

      testWidgets('segmented: the selected segment is an accent pill; taps change it; read as selected', (t) async {
        var chosen = 'Spent';
        await pump(
          t,
          StatefulBuilder(
            builder: (context, set) => SegmentedControl<String>(
              segments: const [('Spent', 'Spent'), ('Received', 'Received')],
              selected: chosen,
              onChanged: (v) => set(() => chosen = v),
            ),
          ),
          b: b,
          sheet: true,
        );
        Color? fill(String label) =>
            t.widget<Material>(find.ancestor(of: find.text(label), matching: find.byType(Material)).first).color;
        Color? ink(String label) => t
            .widget<RichText>(find.descendant(of: find.text(label), matching: find.byType(RichText)))
            .text
            .style
            ?.color;
        expect(fill('Spent'), c.accent);
        expect(ink('Spent'), c.onAccent);
        expect(fill('Received'), Colors.transparent);
        expect(ink('Received'), c.text);
        // The track takes the sheet's raised fill.
        final track = t.widget<Material>(
          find.descendant(of: find.byType(SegmentedControl<String>), matching: find.byType(Material)).first,
        );
        expect(track.color, c.raised);
        expect(t.getSize(find.byType(SegmentedControl<String>)).height, greaterThanOrEqualTo(Sizes.target));
        expect(
          t.getSemantics(find.text('Spent')),
          matchesSemantics(
            isButton: true,
            isSelected: true,
            isInMutuallyExclusiveGroup: true,
            label: 'Spent',
            hasSelectedState: true,
          ),
        );

        await t.tap(find.text('Received'));
        await t.pumpAndSettle();
        expect(chosen, 'Received');
        expect(fill('Received'), c.accent);
        expect(fill('Spent'), Colors.transparent);
      });

      testWidgets('text fields: filled, radius 16, no outline; an accent ring on focus; raised on a sheet', (t) async {
        await pump(t, const TextField(key: ValueKey('field')), b: b);
        InputDecorator decorator() => t.widget<InputDecorator>(find.byType(InputDecorator));
        final theme = Theme.of(t.element(find.byType(TextField)));
        expect(theme.inputDecorationTheme.fillColor, c.card);
        final enabled = theme.inputDecorationTheme.enabledBorder! as OutlineInputBorder;
        expect(enabled.borderSide, BorderSide.none);
        expect(enabled.borderRadius, BorderRadius.circular(Radii.tile));
        final focused = theme.inputDecorationTheme.focusedBorder! as OutlineInputBorder;
        expect(focused.borderSide.color, c.accent);
        await t.tap(find.byType(TextField));
        await t.pump();
        expect(decorator().isFocused, isTrue);

        await pump(t, const TextField(key: ValueKey('field')), b: b, sheet: true);
        expect(Theme.of(t.element(find.byType(TextField))).inputDecorationTheme.fillColor, c.raised);
      });

      testWidgets('chips: no outline unselected, an accent fill selected', (t) async {
        await pump(
          t,
          Row(
            children: [
              ChoiceChip(label: const Text('All'), selected: true, onSelected: (_) {}),
              ChoiceChip(label: const Text('Spent'), selected: false, onSelected: (_) {}),
            ],
          ),
          b: b,
        );
        final theme = Theme.of(t.element(find.text('All'))).chipTheme;
        expect(theme.side, isA<WidgetStateBorderSide>());
        final side = theme.side! as WidgetStateBorderSide;
        expect(side.resolve({}), BorderSide.none);
        expect(side.resolve({WidgetState.selected})?.color, c.accent);
        expect(theme.selectedColor, c.accent);
        expect(theme.backgroundColor, c.card);
      });
    });
  }

  testWidgets('the sheet header: Manrope title, a round close of 48 px that closes the sheet', (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAppSheet<void>(
                context,
                builder: (_) => const SheetFrame(
                  child: Padding(
                    padding: EdgeInsets.all(Space.xl),
                    child: SheetHeader(title: 'Category', subtitle: Text('For this payment.')),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.byType(SheetHandle), findsOneWidget);
    final title = t.widget<Text>(find.text('Category'));
    expect(title.style?.fontFamily, AppFonts.display);
    final close = find.byKey(const ValueKey('sheet-close'));
    expect(t.getSize(close).height, greaterThanOrEqualTo(Sizes.target));
    expect(find.byTooltip('Close'), findsOneWidget);
    await t.tap(close);
    await t.pumpAndSettle();
    expect(find.text('Category'), findsNothing);
  });

  /// Opens a sheet (with [reduced] motion or not) and pumps one 16 ms
  /// frame; returns how far its route's slide got, and what privacy mode
  /// its content saw.
  Future<(double, String)> openSheet(WidgetTester t, {required bool reduced}) async {
    final privacy = ValueNotifier(true);
    addTearDown(privacy.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: child!,
        ),
        home: Builder(
          builder: (context) => PrivacyMode(
            notifier: privacy,
            child: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showAppSheet<void>(
                    context,
                    builder: (context) => SheetFrame(
                      child: Text(key: const ValueKey('inside'), 'hidden: ${PrivacyMode.of(context)?.value}'),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 16));
    final route = ModalRoute.of(t.element(find.byKey(const ValueKey('inside'))))!;
    final shown = t.widget<Text>(find.byKey(const ValueKey('inside'))).data!;
    final progress = route.animation!.value;
    await t.pumpAndSettle();
    return (progress, shown);
  }

  testWidgets('a sheet opens at once with reduced motion, slides otherwise; privacy mode is carried over', (t) async {
    final (still, hidden) = await openSheet(t, reduced: true);
    expect(still, 1.0, reason: 'fully open after one frame: no slide with reduced motion');
    expect(hidden, 'hidden: true');
  });

  testWidgets('without reduced motion the sheet is still sliding after one frame', (t) async {
    final (moving, _) = await openSheet(t, reduced: false);
    expect(moving, lessThan(1.0), reason: 'mid-slide (Motion.emphasis)');
  });

  testWidgets('controls inside a card on the page fill raised; inside a raised group, card', (t) async {
    await pump(
      t,
      Surface(
        child: Column(
          children: [
            ChoiceChip(key: const ValueKey('chip'), label: const Text('3 months'), selected: false, onSelected: (_) {}),
            const TextField(key: ValueKey('field')),
            const TonalButton(key: ValueKey('tonal'), label: 'Retry'),
            const FilledButton(key: ValueKey('off'), onPressed: null, child: Text('Save')),
            const Surface(
              level: SurfaceLevel.raised,
              child: TonalButton(key: ValueKey('inner'), label: 'Undo'),
            ),
          ],
        ),
      ),
    );
    const c = AppColors.light;
    final inCard = Theme.of(t.element(find.byKey(const ValueKey('chip'))));
    expect(inCard.chipTheme.backgroundColor, c.raised);
    expect(Theme.of(t.element(find.byKey(const ValueKey('field')))).inputDecorationTheme.fillColor, c.raised);
    Color? fill(String key) =>
        t.widget<Material>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Material))).color;
    expect(fill('tonal'), c.raised);
    expect(fill('off'), c.raised, reason: 'a disabled primary keeps its pill');
    expect(fill('inner'), c.card, reason: 'in a raised group the tonal pill is the card colour');
  });

  testWidgets('the sheet stays clear of the keyboard, and its content sees no inset of its own', (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    t.view.viewInsets = const FakeViewPadding(bottom: 600);
    addTearDown(t.view.reset);
    addTearDown(t.view.resetViewInsets);
    late double inner;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          resizeToAvoidBottomInset: false,
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SheetFrame(
              child: Builder(
                builder: (context) {
                  inner = MediaQuery.viewInsetsOf(context).bottom;
                  return const SizedBox(key: ValueKey('content'), height: 40, width: 100);
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(inner, 0);
    expect(t.getRect(find.byKey(const ValueKey('content'))).bottom, lessThanOrEqualTo(915 - 300));
  });

  testWidgets('a detail row: chevron when tappable; label over value at large text; 48 px at least', (t) async {
    await pump(
      t,
      DetailRow(
        key: const ValueKey('row'),
        icon: Icons.category_outlined,
        label: 'Category',
        value: 'Food',
        onTap: () {},
      ),
    );
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(t.getSize(find.byKey(const ValueKey('row'))).height, greaterThanOrEqualTo(Sizes.target));
    final beside = t.getTopLeft(find.text('Food')).dy - t.getTopLeft(find.text('Category')).dy;
    expect(beside.abs(), lessThan(2), reason: 'beside each other at normal size');

    await pump(t, const DetailRow(icon: Icons.category_outlined, label: 'Category', value: 'Food'), text: 2);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    expect(t.getTopLeft(find.text('Food')).dy, greaterThan(t.getBottomLeft(find.text('Category')).dy - 1));
    expect(t.takeException(), isNull);
  });

  testWidgets('a list row is at least 48 px and read as selected when it is the current choice', (t) async {
    await pump(t, ListRow(key: const ValueKey('row'), title: 'Nov 2026', selected: true, onTap: () {}));
    expect(t.getSize(find.byKey(const ValueKey('row'))).height, greaterThanOrEqualTo(Sizes.target));
    expect(
      t.getSemantics(find.byKey(const ValueKey('row'))),
      matchesSemantics(
        isSelected: true,
        hasSelectedState: true,
        isButton: true,
        hasTapAction: true,
        label: 'Nov 2026',
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
  });

  testWidgets('segmented: a tap at the very top edge of a segment selects it (a 48 px target)', (t) async {
    var chosen = 'Spent';
    await pump(
      t,
      StatefulBuilder(
        builder: (context, set) => SegmentedControl<String>(
          segments: const [('Spent', 'Spent'), ('Received', 'Received')],
          selected: chosen,
          onChanged: (v) => set(() => chosen = v),
        ),
      ),
      sheet: true,
    );
    final control = t.getRect(find.byType(SegmentedControl<String>));
    final received = t.getRect(find.text('Received'));
    await t.tapAt(Offset(received.center.dx, control.top + 1));
    await t.pumpAndSettle();
    expect(chosen, 'Received');
  });

  testWidgets('segmented: in a bounded parent it keeps its own height', (t) async {
    await pump(
      t,
      SizedBox(
        height: 600,
        child: Center(
          child: SegmentedControl<int>(
            segments: const [(0, 'Equally'), (1, 'Amounts')],
            selected: 0,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    final h = t.getSize(find.byType(SegmentedControl<int>)).height;
    expect(h, greaterThanOrEqualTo(Sizes.target));
    expect(h, lessThan(Sizes.target + Space.lg));
  });
}
