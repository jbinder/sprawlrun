import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/goal.dart';
import '../models/mission.dart';
import '../models/profile.dart';
import '../models/run_record.dart';
import '../models/stride.dart';
import 'energy.dart';
import 'geo.dart';
import 'location_service.dart';
import 'split_readout.dart';
import 'step_source.dart';
import 'music_director.dart';
import 'music_player.dart';
import 'narrator.dart';
import '../l10n/l10n.dart';

enum RunPhase {
  idle,

  /// Tracking and counting.
  running,

  /// Stopped by the runner.
  paused,

  /// Stopped by the app because the runner stopped moving.
  autoPaused,

  finished,
}

/// A pursuit in progress.
class ActiveChase {
  ActiveChase({
    required this.spec,
    required this.startedAtElapsed,
    required this.startDistance,
    required this.requiredMeters,
  });

  final ChaseSpec spec;
  final double startedAtElapsed;
  final double startDistance;

  /// How far the runner must cover inside the window to escape.
  final double requiredMeters;

  double covered = 0;

  double get progress => requiredMeters <= 0 ? 1 : (covered / requiredMeters).clamp(0.0, 1.0);
  bool get isWinning => progress >= 1.0;
}

/// Transient things the HUD reacts to.
sealed class RunEvent {
  const RunEvent();
}

class BeatEvent extends RunEvent {
  const BeatEvent(this.beat);
  final StoryBeat beat;
}

class ChaseStarted extends RunEvent {
  const ChaseStarted(this.chase);
  final ActiveChase chase;
}

class ChaseEnded extends RunEvent {
  const ChaseEnded(this.escaped, this.pursuer);
  final bool escaped;
  final String pursuer;
}

class GoalReached extends RunEvent {
  const GoalReached();
}

/// A free run passed another kilometre (or mile).
class SplitReached extends RunEvent {
  const SplitReached({required this.count, required this.splitSeconds, required this.metric});

  /// How many whole units have now been covered.
  final int count;

  /// How long the last one took.
  final double splitSeconds;
  final bool metric;
}

class CodexUnlocked extends RunEvent {
  const CodexUnlocked(this.entryId);
  final String entryId;
}

/// Fixes have stopped being possible, and why.
class LocationTrouble extends RunEvent {
  const LocationTrouble(this.readiness);
  final LocationReadiness readiness;
}

/// Fixes are arriving again after a [LocationTrouble].
///
/// Its own event rather than `LocationTrouble(ready)`, which would be a
/// contradiction in terms. Emitted on the first fix of any quality, because the
/// warning is about there being no fixes at all — and that is also the moment
/// the warning stops being true, since nothing is recorded until a fix lands.
class LocationRestored extends RunEvent {
  const LocationRestored();
}

/// Drives a single run: consumes position fixes, maintains distance/time/pace,
/// fires story beats against goal progress, and adjudicates chases.
///
/// Deliberately owns no persistence and no UI. It is fed a [LocationSource]
/// and a [Narrator], so a test can run a whole 25-minute mission in
/// milliseconds against synthetic fixes.
class RunEngine extends ChangeNotifier {
  RunEngine({required this.narrator, required this.location, this.stepSource, DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final Narrator narrator;
  final LocationSource location;

  /// Counts steps when the runner has turned that on. Null where nothing can.
  final StepSource? stepSource;
  final DateTime Function() _now;

  // -- tuning ---------------------------------------------------------------

  /// Fixes worse than this are dropped outright.
  static const double maxAcceptableAccuracy = 35;

  /// Movement below this is treated as GPS noise rather than distance.
  static const double minStepMeters = 2.0;

  /// Faster than this between two fixes means the fix is wrong, not the runner.
  static const double maxPlausibleSpeed = 12.5;

  /// Below this the runner is considered stopped.
  static const double movingThresholdMps = 0.65;

  /// How fast the speed estimate bleeds toward zero during a second with no
  /// qualifying movement.
  static const double speedDecayPerSecond = 0.45;

  /// How long the runner must be still before auto-pause engages.
  static const Duration autoPauseAfter = Duration(seconds: 25);

  /// Fixes older than this mean the GPS is effectively dead.
  static const Duration fixStaleAfter = Duration(seconds: 30);

  /// No usable fix for this long, with location itself working, and the run
  /// screen says so — see [gpsQuiet]. The same span after which the engine
  /// stops trusting the GPS for auto-pause; a slow cold start outdoors may
  /// show the note briefly, which is fine for a note that clears itself.
  static const Duration gpsQuietAfter = fixStaleAfter;

  /// Minimum silence between two interludes, so beats never stack up.
  static const Duration minBeatGap = Duration(seconds: 45);

  /// Window used to estimate the runner's current pace when a chase opens.
  static const double chaseBaselineWindow = 180;

  /// A step within this long means the runner is moving, whatever the GPS
  /// says. The step counter reports within a second; a stride takes well
  /// under one.
  static const Duration steppingWithin = Duration(seconds: 3);

  /// No fix for this long, and distance is counted from steps instead. GPS
  /// reports every second; a few missed are a gap, not a reason to estimate.
  static const Duration estimateAfter = Duration(seconds: 5);

  /// The span of step readings cadence is judged over, to tell walking steps
  /// from running ones.
  static const Duration cadenceWindow = Duration(seconds: 10);

  /// The least of that span a cadence is worked out from, and the most a cadence
  /// can be. With the screen off the counter can hold its steps back and report
  /// many at once, and two such readings close together read as a sprint no one
  /// could run: the likely reason the song once lifted on a walk without GPS.
  /// A reading like that says nothing about the gait, so it counts as no cadence.
  static const Duration cadenceNeeds = Duration(seconds: 5);
  static const double cadenceAtMost = 240;

  // -- state ----------------------------------------------------------------

  RunPhase phase = RunPhase.idle;
  Mission? mission;
  RunGoal goal = RunGoal.defaultGoal;
  Profile profile = const Profile();

  /// Running or walking; decides how fast a chase expects the runner to go.
  Activity activity = Activity.run;

  /// Turns steps into distance while there is no GPS. Given at [start].
  Stride stride = Stride.of(const []);

  DateTime? startedAt;
  double distanceMeters = 0;
  double movingSeconds = 0;
  double smoothedSpeed = 0;

  /// Steps this run, or null when nothing is counting them: step counting is
  /// off, or the counter reported it cannot. See [RunRecord.steps].
  int? steps;

  /// The part of [distanceMeters] counted from steps. See
  /// [RunRecord.estimatedMeters].
  double estimatedMeters = 0;

  /// Stride measured this run, from the seconds with GPS and steps together.
  StrideSample strides = const StrideSample();

  /// True once the target has been met. The run may continue afterwards.
  bool goalReached = false;

  ActiveChase? activeChase;
  StoryBeat? currentBeat;
  StoryLine? currentLine;

  /// The song being heard, for the run screen.
  String? currentSong;

  /// How far through it and at what level, on its own notifier, so that the line
  /// under the title moving does not redraw the rest of the run screen with it.
  final ValueNotifier<SongProgress?> songProgress = ValueNotifier(null);

  int chasesTotal = 0;
  int chasesEvaded = 0;
  int beatsHeard = 0;

  final List<TracePoint> trace = [];
  final List<String> codexUnlocked = [];

  /// Lines already delivered this run, newest last — the HUD transcript.
  final List<StoryLine> transcript = [];

  /// Every story moment this run, in order — persisted so the run can be read
  /// back afterwards. References only; see [StoryEvent].
  final List<StoryEvent> story = [];

  /// Every change of music level this run, with what called for it, kept with
  /// the run so a level that seemed wrong can be traced afterwards.
  final List<MusicChange> musicChanges = [];

  void _log(StoryEventKind kind, {String? ref, bool? escaped}) {
    story.add(StoryEvent(atSeconds: elapsedSeconds, kind: kind, ref: ref, escaped: escaped));
  }

  /// Whether the runner is currently being shown a location warning. Held so
  /// the warning is raised and cleared once each, on the change rather than on
  /// every fix or every repeated complaint from the provider.
  bool _locationTroubled = false;

  final _events = StreamController<RunEvent>.broadcast();
  Stream<RunEvent> get events => _events.stream;

  Duration _accumulated = Duration.zero;
  DateTime? _segmentStart;
  GeoFix? _lastFix;
  DateTime? _lastFixAt;

  /// The speed of the last stretch between two accepted fixes, when that was
  /// taken, and the step the latest fix had to clear to be accepted: what the
  /// music judges pace on (see [_musicSpeed]).
  double _fixSpeed = 0;
  DateTime? _fixSpeedAt;
  double _fixFloor = minStepMeters;
  DateTime? _stillSince;
  DateTime? _lastBeatEndedAt;
  bool _beatPlaying = false;

  /// Whole kilometres (or miles) crossed, and the elapsed time of the last
  /// crossing.
  int _splitsDone = 0;
  double _lastSplitAt = 0;

  /// The same for the last one read out. Behind the two above while a
  /// readout waits for the story to finish.
  int _spokenSplits = 0;
  double _spokenSplitAt = 0;
  double _lastTracePointAt = -999;
  double _distanceAtLastTick = 0;
  int _implausibleStreak = 0;

  final Set<String> _firedBeats = {};
  final List<_PaceSample> _paceSamples = [];

  /// The counter's last total, which steps are counted from.
  int? _stepTotal;
  DateTime? _lastStepAt;

  /// Recent readings as (when, steps this run), for [_cadence].
  final List<(DateTime, int)> _stepTimes = [];

  /// Steps since the last fix, so an estimate that starts after
  /// [estimateAfter] still covers the seconds before it.
  int _stepsSinceFix = 0;

  /// Distance is being counted from steps; the next fix starts the GPS over
  /// from where it is rather than adding the straight line across the gap.
  bool _estimating = false;
  int _stepsAtLastTick = 0;

  Timer? _ticker;
  StreamSubscription<GeoFix>? _fixSub;
  StreamSubscription<int>? _stepSub;
  StreamSubscription<NarrationEvent>? _narrationSub;
  StreamSubscription<String?>? _songSub;
  StreamSubscription<SongProgress?>? _progressSub;

  // -- derived --------------------------------------------------------------

  double get elapsedSeconds {
    final base = _accumulated.inMilliseconds / 1000.0;
    if (phase == RunPhase.running && _segmentStart != null) {
      return base + _now().difference(_segmentStart!).inMilliseconds / 1000.0;
    }
    return base;
  }

  double get progress => goal.progress(elapsedSeconds: elapsedSeconds, distanceMeters: distanceMeters);

  double get remaining => goal.remaining(elapsedSeconds: elapsedSeconds, distanceMeters: distanceMeters);

  /// Ending now would leave nothing in the run log. See
  /// [RunRecord.tooShortToLog].
  bool get tooShortToLog =>
      !goalReached && RunRecord.tooShortToLog(elapsedSeconds: elapsedSeconds, distanceMeters: distanceMeters);

  /// Location is on and allowed, yet no usable fix has arrived for
  /// [gpsQuietAfter] — indoors, usually. Not trouble: nothing is switched off
  /// and nothing needs fixing, so the run screen says it calmly rather than
  /// with the warning a disabled GPS gets, and that warning takes precedence.
  /// Read from the clock rather than kept as a flag, so it clears with the
  /// first fix and the next tick redraws it.
  bool get gpsQuiet {
    if (phase != RunPhase.running && phase != RunPhase.autoPaused) return false;
    if (_locationTroubled) return false;
    final since = _lastFixAt ?? startedAt;
    return since != null && _now().difference(since) >= gpsQuietAfter;
  }

  /// See [RunRecord.distanceEstimated].
  bool get distanceEstimated => RunRecord.isEstimate(estimatedMeters, distanceMeters);

  /// Seconds per kilometre over the whole run so far.
  double get paceSecondsPerKm => distanceMeters < 20 ? 0 : elapsedSeconds / (distanceMeters / 1000.0);

  /// Seconds per kilometre right now, from the smoothed speed.
  double get currentPaceSecondsPerKm => smoothedSpeed < 0.3 ? 0 : 1000.0 / smoothedSpeed;

  double get calories =>
      Energy.kcal(distanceMeters: distanceMeters, seconds: elapsedSeconds, weightKg: profile.weightKg);

  bool get isActive => phase == RunPhase.running || phase == RunPhase.paused || phase == RunPhase.autoPaused;

  /// Beats not yet delivered — used by the brief screen to show mission length.
  int get beatsRemaining => (mission?.beats.length ?? 0) - _firedBeats.length;

  // -- lifecycle ------------------------------------------------------------

  Future<LocationReadiness> start({
    Mission? mission,
    required RunGoal goal,
    required Profile profile,
    Activity activity = Activity.run,
    Stride? stride,
    double? usualSpeed,
    List<String> musicQueue = const [],
    RunRecord? resumeFrom,
    List<String> codexHeard = const [],
  }) async {
    if (isActive) return LocationReadiness.ready;

    this.activity = activity;

    this.mission = mission;
    this.goal = goal;
    this.profile = profile;
    this.stride = stride ?? Stride.of(const [], heightCm: profile.heightCm);

    _reset();
    final pendingChase = resumeFrom == null ? null : _restore(resumeFrom, codexHeard);

    final readiness = await location.prepare();
    if (readiness != LocationReadiness.ready) {
      _locationTroubled = true;
      _events.add(LocationTrouble(readiness));
      // The run still starts: time-goal missions are perfectly playable with a
      // dead GPS, and refusing to start would strand the runner at the door.
    }
    // Subscribed either way. The runner can switch location on part-way through
    // a run, and the stream is the only thing that would notice; subscribing
    // only when things started well meant the warning could never clear.
    _fixSub = location.fixes().listen(_onFix, onError: _onFixError);

    if (profile.countSteps && stepSource != null) {
      steps = resumeFrom?.steps ?? 0;
      _stepSub = stepSource!.counts().listen(
        _onSteps,
        // A counter that cannot count — no sensor, or the permission taken
        // back — leaves the run without steps rather than claiming none.
        onError: (Object e) {
          debugPrint('step counter: $e');
          if (_stepTotal == null) steps = null;
        },
      );
    }

    _narrationSub = narrator.events.listen((e) {
      currentLine = e.line;
      if (e.line != null) transcript.add(e.line!);
      notifyListeners();
    });

    // A resumed run keeps its start, and so its id: the copy on disk is
    // overwritten rather than joined by a second one.
    startedAt = resumeFrom?.startedAt ?? _now();
    _segmentStart = _now();
    phase = RunPhase.running;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());

    await narrator.setAmbientBed(profile.ambientBedOn);
    // Before the music starts, or the first song is announced to nobody.
    _songSub = narrator.songPlaying.listen((id) {
      currentSong = id;
      notifyListeners();
    });
    _progressSub = narrator.songProgress.listen((progress) => songProgress.value = progress);
    _song = !profile.generatedMusicOn ? null : (musicQueue.isNotEmpty ? musicQueue.first : profile.music);
    await narrator.startMusic(queue: musicQueue);
    _musicDirector = profile.generatedMusicOn && profile.musicFollowsEffort ? MusicDirector(usualSpeed: usualSpeed) : null;
    notifyListeners();
    if (resumeFrom != null) _announceResume(pendingChase);
    _tick(); // fire the opening beat immediately rather than a second late
    return readiness;
  }

  /// Puts back a run the process died in, from what was last saved of it.
  ///
  /// The time between that save and now is not run time: the clock carries
  /// on from the saved elapsed, as after a pause. The GPS starts over from the
  /// first new fix, so the gap is not crossed in a straight line. Beats
  /// already heard stay heard. A pursuit cut off mid-way is taken out of the
  /// count and returned, to be run again in full — the runner neither escaped
  /// nor was caught; the phone was. Returns that pursuit, if any.
  ChaseSpec? _restore(RunRecord saved, List<String> codexHeard) {
    _accumulated = Duration(milliseconds: (saved.elapsedSeconds * 1000).round());
    distanceMeters = saved.distanceMeters;
    _distanceAtLastTick = saved.distanceMeters;
    movingSeconds = saved.movingSeconds;
    estimatedMeters = saved.estimatedMeters;
    strides = saved.strides ?? const StrideSample();
    goalReached = saved.isSuccess;
    chasesTotal = saved.chasesTotal;
    chasesEvaded = saved.chasesEvaded;
    beatsHeard = saved.beatsHeard;
    trace.addAll(saved.trace);
    if (trace.isNotEmpty) _lastTracePointAt = trace.last.elapsedSeconds;
    codexUnlocked.addAll(codexHeard);
    story.addAll(saved.story);
    musicChanges.addAll(saved.music);
    for (final e in story) {
      if (e.kind == StoryEventKind.beat && e.ref != null) _firedBeats.add(e.ref!);
    }

    final unit = profile.isMetric ? 1000.0 : 1609.344;
    _splitsDone = _spokenSplits = (distanceMeters / unit).floor();
    _lastSplitAt = _spokenSplitAt = saved.elapsedSeconds;

    final lastChase = story.lastIndexWhere(
      (e) => e.kind == StoryEventKind.chaseStarted || e.kind == StoryEventKind.chaseEnded,
    );
    if (lastChase == -1 || story[lastChase].kind != StoryEventKind.chaseStarted) return null;
    final pursuer = story.removeAt(lastChase).ref;
    chasesTotal--;
    for (final beat in mission?.beats ?? const <StoryBeat>[]) {
      if (beat.chase?.pursuer == pursuer) return beat.chase;
    }
    return null;
  }

  /// Says the run is back before anything else is, and holds the story until
  /// it has — then runs again any pursuit the phone cut short.
  void _announceResume(ChaseSpec? pendingChase) {
    _beatPlaying = true;
    final chase = profile.chasesEnabled ? pendingChase : null;
    unawaited(
      narrator
          .speakBeat([_systemLine(l10n.spokenRunResumed), if (chase != null) _chaseWarning(chase)])
          .whenComplete(() {
            _beatPlaying = false;
            _lastBeatEndedAt = _now();
            _startChase(chase);
            notifyListeners();
          }),
    );
  }

  void pause() {
    if (phase != RunPhase.running) return;
    _closeSegment();
    phase = RunPhase.paused;
    unawaited(narrator.setMusicPaused(true));
    notifyListeners();
  }

  void resume() {
    if (phase != RunPhase.paused && phase != RunPhase.autoPaused) return;
    // Only a pause the runner asked for stops the song. Standing at a light is
    // no reason to lose it.
    if (phase == RunPhase.paused) unawaited(narrator.setMusicPaused(false));
    _segmentStart = _now();
    _stillSince = null;
    phase = RunPhase.running;
    notifyListeners();
  }

  /// Ends the run and produces its permanent record.
  ///
  /// The outcome is decided here and nowhere else: goal met is a success,
  /// anything with real distance or time behind it is a failure worth logging,
  /// and a run that never really started is discarded so it cannot pollute
  /// stats or streaks.
  Future<RunRecord> finish() async {
    if (phase == RunPhase.running) _closeSegment();
    phase = RunPhase.finished;

    _ticker?.cancel();
    _detachStreams();
    await location.stop();
    await stepSource?.stop();
    await narrator.stopAll();

    final record = _record(elapsed: _accumulated.inMilliseconds / 1000.0);

    notifyListeners();
    return record;
  }

  /// The run so far, as [finish] would record it if called now — without
  /// ending anything. What the app saves while the run is going, so that a
  /// run cut off by the process dying can still be kept.
  RunRecord snapshot() => _record(elapsed: elapsedSeconds);

  /// The one place a record is assembled, so a snapshot and a finished run
  /// cannot disagree about what a run is.
  RunRecord _record({required double elapsed}) {
    final outcome = goalReached
        ? RunOutcome.success
        : (RunRecord.tooShortToLog(elapsedSeconds: elapsed, distanceMeters: distanceMeters)
              ? RunOutcome.discarded
              : RunOutcome.failed);

    return RunRecord(
      id: '${startedAt?.microsecondsSinceEpoch ?? _now().microsecondsSinceEpoch}',
      startedAt: startedAt ?? _now(),
      endedAt: _now(),
      elapsedSeconds: elapsed,
      movingSeconds: min(movingSeconds, elapsed),
      distanceMeters: distanceMeters,
      calories: Energy.kcal(distanceMeters: distanceMeters, seconds: elapsed, weightKg: profile.weightKg),
      goal: goal,
      outcome: outcome,
      activity: activity,
      missionId: mission?.id,
      missionCodename: mission?.codename,
      missionOrder: mission?.order,
      chasesTotal: chasesTotal,
      chasesEvaded: chasesEvaded,
      beatsHeard: beatsHeard,
      steps: steps,
      estimatedMeters: estimatedMeters,
      strides: strides.isEmpty ? null : strides,
      song: _song,
      story: List.unmodifiable(story),
      music: List.unmodifiable(musicChanges),
      trace: List.unmodifiable(trace),
    );
  }

  /// Abandons an in-flight run without recording it.
  Future<void> abort() async {
    _ticker?.cancel();
    _detachStreams();
    await location.stop();
    await stepSource?.stop();
    await narrator.stopAll();
    phase = RunPhase.idle;
    _reset();
    notifyListeners();
  }

  void _reset() {
    distanceMeters = 0;
    movingSeconds = 0;
    smoothedSpeed = 0;
    steps = null;
    _stepTotal = null;
    _lastStepAt = null;
    estimatedMeters = 0;
    strides = const StrideSample();
    _stepTimes.clear();
    _stepsSinceFix = 0;
    _estimating = false;
    _stepsAtLastTick = 0;
    goalReached = false;
    activeChase = null;
    currentBeat = null;
    currentLine = null;
    currentSong = null;
    songProgress.value = null;
    chasesTotal = 0;
    chasesEvaded = 0;
    beatsHeard = 0;
    trace.clear();
    codexUnlocked.clear();
    _locationTroubled = false;
    transcript.clear();
    story.clear();
    musicChanges.clear();
    _accumulated = Duration.zero;
    _segmentStart = null;
    _lastFix = null;
    _lastFixAt = null;
    _fixSpeedAt = null;
    _stillSince = null;
    _lastBeatEndedAt = null;
    _beatPlaying = false;
    _splitsDone = 0;
    _lastSplitAt = 0;
    _spokenSplits = 0;
    _spokenSplitAt = 0;
    _lastTracePointAt = -999;
    _distanceAtLastTick = 0;
    _implausibleStreak = 0;
    _firedBeats.clear();
    _paceSamples.clear();
  }

  void _closeSegment() {
    if (_segmentStart != null) {
      _accumulated += _now().difference(_segmentStart!);
      _segmentStart = null;
    }
  }

  /// Drops both stream subscriptions without waiting on them.
  ///
  /// Cancelling a broadcast subscription is fire-and-forget by nature, and
  /// awaiting it would make ending a run depend on stream teardown for no
  /// benefit.
  void _detachStreams() {
    unawaited(_songSub?.cancel());
    _songSub = null;
    unawaited(_progressSub?.cancel());
    _progressSub = null;
    unawaited(_fixSub?.cancel() ?? Future<void>.value());
    _fixSub = null;
    unawaited(_stepSub?.cancel() ?? Future<void>.value());
    _stepSub = null;
    unawaited(_narrationSub?.cancel() ?? Future<void>.value());
    _narrationSub = null;
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _detachStreams();
    _events.close();
    songProgress.dispose();
    super.dispose();
  }

  // -- steps ----------------------------------------------------------------

  /// Whether a step landed just now. Moving time counts it as movement, so a
  /// run through a GPS dropout — or under a roof — still has a moving time.
  bool get _stepping => _lastStepAt != null && _now().difference(_lastStepAt!) <= steppingWithin;

  /// The counter's total, from which this run's steps are the difference.
  ///
  /// The first total only sets where counting starts. Steps taken while the
  /// run is paused by hand are not the run's; while auto-paused they are, and
  /// two readings in a row with steps resume it, since walking off again is
  /// exactly what auto-pause waits for.
  void _onSteps(int total) {
    final previous = _stepTotal;
    _stepTotal = total;
    if (previous == null || total <= previous) return;
    if (phase != RunPhase.running && phase != RunPhase.autoPaused) return;

    final wasStepping = _stepping;
    final taken = total - previous;
    steps = (steps ?? 0) + taken;
    _lastStepAt = _now();
    _stepTimes.add((_lastStepAt!, steps!));
    while (_lastStepAt!.difference(_stepTimes.first.$1) > cadenceWindow) {
      _stepTimes.removeAt(0);
    }
    if (phase == RunPhase.autoPaused && wasStepping) resume();
    _stepsSinceFix += taken;
    if (!_gpsFresh) _estimateFromSteps();
    notifyListeners();
  }

  /// Steps per minute over the last few readings, or 0 before there are two.
  double get _cadence {
    if (_stepTimes.length < 2) return 0;
    final (from, atFrom) = _stepTimes.first;
    final (to, atTo) = _stepTimes.last;
    final seconds = to.difference(from).inMilliseconds / 1000;
    if (seconds * 1000 < cadenceNeeds.inMilliseconds) return 0;
    final cadence = (atTo - atFrom) / seconds * 60;
    return cadence > cadenceAtMost ? 0 : cadence;
  }

  /// A fix arrived within [estimateAfter]. Never true before the first fix —
  /// a treadmill run with no GPS at all is counted from steps throughout.
  bool get _gpsFresh {
    final at = _lastFixAt;
    return at != null && _now().difference(at) < estimateAfter;
  }

  /// Counts the steps since the last fix as distance, at the stride for the
  /// current cadence — so a run without GPS still moves the goal, the chases
  /// and the splits, rather than standing at zero.
  void _estimateFromSteps() {
    final taken = _stepsSinceFix;
    _stepsSinceFix = 0;
    if (taken <= 0) return;
    _estimating = true;
    final cadence = _cadence;
    // The first readings come before there is a cadence to go by; a stride
    // between the two is the least wrong for them.
    final perStep = cadence > 0 ? stride.at(cadence) : (stride.walk + stride.run) / 2;
    final meters = taken * perStep;
    distanceMeters += meters;
    estimatedMeters += meters;
    if (cadence > 0) {
      final speed = perStep * cadence / 60;
      smoothedSpeed = smoothedSpeed == 0 ? speed : smoothedSpeed * 0.6 + speed * 0.4;
    }
    activeChase?.covered = distanceMeters - activeChase!.startDistance;
  }

  // -- position -------------------------------------------------------------

  /// A fix stream that has stopped being able to produce fixes.
  ///
  /// Only [LocationUnavailable] reaches the runner: it means no distance will be
  /// recorded for the rest of the run, which they need to know now rather than
  /// in the summary. Anything else is a transient the stream recovers from, and
  /// a banner for it would only teach them to ignore banners. The run continues
  /// either way — a time goal is perfectly playable with a dead GPS.
  void _onFixError(Object e) {
    if (e is LocationUnavailable) {
      // Repeats are swallowed: the provider can report itself off more than
      // once, and the runner needs telling only when the state changes.
      if (_locationTroubled) return;
      _locationTroubled = true;
      _events.add(LocationTrouble(e.readiness));
      return;
    }
    debugPrint('fix error: $e');
  }

  void _onFix(GeoFix fix) {
    // Before the accuracy gate: a fix of any quality means the provider is
    // delivering again, and the warning says fixes are not arriving at all.
    if (_locationTroubled) {
      _locationTroubled = false;
      _events.add(const LocationRestored());
    }
    if (fix.accuracy > maxAcceptableAccuracy) return;
    _lastFixAt = _now();
    _stepsSinceFix = 0;
    _fixFloor = max(minStepMeters, fix.accuracy * 0.35);

    if (phase != RunPhase.running && phase != RunPhase.autoPaused) {
      _lastFix = fix;
      return;
    }

    // Back from a stretch counted in steps: those already covered the gap,
    // and the straight line from the last fix would count it twice.
    if (_estimating) {
      _estimating = false;
      _lastFix = fix;
      _fixSpeedAt = null;
      _addTracePoint(fix);
      return;
    }

    final previous = _lastFix;
    if (previous == null) {
      _lastFix = fix;
      _addTracePoint(fix);
      return;
    }

    final dt = fix.timestamp.difference(previous.timestamp).inMilliseconds / 1000.0;
    // Devices occasionally replay an old fix after a cold start; it carries no
    // usable information and must not move the reference point.
    if (dt <= 0) return;

    final step = Geo.distance(previous.lat, previous.lon, fix.lat, fix.lon);
    final speed = step / dt;

    if (speed > maxPlausibleSpeed) {
      // A single impossible jump is a bad fix, and the reference point stays
      // put. A run of them means the device really has moved — a tunnel, a
      // train — and the reference has to catch up or distance stops forever.
      if (++_implausibleStreak >= 5) {
        _lastFix = fix;
        _implausibleStreak = 0;
      }
      return;
    }
    _implausibleStreak = 0;

    // Below the noise floor the reference is deliberately *not* advanced, so
    // genuinely slow movement accumulates until it clears the floor instead of
    // being thrown away a metre at a time. Jitter around a fixed point never
    // accumulates, because it does not drift in one direction.
    if (step < _fixFloor) return;

    _lastFix = fix;
    distanceMeters += step;
    _fixSpeed = speed;
    _fixSpeedAt = _now();
    smoothedSpeed = smoothedSpeed == 0 ? speed : smoothedSpeed * 0.6 + speed * 0.4;

    if (phase == RunPhase.autoPaused && smoothedSpeed > movingThresholdMps) resume();

    activeChase?.covered = distanceMeters - activeChase!.startDistance;
    _addTracePoint(fix);
    notifyListeners();
  }

  /// Auto-pause is only trustworthy while fixes are actually arriving. With a
  /// dead or denied GPS there is no way to tell a stopped runner from a lost
  /// signal, and freezing the clock would silently ruin a time-based mission.
  bool get _gpsIsLive {
    final at = _lastFixAt;
    return at != null && _now().difference(at) < fixStaleAfter;
  }

  void _addTracePoint(GeoFix fix) {
    final t = elapsedSeconds;
    if (t - _lastTracePointAt < 3) return;
    _lastTracePointAt = t;
    trace.add(TracePoint(lat: fix.lat, lon: fix.lon, elapsedSeconds: t, speedMps: smoothedSpeed));
  }

  // -- per-second update ----------------------------------------------------

  /// The song this run opened with, for its record.
  String? _song;

  /// Decides how much of the song plays. Null with the music off or playing
  /// straight, and then nothing here touches it.
  MusicDirector? _musicDirector;

  /// The speed the music judges pace on. [smoothedSpeed] loses speed every
  /// second no fix moves the run, which is right for a runner who stopped but
  /// not for one whose fixes are only accepted every few seconds because the
  /// signal is poor: an outdoor run at its usual pace read 20% slow that way,
  /// and the song dropped to low for a minute at a time. So with fresh fixes it
  /// is the speed between the last two accepted ones, held until that would
  /// have carried the runner past the step a fix has to clear, and only then
  /// falling as a stop would. Counted in steps, it is the step speed.
  double get _musicSpeed {
    final at = _fixSpeedAt;
    if (at == null || !_gpsFresh) return smoothedSpeed;
    final since = _now().difference(at).inMilliseconds / 1000;
    return since <= 1 ? _fixSpeed : min(_fixSpeed, _fixFloor / since);
  }

  void _cueMusic(MusicCue? cue, MusicCause cause) {
    if (cue == null) return;
    musicChanges.add(
      MusicChange(atSeconds: elapsedSeconds, level: cue.level, cause: cause, speedMps: _musicSpeed),
    );
    unawaited(narrator.setMusicLevel(cue.level, atOnce: cue.atOnce));
  }

  void _tick() {
    if (phase == RunPhase.running || phase == RunPhase.autoPaused) {
      // A second with no qualifying movement bleeds the speed estimate down,
      // so a stopped runner does not keep reading as if they were still going
      // at their last known pace.
      if (distanceMeters - _distanceAtLastTick < 0.5) {
        smoothedSpeed = max(0, smoothedSpeed - speedDecayPerSecond);
      }
      _learnStride();
      _distanceAtLastTick = distanceMeters;
      _cueMusic(
        _musicDirector?.tick(_gpsIsLive || _stepping ? _musicSpeed : null),
        _gpsFresh ? MusicCause.gps : MusicCause.steps,
      );
    }

    if (phase == RunPhase.running) {
      final moving = smoothedSpeed >= movingThresholdMps || _stepping;
      if (moving) {
        movingSeconds += 1;
        _stillSince = null;
      } else {
        _stillSince ??= _now();
        if (profile.autoPause && _gpsIsLive && _now().difference(_stillSince!) >= autoPauseAfter) {
          _closeSegment();
          phase = RunPhase.autoPaused;
        }
      }
      _paceSamples.add(_PaceSample(elapsedSeconds, distanceMeters));
      if (_paceSamples.length > 600) _paceSamples.removeAt(0);
    }

    _checkGoal();
    _updateChase();
    _maybeFireBeat();
    _maybeReadSplit();
    notifyListeners();
  }

  /// Adds the last second to [strides] when it had both steps and GPS to
  /// measure them against. Seconds counted from steps teach nothing.
  void _learnStride() {
    final now = steps ?? 0;
    final taken = now - _stepsAtLastTick;
    _stepsAtLastTick = now;
    if (taken <= 0 || _estimating || !_gpsFresh) return;
    // Without a cadence yet there is no telling which gait these steps were.
    final cadence = _cadence;
    if (cadence <= 0) return;
    final meters = distanceMeters - _distanceAtLastTick;
    strides = strides.add(running: cadence >= Stride.runningCadence, steps: taken, meters: meters);
  }

  /// Reads out each kilometre (or mile) as the run passes it.
  ///
  /// On a mission the story comes first: a split never cuts into a beat or a
  /// pursuit, and waits for it to end. Crossings are still timed the moment
  /// they happen — only the readout waits — so a kilometre passed mid-scene is
  /// not announced slower than it was run. It goes through `speakBeat` all the
  /// same, rather than a path of its own: that is what queues it behind
  /// anything already speaking and takes and returns audio focus, which is the
  /// part that has needed fixing on real runs before.
  void _maybeReadSplit() {
    if (!profile.splitsEnabled || phase != RunPhase.running) return;
    final metric = profile.isMetric;
    final reached = (distanceMeters / (metric ? 1000.0 : 1609.344)).floor();
    if (reached > _splitsDone) {
      // The flash on screen is per crossing, so it times from the last one.
      final split = (elapsedSeconds - _lastSplitAt) / (reached - _splitsDone);
      _splitsDone = reached;
      _lastSplitAt = elapsedSeconds;
      _events.add(SplitReached(count: reached, splitSeconds: split, metric: metric));
    }

    if (_splitsDone <= _spokenSplits) return;
    // The story's turn: wait for the scene and the chase to be over.
    if (_beatPlaying || activeChase != null) return;

    // A jump in the GPS can cross two boundaries between ticks, and a long
    // scene can hold a readout past the next one. Either way: one readout for
    // where the runner now is — a backlog of stale ones queued behind each
    // other would still be talking a minute later — with the time shared out.
    final split = (_lastSplitAt - _spokenSplitAt) / (_splitsDone - _spokenSplits);
    final total = _lastSplitAt;
    final count = _splitsDone;
    _spokenSplits = _splitsDone;
    _spokenSplitAt = _lastSplitAt;
    unawaited(
      narrator.speakBeat([
        _systemLine(SplitReadout.line(count: count, metric: metric, splitSeconds: split, totalSeconds: total)),
      ]),
    );
  }


  void _checkGoal() {
    if (goalReached) return;
    if (!goal.isMet(elapsedSeconds: elapsedSeconds, distanceMeters: distanceMeters)) return;
    goalReached = true;
    _cueMusic(_musicDirector?.goalReached(), MusicCause.goal);
    _log(StoryEventKind.goal);
    _events.add(const GoalReached());
  }

  // -- story ----------------------------------------------------------------

  void _maybeFireBeat() {
    final m = mission;
    if (m == null || _beatPlaying || phase != RunPhase.running) return;
    if (activeChase != null) return;

    final last = _lastBeatEndedAt;
    if (last != null && _now().difference(last) < minBeatGap) return;

    StoryBeat? next;
    for (final beat in m.beats) {
      if (_firedBeats.contains(beat.id)) continue;
      if (beat.trigger.isReady(
        progress: progress,
        elapsedSeconds: elapsedSeconds,
        distanceMeters: distanceMeters,
      )) {
        next = beat;
      }
      // Beats are authored in order; stop at the first one not yet due so a
      // late beat can never overtake an earlier one.
      break;
    }
    if (next == null) return;

    _fireBeat(next);
  }

  CodexEntry? _codexEntry(String id) {
    for (final entry in mission?.codex ?? const <CodexEntry>[]) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  void _fireBeat(StoryBeat beat) {
    _firedBeats.add(beat.id);
    _beatPlaying = true;
    currentBeat = beat;
    beatsHeard++;
    _log(StoryEventKind.beat, ref: beat.id);

    var lines = beat.lines.map(profile.address).toList();
    // Hearing the line *intercepts* the entry; it is only *recovered* — banked
    // in the codex — when the operation succeeds. An entry already in the codex
    // is neither announced nor flashed again; hearing the line is just the
    // story. One that was intercepted on a failed attempt is announced again,
    // because the runner still does not have it.
    final codexId = beat.unlocksCodex;
    if (codexId != null && !codexUnlocked.contains(codexId) && !profile.unlockedCodex.contains(codexId)) {
      codexUnlocked.add(codexId);
      _log(StoryEventKind.codex, ref: codexId);
      _events.add(CodexUnlocked(codexId));
      // Announced inside the same transmission, after the character has
      // finished: the runner is not looking at the screen, so the voice is the
      // only channel that reliably reaches them, and one interruption of their
      // music is better than two.
      final entry = _codexEntry(codexId);
      if (entry != null) {
        lines = [
          ...lines,
          _systemLine(l10n.spokenIntelIntercepted(entry.title), sfxBefore: 'unlock', pauseAfterMs: 120),
        ];
      }
    }
    // Said inside the transmission too, so the clock can start the moment the
    // runner has been told: none of the pursuit is lost to its own warning.
    final chase = profile.chasesEnabled ? beat.chase : null;
    if (chase != null) lines = [...lines, _chaseWarning(chase)];
    _events.add(BeatEvent(beat));

    unawaited(
      narrator.speakBeat(lines).whenComplete(() {
        _beatPlaying = false;
        _lastBeatEndedAt = _now();
        currentBeat = null;
        _startChase(chase);
        notifyListeners();
      }),
    );
  }

  /// A line the app itself says during a run, in the interface language.
  StoryLine _systemLine(String text, {String? sfxBefore, int pauseAfterMs = 260}) => StoryLine(
    speaker: 'SYSTEM',
    text: text,
    language: l10n.localeName,
    sfxBefore: sfxBefore,
    pauseAfterMs: pauseAfterMs,
  );

  // -- chases ---------------------------------------------------------------

  /// Says plainly that a pursuit is starting and how long it lasts. The pack's
  /// own line before it may only hint at one. The pursuer is not named: names
  /// are written for the screen ("GRIMWALD // TOTAL"), not for the ear.
  StoryLine _chaseWarning(ChaseSpec spec) {
    final seconds = spec.duration.inSeconds;
    final duration = seconds % 60 == 0 ? l10n.spokenMinutes(seconds ~/ 60) : l10n.spokenSeconds(seconds);
    return _systemLine(l10n.spokenPursuitStart(duration), sfxBefore: 'chase_start');
  }

  /// Opens the pursuit [_chaseWarning] has just announced, if there is one. A
  /// run paused during the warning still gets it: the clock stands still until
  /// the run goes on.
  void _startChase(ChaseSpec? spec) {
    if (spec == null || !profile.chasesEnabled || phase == RunPhase.finished) return;
    final baseline = _baselineSpeed();
    final chase = ActiveChase(
      spec: spec,
      startedAtElapsed: elapsedSeconds,
      startDistance: distanceMeters,
      requiredMeters: baseline * spec.paceFactor * spec.duration.inSeconds,
    );
    activeChase = chase;
    chasesTotal++;
    _log(StoryEventKind.chaseStarted, ref: spec.pursuer);
    _cueMusic(_musicDirector?.setChasing(true), MusicCause.chase);
    _events.add(ChaseStarted(chase));
    notifyListeners();
  }

  void _updateChase() {
    final chase = activeChase;
    if (chase == null) return;
    chase.covered = distanceMeters - chase.startDistance;
    if (elapsedSeconds - chase.startedAtElapsed < chase.spec.duration.inSeconds) return;

    final escaped = chase.covered >= chase.requiredMeters;
    activeChase = null;
    _cueMusic(_musicDirector?.setChasing(false), MusicCause.chase);
    if (escaped) chasesEvaded++;

    _log(StoryEventKind.chaseEnded, ref: chase.spec.pursuer, escaped: escaped);
    _events.add(ChaseEnded(escaped, chase.spec.pursuer));

    // The outcome first, then what the story makes of it. Its sound rides with
    // the line: played on its own, the comm-open would cut it off.
    final lines = [
      _systemLine(
        escaped ? l10n.spokenPursuitEscaped : l10n.spokenPursuitCaught,
        sfxBefore: escaped ? 'chase_clear' : 'chase_failed',
      ),
      ...(escaped ? chase.spec.escapedLines : chase.spec.caughtLines).map(profile.address),
    ];
    _beatPlaying = true;
    unawaited(
      narrator.speakBeat(lines).whenComplete(() {
        _beatPlaying = false;
        _lastBeatEndedAt = _now();
        notifyListeners();
      }),
    );
    notifyListeners();
  }

  /// The runner's own recent speed, which every chase target is scaled from.
  ///
  /// Clamped at both ends: a chase that opens in the first minute would
  /// otherwise be scaled off a near-zero baseline and be trivially winnable,
  /// and a downhill sprint just before a chase should not make the next one
  /// impossible. A walk has its own band — held to the running floor, a
  /// walker at 1.4 m/s would be asked for a jog and lose every chase.
  double _baselineSpeed() {
    final now = elapsedSeconds;
    _PaceSample? oldest;
    for (final s in _paceSamples) {
      if (now - s.elapsed <= chaseBaselineWindow) {
        oldest = s;
        break;
      }
    }
    var speed = 0.0;
    if (oldest != null && now - oldest.elapsed > 30) {
      speed = (distanceMeters - oldest.distance) / (now - oldest.elapsed);
    } else if (now > 0) {
      speed = distanceMeters / now;
    }
    return activity == Activity.walk ? speed.clamp(0.9, 2.2) : speed.clamp(1.9, 4.6);
  }
}

class _PaceSample {
  const _PaceSample(this.elapsed, this.distance);
  final double elapsed;
  final double distance;
}
