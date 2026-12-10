import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sprawl_run/audio/song.dart';
import 'package:sprawl_run/data/active_run_store.dart';
import 'package:sprawl_run/data/mission_repository.dart';
import 'package:sprawl_run/data/profile_repository.dart';
import 'package:sprawl_run/data/run_repository.dart';
import 'package:sprawl_run/l10n/l10n.dart';
import 'package:sprawl_run/models/goal.dart';
import 'package:sprawl_run/models/mission.dart';
import 'package:sprawl_run/models/profile.dart';
import 'package:sprawl_run/models/run_record.dart' show Activity;
import 'package:sprawl_run/screens/run_screen.dart';
import 'package:sprawl_run/services/music_player.dart';
import 'package:sprawl_run/services/run_engine.dart';
import 'package:sprawl_run/theme/cyber_palette.dart';
import 'package:sprawl_run/state/app_state.dart';
import 'package:sprawl_run/theme/cyber_theme.dart';

import 'support/fakes.dart';

const _notifications = MethodChannel('io.github.jbinder.sprawlrun/notifications');

/// A run screen with a live run behind it, the way the app starts one.
class _Run {
  _Run(this.state, this.engine, this._clock, this.noticeCalls, this.narrator);

  final AppState state;
  final RunEngine engine;
  final FakeNarrator narrator;
  final _Clock _clock;

  /// Everything the screen told the notification, oldest first.
  final List<MethodCall> noticeCalls;

  /// The last update sent to the notification.
  Map<Object?, Object?> get lastNotice => lastNoticeOrNull!;

  Map<Object?, Object?>? get lastNoticeOrNull {
    for (final c in noticeCalls.reversed) {
      if (c.method == 'updateMissionNotice') return c.arguments as Map<Object?, Object?>;
    }
    return null;
  }

  /// A tap on one of the notification's buttons, as Android delivers it.
  Future<void> tapNotice(WidgetTester tester, String action) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      _notifications.name,
      _notifications.codec.encodeMethodCall(MethodCall('noticeAction', action)),
      (_) {},
    );
    await tester.pump();
  }

  /// Moves the run on by whole seconds, at a steady pace.
  Future<void> run(WidgetTester tester, int seconds, {double mps = 3.0}) async {
    for (var i = 0; i < seconds; i++) {
      _clock.now = _clock.now.add(const Duration(seconds: 1));
      _clock.location.step(_clock.now, mps);
      await tester.pump(const Duration(seconds: 1));
    }
  }
}

class _Clock {
  DateTime now = DateTime(2026, 10, 4, 9);
  final location = FakeLocation();
}

Future<_Run> _startRun(WidgetTester tester, {double goalSeconds = 1500, Activity activity = Activity.run}) async {
  final root = tempRoot('runscreen');
  addTearDown(() => root.deleteSync(recursive: true));
  tester.view.physicalSize = const Size(1179, 2556);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  // The run asks for notification permission before it starts, and an
  // unanswered platform call never returns in the harness.
  final noticeCalls = <MethodCall>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_notifications, (call) async {
    noticeCalls.add(call);
    return true;
  });

  final profiles = ProfileRepository(root);
  final state = AppState(
    profiles: profiles,
    runs: RunRepository(Directory('${root.path}/runs')),
    missions: MissionRepository(externalDir: Directory('${root.path}/packs')),
    narrator: FakeNarrator(),
  );
  await tester.runAsync(() async {
    // wakelock_plus has no implementation in the harness.
    await profiles.save(const Profile(keepScreenOn: false));
    await state.load();
  });
  final mission = state.currentMission!.mission;

  final clock = _Clock();
  final narrator = FakeNarrator();
  final engine = RunEngine(narrator: narrator, location: clock.location, clock: () => clock.now);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: state),
        ChangeNotifierProvider.value(value: engine),
      ],
      child: MaterialApp(
        localizationsDelegates: L.localizationsDelegates,
        theme: buildCyberTheme(),
        // The harness's placeholder font is far wider than the real one and
        // pushes the big readout a few pixels past its box. Scaled slightly
        // rather than silencing overflow errors, so a real one still fails.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.85)),
          child: child!,
        ),
        home: RunScreen(mission: mission, goal: RunGoal(GoalType.time, goalSeconds), activity: activity),
      ),
    ),
  );
  for (var i = 0; i < 10 && engine.phase == RunPhase.idle; i++) {
    clock.now = clock.now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }
  expect(engine.phase, RunPhase.running);
  return _Run(state, engine, clock, noticeCalls, narrator);
}

/// Ends the run so its ticker stops, and lets the line in flight run out.
Future<void> _stop(WidgetTester tester, _Run run) async {
  await run.engine.abort();
  await tester.pump(const Duration(minutes: 2));
}

void main() {
  // The HUD panel has room for three lines and a beat can be five, so after
  // the goal's beat everything before it had scrolled out of reach. A runner
  // noticed on a real run; the whole transcript now opens from the panel.
  testWidgets('the whole run transcript opens from the panel, newest first in view', (tester) async {
    final run = await _startRun(tester);
    final engine = run.engine;

    // Six lines delivered — twice what the panel has room for.
    for (var i = 1; i <= 6; i++) {
      engine.transcript.add(StoryLine(speaker: 'KESTREL', text: 'line $i'));
    }
    await run.run(tester, 1, mps: 0);

    expect(find.text('line 1', findRichText: true), findsNothing, reason: 'the panel holds only the last three');
    // Six of ours, plus whatever the mission's opening beat has said by now.
    final all = 'ALL ${engine.transcript.length} ›';
    expect(engine.transcript.length, greaterThanOrEqualTo(6));
    expect(find.text(all), findsOneWidget);

    await tester.tap(find.text(all));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('TRANSCRIPT'), findsOneWidget);
    for (var i = 1; i <= 6; i++) {
      expect(find.textContaining('line $i', findRichText: true), findsWidgets, reason: 'line $i is reachable again');
    }

    await tester.tap(find.text('BACK TO THE RUN'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('TRANSCRIPT'), findsNothing);

    await _stop(tester, run);
  });

  // The line under the song's name says which level is being heard, so a runner
  // can tell the music is following them; a phone that fell behind says so.
  testWidgets('the song line shows the level heard, and a phone that fell behind', (tester) async {
    final run = await _startRun(tester);
    run.narrator.hearSong(run.state.songs.first.id);
    await tester.pump();

    Color fill() => (tester.widget<AnimatedContainer>(find.byKey(const ValueKey('songProgressFill'))).decoration!
            as BoxDecoration)
        .color!;

    final l10n = L.of(tester.element(find.byType(RunScreen)));
    for (final (level, colour, arrow) in [
      (MusicLevel.low, Cy.cyanDim, l10n.musicEasingOff),
      (MusicLevel.high, Cy.magenta.withValues(alpha: 0.85), l10n.musicLifted),
      (MusicLevel.normal, Cy.cyan.withValues(alpha: 0.7), null),
    ]) {
      run.narrator.hearProgress(SongProgress(0.3, level: level));
      await tester.pump();
      expect(fill(), colour, reason: '$level');
      expect(find.byIcon(Icons.keyboard_double_arrow_down), level == MusicLevel.low ? findsOneWidget : findsNothing);
      expect(find.byIcon(Icons.keyboard_double_arrow_up), level == MusicLevel.high ? findsOneWidget : findsNothing);
      if (arrow != null) expect(find.bySemanticsLabel(arrow), findsOneWidget);
    }
    expect(find.byIcon(Icons.music_note), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);

    run.narrator.hearProgress(const SongProgress(0.31, level: MusicLevel.normal, limited: true));
    await tester.pump();
    expect(find.byIcon(Icons.music_note), findsNothing);
    expect(find.bySemanticsLabel(l10n.musicHeldBack), findsOneWidget);

    await _stop(tester, run);
  });

  testWidgets('a walk is marked beside its name, as in the run log', (tester) async {
    final walk = await _startRun(tester, activity: Activity.walk);
    expect(walk.engine.activity, Activity.walk, reason: 'and the engine records it as one');
    expect(find.byIcon(Icons.directions_walk), findsOneWidget);
    await _stop(tester, walk);
  });

  testWidgets('a run carries no walk mark', (tester) async {
    final run = await _startRun(tester);
    expect(find.byIcon(Icons.directions_walk), findsNothing);
    await _stop(tester, run);
  });

  testWidgets('no GPS signal for half a minute shows a calm note, which the first fix clears', (tester) async {
    final run = await _startRun(tester);

    // Indoors: the clock runs, no fix arrives.
    for (var i = 0; i < 31; i++) {
      run._clock.now = run._clock.now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text(l10n.gpsQuiet), findsOneWidget);
    expect(find.textContaining(l10n.locationTimeStillWorks), findsNothing, reason: 'quiet, not the warning for a GPS switched off');

    await run.run(tester, 1, mps: 0);
    expect(find.text(l10n.gpsQuiet), findsNothing);

    await _stop(tester, run);
  });

  // The notification's buttons work without opening the app — including after
  // it has been swiped away, when the run carries on with no screen at all.
  testWidgets('Pause and Resume on the notification pause and resume the run', (tester) async {
    final run = await _startRun(tester);
    await run.run(tester, 30);
    expect(run.lastNotice['paused'], isFalse);

    await run.tapNotice(tester, 'pause');
    await run.run(tester, 1, mps: 0);
    expect(run.engine.phase, RunPhase.paused);
    expect(run.lastNotice['paused'], isTrue, reason: 'the button now offers Resume');
    expect(run.lastNotice['text'], startsWith('Paused'));
    expect(find.text('RESUME'), findsOneWidget, reason: 'the screen agrees');

    // The clock stands still while paused, and a fix does not resume a pause
    // the runner chose.
    final held = run.engine.elapsedSeconds;
    await run.run(tester, 20);
    expect(run.engine.phase, RunPhase.paused);
    expect(run.engine.elapsedSeconds, held);

    await run.tapNotice(tester, 'resume');
    await run.run(tester, 2);
    expect(run.engine.phase, RunPhase.running);
    expect(run.lastNotice['paused'], isFalse);

    await _stop(tester, run);
  });

  testWidgets('Stop on the notification asks first, short of the goal', (tester) async {
    final run = await _startRun(tester);
    await run.run(tester, 30);

    await run.tapNotice(tester, 'stop');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('ABORT?'), findsOneWidget, reason: 'the same question the screen asks');
    expect(run.engine.phase, RunPhase.running, reason: 'nothing ends until the runner says so');

    await tester.tap(find.text('KEEP GOING'));
    // The first frame after a route pops only starts its animation.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('ABORT?'), findsNothing);
    expect(run.engine.phase, RunPhase.running);

    await _stop(tester, run);
  });

  // A finished run used to keep the red Abort button too, relabelled "End",
  // doing exactly what Complete does — it read as if a won run could be
  // cancelled.
  testWidgets('past the goal, Complete replaces Abort — on screen and on the notification', (tester) async {
    final run = await _startRun(tester, goalSeconds: 60);
    expect(find.text('ABORT'), findsOneWidget);
    expect(run.lastNoticeOrNull?['goalReached'], isNot(isTrue));

    await run.run(tester, 70);
    expect(run.engine.goalReached, isTrue);
    expect(find.text('COMPLETE OPERATION'), findsOneWidget);
    expect(find.text('ABORT'), findsNothing);
    expect(find.text('END'), findsNothing);
    expect(find.text('PAUSE'), findsOneWidget, reason: 'running on past the goal still counts');
    expect(run.lastNotice['goalReached'], isTrue, reason: 'the notification says Complete, not Stop');

    await _stop(tester, run);
  });

  testWidgets('an unknown button is ignored, not thrown', (tester) async {
    final run = await _startRun(tester);
    await run.tapNotice(tester, 'self-destruct');
    expect(tester.takeException(), isNull);
    expect(run.engine.phase, RunPhase.running);
    await _stop(tester, run);
  });

  // A run used to live only in memory until finished, and a runner lost a
  // whole one by swiping the app away. The screen now keeps it on disk.
  testWidgets('the run in progress is saved as it goes, ready to be offered back', (tester) async {
    final run = await _startRun(tester);
    final store = run.state.activeRun;

    // Real file I/O never completes inside the fake-async zone (CLAUDE.md,
    // "Test traps"), so each second lets real time pass for the save to land.
    for (var i = 0; i < 40; i++) {
      await run.run(tester, 1);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }

    // A save is several file operations, each resuming in the fake zone, and
    // on a slow CI runner the one started at 30 s had not landed by 40 s. Let
    // it finish: pump() moves no run time. Slower still, the 15 s save was
    // still writing at 30 s, so the screen skipped that save and retries it
    // each second — which needs run time. Every tenth wait moves the run on a
    // second, so a skipped save gets its retry.
    ActiveRunSnapshot? saved;
    for (var i = 0; i < 100; i++) {
      saved = await tester.runAsync<ActiveRunSnapshot?>(store.load);
      if (saved != null && saved.record.distanceMeters > 60) break;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      if (i % 10 == 9) {
        await run.run(tester, 1);
      } else {
        await tester.pump();
      }
    }
    expect(saved, isNotNull, reason: 'saved within its first 15 seconds and kept current');
    expect(saved!.record.distanceMeters, greaterThan(60));
    expect(saved.record.missionId, run.engine.mission!.id);
    expect(run.engine.snapshot().elapsedSeconds - saved.record.elapsedSeconds, lessThan(16),
        reason: 'never more than one save interval behind');

    await _stop(tester, run);
  });
}
