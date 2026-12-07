import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sprawl_run/data/mission_repository.dart';
import 'package:sprawl_run/data/profile_repository.dart';
import 'package:sprawl_run/data/run_repository.dart';
import 'package:sprawl_run/models/achievement.dart';
import 'package:sprawl_run/models/mission.dart';
import 'package:sprawl_run/models/profile.dart';
import 'package:sprawl_run/services/achievement_engine.dart';
import 'package:sprawl_run/services/narrator.dart';
import 'package:sprawl_run/services/signal_planner.dart';
import 'package:sprawl_run/services/stats_service.dart';
import 'package:sprawl_run/state/app_state.dart';
import 'package:sprawl_run/theme/colour_theme.dart';
import 'package:sprawl_run/theme/cyber_palette.dart';
import 'package:sprawl_run/theme/season.dart';
import 'package:sprawl_run/util/clock.dart';

import 'support/fakes.dart';

void main() {
  tearDown(() {
    debugNow = null;
    Season.debugReset();
  });

  group('the window', () {
    test('SAMHAIN PROTOCOL is 10 October to 2 November, inclusive, every year', () {
      const s = Season.samhain;
      expect(s.from, (month: 10, day: 10));
      expect(s.until, (month: 11, day: 2));
      expect(s.contains(DateTime(2026, 10, 9, 23, 59)), isFalse);
      expect(s.contains(DateTime(2026, 10, 10)), isTrue);
      expect(s.contains(DateTime(2031, 10, 31, 22)), isTrue);
      expect(s.contains(DateTime(2026, 11, 2, 23, 59)), isTrue);
      expect(s.contains(DateTime(2026, 11, 3)), isFalse);
    });

    test('counts down the days left', () {
      const s = Season.samhain;
      expect(s.daysLeft(DateTime(2026, 10, 30, 23)), 3);
      expect(s.daysLeft(DateTime(2026, 11, 2, 8)), 0);
      // Across the clocks going back on 25 October.
      expect(s.daysLeft(DateTime(2026, 10, 20, 12)), 13);
    });

    test('RAUHNACHT is 1 December to 6 January, inclusive, across the New Year', () {
      const s = Season.rauhnacht;
      expect(s.contains(DateTime(2026, 11, 30, 23, 59)), isFalse);
      expect(s.contains(DateTime(2026, 12, 1)), isTrue);
      expect(s.contains(DateTime(2026, 12, 31, 23, 59)), isTrue);
      expect(s.contains(DateTime(2027, 1, 1)), isTrue);
      expect(s.contains(DateTime(2027, 1, 6, 23, 59)), isTrue);
      expect(s.contains(DateTime(2027, 1, 7)), isFalse);
      expect(s.contains(DateTime(2027, 6, 15)), isFalse);
      expect(Season.at(DateTime(2026, 12, 24, 20)), Season.rauhnacht);
      expect(Season.at(DateTime(2027, 1, 3, 8)), Season.rauhnacht);
    });

    test('a season that crosses the New Year belongs to the year it began', () {
      const s = Season.rauhnacht;
      expect(s.seasonYear(DateTime(2026, 12, 10)), 2026);
      expect(s.seasonYear(DateTime(2027, 1, 5)), 2026);
      expect(s.firstDay(DateTime(2027, 1, 5)), DateTime(2026, 12, 1));
      expect(s.lastDay(DateTime(2026, 12, 10)), DateTime(2027, 1, 6));
      expect(s.daysLeft(DateTime(2026, 12, 31, 22)), 6);
      expect(s.daysLeft(DateTime(2027, 1, 6, 8)), 0);
      expect(s.dayInWindow(DateTime(2026, 12, 3), (month: 12, day: 25)), DateTime(2026, 12, 25));
      expect(s.dayInWindow(DateTime(2027, 1, 2), (month: 12, day: 25)), DateTime(2026, 12, 25));
      expect(Season.samhain.seasonYear(DateTime(2026, 10, 31)), 2026);
    });

    test("every season's palette can be read", () {
      for (final season in Season.values) {
        expect(ColourTheme.legibilityIssue(season.palette), isNull, reason: season.title);
      }
    });

    test('nothing is in season in the summer', () {
      expect(Season.at(DateTime(2026, 7, 27, 21, 14)), isNull);
      // The store screenshots are pinned to this instant; they must show the
      // year-round look.
      expect(Season.at(DateTime(2026, 9, 27, 21)), isNull);
    });

    test('applying a season swaps the palette and clearing it puts it back', () {
      expect(Season.apply(Season.samhain), isTrue);
      expect(Cy.cyan, CyPalette.samhain.cyan);
      expect(Season.apply(Season.samhain), isFalse, reason: 'no change, nothing to rebuild');
      Season.apply(null);
      expect(Cy.cyan, CyPalette.standard.cyan);
    });
  });

  test("a season is worn over the runner's theme, which comes back when it ends", () {
    final glacier = ColourTheme.parse(File('assets/themes/glacier.json').readAsStringSync()).palette;
    expect(Season.apply(null, otherwise: glacier), isTrue, reason: 'a new theme is a change');
    expect(Cy.cyan, glacier.cyan);
    expect(Season.apply(null, otherwise: glacier), isFalse);

    Season.apply(Season.samhain, otherwise: glacier);
    expect(Cy.cyan, CyPalette.samhain.cyan);
    expect(Season.apply(null, otherwise: glacier), isTrue);
    expect(Cy.cyan, glacier.cyan);
  });

  test('every seasonal sound effect has its file', () {
    for (final season in Season.values) {
      for (final name in season.sfxVariants) {
        final asset = AudioNarrator.sfxAsset(name, season);
        expect(File(asset).existsSync(), isTrue, reason: '$asset is missing; run tool/gen_sfx.dart');
      }
    }
    expect(AudioNarrator.sfxAsset('alert', Season.samhain), 'assets/sfx/alert.wav', reason: 'no variant, plain one');
    expect(AudioNarrator.sfxAsset('drone', null), 'assets/sfx/drone.wav');
  });

  test('an old profile has seasonal events on', () {
    expect(Profile.fromJson(const {'callsign': 'CASE'}).seasonalEvents, isTrue);
    expect(Profile.fromJson(const Profile(seasonalEvents: false).toJson()).seasonalEvents, isFalse);
  });

  group('the event pack', () {
    late Directory root;
    setUp(() => root = tempRoot('season'));
    tearDown(() => root.deleteSync(recursive: true));

    Future<AppState> loaded({required DateTime at, bool events = true, Set<String> completed = const {}}) async {
      debugNow = at;
      final profiles = ProfileRepository(root);
      await profiles.save(Profile(callsign: 'CASE', seasonalEvents: events, completedMissions: completed));
      final state = AppState(
        profiles: profiles,
        runs: RunRepository(Directory('${root.path}/runs')),
        missions: MissionRepository(externalDir: Directory('${root.path}/packs'), bundle: _DiskBundle()),
        narrator: FakeNarrator(),
      );
      await state.load();
      return state;
    }

    test('is offered in season', () async {
      final state = await loaded(at: DateTime(2026, 10, 30, 19));
      expect(state.season, Season.samhain);
      expect(state.visiblePacks.map((p) => p.id), contains('samhain'));
      expect(state.seasonalPack?.id, 'samhain');
    });

    test('is hidden out of season, but its missions still resolve for old runs', () async {
      final state = await loaded(at: DateTime(2026, 11, 15, 19));
      expect(state.season, isNull);
      expect(state.visiblePacks.map((p) => p.id), isNot(contains('samhain')));
      expect(state.missionById('sh01'), isNotNull);
    });

    test('is hidden when the runner turned seasonal events off', () async {
      final state = await loaded(at: DateTime(2026, 10, 30, 19), events: false);
      expect(state.season, isNull);
      expect(state.seasonalPack, isNull);
    });

    test('RAUHNACHT is offered in December and still in the first week of January', () async {
      var state = await loaded(at: DateTime(2026, 12, 6, 19));
      expect(state.seasonalPack?.id, 'rauhnacht');
      state = await loaded(at: DateTime(2027, 1, 4, 19));
      expect(state.seasonalPack?.id, 'rauhnacht');
      expect(state.visiblePacks.map((p) => p.id), isNot(contains('samhain')));
    });

    group('a finale that opens on its day', () {
      const firstFive = {'rn01', 'rn02', 'rn03', 'rn04', 'rn05'};

      MissionProgress finale(AppState state) =>
          state.chainFor(state.packs.firstWhere((p) => p.id == 'rauhnacht')).firstWhere((p) => p.mission.id == 'rn06');

      test('waits, dated, until 25 December, and is the mission waiting', () async {
        final state = await loaded(at: DateTime(2026, 12, 20, 19), completed: firstFive);
        await state.selectPack('rauhnacht');
        expect(finale(state).state, MissionState.waiting);
        expect(finale(state).opensOn, DateTime(2026, 12, 25));
        expect(finale(state).isPlayable, isFalse);
        expect(state.currentMission?.mission.id, 'rn06', reason: 'waiting is not the pack being done');
      });

      test('opens on the day and stays open into January', () async {
        var state = await loaded(at: DateTime(2026, 12, 25, 0, 5), completed: firstFive);
        expect(finale(state).state, MissionState.available);
        state = await loaded(at: DateTime(2027, 1, 5, 19), completed: firstFive);
        expect(finale(state).state, MissionState.available);
      });

      test('is locked, not waiting, until the mission before it is cleared', () async {
        final state = await loaded(at: DateTime(2026, 12, 20, 19), completed: const {'rn01'});
        expect(finale(state).state, MissionState.locked);
      });

      test('never waits out of season, so an old run still resolves to an open mission', () async {
        final state = await loaded(at: DateTime(2027, 3, 1, 19), completed: firstFive);
        expect(finale(state).state, MissionState.available);
      });
    });

    test('a selected event pack falls back to a campaign once the season is over', () async {
      final inSeason = await loaded(at: DateTime(2026, 10, 30, 19));
      await inSeason.selectPack('samhain');
      expect(inSeason.activePack?.id, 'samhain');

      debugNow = DateTime(2026, 11, 20, 19);
      expect(inSeason.activePack?.id, 'sprawl_prime');
    });
  });

  group('handler traffic', () {
    const settings = SignalSettings(ambientPerWeek: 14);
    final seasonal = SignalPool(
      ambient: [for (var i = 0; i < 20; i++) Signal(from: 'LANTERN', text: 'seasonal $i')],
      reminder: const [Signal(from: 'LANTERN', text: 'seasonal reminder')],
    );
    final campaign = MissionPack(
      id: 'c',
      title: 'C',
      tagline: '',
      missions: const [],
      signals: SignalPool(ambient: [for (var i = 0; i < 20; i++) Signal(from: 'KESTREL', text: 'campaign $i')]),
    );

    test('a season cuts in on the campaign rather than replacing it', () {
      final plan = SignalPlanner.plan(
        now: DateTime(2026, 10, 26, 9),
        settings: settings,
        runLog: const [],
        pack: campaign,
        seasonal: seasonal,
      );
      final from = plan.where((p) => p.kind == SignalKind.ambient).map((p) => p.from).toSet();
      expect(from, containsAll(['LANTERN', 'KESTREL']));
    });

    test('nothing seasonal without a season', () {
      final plan = SignalPlanner.plan(now: DateTime(2026, 10, 26, 9), settings: settings, runLog: const [], pack: campaign);
      expect(plan.map((p) => p.from), everyElement('KESTREL'));
    });
  });

  group('seasonal achievements', () {
    test('count runs by the calendar, across years', () {
      final log = [
        run(at: DateTime(2025, 10, 31, 21)),
        run(at: DateTime(2026, 10, 10, 7)),
        run(at: DateTime(2026, 10, 25, 7)),
        run(at: DateTime(2026, 11, 2, 7)),
        run(at: DateTime(2026, 11, 3, 7)),
        run(at: DateTime(2026, 10, 9, 7)),
      ];
      final stats = StatsService.lifetime(log, const StreakGoal());
      expect(stats.hallowsEveRuns, 1);
      expect(stats.samhainRuns, 4);
      expect(stats.samhainYears, 2);

      final earned = AchievementEngine.newlyEarned(stats, const {}).map((a) => a.id);
      expect(earned, containsAll(['hallows_eve', 'samhain_years_2']));
      expect(earned, isNot(contains('samhain_5')));
    });

    test('a RAUHNACHT that crosses the New Year counts as one season', () {
      final log = [
        run(at: DateTime(2025, 12, 24, 18)),
        run(at: DateTime(2026, 1, 3, 9)),
        run(at: DateTime(2026, 12, 1, 7)),
        run(at: DateTime(2026, 12, 24, 7)),
        run(at: DateTime(2027, 1, 6, 7)),
        run(at: DateTime(2027, 1, 7, 7)),
        run(at: DateTime(2026, 11, 30, 7)),
      ];
      final stats = StatsService.lifetime(log, const StreakGoal());
      expect(stats.christmasEveRuns, 2);
      expect(stats.rauhnachtRuns, 5);
      expect(stats.rauhnachtYears, 2, reason: 'the 2025 season and the 2026 one, each with its January');

      final earned = AchievementEngine.newlyEarned(stats, const {}).map((a) => a.id);
      expect(earned, containsAll(['christmas_eve', 'rauhnacht_5', 'rauhnacht_years_2']));
    });

    test('the event packs have their completion achievements', () {
      expect(
        kAchievements.where((a) => a.category == AchCategory.seasonal).map((a) => a.id),
        containsAll(['sh_1', 'sh_4', 'rn_1', 'rn_6']),
      );
    });
  });
}

class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final bytes = File(key).readAsBytesSync();
    return ByteData.view(bytes.buffer);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async => File(key).readAsStringSync();
}
