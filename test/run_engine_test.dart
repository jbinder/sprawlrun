import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sprawl_run/audio/song.dart';
import 'package:sprawl_run/l10n/l10n.dart';
import 'package:sprawl_run/models/goal.dart';
import 'package:sprawl_run/models/mission.dart';
import 'package:sprawl_run/models/profile.dart';
import 'package:sprawl_run/models/run_record.dart';
import 'package:sprawl_run/services/geo.dart';
import 'package:sprawl_run/services/location_service.dart';
import 'package:sprawl_run/services/music_player.dart';
import 'package:sprawl_run/services/music_director.dart';
import 'package:sprawl_run/services/run_engine.dart';

import 'support/fakes.dart';

/// Drives a whole run in fake time.
///
/// [metersPerSecond] can vary per second so a test can slow down or sprint;
/// returning 0 simulates standing still.
class Harness {
  Harness(
    this.fake, {
    Mission? mission,
    RunGoal? goal,
    Profile profile = const Profile(),
    this.activity = Activity.run,
  }) : start = DateTime(2026, 7, 22, 19, 0) {
    location = FakeLocation();
    narrator = FakeNarrator();
    engine = RunEngine(narrator: narrator, location: location, clock: now);
    _mission = mission;
    _goal = goal ?? const RunGoal(GoalType.time, 600);
    _profile = profile;
  }

  final FakeAsync fake;
  final DateTime start;
  final Activity activity;
  late final FakeLocation location;
  late final FakeNarrator narrator;
  late final RunEngine engine;
  late final Mission? _mission;
  late final RunGoal _goal;
  late final Profile _profile;

  DateTime now() => start.add(fake.elapsed);

  void begin() {
    engine.start(mission: _mission, goal: _goal, profile: _profile, activity: activity);
    fake.flushMicrotasks();
  }

  /// Starts this harness's engine as the app does after the process died:
  /// from what was last saved of the run.
  void resume(RunRecord saved, {List<String> codexHeard = const []}) {
    engine.start(
      mission: _mission,
      goal: _goal,
      profile: _profile,
      activity: activity,
      resumeFrom: saved,
      codexHeard: codexHeard,
    );
    fake.flushMicrotasks();
  }

  /// The app being killed: the run is gone from memory, nothing is recorded.
  void die() {
    engine.abort();
    fake.flushMicrotasks();
  }

  /// Advances [seconds] of run time, emitting one fix per second — including
  /// while stationary, which is what a real GPS does.
  void runFor(int seconds, double Function(int second) metersPerSecond) {
    for (var i = 0; i < seconds; i++) {
      fake.elapse(const Duration(seconds: 1));
      location.step(now(), metersPerSecond(i));
      fake.flushMicrotasks();
    }
  }

  void steady(int seconds, double mps) => runFor(seconds, (_) => mps);

  /// Advances time without any GPS activity at all.
  void runBlind(int seconds) {
    fake.elapse(Duration(seconds: seconds));
    fake.flushMicrotasks();
  }

  RunRecord finish() {
    RunRecord? record;
    engine.finish().then((r) => record = r);
    fake.elapse(const Duration(milliseconds: 50));
    return record!;
  }
}

Mission missionWith(List<StoryBeat> beats, {List<CodexEntry> codex = const []}) => Mission(
  id: 'test',
  codex: codex,
  packId: 'test',
  order: 1,
  codename: 'TEST OP',
  title: 'Test Operation',
  location: 'Nowhere',
  brief: '',
  objective: '',
  debrief: '',
  suggestedGoal: const RunGoal(GoalType.time, 600),
  beats: beats,
);

StoryBeat beat(String id, {double? fraction, double? seconds, ChaseSpec? chase, String? codex}) => StoryBeat(
  id: id,
  trigger: BeatTrigger(fraction: fraction, seconds: seconds),
  lines: [StoryLine(speaker: 'KESTREL', text: 'line for $id')],
  chase: chase,
  unlocksCodex: codex,
);

void main() {
  group('distance tracking', () {
    test('accumulates plausible movement', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(120))..begin();
        h.steady(60, 3.0);
        // 60 fixes of 3 m each; the first establishes the origin.
        expect(h.engine.distanceMeters, closeTo(177, 3));
        expect(h.engine.elapsedSeconds, closeTo(60, 1));
      });
    });

    test('rejects fixes with unusable accuracy', () {
      fakeAsync((fake) {
        final h = Harness(fake)..begin();
        h.location.accuracy = 90;
        h.steady(30, 3.0);
        expect(h.engine.distanceMeters, 0, reason: 'every fix was too imprecise to trust');
      });
    });

    test('rejects teleports that no runner could produce', () {
      fakeAsync((fake) {
        final h = Harness(fake)..begin();
        h.steady(10, 3.0);
        final before = h.engine.distanceMeters;
        fake.elapse(const Duration(seconds: 1));
        h.location.step(h.now(), 900); // 900 m in one second
        fake.flushMicrotasks();
        expect(h.engine.distanceMeters, before);
      });
    });

    // Jitter of +/-0.9 m produces 1.8 m between consecutive fixes, under the
    // 2 m noise floor. Larger oscillation at 1 Hz is indistinguishable from
    // real movement without a second sensor, and is not claimed to be handled.
    test('treats jitter around a fixed point as standing still', () {
      fakeAsync((fake) {
        final h = Harness(fake)..begin();
        for (var i = 0; i < 60; i++) {
          fake.elapse(const Duration(seconds: 1));
          h.location.jitter(h.now(), 0.9);
          fake.flushMicrotasks();
        }
        expect(h.engine.distanceMeters, 0);
      });
    });

    test('accumulates genuinely slow movement instead of discarding it', () {
      fakeAsync((fake) {
        // 0.8 m/s is below the per-fix noise floor, but it is real movement:
        // holding the reference point until it clears the floor keeps it.
        final h = Harness(fake, goal: RunGoal.seconds(300))..begin();
        h.steady(120, 0.8);
        expect(h.engine.distanceMeters, closeTo(96, 6));
      });
    });
  });

  group('goal completion', () {
    test('a time goal completes on elapsed time and can be exceeded', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(60))..begin();
        h.steady(59, 3.0);
        expect(h.engine.goalReached, isFalse);
        h.steady(5, 3.0);
        expect(h.engine.goalReached, isTrue);
        expect(h.engine.progress, 1.0);

        // Running on past the target keeps recording.
        final atGoal = h.engine.distanceMeters;
        h.steady(30, 3.0);
        expect(h.engine.distanceMeters, greaterThan(atGoal));
      });
    });

    test('a distance goal completes on distance, not time', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.metres(300))..begin();
        h.steady(60, 3.0); // ~177 m
        expect(h.engine.goalReached, isFalse);
        h.steady(60, 3.0); // ~354 m
        expect(h.engine.goalReached, isTrue);
      });
    });

    test('finishing after the goal records a success', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(60))..begin();
        h.steady(65, 3.0);
        final record = h.finish();
        expect(record.outcome, RunOutcome.success);
        expect(record.distanceMeters, greaterThan(150));
      });
    });

    test('stopping short records a failure but keeps the distance', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(600))..begin();
        h.steady(200, 3.0);
        final record = h.finish();
        expect(record.outcome, RunOutcome.failed);
        expect(record.distanceMeters, greaterThan(500));
      });
    });

    test('a run that never really started is discarded', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(600))..begin();
        h.steady(20, 0.0);
        expect(h.finish().outcome, RunOutcome.discarded);
      });
    });
  });

  group('pausing', () {
    test('a manual pause stops the clock', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(600))..begin();
        h.steady(30, 3.0);
        h.engine.pause();
        final frozen = h.engine.elapsedSeconds;
        fake.elapse(const Duration(seconds: 60));
        expect(h.engine.elapsedSeconds, frozen);
        h.engine.resume();
        h.steady(10, 3.0);
        expect(h.engine.elapsedSeconds, closeTo(frozen + 10, 1));
      });
    });

    test('auto-pause engages when the runner stops and lifts when they move', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(3600))..begin();
        h.steady(30, 3.0);
        expect(h.engine.phase, RunPhase.running);

        h.steady(40, 0.0); // stand still past the auto-pause threshold
        expect(h.engine.phase, RunPhase.autoPaused);
        final frozen = h.engine.elapsedSeconds;

        fake.elapse(const Duration(seconds: 20));
        expect(h.engine.elapsedSeconds, frozen, reason: 'the clock is stopped while auto-paused');

        h.steady(6, 3.0);
        expect(h.engine.phase, RunPhase.running);
      });
    });

    test('auto-pause can be switched off', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          goal: RunGoal.seconds(3600),
          profile: const Profile(autoPause: false),
        )..begin();
        h.steady(30, 3.0);
        h.steady(60, 0.0);
        expect(h.engine.phase, RunPhase.running);
      });
    });
  });

  group('story beats', () {
    group('a line that can name the runner', () {
      const named = StoryLine(speaker: 'KESTREL', text: 'Good work, {callsign}.');
      final mission = missionWith([
        StoryBeat(id: 'b0', trigger: const BeatTrigger(fraction: 0), lines: const [named]),
        StoryBeat(
          id: 'b1',
          trigger: const BeatTrigger(seconds: 10),
          lines: const [StoryLine(speaker: 'SIX', text: 'Run.')],
          chase: const ChaseSpec(
            duration: Duration(seconds: 20),
            paceFactor: 0.1,
            escapedLines: [StoryLine(speaker: 'SIX', text: 'Clear, {callsign}.')],
          ),
        ),
      ]);

      List<StoryLine> heard(Profile profile) {
        late List<StoryLine> lines;
        fakeAsync((fake) {
          final h = Harness(fake, mission: mission, goal: RunGoal.seconds(600), profile: profile)..begin();
          h.steady(240, 3);
          lines = [for (final beat in h.narrator.beats) ...beat];
        });
        return lines;
      }

      test('names them by callsign, said the way they spelled it, chase lines too', () {
        final lines = heard(const Profile(callsign: 'JB', callsignSpoken: 'Jay Bee'));
        expect(lines.map((l) => l.text), containsAllInOrder(['Good work, JB.', 'Clear, JB.']));
        expect(lines.first.spoken, 'Good work, Jay Bee.');
      });

      test('calls them runner once they turn it off', () {
        final lines = heard(const Profile(callsign: 'JB', callsignSpoken: 'Jay Bee', addressByCallsign: false));
        expect(lines.map((l) => l.text), containsAllInOrder(['Good work, runner.', 'Clear, runner.']));
        expect(lines.first.spoken, 'Good work, runner.');
      });
    });

    test('the opening beat fires immediately', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          mission: missionWith([beat('b0', fraction: 0.0)]),
          goal: RunGoal.seconds(600),
        )..begin();
        fake.flushMicrotasks();
        expect(h.narrator.beats, hasLength(1));
        expect(h.engine.beatsHeard, 1);
      });
    });

    test('beats fire in order as goal progress advances', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          mission: missionWith([
            beat('b0', fraction: 0.0),
            beat('b1', fraction: 0.25),
            beat('b2', fraction: 0.5),
            beat('b3', fraction: 1.0),
          ]),
          goal: RunGoal.seconds(600),
        )..begin();

        h.steady(160, 3.0);
        expect(h.narrator.spokenText, ['line for b0', 'line for b1']);

        h.steady(160, 3.0);
        expect(h.narrator.spokenText.last, 'line for b2');

        h.steady(300, 3.0);
        expect(h.narrator.spokenText.last, 'line for b3');
      });
    });

    test('two beats due at once are spaced out, never stacked', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          // Both are due the instant the run starts.
          mission: missionWith([beat('b0', fraction: 0.0), beat('b1', fraction: 0.0)]),
          goal: RunGoal.seconds(600),
        )..begin();

        h.steady(10, 3.0);
        expect(h.narrator.beats, hasLength(1), reason: 'the second beat waits out the minimum gap');

        h.steady(60, 3.0);
        expect(h.narrator.beats, hasLength(2));
      });
    });

    test('an absolute time trigger fires on the clock regardless of progress', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          mission: missionWith([beat('b0', seconds: 120)]),
          goal: RunGoal.seconds(3600),
        )..begin();

        h.steady(110, 3.0);
        expect(h.narrator.beats, isEmpty);
        h.steady(20, 3.0);
        expect(h.narrator.beats, hasLength(1));
      });
    });

    test('codex entries unlock when their beat plays', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          mission: missionWith([beat('b0', fraction: 0.0, codex: 'cdx_test')]),
          goal: RunGoal.seconds(600),
        )..begin();
        fake.flushMicrotasks();
        expect(h.engine.codexUnlocked, ['cdx_test']);
      });
    });

    test('an interception is announced by the system voice inside the same transmission', () {
      fakeAsync((fake) {
        const entry = CodexEntry(id: 'cdx_test', title: 'The Turing Registry', category: 'LAW', body: '…');
        final h = Harness(
          fake,
          mission: missionWith([beat('b0', fraction: 0.0, codex: 'cdx_test')], codex: [entry]),
          goal: RunGoal.seconds(600),
        )..begin();
        fake.flushMicrotasks();

        final spoken = h.narrator.beats.single;
        expect(spoken, hasLength(2), reason: 'the character line, then the announcement');
        expect(spoken.first.text, 'line for b0');
        expect(spoken.last.speaker, 'SYSTEM');
        expect(spoken.last.text, contains('Intel intercepted: The Turing Registry'));
        expect(spoken.last.sfxBefore, 'unlock', reason: 'the sting rides with the line, not over the comm-open');
      });
    });

    test('an entry already in the codex is neither announced nor unlocked again', () {
      fakeAsync((fake) {
        const entry = CodexEntry(id: 'cdx_test', title: 'The Turing Registry', category: 'LAW', body: '…');
        final h = Harness(
          fake,
          mission: missionWith([beat('b0', fraction: 0.0, codex: 'cdx_test')], codex: [entry]),
          goal: RunGoal.seconds(600),
          // Heard on a previous attempt — aborted or completed, it is banked.
          profile: const Profile(unlockedCodex: {'cdx_test'}),
        );
        final events = <RunEvent>[];
        h.engine.events.listen(events.add);
        h.begin();
        fake.flushMicrotasks();

        expect(h.engine.codexUnlocked, isEmpty, reason: 'nothing new to bank');
        expect(events.whereType<CodexUnlocked>(), isEmpty, reason: 'no HUD flash');
        expect(h.narrator.beats.single, hasLength(1), reason: 'the story line only, no SYSTEM announcement');
      });
    });

    test('an entry the mission does not define is unlocked silently', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          mission: missionWith([beat('b0', fraction: 0.0, codex: 'cdx_unknown')]),
          goal: RunGoal.seconds(600),
        )..begin();
        fake.flushMicrotasks();
        expect(h.engine.codexUnlocked, ['cdx_unknown']);
        expect(h.narrator.beats.single, hasLength(1), reason: 'nothing to name, nothing to say');
      });
    });
  });

  group('music following the run', () {
    ChaseSpec spec() => ChaseSpec(
      duration: const Duration(seconds: 60),
      paceFactor: 1.2,
      pursuer: 'ICE',
    );

    test('a chase lifts the song at once, and its end lets go', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          mission: missionWith([beat('b0', fraction: 0.1, chase: spec())]),
          goal: const RunGoal(GoalType.time, 600),
          profile: const Profile(music: 'neon_pursuit'),
        );
        h.begin();
        h.runFor(90, (_) => 3);
        expect(h.engine.activeChase, isNotNull);
        expect(h.narrator.musicLevels, [(MusicLevel.high, true)]);
        h.runFor(90, (_) => 4);
        expect(h.engine.activeChase, isNull);
        expect(h.narrator.musicLevels.last, (MusicLevel.normal, false));
        h.die();
      });
    });

    test('the goal gets its lift', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          goal: const RunGoal(GoalType.time, 60),
          profile: const Profile(music: 'neon_pursuit'),
        );
        h.begin();
        h.runFor(70, (_) => 3);
        expect(h.narrator.musicLevels.first, (MusicLevel.high, true));
        h.die();
      });
    });

    test('with the switch off the song plays straight, chases included', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          mission: missionWith([beat('b0', fraction: 0.1, chase: spec())]),
          goal: const RunGoal(GoalType.time, 300),
          profile: const Profile(music: 'neon_pursuit', musicFollowsEffort: false),
        );
        h.begin();
        h.runFor(320, (_) => 3);
        expect(h.engine.goalReached, isTrue);
        expect(h.narrator.musicLevels, isEmpty);
        h.die();
      });
    });

    group('whatever measures the speed', () {
      const usual = 3.5;

      ({FakeNarrator narrator, FakeLocation gps, FakeSteps steps, DateTime Function() now}) begin(
        FakeAsync fake, {
        LocationReadiness readiness = LocationReadiness.ready,
        bool countSteps = false,
      }) {
        final narrator = FakeNarrator();
        final gps = FakeLocation(readiness: readiness);
        final steps = FakeSteps();
        final started = DateTime(2026, 7, 22, 19);
        DateTime now() => started.add(fake.elapsed);
        RunEngine(narrator: narrator, location: gps, stepSource: steps, clock: now).start(
          goal: const RunGoal(GoalType.time, 3600),
          profile: Profile(music: 'neon_pursuit', autoPause: false, countSteps: countSteps, heightCm: 180),
          usualSpeed: usual,
        );
        fake.flushMicrotasks();
        steps.take(0);
        fake.flushMicrotasks();
        return (narrator: narrator, gps: gps, steps: steps, now: now);
      }

      test('GPS: easing off thins the song out', () {
        fakeAsync((fake) {
          final run = begin(fake);
          for (var i = 0; i < 100; i++) {
            fake.elapse(const Duration(seconds: 1));
            run.gps.step(run.now(), 1.5);
            fake.flushMicrotasks();
          }
          expect(run.narrator.musicLevels.single.$1, MusicLevel.low);
        });
      });

      test('GPS: holding the usual pace leaves it alone', () {
        fakeAsync((fake) {
          final run = begin(fake);
          for (var i = 0; i < 120; i++) {
            fake.elapse(const Duration(seconds: 1));
            run.gps.step(run.now(), usual);
            fake.flushMicrotasks();
          }
          expect(run.narrator.musicLevels, isEmpty);
        });
      });

      test('GPS: a poor signal accepting a fix every few seconds is not easing off', () {
        fakeAsync((fake) {
          final run = begin(fake);
          // A 10.5 m step to clear, so only every fourth fix moves the run.
          run.gps.accuracy = 30;
          for (var i = 0; i < 180; i++) {
            fake.elapse(const Duration(seconds: 1));
            run.gps.step(run.now(), usual * 0.94);
            fake.flushMicrotasks();
          }
          expect(run.narrator.musicLevels, isEmpty);
        });
      });

      test('GPS: with a poor signal, stopping still thins the song out', () {
        fakeAsync((fake) {
          final run = begin(fake);
          run.gps.accuracy = 30;
          for (var i = 0; i < 60; i++) {
            fake.elapse(const Duration(seconds: 1));
            run.gps.step(run.now(), usual);
            fake.flushMicrotasks();
          }
          for (var i = 0; i < 100; i++) {
            fake.elapse(const Duration(seconds: 1));
            run.gps.step(run.now(), 0);
            fake.flushMicrotasks();
          }
          expect(run.narrator.musicLevels.single.$1, MusicLevel.low);
        });
      });

      test('steps with no GPS: easing off thins the song out', () {
        fakeAsync((fake) {
          final run = begin(fake, readiness: LocationReadiness.gpsDisabled, countSteps: true);
          for (var i = 0; i < 100; i++) {
            fake.elapse(const Duration(seconds: 1));
            run.steps.take(1); // A walking cadence, well under the usual pace.
            fake.flushMicrotasks();
          }
          expect(run.narrator.musicLevels.single.$1, MusicLevel.low);
        });
      });

      test('steps with no GPS: a running cadence leaves it alone', () {
        fakeAsync((fake) {
          final run = begin(fake, readiness: LocationReadiness.gpsDisabled, countSteps: true);
          for (var i = 0; i < 120; i++) {
            fake.elapse(const Duration(seconds: 1));
            run.steps.take(3);
            fake.flushMicrotasks();
          }
          expect(run.narrator.musicLevels.where((l) => l.$1 == MusicLevel.low), isEmpty);
        });
      });

      test('steps with no GPS: a walk the counter reports in bursts does not lift the song', () {
        fakeAsync((fake) {
          final run = begin(fake, readiness: LocationReadiness.gpsDisabled, countSteps: true);
          // Two steps a second, held back and handed over in two readings close
          // together, which read as 500 steps a minute between them.
          for (var i = 0; i < 12; i++) {
            fake.elapse(const Duration(seconds: 17));
            run.steps.take(9);
            fake.flushMicrotasks();
            fake.elapse(const Duration(seconds: 3));
            run.steps.take(31);
            fake.flushMicrotasks();
          }
          expect(run.narrator.musicLevels.where((l) => l.$1 == MusicLevel.high), isEmpty);
        });
      });

      test('steps with no GPS: more steps a minute than anyone takes is no cadence', () {
        fakeAsync((fake) {
          final run = begin(fake, readiness: LocationReadiness.gpsDisabled, countSteps: true);
          for (var i = 0; i < 30; i++) {
            fake.elapse(const Duration(seconds: 6));
            run.steps.take(30);
            fake.flushMicrotasks();
          }
          expect(run.narrator.musicLevels.where((l) => l.$1 == MusicLevel.high), isEmpty);
        });
      });

      test('a change of level is kept with the run, with what called for it', () {
        fakeAsync((fake) {
          final narrator = FakeNarrator();
          final gps = FakeLocation();
          final started = DateTime(2026, 7, 22, 19);
          DateTime now() => started.add(fake.elapsed);
          final engine = RunEngine(narrator: narrator, location: gps, clock: now)
            ..start(
              goal: const RunGoal(GoalType.time, 3600),
              profile: const Profile(music: 'neon_pursuit', autoPause: false),
              usualSpeed: usual,
            );
          fake.flushMicrotasks();
          for (var i = 0; i < 100; i++) {
            fake.elapse(const Duration(seconds: 1));
            gps.step(now(), 1.5);
            fake.flushMicrotasks();
          }
          final change = engine.musicChanges.single;
          expect(change.level, MusicLevel.low);
          expect(change.cause, MusicCause.gps);
          expect(change.speedMps, inExclusiveRange(0.65, usual * MusicDirector.lowBelow));
          // Past the first minute, when pace starts being judged.
          expect(change.atSeconds, inInclusiveRange(MusicDirector.warmUpSeconds, MusicDirector.warmUpSeconds + 25));

          final kept = RunRecord.fromJson(engine.snapshot().toJson()).music.single;
          expect((kept.level, kept.cause), (MusicLevel.low, MusicCause.gps));
        });
      });

      test('a run from before level changes were kept has none, and an unknown one is left out', () {
        fakeAsync((fake) {
          final engine = RunEngine(narrator: FakeNarrator(), location: FakeLocation(), clock: () => DateTime(2026, 7, 22))
            ..start(goal: const RunGoal(GoalType.time, 3600), profile: const Profile());
          fake.flushMicrotasks();
          final json = engine.snapshot().toJson();
          expect(json.containsKey('music'), isFalse);
          expect(RunRecord.fromJson(json).music, isEmpty);
          json['music'] = [
            [12.0, 'high', 'steps', 3.4],
            [20.0, 'louder', 'gps', 3.0],
            'nonsense',
          ];
          expect(RunRecord.fromJson(json).music.single.cause, MusicCause.steps);
        });
      });

      test('neither: not knowing the speed does not read as standing still', () {
        fakeAsync((fake) {
          final run = begin(fake, readiness: LocationReadiness.gpsDisabled);
          fake.elapse(const Duration(seconds: 300));
          expect(run.narrator.musicLevels, isEmpty);
        });
      });

      test('GPS lost part way holds the level rather than dropping it', () {
        fakeAsync((fake) {
          final run = begin(fake);
          for (var i = 0; i < 60; i++) {
            fake.elapse(const Duration(seconds: 1));
            run.gps.step(run.now(), usual);
            fake.flushMicrotasks();
          }
          fake.elapse(const Duration(seconds: 300));
          expect(run.narrator.musicLevels, isEmpty);
        });
      });
    });

    test('a run plays its queue and records the song it opened with', () {
      fakeAsync((fake) {
        final narrator = FakeNarrator();
        final engine = RunEngine(narrator: narrator, location: FakeLocation());
        engine.start(
          goal: const RunGoal(GoalType.time, 600),
          profile: const Profile(music: Profile.shuffleMusic),
          musicQueue: const ['cold_boot', 'undercity'],
        );
        fake.flushMicrotasks();
        expect(narrator.musicQueue, ['cold_boot', 'undercity']);
        expect(engine.snapshot().song, 'cold_boot');
        engine.abort();
        fake.flushMicrotasks();
      });
    });

    test('a run without a song records none, and a chosen song by its name', () {
      fakeAsync((fake) {
        final none = RunEngine(narrator: FakeNarrator(), location: FakeLocation());
        none.start(goal: const RunGoal(GoalType.time, 600), profile: const Profile(music: Profile.ambientMusic));
        fake.flushMicrotasks();
        expect(none.snapshot().song, isNull);
        none.abort();

        final chosen = RunEngine(narrator: FakeNarrator(), location: FakeLocation());
        chosen.start(goal: const RunGoal(GoalType.time, 600), profile: const Profile(music: 'undercity'));
        fake.flushMicrotasks();
        expect(chosen.snapshot().song, 'undercity');
        chosen.abort();
        fake.flushMicrotasks();
      });
    });

    test('the engine knows what is being heard, and forgets it when the music stops', () {
      fakeAsync((fake) {
        final narrator = FakeNarrator();
        final engine = RunEngine(narrator: narrator, location: FakeLocation());
        engine.start(goal: const RunGoal(GoalType.time, 600), profile: const Profile(music: Profile.shuffleMusic));
        fake.flushMicrotasks();
        narrator.hearSong('cold_boot');
        fake.flushMicrotasks();
        expect(engine.currentSong, 'cold_boot');
        narrator.hearSong('undercity');
        fake.flushMicrotasks();
        expect(engine.currentSong, 'undercity');
        narrator.hearSong(null);
        fake.flushMicrotasks();
        expect(engine.currentSong, isNull);
        engine.abort();
        fake.flushMicrotasks();
      });
    });

    test('the engine follows how far through the song it is', () {
      fakeAsync((fake) {
        final narrator = FakeNarrator();
        final engine = RunEngine(narrator: narrator, location: FakeLocation());
        engine.start(goal: const RunGoal(GoalType.time, 600), profile: const Profile(music: 'undercity'));
        fake.flushMicrotasks();
        narrator.hearProgress(const SongProgress(0.4, level: MusicLevel.low));
        fake.flushMicrotasks();
        expect(engine.songProgress.value, const SongProgress(0.4, level: MusicLevel.low));
        engine.abort();
        fake.flushMicrotasks();
        expect(engine.songProgress.value, isNull);
      });
    });

    test('with no song, nothing is asked of the player', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: const RunGoal(GoalType.time, 60));
        h.begin();
        h.runFor(70, (_) => 3);
        expect(h.narrator.musicLevels, isEmpty);
        h.die();
      });
    });
  });

  group('chases', () {
    ChaseSpec chase({double paceFactor = 1.2, int seconds = 60}) => ChaseSpec(
      duration: Duration(seconds: seconds),
      paceFactor: paceFactor,
      pursuer: 'TEST DRONE',
      escapedLines: const [StoryLine(speaker: 'SIX', text: 'escaped')],
      caughtLines: const [StoryLine(speaker: 'SIX', text: 'caught')],
    );

    test('speeding up during the window escapes', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          mission: missionWith([beat('b0', fraction: 0.2, chase: chase())]),
          goal: RunGoal.seconds(1200),
        )..begin();

        h.steady(250, 3.0); // establish a 3 m/s baseline, then the beat fires
        expect(h.engine.activeChase, isNotNull);

        h.steady(70, 4.2); // 40% faster than baseline, well over the 1.2 factor
        expect(h.engine.activeChase, isNull);
        expect(h.engine.chasesEvaded, 1);
        expect(h.engine.chasesTotal, 1);
        expect(h.narrator.spokenText, contains('escaped'));
        final ending = h.narrator.beats.singleWhere((b) => b.first.text.startsWith('Pursuit over'));
        expect(ending.map((l) => l.text), ['Pursuit over. You got away.', 'escaped'], reason: 'the outcome, then the story');
        expect(ending.first.speaker, 'SYSTEM');
        expect(ending.first.sfxBefore, 'chase_clear', reason: 'with the line, or the comm-open cuts it off');
      });
    });

    group('on a walk', () {
      Harness walk(FakeAsync fake) => Harness(
        fake,
        mission: missionWith([beat('b0', fraction: 0.2, chase: chase())]),
        goal: RunGoal.seconds(1200),
        activity: Activity.walk,
      )..begin();

      test('a brisk walk escapes, measured against the walker\'s own pace', () {
        fakeAsync((fake) {
          final h = walk(fake);
          h.steady(250, 1.4); // an ordinary walking pace
          expect(h.engine.activeChase, isNotNull);
          // 1.2 × 1.4 m/s. Judged on the running floor of 1.9 m/s, this
          // would need a jog of 2.3 m/s and every walker would be caught.
          h.steady(70, 1.8);
          expect(h.engine.chasesEvaded, 1);
          expect(h.engine.snapshot().activity, Activity.walk);
        });
      });

      test('and strolling on is still caught', () {
        fakeAsync((fake) {
          final h = walk(fake);
          h.steady(250, 1.4);
          h.steady(70, 1.4);
          expect(h.engine.chasesTotal, 1);
          expect(h.engine.chasesEvaded, 0);
        });
      });
    });

    test('holding the same pace is not enough', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          mission: missionWith([beat('b0', fraction: 0.2, chase: chase())]),
          goal: RunGoal.seconds(1200),
        )..begin();

        h.steady(250, 3.0);
        expect(h.engine.activeChase, isNotNull);

        h.steady(70, 3.0);
        expect(h.engine.chasesEvaded, 0);
        expect(h.engine.chasesTotal, 1);
        expect(h.narrator.spokenText, contains('caught'));
        final ending = h.narrator.beats.singleWhere((b) => b.first.text.startsWith('Pursuit over'));
        expect(ending.map((l) => l.text), ['Pursuit over. You were caught.', 'caught']);
        expect(ending.first.sfxBefore, 'chase_failed');
      });
    });

    test('the target scales to the runner, not to an absolute speed', () {
      // A slow runner and a fast runner should face a chase of equal difficulty.
      double requiredFor(double baselineMps) {
        late double required;
        fakeAsync((fake) {
          final h = Harness(
            fake,
            mission: missionWith([beat('b0', fraction: 0.2, chase: chase(paceFactor: 1.2))]),
            goal: RunGoal.seconds(1200),
          )..begin();
          h.steady(250, baselineMps);
          required = h.engine.activeChase!.requiredMeters;
        });
        return required;
      }

      final slow = requiredFor(2.2);
      final fast = requiredFor(4.0);
      expect(fast, greaterThan(slow));
      // Both are 60 s at 1.2x their own pace.
      expect(slow, closeTo(2.2 * 1.2 * 60, 12));
      expect(fast, closeTo(4.0 * 1.2 * 60, 20));
    });

    test('chases can be switched off entirely', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          mission: missionWith([beat('b0', fraction: 0.2, chase: chase())]),
          goal: RunGoal.seconds(1200),
          profile: const Profile(chasesEnabled: false),
        )..begin();

        h.steady(300, 3.0);
        expect(h.engine.activeChase, isNull);
        expect(h.engine.chasesTotal, 0);
        expect(h.narrator.spokenText, ['line for b0'], reason: 'a pursuit that will not come is not announced');
      });
    });

    group('the announcement', () {
      Harness opening(FakeAsync fake, {int seconds = 75, Profile profile = const Profile()}) => Harness(
        fake,
        mission: missionWith([beat('b0', fraction: 0.0, chase: chase(seconds: seconds))]),
        goal: RunGoal.seconds(1200),
        profile: profile,
      )..begin();

      test('closes the transmission, and the clock starts only once it has been said', () {
        fakeAsync((fake) {
          final h = opening(fake);
          fake.elapse(const Duration(seconds: 3)); // the story line and half the warning
          final lines = h.narrator.beats.single;
          expect(lines.map((l) => l.text), ['line for b0', 'Pursuit. Push hard for 75 seconds.']);
          expect(lines.last.speaker, 'SYSTEM');
          expect(lines.last.sfxBefore, 'chase_start');
          expect(h.engine.activeChase, isNull);

          fake.elapse(const Duration(seconds: 2));
          expect(h.engine.activeChase!.startedAtElapsed, greaterThanOrEqualTo(4));
          h.die();
        });
      });

      test('gives whole minutes as minutes', () {
        for (final (seconds, said) in [(60, '1 minute'), (90, '90 seconds'), (120, '2 minutes')]) {
          fakeAsync((fake) {
            final h = opening(fake, seconds: seconds);
            fake.flushMicrotasks();
            expect(h.narrator.spokenText.last, 'Pursuit. Push hard for $said.');
            h.die();
          });
        }
      });

      test('a run paused while it is said still gets the pursuit, in full', () {
        fakeAsync((fake) {
          final h = opening(fake);
          fake.elapse(const Duration(seconds: 3));
          h.engine.pause();
          fake.elapse(const Duration(minutes: 5));
          expect(h.engine.activeChase, isNotNull);
          h.engine.resume();
          h.steady(60, 3.0);
          expect(h.engine.activeChase, isNotNull, reason: 'the pause is not pursuit time');
          h.steady(20, 3.0);
          expect(h.engine.activeChase, isNull);
          h.die();
        });
      });

      test('a run ended while it is said opens no pursuit', () {
        fakeAsync((fake) {
          final h = opening(fake);
          fake.elapse(const Duration(seconds: 3));
          unawaited(h.engine.finish());
          fake.elapse(const Duration(seconds: 10));
          expect(h.engine.chasesTotal, 0);
        });
      });

      test('says how it ended even when the pack has nothing to add', () {
        fakeAsync((fake) {
          const silent = ChaseSpec(duration: Duration(seconds: 30), paceFactor: 0.1);
          final h = Harness(
            fake,
            mission: missionWith([beat('b0', fraction: 0.0, chase: silent)]),
            goal: RunGoal.seconds(1200),
          )..begin();
          h.steady(60, 3.0);
          expect(h.narrator.spokenText.last, 'Pursuit over. You got away.');
          h.die();
        });
      });
    });

    test('no story beat interrupts an active chase', () {
      fakeAsync((fake) {
        final h = Harness(
          fake,
          mission: missionWith([
            beat('b0', fraction: 0.0, chase: chase(seconds: 120)),
            beat('b1', fraction: 0.05),
          ]),
          goal: RunGoal.seconds(1200),
        )..begin();

        h.steady(90, 3.0);
        expect(h.engine.activeChase, isNotNull);
        expect(h.narrator.spokenText, isNot(contains('line for b1')));
      });
    });
  });

  group('snapshot', () {
    test('is the run so far, as finishing now would record it, and ends nothing', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(1800))..begin();
        h.steady(300, 3.0);

        final snap = h.engine.snapshot();
        expect(snap.distanceMeters, closeTo(900, 30));
        expect(snap.elapsedSeconds, closeTo(300, 2), reason: 'counts the segment still open');
        expect(snap.outcome, RunOutcome.failed, reason: 'short of the goal, like finishing now');
        expect(snap.trace, isNotEmpty);
        expect(h.engine.phase, RunPhase.running, reason: 'a snapshot must not stop the run');

        h.steady(60, 3.0);
        expect(h.engine.distanceMeters, greaterThan(snap.distanceMeters), reason: 'the run carries on');
        expect(snap.id, h.engine.snapshot().id, reason: 'every snapshot of one run is the same run');
      });
    });

    test('a run past its goal snapshots as a success', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(120))..begin();
        h.steady(150, 3.0);
        expect(h.engine.snapshot().outcome, RunOutcome.success);
      });
    });
  });

  // A Sony battery manager killed a foreground-service run at 4.6 of 5 km on
  // 2026-11-01. The snapshot survived; there was no way to carry on from it.
  group('resuming after the process died', () {
    test('carries on from the snapshot: same run, same clock, beats not repeated', () {
      fakeAsync((fake) {
        final mission = missionWith([beat('b0', fraction: 0), beat('b1', fraction: 0.5)]);
        final first = Harness(fake, mission: mission, goal: RunGoal.seconds(600))..begin();
        first.steady(120, 3.0);
        final saved = first.engine.snapshot();
        first.die();

        fake.elapse(const Duration(minutes: 10)); // the runner restarts the app

        final h = Harness(fake, mission: mission, goal: RunGoal.seconds(600))..resume(saved);
        expect(h.engine.elapsedSeconds, closeTo(saved.elapsedSeconds, 0.01), reason: 'the gap is not run time');
        expect(h.engine.distanceMeters, saved.distanceMeters);
        expect(h.engine.snapshot().id, saved.id, reason: 'it saves over its own copy');
        expect(h.engine.trace, hasLength(saved.trace.length));
        expect(h.narrator.spokenText.first, l10n.spokenRunResumed);

        h.steady(200, 3.0);
        expect(h.narrator.spokenText, isNot(contains('line for b0')), reason: 'heard before the phone killed it');
        expect(h.narrator.spokenText, contains('line for b1'), reason: 'due at 300 s of run time');
        expect(h.engine.elapsedSeconds, closeTo(320, 2));
        // The first fix after the gap starts the GPS over: no straight line
        // across ten minutes of not knowing.
        expect(h.engine.distanceMeters, closeTo(saved.distanceMeters + 199 * 3, 10));
        expect(h.engine.beatsHeard, 2);
      });
    });

    test('a run that had already met its goal comes back met', () {
      fakeAsync((fake) {
        final first = Harness(fake, goal: RunGoal.seconds(120))..begin();
        first.steady(150, 3.0);
        final saved = first.engine.snapshot();
        first.die();

        final h = Harness(fake, goal: RunGoal.seconds(120))..resume(saved);
        expect(h.engine.goalReached, isTrue);
        h.steady(10, 3.0);
        expect(h.engine.story.where((e) => e.kind == StoryEventKind.goal), hasLength(1));
      });
    });

    test('a split already read out is not read again', () {
      fakeAsync((fake) {
        final first = Harness(fake, goal: RunGoal.seconds(3600))..begin();
        first.steady(400, 3.0); // past the first kilometre
        final saved = first.engine.snapshot();
        first.die();

        final h = Harness(fake, goal: RunGoal.seconds(3600))..resume(saved);
        h.steady(60, 3.0);
        expect(h.narrator.spokenText.where((t) => t.startsWith('Kilometre 1.')), isEmpty);
        h.steady(300, 3.0);
        expect(h.narrator.spokenText.where((t) => t.startsWith('Kilometre 2.')), hasLength(1));
      });
    });

    test('a pursuit the phone cut short is run again in full, and counted once', () {
      fakeAsync((fake) {
        final pursuit = ChaseSpec(
          duration: const Duration(seconds: 60),
          paceFactor: 1.2,
          pursuer: 'TEST DRONE',
          escapedLines: const [StoryLine(speaker: 'SIX', text: 'escaped')],
          caughtLines: const [StoryLine(speaker: 'SIX', text: 'caught')],
        );
        final mission = missionWith([beat('b0', fraction: 0.2, chase: pursuit)]);
        final first = Harness(fake, mission: mission, goal: RunGoal.seconds(1200))..begin();
        first.steady(250, 3.0);
        expect(first.engine.activeChase, isNotNull);
        first.steady(20, 3.0);
        final saved = first.engine.snapshot();
        first.die();

        final h = Harness(fake, mission: mission, goal: RunGoal.seconds(1200))..resume(saved);
        expect(h.engine.chasesTotal, 0, reason: 'neither escaped nor caught: the phone was');
        h.steady(5, 3.0); // the resume line ends, and the pursuit is announced again
        expect(h.narrator.beats.first.last.text, 'Pursuit. Push hard for 1 minute.');
        expect(h.engine.activeChase, isNotNull, reason: 'the pursuit starts again');
        expect(h.engine.chasesTotal, 1);

        h.steady(70, 4.2);
        expect(h.engine.chasesEvaded, 1);
        expect(h.engine.story.where((e) => e.kind == StoryEventKind.chaseStarted), hasLength(1));
      });
    });

    test('intel heard before the phone killed it is kept', () {
      fakeAsync((fake) {
        final mission = missionWith(
          [beat('b0', fraction: 0, codex: 'cdx_a')],
          codex: const [CodexEntry(id: 'cdx_a', title: 'A', category: 'PLACES', body: 'a')],
        );
        final first = Harness(fake, mission: mission, goal: RunGoal.seconds(600))..begin();
        first.steady(30, 3.0);
        final saved = first.engine.snapshot();
        final heard = List.of(first.engine.codexUnlocked);
        first.die();

        final h = Harness(fake, mission: mission, goal: RunGoal.seconds(600))..resume(saved, codexHeard: heard);
        expect(h.engine.codexUnlocked, ['cdx_a']);
      });
    });
  });

  group('splits', () {
    List<SplitReached> splitsOf(Harness h) {
      final seen = <SplitReached>[];
      h.engine.events.listen((e) {
        if (e is SplitReached) seen.add(e);
      });
      return seen;
    }

    test('each kilometre is read out, with its own time', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(1800))..begin();
        final splits = splitsOf(h);

        // 3 m/s is 333 seconds a kilometre.
        h.steady(700, 3.0);
        fake.flushMicrotasks();

        expect(splits.map((s) => s.count), [1, 2]);
        for (final s in splits) {
          expect(s.splitSeconds, closeTo(333, 3));
        }
        // The exact seconds depend on where the first fix lands, so the shape
        // is what is pinned here; the wording itself is split_readout_test's.
        final said = h.narrator.spokenText.where((t) => t.startsWith('Kilometre')).toList();
        expect(said, hasLength(2));
        expect(said[0], matches(RegExp(r'^Kilometre 1\. Split 5 minutes \d+\. Total 5 minutes \d+\.$')));
        expect(said[1], matches(RegExp(r'^Kilometre 2\. Split 5 minutes \d+\. Total 11 minutes \d+\.$')));
        expect(h.narrator.beats.expand((b) => b).every((l) => l.speaker == 'SYSTEM'), isTrue);
      });
    });

    test('in miles for a runner who uses them', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(1800), profile: const Profile(units: UnitSystem.imperial))
          ..begin();
        final splits = splitsOf(h);

        h.steady(600, 3.0); // 1.8 km: past one mile, short of two
        fake.flushMicrotasks();

        expect(splits.map((s) => s.count), [1]);
        expect(splits.single.metric, isFalse);
        expect(h.narrator.spokenText.single, startsWith('Mile 1.'));
      });
    });

    test('on a mission too, when the story is quiet', () {
      fakeAsync((fake) {
        final h = Harness(fake, mission: missionWith(const []), goal: RunGoal.seconds(1800))..begin();
        final splits = splitsOf(h);

        h.steady(700, 3.0);
        fake.flushMicrotasks();

        expect(splits.map((s) => s.count), [1, 2]);
        expect(h.narrator.spokenText.where((t) => t.startsWith('Kilometre')), hasLength(2));
      });
    });

    test('on a mission, held through a pursuit and timed as it was run', () {
      fakeAsync((fake) {
        // The pursuit opens at 300 s and lasts two minutes; at 3 m/s the first
        // kilometre falls at about 333 s, right in the middle of it.
        final pursuit = ChaseSpec(
          duration: const Duration(seconds: 120),
          paceFactor: 1.2,
          pursuer: 'TEST DRONE',
          escapedLines: const [StoryLine(speaker: 'SIX', text: 'escaped')],
          caughtLines: const [StoryLine(speaker: 'SIX', text: 'caught')],
        );
        final h = Harness(
          fake,
          mission: missionWith([beat('b0', fraction: 0.25, chase: pursuit)]),
          goal: RunGoal.seconds(1200),
        )..begin();
        final splits = splitsOf(h);

        h.steady(360, 3.0);
        fake.flushMicrotasks();
        expect(h.engine.activeChase, isNotNull);
        expect(splits.map((s) => s.count), [1], reason: 'the crossing is still seen on screen');
        expect(h.narrator.spokenText.where((t) => t.startsWith('Kilometre')), isEmpty,
            reason: 'nothing talks over the pursuit');

        h.steady(120, 3.0);
        fake.flushMicrotasks();
        expect(h.engine.activeChase, isNull);
        final said = h.narrator.spokenText.where((t) => t.startsWith('Kilometre')).toList();
        expect(said, hasLength(1), reason: 'read out once the pursuit and its lines are over');
        expect(said.single, matches(RegExp(r'^Kilometre 1\. Split 5 minutes \d+\.')),
            reason: 'timed at the crossing, not when it could finally be said');
        expect(h.narrator.spokenText.indexOf('caught'), lessThan(h.narrator.spokenText.indexOf(said.single)),
            reason: 'after the pursuit\'s own lines, not before');
      });
    });

    test('silent when switched off', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(1800), profile: const Profile(splitsEnabled: false))..begin();
        final splits = splitsOf(h);
        h.steady(700, 3.0);
        fake.flushMicrotasks();
        expect(splits, isEmpty);
        expect(h.narrator.spokenText, isEmpty);
      });
    });

    test('a jump across two boundaries is one readout, not a backlog', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(1800))..begin();
        final splits = splitsOf(h);

        h.steady(60, 3.0);
        // A burst of distance between two ticks — a GPS jump, say.
        h.engine.distanceMeters = 2500;
        h.steady(1, 3.0);
        fake.flushMicrotasks();

        expect(splits.map((s) => s.count), [2], reason: 'where the runner is now, said once');
        expect(h.narrator.spokenText.where((t) => t.startsWith('Kilometre')), hasLength(1));
      });
    });

    test('nothing during an auto-pause, and the pause does not count toward the split', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(3600))..begin();
        final splits = splitsOf(h);

        h.steady(200, 3.0); // 600 m
        h.steady(120, 0); // stopped long enough to auto-pause
        h.steady(150, 3.0); // on past the kilometre
        fake.flushMicrotasks();

        expect(splits.map((s) => s.count), [1]);
        expect(splits.single.splitSeconds, lessThan(400), reason: 'the stopped minutes are not in it');
      });
    });
  });

  group('degraded conditions', () {
    test('a run still starts with no location permission', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(600));
        h.location.readiness = LocationReadiness.denied;
        h.begin();

        h.runBlind(120);
        expect(h.engine.phase, RunPhase.running, reason: 'no fixes means auto-pause cannot be trusted');
        expect(h.engine.elapsedSeconds, closeTo(120, 1));
        expect(h.engine.distanceMeters, 0);
      });
    });

    test('a time-goal mission completes without a single fix', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(60));
        h.location.readiness = LocationReadiness.serviceDisabled;
        h.begin();

        h.runBlind(65);
        expect(h.engine.goalReached, isTrue);
      });
    });

    test('GPS switched off mid-run tells the runner rather than going quiet', () {
      fakeAsync((fake) {
        // Battery-saver location mode switches the GPS provider off while
        // leaving network location on, so `prepare` reports everything ready and
        // the stream simply stops. Before this was reported, a two-hour run
        // recorded as time-only with nothing on screen to explain it.
        final h = Harness(fake, goal: RunGoal.seconds(600))..begin();
        final seen = <LocationReadiness>[];
        h.engine.events.listen((e) {
          if (e is LocationTrouble) seen.add(e.readiness);
        });

        h.steady(20, 3.0);
        final recorded = h.engine.distanceMeters;
        expect(recorded, greaterThan(0));

        h.location.fail(LocationReadiness.gpsDisabled);
        fake.flushMicrotasks();

        expect(seen, [LocationReadiness.gpsDisabled]);
        expect(h.engine.phase, RunPhase.running, reason: 'a time goal is still playable');

        // And the run carries on, keeping what it already measured.
        h.runBlind(60);
        expect(h.engine.distanceMeters, recorded);
        expect(h.engine.elapsedSeconds, closeTo(80, 1));
      });
    });

    test('half a minute without a fix is quiet GPS, not trouble, and the first fix ends it', () {
      fakeAsync((fake) {
        // Indoors: location is on and allowed, the stream is open, and no
        // fix ever comes. A real run on 2026-10-31 went 25 minutes like this
        // with nothing on screen but the ≈ on its distance.
        final h = Harness(fake, goal: RunGoal.seconds(1500))..begin();
        h.runBlind(29);
        expect(h.engine.gpsQuiet, isFalse, reason: 'a cold start outdoors can take this long');
        h.runBlind(2);
        expect(h.engine.gpsQuiet, isTrue);

        h.steady(1, 3.0);
        expect(h.engine.gpsQuiet, isFalse, reason: 'a fix arrived');
        h.runBlind(31);
        expect(h.engine.gpsQuiet, isTrue, reason: 'and the signal went again');

        h.location.fail(LocationReadiness.gpsDisabled);
        fake.flushMicrotasks();
        expect(h.engine.gpsQuiet, isFalse, reason: 'the warning for a disabled GPS says it instead');
        h.engine.abort();
        fake.flushMicrotasks();
      });
    });

    test('steady fixes never read as quiet', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(600))..begin();
        h.steady(180, 3.0);
        expect(h.engine.gpsQuiet, isFalse);
      });
    });

    test('the warning clears when GPS comes back mid-run', () {
      fakeAsync((fake) {
        // Found on a real run: the warning appeared when GPS was switched off
        // and then stayed for the rest of the run even though fixes resumed.
        final h = Harness(fake, goal: RunGoal.seconds(600))..begin();
        final seen = <Object>[];
        h.engine.events.listen((e) {
          if (e is LocationTrouble || e is LocationRestored) seen.add(e);
        });

        h.location.fail(LocationReadiness.gpsDisabled);
        fake.flushMicrotasks();
        expect(seen, hasLength(1));
        expect(seen.single, isA<LocationTrouble>());

        h.steady(10, 3.0);
        expect(seen, hasLength(2));
        expect(seen.last, isA<LocationRestored>(), reason: 'fixes are arriving again');
        expect(h.engine.distanceMeters, greaterThan(0));
      });
    });

    test('an inaccurate fix still counts as the provider coming back', () {
      fakeAsync((fake) {
        // The warning says no fixes are arriving, not that they are poor, so a
        // fix too rough to record still means the trouble is over.
        final h = Harness(fake, goal: RunGoal.seconds(600))..begin();
        final seen = <Object>[];
        h.engine.events.listen((e) {
          if (e is LocationRestored) seen.add(e);
        });

        h.location.fail(LocationReadiness.gpsDisabled);
        fake.flushMicrotasks();
        h.location.emitRaw(GeoFix(lat: 52.52, lon: 13.4, timestamp: h.now(), accuracy: 9999));
        fake.flushMicrotasks();

        expect(seen, hasLength(1));
      });
    });

    test('the provider complaining twice warns once', () {
      fakeAsync((fake) {
        final h = Harness(fake, goal: RunGoal.seconds(600))..begin();
        final seen = <Object>[];
        h.engine.events.listen((e) {
          if (e is LocationTrouble) seen.add(e);
        });

        h.location.fail(LocationReadiness.gpsDisabled);
        h.location.fail(LocationReadiness.gpsDisabled);
        fake.flushMicrotasks();

        expect(seen, hasLength(1));
      });
    });

    test('location switched on part-way through a run is noticed', () {
      fakeAsync((fake) {
        // `prepare` said no, so the run started warned — but the fix stream is
        // subscribed anyway, because the runner can fix it from the shade
        // without ever leaving the run screen.
        final h = Harness(fake, goal: RunGoal.seconds(600));
        h.location.readiness = LocationReadiness.serviceDisabled;
        h.begin();
        final seen = <Object>[];
        h.engine.events.listen((e) {
          if (e is LocationRestored) seen.add(e);
        });

        h.runBlind(30);
        expect(seen, isEmpty, reason: 'nothing has arrived yet');

        h.steady(10, 3.0);
        expect(seen, hasLength(1));
        expect(h.engine.distanceMeters, greaterThan(0), reason: 'and it records from then on');
      });
    });

    test('a passing fix error is not dressed up as a dead GPS', () {
      fakeAsync((fake) {
        // A banner for every transient would teach the runner to ignore banners.
        final h = Harness(fake, goal: RunGoal.seconds(600))..begin();
        final seen = <LocationReadiness>[];
        h.engine.events.listen((e) {
          if (e is LocationTrouble) seen.add(e.readiness);
        });

        h.location.glitch();
        fake.flushMicrotasks();
        h.steady(10, 3.0);

        expect(seen, isEmpty);
        expect(h.engine.distanceMeters, greaterThan(0), reason: 'the stream recovered');
      });
    });

    test('an out-of-order fix does not corrupt the distance', () {
      fakeAsync((fake) {
        final h = Harness(fake)..begin();
        h.steady(20, 3.0);
        final before = h.engine.distanceMeters;
        // A fix stamped in the past — some devices do this after a cold start.
        h.location.emitRaw(
          GeoFix(lat: h.location.lat + 0.001, lon: h.location.lon, timestamp: h.now().subtract(const Duration(seconds: 30))),
        );
        fake.flushMicrotasks();
        expect(h.engine.distanceMeters, before);
      });
    });
  });

  test('the finished record carries the whole run', () {
    fakeAsync((fake) {
      final h = Harness(
        fake,
        mission: missionWith([beat('b0', fraction: 0.0), beat('b1', fraction: 0.5)]),
        goal: RunGoal.seconds(120),
        profile: const Profile(weightKg: 70),
      )..begin();

      h.steady(130, 3.0);
      final record = h.finish();

      expect(record.missionCodename, 'TEST OP');
      expect(record.missionOrder, 1);
      expect(record.beatsHeard, 2);
      expect(record.calories, greaterThan(0));
      expect(record.trace, isNotEmpty);
      expect(record.movingSeconds, lessThanOrEqualTo(record.elapsedSeconds));
      expect(h.narrator.stopped, isTrue);
      expect(h.location.stopped, isTrue);
    });
  });

  test('the record keeps the story in order, with when each moment happened', () {
    fakeAsync((fake) {
      const entry = CodexEntry(id: 'cdx_x', title: 'X', category: 'K', body: '');
      final pursuit = ChaseSpec(
        duration: const Duration(seconds: 30),
        paceFactor: 1.2,
        pursuer: 'TEST DRONE',
        escapedLines: const [],
        caughtLines: const [],
      );
      final h = Harness(
        fake,
        mission: missionWith(
          [beat('b0', fraction: 0.0, codex: 'cdx_x'), beat('b1', seconds: 40, chase: pursuit)],
          codex: [entry],
        ),
        goal: RunGoal.seconds(100),
        profile: const Profile(chasesEnabled: true),
      )..begin();

      h.steady(110, 3.0);
      final record = h.finish();

      expect(record.story.map((e) => e.kind), [
        StoryEventKind.beat,
        StoryEventKind.codex,
        StoryEventKind.beat,
        StoryEventKind.chaseStarted,
        StoryEventKind.chaseEnded,
        StoryEventKind.goal,
      ]);
      expect(record.story[0].ref, 'b0');
      expect(record.story[1].ref, 'cdx_x');
      expect(record.story[3].ref, 'TEST DRONE');
      expect(record.story[4].escaped, isNotNull);
      expect(record.story.map((e) => e.atSeconds), isNonDecreasing_);
      expect(record.story.last.atSeconds, closeTo(100, 2), reason: 'the target fell at the 100 s mark');

      // Round-trips through JSON intact, and an old record without one is
      // simply a run with no story.
      final again = RunRecord.fromJson(record.toJson());
      expect(again.story.length, record.story.length);
      expect(again.story[4].escaped, record.story[4].escaped);
      final json = record.toJson()..remove('story');
      expect(RunRecord.fromJson(json).story, isEmpty);
    });
  });
}

/// Non-decreasing sequence matcher — run time never goes backwards.
final Matcher isNonDecreasing_ = predicate<Iterable<double>>((xs) {
  double? prev;
  for (final x in xs) {
    if (prev != null && x < prev) return false;
    prev = x;
  }
  return true;
}, 'is non-decreasing');
