import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sprawl_run/l10n/l10n.dart';
import 'package:sprawl_run/models/achievement.dart';
import 'package:sprawl_run/models/profile.dart';
import 'package:sprawl_run/models/run_record.dart';
import 'package:sprawl_run/models/share_facts.dart';
import 'package:sprawl_run/models/share_style.dart';
import 'package:sprawl_run/screens/achievements_screen.dart';
import 'package:sprawl_run/screens/share_screen.dart';
import 'package:sprawl_run/state/app_state.dart';
import 'package:sprawl_run/widgets/panels.dart';
import 'package:sprawl_run/widgets/route_trace.dart';
import 'package:sprawl_run/widgets/share_card.dart';

import '../tool/screenshots/showcase.dart';
import 'support/fakes.dart';

/// What a shared image says and leaves out, and that what the runner sees in
/// the preview is what gets sent.
void main() {
  final at = DateTime(2026, 9, 27, 7);

  /// [record] with a mission's name, which the shared fake leaves out.
  RunRecord named(RunRecord record) => RunRecord.fromJson(record.toJson()..['missionCodename'] = 'DEAD DROP');

  group('what a run says', () {
    test('a completed operation goes by its name', () {
      final facts = ShareFacts.run(
        named(run(at: at, meters: 8200, seconds: 2592, missionId: 'sp01', chasesTotal: 2, chasesEvaded: 1)),
        UnitSystem.metric,
      );
      expect(facts.heading, l10n.shareOperationComplete);
      expect(facts.title, 'DEAD DROP');
      expect((facts.main!.value, facts.main!.unit), ('8.20', 'km'));
      expect([for (final f in facts.figures) f.value], ['43:12', '5:16', '1/2']);
      expect(facts.date, '27 SEP 2026');
    });

    test('one that fell short is a logged run, with nothing about failing', () {
      final facts = ShareFacts.run(
        named(run(at: at, meters: 3000, seconds: 1000, missionId: 'sp01', outcome: RunOutcome.failed)),
        UnitSystem.metric,
      );
      expect(facts.heading, l10n.runLogged);
      expect(facts.title, isNull);
      expect(facts.stamp, isNull);
      expect(facts.main!.value, '3.00');
    });

    test('a walk is a walk, and pursuits only show where there were any', () {
      final walk = RunRecord.fromJson(run(at: at, meters: 2000, seconds: 1500).toJson()..['activity'] = 'walk');
      final facts = ShareFacts.run(walk, UnitSystem.metric);
      expect(facts.heading, l10n.walkLogged);
      expect([for (final f in facts.figures) f.label], [l10n.goalTime, l10n.sharePace]);
    });

    test('a run without a distance leads with its time and claims no pace', () {
      final facts = ShareFacts.run(run(at: at, meters: 0, seconds: 1500), UnitSystem.metric);
      expect(facts.main!.value, '25:00');
      expect(facts.figures, isEmpty);
    });

    test('miles for a runner who uses them', () {
      final facts = ShareFacts.run(run(at: at, meters: 8046.72, seconds: 2400), UnitSystem.imperial);
      expect((facts.main!.value, facts.main!.unit), ('5.00', 'mi'));
    });
  });

  test('an achievement leads with its number, unless it is a feat done once', () {
    AchievementDef def(bool Function(AchievementDef) test) => kAchievements.firstWhere(test);
    expect(ShareFacts.achievement(def((a) => a.id == 'dist_100k')).main!.value, '100 KM');
    expect(ShareFacts.achievement(def((a) => a.target <= 1)).main, isNull);
  });

  group('the file name', () {
    final shared = DateTime(2026, 9, 27, 8, 5, 9);
    String of(RunRecord record) => ShareFacts.run(record, UnitSystem.metric).fileName(shared);

    test('says what was shared and when, to the second', () {
      expect(of(named(run(at: at, missionId: 'sp01'))), 'sprawlrun-2026-09-27-080509-run-dead-drop.png');
      expect(of(run(at: at)), 'sprawlrun-2026-09-27-080509-run.png');
      final walk = RunRecord.fromJson(run(at: at).toJson()..['activity'] = 'walk');
      expect(of(walk), 'sprawlrun-2026-09-27-080509-walk.png');
    });

    test('does not name an operation the image leaves out', () {
      final failed = named(run(at: at, missionId: 'sp01', outcome: RunOutcome.failed));
      expect(of(failed), 'sprawlrun-2026-09-27-080509-run.png');
    });

    test('tells every achievement apart, in English whatever the language', () {
      List<String> all() => [for (final a in kAchievements) ShareFacts.achievement(a).fileName(shared)];
      final english = all();
      expect(english.toSet(), hasLength(kAchievements.length));
      addTearDown(() => useLocale(const Locale('en')));
      useLocale(const Locale('es'));
      expect(all(), english);
    });
  });

  group('the profile', () {
    test('keeps the look and the callsign choice, and knows neither in an older file', () {
      final kept = Profile.fromJson(
        const Profile(shareStyle: ShareStyle.poster, shareCallsign: false).toJson(),
      );
      expect((kept.shareStyle, kept.shareCallsign), (ShareStyle.poster, false));

      final old = Profile.fromJson(const {});
      expect((old.shareStyle, old.shareCallsign), (ShareStyle.terminal, true));
      expect(ShareStyle.parse('hologram'), ShareStyle.terminal);
    });

    test('has no callsign to show until one is chosen', () {
      expect(const Profile().chosenCallsign, isNull);
      expect(const Profile(callsign: ' MOLLY ').chosenCallsign, 'MOLLY');
    });
  });

  group('the preview', () {
    setUpAll(loadFonts);
    final trace = sampleRoute(seconds: 900, meters: 3100, fastFrom: 428, fastTo: 518);
    final record = named(run(at: at, meters: 8200, seconds: 2592, missionId: 'sp01'));

    Future<AppState> open(WidgetTester tester, Widget screen, {Profile Function(Profile)? change}) async {
      final state = await seedShowcase(tester, logicalSize: const Size(393, 1400));
      if (change != null) await tester.runAsync(() => state.updateProfile(change(state.profile)));
      await pumpShowcase(tester, screen, state);
      return state;
    }

    /// Lets the capture or a save, both real asynchronous work, land.
    Future<void> settle(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect(done(), isTrue);
    }

    ShareCard card(WidgetTester tester) => tester.widget<ShareCard>(find.byType(ShareCard));
    Finder onCard(Finder what) => find.descendant(of: find.byType(ShareCard), matching: what);
    Finder switchFor(String label) =>
        find.descendant(of: find.ancestor(of: find.text(label), matching: find.byType(Row)).first, matching: find.byType(Switch));

    testWidgets('leaves the route out until it is asked for', (tester) async {
      await open(tester, ShareScreen.run(record, trace: trace));
      expect(onCard(find.byType(RouteTrace)), findsNothing);
      await tester.tap(switchFor(l10n.shareShowRoute));
      await tester.pump();
      expect(onCard(find.byType(RouteTrace)), findsOneWidget);

      // The next image starts without it again.
      await tester.pumpWidget(const SizedBox());
      await open(tester, ShareScreen.run(record, trace: trace));
      expect(onCard(find.byType(RouteTrace)), findsNothing);
    });

    testWidgets('offers no route where none was recorded', (tester) async {
      await open(tester, ShareScreen.run(record));
      expect(find.text(l10n.shareShowRoute), findsNothing);
    });

    testWidgets('names the runner, unless they switch it off', (tester) async {
      final state = await open(tester, ShareScreen.run(record));
      expect(onCard(find.text('MOLLY')), findsOneWidget);
      await tester.tap(switchFor(l10n.shareShowCallsign));
      await settle(tester, () => card(tester).callsign == null);
      expect(state.profile.shareCallsign, isFalse, reason: 'remembered for the next image');
      expect(onCard(find.text('MOLLY')), findsNothing);
    });

    testWidgets('does not call a runner without a callsign RUNNER', (tester) async {
      await open(tester, ShareScreen.run(record), change: (p) => p.copyWith(callsign: 'RUNNER'));
      expect(onCard(find.text('RUNNER')), findsNothing);
      expect(find.text(l10n.shareShowCallsign), findsNothing);
    });

    testWidgets('sends the card at 1080 by 1350, in every style', (tester) async {
      final sent = <Uint8List>[];
      final names = <String>[];
      await open(tester, ShareScreen.run(record, trace: trace, share: (png, name) async {
        sent.add(png);
        names.add(name);
      }));
      for (final style in ShareStyle.values) {
        await tester.tap(find.text(style.label));
        await settle(tester, () => card(tester).style == style);
        final button = find.widgetWithText(CyberButton, l10n.shareAction.toUpperCase());
        await tester.tap(button);
        final count = style.index + 1;
        await settle(tester, () => sent.length == count);
        await settle(tester, () => tester.widget<CyberButton>(button).onPressed != null);
        final image = await tester.runAsync(() async => (await (await ui.instantiateImageCodec(sent.last)).getNextFrame()).image);
        expect((image!.width, image.height), (1080, 1350));
        image.dispose();
      }
      expect(names, everyElement(matches(r'^sprawlrun-\d{4}-\d\d-\d\d-\d{6}-run-dead-drop\.png$')));
    });

    testWidgets('says so when the image cannot be shared', (tester) async {
      await open(tester, ShareScreen.run(record, share: (_, _) async => throw StateError('no room')));
      await tester.tap(find.widgetWithText(CyberButton, l10n.shareAction.toUpperCase()));
      await settle(tester, () => find.text(l10n.shareImageFailed).evaluate().isNotEmpty);
    });
  });

  testWidgets('only an earned achievement can be shared, and opens as itself', (tester) async {
    final state = await seedShowcase(tester, logicalSize: const Size(393, 14000));
    await pumpShowcase(tester, const Scaffold(body: AchievementsScreen()), state);
    final earned = state.achievementWall.where((v) => v.earned).toList();
    final buttons = find.byTooltip(l10n.shareAsImage);
    expect(earned, isNotEmpty);
    expect(buttons, findsNWidgets(earned.length));

    await tester.tap(buttons.first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final shown = tester.widget<ShareScreen>(find.byType(ShareScreen));
    expect(shown.achievement, isA<AchievementDef>().having((a) => a.id, 'id', earned.first.def.id));
    expect(shown.earnedAt, earned.first.earnedAt);
  });
}
