// UI-3b: Spaces covers, avatars, the first-run brand moment and the Settings
// frame. Sample data only (preview sources); no real names or amounts.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/routes.dart';
import 'package:money_app/preview/sample_settings.dart';
import 'package:money_app/app/controls.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/money_view.dart';
import 'package:money_app/app/settings_frame.dart';
import 'package:money_app/app/surfaces.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/setup/first_run_page.dart';
import 'package:money_app/features/splits/group_page.dart';
import 'package:money_app/features/splits/splits_page.dart';
import 'package:money_app/preview/sample_setup.dart';
import 'package:money_app/preview/sample_source.dart';

void phone(WidgetTester t, {double height = 1400}) {
  t.view.physicalSize = Size(412 * 3, height * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

Color badgeHue(WidgetTester t, int id) => t.widget<CoverBadge>(find.byKey(ValueKey('group-cover-$id'))).hue;

void main() {
  group('a space\'s cover colour', () {
    test('is the same for an id every time, in both themes, and neighbouring ids differ', () {
      for (final b in Brightness.values) {
        final hues = b == Brightness.dark ? CategoryColors.coversDark : CategoryColors.covers;
        for (var id = 0; id < 40; id++) {
          expect(CategoryColors.cover(id, b), CategoryColors.cover(id, b));
          expect(hues, contains(CategoryColors.cover(id, b)));
          expect(CategoryColors.cover(id, b), isNot(CategoryColors.cover(id + 1, b)), reason: 'ids $id and ${id + 1}');
        }
        // Every hue in use; the same id across a full cycle comes back.
        expect({for (var id = 0; id < hues.length; id++) CategoryColors.cover(id, b)}, hues.toSet());
        expect(CategoryColors.cover(3, b), CategoryColors.cover(3 + hues.length, b));
      }
    });

    test('is never income (positive) or a grey', () {
      for (final b in Brightness.values) {
        for (var id = 0; id < 7; id++) {
          final hue = CategoryColors.cover(id, b);
          expect(hue, isNot(anyOf(CategoryColors.income, CategoryColors.incomeDark)));
          expect(hue, isNot(anyOf(CategoryColors.other, CategoryColors.otherDark)));
        }
      }
    });

    for (final b in Brightness.values) {
      testWidgets('${b.name}: the card\'s badge and the group page\'s cover use the id\'s hue, across rebuilds', (
        t,
      ) async {
        phone(t);
        final source = SampleMoneySource();
        final money = MoneyModel(source);
        await money.refresh();
        final g = money.snapshot!.groups.first;
        final expected = CategoryColors.cover(g.id, b);

        Future<void> showSpaces() async {
          await t.pumpWidget(
            MaterialApp(
              theme: buildTheme(b),
              home: Scaffold(
                body: SplitsPage(people: money.snapshot!.people, groups: money.snapshot!.groups),
              ),
            ),
          );
          await t.pumpAndSettle();
        }

        await showSpaces();
        expect(badgeHue(t, g.id), expected);
        // Rebuilt from the same snapshot: the same hue (nothing random).
        await t.pumpWidget(const SizedBox());
        await showSpaces();
        expect(badgeHue(t, g.id), expected);

        await t.pumpWidget(
          MaterialApp(
            theme: buildTheme(b),
            home: GroupPage(money: money, groups: source.groups, groupId: g.id),
          ),
        );
        await t.pumpAndSettle();
        final c = b == Brightness.dark ? AppColors.dark : AppColors.light;
        final header = t.widget<Material>(find.byKey(const ValueKey('group-header')));
        expect(header.color, c.coverFill(expected));
        // The name on the cover, in the page title's style.
        final name = t.widget<Text>(
          find.descendant(of: find.byKey(const ValueKey('group-header')), matching: find.text(g.name)),
        );
        expect(name.style?.fontFamily, AppFonts.display);
      });
    }
  });

  testWidgets('Spaces: a group card shows its members\' avatars and says "you\'re owed" in positive', (t) async {
    phone(t);
    final money = MoneyModel(SampleMoneySource());
    await money.refresh();
    final g = money.snapshot!.groups.first;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: SplitsPage(people: money.snapshot!.people, groups: money.snapshot!.groups),
        ),
      ),
    );
    await t.pumpAndSettle();
    final card = find.byKey(ValueKey('group-card-${g.id}'));
    expect(find.descendant(of: card, matching: find.byType(AvatarStack)), findsOneWidget);
    expect(find.descendant(of: card, matching: find.byType(PersonAvatar)), findsNWidgets(1 + g.members.length));
    final owed = t.widget<Text>(find.descendant(of: card, matching: find.text("you're owed")));
    expect(owed.style?.color, AppColors.light.positive);
    // Section headings in Manrope.
    final heading = t.widget<Text>(find.text('Groups'));
    expect(heading.style?.fontFamily, AppFonts.display);
  });

  testWidgets('AvatarStack shows at most max discs, then "+N"', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: const Scaffold(body: AvatarStack(names: ['You', 'Asha', 'Ravi', 'Zoya', 'Neha', 'Kabir'], max: 4)),
      ),
    );
    expect(find.byType(PersonAvatar), findsNWidgets(4));
    expect(find.text('+2'), findsOneWidget);
    expect(find.bySemanticsLabel('You, Asha, Ravi, Zoya and 2 more'), findsOneWidget);
  });

  testWidgets('first run: the mark, the wordmark and the tagline, then what is read and that it stays here', (t) async {
    phone(t, height: 915);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: FirstRunPage(
          actions: SampleSetup(pause: Duration.zero),
          onDone: () {},
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(AppMark), findsOneWidget);
    expect(find.text('money.'), findsOneWidget);
    expect(find.text('Money, minus the noise.'), findsOneWidget);
    expect(find.text('Money records your payments from the SMS your banks, cards and wallets send. '
        'OTPs and messages from people are skipped and never saved.'), findsOneWidget);
    expect(find.text('It reads them on this phone only. Nothing is uploaded.'), findsOneWidget);
    // One full-width primary button for the step.
    final primary = find.widgetWithText(FilledButton, 'Allow SMS access');
    expect(t.getSize(primary).width, greaterThan(412 - 2 * 16 - 1));
    expect(t.getSize(primary).height, greaterThanOrEqualTo(48));
    // The tagline is the first step's only.
    await t.tap(find.text('Not now'));
    await t.pumpAndSettle();
    expect(find.text('Money, minus the noise.'), findsNothing);
    expect(find.byType(AppMark), findsOneWidget);
  });

  testWidgets('a pushed page\'s large title is Manrope; its top bar title shows once it scrolls away', (t) async {
    phone(t, height: 800);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: SettingsFrame(
          title: 'Budgets',
          children: [
            for (var i = 0; i < 30; i++) SettingsSection('Section $i', children: const [Text('Row')]),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    final title = find.widgetWithText(PageHeader, 'Budgets');
    expect(
      t.widget<Text>(find.descendant(of: title, matching: find.text('Budgets'))).style?.fontFamily,
      AppFonts.display,
    );
    double barOpacity() => t
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.descendant(of: find.byType(TopBar), matching: find.text('Budgets')),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(barOpacity(), 0);
    await t.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await t.pumpAndSettle();
    expect(barOpacity(), 1);
    // Section headings in Manrope 20.
    final heading = t.widget<Text>(find.text('Section 0', skipOffstage: false));
    expect(heading.style?.fontFamily, AppFonts.display);
    expect(heading.style?.fontSize, 20);
  });

  testWidgets('Spaces at 2× text: the net goes under the group\'s name and the amounts sit one over the other', (
    t,
  ) async {
    phone(t, height: 2400);
    final money = MoneyModel(SampleMoneySource());
    await money.refresh();
    final g = money.snapshot!.groups.first;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: SplitsPage(people: money.snapshot!.people, groups: money.snapshot!.groups),
        ),
      ),
    );
    await t.pumpAndSettle();
    final card = find.byKey(ValueKey('group-card-${g.id}'));
    final name = find.descendant(of: card, matching: find.text(g.name));
    final owed = find.descendant(of: card, matching: find.text("you're owed"));
    expect(t.getTopLeft(owed).dy, greaterThan(t.getBottomLeft(name).dy));
    expect(t.getTopLeft(find.text('You owe')).dy, greaterThan(t.getBottomLeft(find.text('Owed to you')).dy));
    expect(t.takeException(), isNull);
  });

  testWidgets('privacy mode masks the rupees in Spaces\' sentences ("to match", "paid back", "of")', (t) async {
    phone(t, height: 2400);
    final money = MoneyModel(SampleMoneySource());
    await money.refresh();
    final data = money.snapshot!;
    Future<void> showWith(bool hidden) async {
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: PrivacyMode(
            notifier: ValueNotifier(hidden),
            child: Scaffold(
              body: SplitsPage(people: data.people, groups: data.groups),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    // A part paid back shows on the person's sheet (their splits).
    final partPaid = data.people.firstWhere((p) => p.loosePayments.any((s) => s.partPaid)).name;
    Future<void> openPartPaid() async {
      await t.tap(find.byKey(ValueKey('person-row-$partPaid')));
      await t.pumpAndSettle();
    }

    await showWith(false);
    expect(find.textContaining(RegExp(r'₹[\d,]+ to match')), findsWidgets);
    await openPartPaid();
    expect(find.textContaining(RegExp(r'₹[\d,]+ of ₹[\d,]+ paid back')), findsWidgets);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    await showWith(true);
    expect(find.textContaining(RegExp(r'₹[\d,]+ to match')), findsNothing);
    expect(find.textContaining('₹••• to match'), findsWidgets);
    await openPartPaid();
    expect(find.textContaining('₹••• of ₹••• paid back'), findsWidgets);
  });

  testWidgets('money://settings/<section> lands the section\'s heading just under the top bar', (t) async {
    phone(t, height: 800);
    final kv = MemoryKeyValueStore();
    final prefs = Prefs(kv);
    final nudges = NudgeCenter(prefs: prefs, store: kv, notifier: MemoryNudgeNotifier(), interactive: true);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: SampleSettingsPage(prefs: prefs, nudges: nudges, section: SettingsRoute.notifications),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    final heading = find.descendant(of: find.byType(SectionHeading), matching: find.text('Notifications'));
    final top = t.getTopLeft(heading).dy;
    // Below the bar (no status bar in tests: the bar is 56 tall), and near it.
    expect(top, greaterThanOrEqualTo(kToolbarHeight));
    expect(top, lessThan(kToolbarHeight + 2 * Sizes.target));
  });
}
