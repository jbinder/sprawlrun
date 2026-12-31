import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sprawl_run/audio/song.dart';
import 'package:sprawl_run/app.dart';
import 'package:sprawl_run/data/active_run_store.dart';
import 'package:sprawl_run/data/mission_repository.dart';
import 'package:sprawl_run/l10n/l10n.dart';
import 'package:sprawl_run/models/achievement.dart';
import 'package:sprawl_run/models/goal.dart';
import 'package:sprawl_run/models/mission.dart';
import 'package:sprawl_run/models/pack_strings.dart';
import 'package:sprawl_run/models/run_outcome.dart';
import 'package:sprawl_run/models/run_record.dart';
import 'package:sprawl_run/models/share_style.dart';
import 'package:sprawl_run/util/format.dart';
import 'package:sprawl_run/screens/history_screen.dart';
import 'package:sprawl_run/screens/mission_brief_screen.dart';
import 'package:sprawl_run/screens/mission_debrief_screen.dart';
import 'package:sprawl_run/screens/missions_screen.dart';
import 'package:sprawl_run/screens/run_detail_screen.dart';
import 'package:sprawl_run/screens/run_screen.dart';
import 'package:sprawl_run/screens/run_summary_screen.dart';
import 'package:sprawl_run/screens/share_screen.dart';
import 'package:sprawl_run/screens/speech_engine_screen.dart';
import 'package:sprawl_run/services/speech_check.dart';
import 'package:sprawl_run/services/speech_engines/speech_engines.dart';
import 'package:sprawl_run/screens/theme_editor_screen.dart';
import 'package:sprawl_run/theme/theme_draft.dart';
import 'package:sprawl_run/theme/colour_theme.dart';
import 'package:sprawl_run/theme/season.dart';
import 'package:sprawl_run/widgets/colour_picker.dart';
import 'package:sprawl_run/widgets/panels.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sprawl_run/models/profile.dart';
import 'package:sprawl_run/models/release_notes.dart';
import 'package:sprawl_run/widgets/release_notes_dialog.dart';
import 'package:sprawl_run/screens/themes_screen.dart';
import 'package:sprawl_run/screens/rig_screen.dart';
import 'package:sprawl_run/screens/settings_screen.dart';
import 'package:sprawl_run/screens/packs_screen.dart';
import 'package:sprawl_run/screens/song_library_screen.dart';
import 'package:sprawl_run/screens/songs_screen.dart';
import 'package:sprawl_run/screens/timeline_screen.dart';
import 'package:sprawl_run/services/battery_optimization.dart';
import 'package:sprawl_run/services/music_player.dart';
import 'package:sprawl_run/services/run_engine.dart';
import 'package:sprawl_run/services/location_service.dart';
import 'package:sprawl_run/state/app_state.dart';
import 'package:sprawl_run/util/clock.dart';
import 'package:sprawl_run/widgets/unlock_reveal.dart';

import '../tool/screenshots/showcase.dart';
import 'support/fakes.dart';
import 'support/pseudo.dart';
import 'support/pseudo_locale.dart';

/// Every screen, in the pseudo-locale, on a narrow phone.
///
/// Translations run longer than English — German and Spanish by a fifth to a
/// third, short labels by much more — and a label that only just fits in
/// English is a RenderFlex overflow in the first translation that arrives.
/// The harness reports an overflow as an error, so pumping a screen is the
/// whole assertion. Real fonts, since overflow is a matter of their metrics.
///
/// Story text grows with it: the pseudo-locale offers every pack string
/// grown the same way, and a shipped language its packs' translations.
///
/// Run once in the pseudo-locale, which stands for every language to come,
/// and once in each language the app ships, whose real words can break in
/// places the pseudo text does not.
void main() {
  for (final (name, strings) in [
    ('pseudo', PseudoL()),
    for (final locale in L.supportedLocales)
      if (locale.languageCode != 'en') (locale.languageCode, lookupL(locale)),
  ]) {
    group(name, () => _screens(strings, _story(name)));
  }
}

/// The story text to show alongside [language]'s interface: every string grown
/// for the pseudo-locale, else the shipped translation of each pack, if any.
Map<String, String> Function(MissionPack) _story(String language) => (pack) {
  final strings = packStrings(pack);
  if (language == 'pseudo') return {for (final e in strings.entries) e.key: pseudo(e.value.english)};
  final path = MissionRepository.bundledPacks.firstWhere((p) => p.contains(pack.id), orElse: () => '');
  final file = File(MissionRepository.translationPath(path, language));
  return path.isNotEmpty && file.existsSync() ? MissionRepository.parseTranslation(file.readAsStringSync()) : const {};
};

void _screens(L strings, Map<String, String> Function(MissionPack) story) {
  final delegates = delegatesFor(strings);

  /// A small, common Android width. Tall where the screen scrolls, so a lazy
  /// list builds all of itself rather than the first screenful.
  const narrow = Size(360, 780);
  const tall = Size(360, 4000);

  /// The showcase, with its packs in the language under test. Under the
  /// English the harness reports, so the translation is filed under `en`.
  Future<AppState> seed(WidgetTester tester, {Size logicalSize = tall, BatteryOptimization? battery}) async {
    final state = await seedShowcase(tester, logicalSize: logicalSize, battery: battery);
    state.debugTranslatePacks('en', story);
    return state;
  }

  setUpAll(() async {
    await loadFonts();
    debugUseStrings(strings);
  });
  tearDownAll(() => debugUseStrings(null));

  Future<AppState> show(WidgetTester tester, Widget home, {Size size = tall, RunEngine? engine}) async {
    final state = await seed(tester, logicalSize: size);
    await pumpShowcase(tester, home, state, engine: engine, delegates: delegates);
    return state;
  }

  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('home tabs', (tester) async {
    await show(tester, const HomeShell());
    await tab(tester, l10n.navStats);
    await tab(tester, l10n.navWall);
    await tab(tester, l10n.navCodex);
  });

  for (final style in ShareStyle.values) {
    testWidgets('sharing, as ${style.name}', (tester) async {
      final state = await seed(tester);
      await tester.runAsync(() => state.updateProfile(state.profile.copyWith(shareStyle: style)));
      final trace = sampleRoute(seconds: 900, meters: 3100, fastFrom: 428, fastTo: 518);
      final done = run(
        at: DateTime(2026, 9, 27, 7),
        meters: 12345,
        seconds: 5025,
        missionId: 'sp01',
        chasesTotal: 12,
        chasesEvaded: 10,
      );
      await pumpShowcase(tester, ShareScreen.run(done, trace: trace), state, delegates: delegates);
      await tester.tap(find.byType(Switch).last);
      await tester.pump();
      // The longest texts of the wall, which every other one fits inside.
      int length(AchievementDef a) => a.title.length + a.description.length;
      final longest = kAchievements.reduce((a, b) => length(a) >= length(b) ? a : b);
      await pumpShowcase(
        tester,
        ShareScreen.achievement(longest, earnedAt: DateTime(2026, 9, 27)),
        state,
        delegates: delegates,
      );
    });
  }

  testWidgets('home, with the season card and the backup nudge', (tester) async {
    final state = await seed(tester, logicalSize: tall);
    // The last days of SAMHAIN, so the card carries its closing note too.
    debugNow = DateTime(2026, 11, 1, 20);
    await tester.runAsync(() => state.updateProfile(state.profile.copyWith(lastExportAt: DateTime(2026, 8, 1))));
    expect(state.season, isNotNull);
    expect(state.backupNudge, isNotNull);
    await pumpShowcase(tester, const HomeShell(), state, delegates: delegates);
  });

  /// RAUHNACHT's pack played up to its finale, which opens on 25 December.
  Future<AppState> rauhnacht(WidgetTester tester, DateTime at) async {
    final state = await seed(tester, logicalSize: tall);
    debugNow = at;
    await tester.runAsync(() async {
      await state.updateProfile(
        state.profile.copyWith(
          completedMissions: {...state.profile.completedMissions, 'rn01', 'rn02', 'rn03', 'rn04', 'rn05'},
        ),
      );
      await state.selectPack('rauhnacht');
    });
    expect(state.season, Season.rauhnacht);
    return state;
  }

  testWidgets('home, in RAUHNACHT, with the finale waiting for its day', (tester) async {
    final state = await rauhnacht(tester, DateTime(2026, 12, 20, 20));
    expect(state.currentMission?.state, MissionState.waiting);
    await pumpShowcase(tester, const HomeShell(), state, delegates: delegates);
  });

  testWidgets('mission packs, in RAUHNACHT, with the finale waiting for its day', (tester) async {
    final state = await rauhnacht(tester, DateTime(2026, 12, 20, 20));
    await pumpShowcase(tester, const MissionsScreen(), state, delegates: delegates);
  });

  testWidgets('home, in the last days of RAUHNACHT', (tester) async {
    final state = await rauhnacht(tester, DateTime(2027, 1, 5, 7));
    await pumpShowcase(tester, const HomeShell(), state, delegates: delegates);
  });

  testWidgets('home, with a run the phone killed, to resume', (tester) async {
    final state = await seed(tester, logicalSize: tall);
    final mission = state.currentMission!.mission;
    // Saved five minutes ago, so all three choices are on the card.
    state.interruptedRun = ActiveRunSnapshot(
      record: run(at: appNow().subtract(const Duration(minutes: 31)), meters: 4626, seconds: 1546, missionId: mission.id),
      codexHeard: const [],
    );
    expect(state.canResume(state.interruptedRun!), isTrue);
    await pumpShowcase(tester, const HomeShell(), state, delegates: delegates);
    expect(find.text(l10n.resumeRun.toUpperCase()), findsOneWidget);
    expect(find.text(l10n.keepRun.toUpperCase()), findsOneWidget);
  });

  testWidgets('home, with a campaign finished', (tester) async {
    final state = await seed(tester, logicalSize: tall);
    final pack = state.activePack!;
    await tester.runAsync(
      () => state.updateProfile(
        state.profile.copyWith(completedMissions: {...state.profile.completedMissions, for (final m in pack.missions) m.id}),
      ),
    );
    await pumpShowcase(tester, const HomeShell(), state, delegates: delegates);
  });

  testWidgets('briefing and target picker', (tester) async {
    final state = await seed(tester, logicalSize: tall);
    // No voice for the story's language, so the notice saying so shows too.
    (state.narrator as FakeNarrator).voices = {};
    await pumpShowcase(tester, MissionBriefScreen(mission: state.currentMission!.mission), state, delegates: delegates);
    await tester.pump(const Duration(seconds: 20)); // typed out
    await tester.tap(find.text(l10n.goalDistance));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('briefing, asking once to keep runs alive', (tester) async {
    final state = await seed(tester, logicalSize: narrow, battery: BatteryOptimization(optimized: () async => true, requestExemption: () async => false));
    expect(state.shouldAskBatteryExemption, isTrue);
    await pumpShowcase(tester, const MissionBriefScreen(mission: null), state, delegates: delegates);
    await tester.tap(find.text(l10n.startRun.toUpperCase()));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(l10n.batteryTitle), findsOneWidget);
    await tester.tap(find.text(l10n.batteryNotNow.toUpperCase()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('free run briefing', (tester) async {
    await show(tester, const MissionBriefScreen(mission: null));
  });

  testWidgets('free walk briefing', (tester) async {
    final state = await seed(tester, logicalSize: tall);
    await tester.runAsync(() => state.updateProfile(state.profile.copyWith(lastActivity: Activity.walk)));
    await pumpShowcase(tester, const MissionBriefScreen(mission: null), state, delegates: delegates);
    expect(find.text(l10n.activityWalkExplainer), findsOneWidget);
    expect(find.text(l10n.startWalk.toUpperCase()), findsOneWidget);
  });

  testWidgets('walk summary', (tester) async {
    final state = await seed(tester, logicalSize: narrow);
    final report = RunOutcomeReport(
      record: run(at: DateTime(2026, 7, 27, 21, 14), meters: 4200, seconds: 2900, activity: Activity.walk),
      newAchievements: [kAchievements.firstWhere((a) => a.id == 'walk_first')],
    );
    await pumpShowcase(tester, RunSummaryScreen(report: report, mission: null), state, delegates: delegates);
    expect(find.text(l10n.walkLogged), findsOneWidget);
  });

  testWidgets('debriefing', (tester) async {
    final state = await seed(tester, logicalSize: tall);
    await pumpShowcase(tester, MissionDebriefScreen(mission: state.missionById('sp02')!), state, delegates: delegates);
  });

  testWidgets('run screen, mid-pursuit', (tester) async {
    final state = await seed(tester, logicalSize: narrow);
    // Counting steps, so the fourth figure is on the row too.
    await tester.runAsync(() => state.updateProfile(state.profile.copyWith(countSteps: true)));
    var now = DateTime(2026, 7, 27, 21, 14);
    final location = FakeLocation();
    final steps = FakeSteps();
    final engine = RunEngine(
      narrator: FakeNarrator(lineDuration: const Duration(seconds: 6)),
      location: location,
      stepSource: steps,
      clock: () => now,
    );
    await pumpShowcase(
      tester,
      RunScreen(mission: state.currentMission!.mission, goal: const RunGoal(GoalType.time, 1500)),
      state,
      engine: engine,
      delegates: delegates,
    );
    for (var i = 0; i < 1500 && engine.activeChase == null; i++) {
      now = now.add(const Duration(seconds: 1));
      location.step(now, 3.2);
      steps.take(3);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(engine.activeChase, isNotNull, reason: 'no pursuit to look at');
    expect(engine.steps, greaterThan(0), reason: 'the step figure is on screen');
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text(l10n.abort.toUpperCase()));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(l10n.keepGoing.toUpperCase()));
    await tester.pump(const Duration(milliseconds: 300));
    // Past the target, where the controls change.
    for (var i = 0; i < 900 && !engine.goalReached; i++) {
      now = now.add(const Duration(seconds: 1));
      location.step(now, 3.2);
      steps.take(3);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(engine.goalReached, isTrue);
    // Lets the line in flight run out before the tree is torn down.
    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets('run screen, on a treadmill', (tester) async {
    final state = await seed(tester, logicalSize: narrow);
    await tester.runAsync(() => state.updateProfile(state.profile.copyWith(countSteps: true)));
    var now = DateTime(2026, 7, 27, 21, 14);
    final steps = FakeSteps();
    final engine = RunEngine(
      narrator: FakeNarrator(),
      location: FakeLocation(readiness: LocationReadiness.gpsDisabled),
      stepSource: steps,
      clock: () => now,
    );
    await pumpShowcase(
      tester,
      RunScreen(mission: state.currentMission!.mission, goal: const RunGoal(GoalType.distance, 5000)),
      state,
      engine: engine,
      delegates: delegates,
    );
    // Still too short to log, which the abort dialog says instead.
    await tester.tap(find.text(l10n.abort.toUpperCase()));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(l10n.abortBodyTooShort(Fmt.distanceWithUnit(100, state.profile.units))), findsOneWidget);
    await tester.tap(find.text(l10n.keepGoing.toUpperCase()));
    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 120; i++) {
      now = now.add(const Duration(seconds: 1));
      steps.take(3);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(engine.distanceEstimated, isTrue, reason: 'the ≈ distance and the steps warning are on screen');
    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets('run screen, naming the song', (tester) async {
    final state = await seed(tester, logicalSize: narrow);
    final narrator = FakeNarrator();
    final engine = RunEngine(narrator: narrator, location: FakeLocation());
    await pumpShowcase(
      tester,
      RunScreen(mission: state.currentMission!.mission, goal: const RunGoal(GoalType.time, 1500)),
      state,
      engine: engine,
      delegates: delegates,
    );
    expect(find.byIcon(Icons.music_note), findsNothing);
    final song = state.songs.first;
    narrator.hearSong(song.id);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(song.name), findsOneWidget);
    // Held back, so the warning beside the name has to fit as well.
    narrator.hearProgress(const SongProgress(0.4, level: MusicLevel.low, limited: true));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets('song library, in both its modes', (tester) async {
    final state = await seed(tester, logicalSize: narrow);
    await tester.runAsync(() => state.updateProfile(state.profile.copyWith(music: Profile.bestMatchMusic)));
    await pumpShowcase(tester, const SongLibraryScreen(), state, delegates: delegates);
    await tester.runAsync(() => state.updateProfile(state.profile.copyWith(music: state.songs.first.id)));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('speech engine, with every problem and the launch alert', (tester) async {
    final state = await seed(tester, logicalSize: narrow);
    final narrator = state.narrator as FakeNarrator;
    // An engine the app does not know, with its voice names to send in.
    narrator.speech = (language) => SpeechStatus(
      package: 'com.example.speech.engine',
      language: language,
      voices: 2,
      voiceNames: const ['en-us (en-US)'],
    );
    await tester.runAsync(() => state.checkSpeech());
    await pumpShowcase(tester, const SpeechEngineScreen(), state, delegates: delegates);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.open_in_new), findsNWidgets(4), reason: 'three engines to get, and the button');
    for (final problem in SpeechProblem.values) {
      narrator.speech = (language) => SpeechStatus(
        package: problem == SpeechProblem.noEngine ? null : const SherpaTts().package,
        language: language,
        voices: 2,
        problem: problem,
        fewVoices: true,
      );
      await tester.runAsync(() => state.checkSpeech());
      await pumpShowcase(tester, const SpeechEngineScreen(), state, delegates: delegates);
      await tester.pump(const Duration(milliseconds: 300));
    }
    // The voices playing: a speaker's name, the bar and the count.
    await tester.ensureVisible(find.byIcon(Icons.play_arrow));
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    await tester.pump(narrator.lineDuration * 7);
    expect(find.byIcon(Icons.stop), findsOneWidget);
    await tester.tap(find.byIcon(Icons.stop));
    await tester.pump(narrator.lineDuration * 30);
    await pumpShowcase(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showSpeechNotice(context, state.speechStatus!),
          child: const Text('open'),
        ),
      ),
      state,
      delegates: delegates,
    );
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 300));
    // The notices of engines that work, one after the other.
    for (final engine in ['com.example.tts', const SherpaTts().package]) {
      final status = SpeechStatus(package: engine, language: 'en', voices: 1);
      await pumpShowcase(
        tester,
        Builder(
          builder: (context) => TextButton(onPressed: () => showSpeechNotice(context, status), child: Text(engine)),
        ),
        state,
        delegates: delegates,
      );
      await tester.tap(find.text(engine));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(Dialog), findsOneWidget);
    }
  });

  testWidgets('run summary and its reveal', (tester) async {
    final state = await seed(tester, logicalSize: narrow);
    final mission = state.currentMission!.mission;
    final report = RunOutcomeReport(
      record: run(at: DateTime(2026, 7, 27, 21, 14), meters: 8200, seconds: 2700, missionId: mission.id, steps: 7950, estimatedMeters: 8200),
      newAchievements: [kAchievements.firstWhere((a) => a.tier == AchTier.legend)],
      codexRecovered: mission.codex.take(1).toList(),
      missionUnlocked: 'COOLING LOOP',
    );
    await pumpShowcase(tester, RunSummaryScreen(report: report, mission: mission), state, delegates: delegates);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.tap(find.byType(UnlockReveal));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }
  });

  testWidgets('run summary, too short to log', (tester) async {
    final state = await seed(tester, logicalSize: narrow);
    final report = RunOutcomeReport(
      record: run(
        at: DateTime(2026, 7, 27, 21, 14),
        meters: 90,
        seconds: 40,
        outcome: RunOutcome.discarded,
        steps: 80,
        estimatedMeters: 90,
      ),
    );
    await pumpShowcase(tester, RunSummaryScreen(report: report, mission: null), state, delegates: delegates);
    expect(find.text(l10n.runTooShort(Fmt.distanceWithUnit(100, state.profile.units))), findsOneWidget);
  });

  testWidgets('run detail', (tester) async {
    final state = await seed(tester, logicalSize: tall);
    final counted = RunRecord.fromJson(
      state.runLog.first.toJson()
        ..['steps'] = 7950
        ..['estimatedMeters'] = state.runLog.first.distanceMeters
        ..['activity'] = 'walk',
    );
    await pumpShowcase(tester, RunDetailScreen(run: counted), state, delegates: delegates);
    for (var i = 0; i < 40 && find.text(l10n.loadingTrace).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.tap(find.byTooltip(l10n.deleteRun));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('mission packs', (tester) async {
    await show(tester, const MissionsScreen());
  });

  testWidgets('history', (tester) async {
    await show(tester, const HistoryScreen());
  });

  testWidgets('the wire', (tester) async {
    await show(tester, const TimelineScreen());
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
  });

  testWidgets('theme editor, every colour, one too faint, and the picker', (tester) async {
    final state = await seed(tester, logicalSize: const Size(360, 2400));
    final glacier = state.themes.singleWhere((t) => t.id == 'glacier');
    final draft = ThemeDraft(base: glacier.palette, name: 'MY GLACIER')..set('text', glacier.palette.panelHi);
    await pumpShowcase(tester, ThemeEditorScreen(draft: draft), state, delegates: delegates);
    expect(draft.issue, isA<LowContrast>());
    expect(tester.widget<CyberButton>(find.byType(CyberButton)).onPressed, isNull, reason: 'an unreadable theme cannot be saved');
    await tester.tap(find.byIcon(Icons.expand_more));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(l10n.themeRoleHostileDim));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ColourPicker), findsOneWidget);
  });

  testWidgets('look, wearing a theme of the runner\'s own', (tester) async {
    final state = await seed(tester, logicalSize: const Size(360, 6000));
    final glacier = state.themes.singleWhere((t) => t.id == 'glacier');
    await tester.runAsync(() => state.saveThemeDraft(ThemeDraft(base: glacier.palette, name: 'MINE')));
    await pumpShowcase(tester, const ThemesScreen(), state, delegates: delegates);
    expect(find.byTooltip(l10n.themeEditTooltip('MINE')), findsOneWidget);
  });

  testWidgets('songs on the rig', (tester) async {
    final state = await seed(tester, logicalSize: const Size(360, 3000));
    await pumpShowcase(tester, const SongsScreen(), state, delegates: delegates);
    expect(find.text(l10n.songExplainer), findsOneWidget);
  });

  testWidgets('the rig', (tester) async {
    final state = await seed(tester);
    await pumpShowcase(tester, const RigScreen(), state, delegates: delegates);
    expect(find.text(l10n.rigPacksHint), findsOneWidget);
  });

  testWidgets('settings, playing the song library', (tester) async {
    final state = await seed(tester, logicalSize: const Size(360, 6000));
    await tester.runAsync(() => state.updateProfile(state.profile.copyWith(music: Profile.bestMatchMusic)));
    await pumpShowcase(tester, const SettingsScreen(), state, delegates: delegates);
    expect(find.text(l10n.settingMusicFollowsEffort), findsOneWidget);
  });

  testWidgets('settings, playing a folder that has no folder yet', (tester) async {
    final state = await seed(tester, logicalSize: const Size(360, 6000));
    await tester.runAsync(() => state.updateProfile(state.profile.copyWith(music: Profile.folderMusic)));
    await pumpShowcase(tester, const SettingsScreen(), state, delegates: delegates);
    expect(find.text(l10n.musicFolderChoose), findsOneWidget);
  });

  testWidgets('settings, picking colours', (tester) async {
    final state = await seed(tester, logicalSize: const Size(360, 6000));
    await pumpShowcase(tester, const SettingsScreen(), state, delegates: delegates);
    await tester.tap(find.text(l10n.settingLook));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Dialog), findsOneWidget);
  });

  testWidgets('story', (tester) async {
    final state = await seed(tester, logicalSize: const Size(360, 3000));
    await pumpShowcase(tester, const PacksScreen(), state, delegates: delegates);
  });

  testWidgets('settings, every row showing', (tester) async {
    // Optimised, so the battery row carries its warning and its button.
    final state = await seed(tester, logicalSize: const Size(360, 6000), battery: BatteryOptimization(optimized: () async => true, requestExemption: () async => false));
    await tester.runAsync(
      () => state.updateProfile(
        state.profile.copyWith(
          signals: state.profile.signals.copyWith(remindersEnabled: true, ambientPerWeek: 4),
          lastExportAt: DateTime(2026, 8, 1),
          countSteps: true,
          heightCm: 183,
        ),
      ),
    );
    state.stepCounterAvailable = true;
    await pumpShowcase(tester, const SettingsScreen(), state, delegates: delegates);
    expect(find.text(l10n.settingBatteryOptimized), findsOneWidget);
    await tester.tap(find.text(l10n.resetProgress.toUpperCase()));
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('what\'s new, after skipping versions', (tester) async {
    final latest = ReleaseNotes.all.first;
    final skipped = [
      for (final v in ['0.12.0', '0.11.0', '0.10.0']) ReleaseNote(version: v, name: latest.name, items: latest.items),
    ];
    await show(tester, Scaffold(body: ReleaseNotesDialog(notes: skipped)), size: narrow);
  });

  testWidgets('settings, naming the version', (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'SPRAWL//RUN',
      packageName: 'io.github.jbinder.sprawlrun',
      version: ReleaseNotes.all.first.version,
      buildNumber: '1133',
      buildSignature: '',
    );
    await show(tester, const SettingsScreen(), size: const Size(360, 6000));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.text(l10n.whatsNewHint), findsOneWidget);
  });
}
