import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:sprawl_run/audio/song.dart';
import 'package:sprawl_run/models/goal.dart';
import 'package:sprawl_run/models/mission.dart';
import 'package:sprawl_run/models/profile.dart';
import 'package:sprawl_run/models/run_record.dart';
import 'package:sprawl_run/models/stride.dart';
import 'package:sprawl_run/models/voice_cast.dart';
import 'package:sprawl_run/services/geo.dart';
import 'package:sprawl_run/services/location_service.dart';
import 'package:sprawl_run/services/music_player.dart';
import 'package:sprawl_run/services/narrator.dart';
import 'package:sprawl_run/services/speech_check.dart';
import 'package:sprawl_run/services/speech_engines/speech_engines.dart';
import 'package:sprawl_run/services/step_source.dart';

/// A location source the test drives by hand, one step at a time.
class FakeLocation implements LocationSource {
  FakeLocation({this.readiness = LocationReadiness.ready, this.accuracy = 5});

  LocationReadiness readiness;
  double accuracy;

  final _controller = StreamController<GeoFix>.broadcast();

  double lat = 52.5200;
  double lon = 13.4050;
  bool stopped = false;

  @override
  Future<LocationReadiness> prepare() async => readiness;

  @override
  Stream<GeoFix> fixes() => _controller.stream;

  @override
  Future<void> stop() async => stopped = true;

  /// Moves due north by [meters] and emits a fix stamped [now].
  ///
  /// A real GPS keeps reporting while the runner stands still, so this emits
  /// even when [meters] is zero.
  void step(DateTime now, double meters) {
    // 1 degree of latitude is ~111.32 km everywhere, which keeps the test's
    // expected distances trivial to reason about.
    lat += meters / 111320.0;
    _controller.add(GeoFix(lat: lat, lon: lon, timestamp: now, accuracy: accuracy, speed: meters));
  }

  /// Emits a fix jittering [meters] alternately north and south of the current
  /// position — GPS noise while genuinely stationary.
  void jitter(DateTime now, double meters) {
    _jitterSign = -_jitterSign;
    _controller.add(
      GeoFix(
        lat: lat + _jitterSign * meters / 111320.0,
        lon: lon,
        timestamp: now,
        accuracy: accuracy,
      ),
    );
  }

  int _jitterSign = 1;

  void emitRaw(GeoFix fix) => _controller.add(fix);

  /// The provider going away mid-stream — battery-saver location mode, or the
  /// runner switching GPS off. `GpsStream.kt` reports both this way.
  void fail(LocationReadiness readiness) =>
      _controller.addError(LocationUnavailable(readiness));

  /// An ordinary transient stream error, which the runner should never be shown.
  void glitch() => _controller.addError(Exception('a passing fix error'));
}

/// Records what would have been spoken, and takes [lineDuration] per line so
/// beat-gap logic is exercised the way it is in the real app.
class FakeNarrator implements Narrator {
  FakeNarrator({this.lineDuration = const Duration(seconds: 2)});

  final Duration lineDuration;

  final List<List<StoryLine>> beats = [];
  final List<String> sfxPlayed = [];
  final _events = StreamController<NarrationEvent>.broadcast();

  bool ambientBed = false;
  bool stopped = false;

  @override
  bool oneVoiceByDefault = false;

  /// What [setCast] was last given.
  VoiceCast cast = VoiceCast.empty;

  @override
  void setCast(VoiceCast cast) => this.cast = cast;

  List<String> get spokenText => [
    for (final beat in beats)
      for (final line in beat) line.text,
  ];

  @override
  Stream<NarrationEvent> get events => _events.stream;

  final _songs = StreamController<String?>.broadcast();

  @override
  Stream<String?> get songPlaying => _songs.stream;

  void hearSong(String? id) => _songs.add(id);

  final _progress = StreamController<SongProgress?>.broadcast();

  @override
  Stream<SongProgress?> get songProgress => _progress.stream;

  void hearProgress(SongProgress? progress) => _progress.add(progress);

  @override
  Future<void> init(Profile profile) async {}

  @override
  Future<void> applyProfile(Profile profile) async {}

  @override
  Future<void> speakBeat(List<StoryLine> lines, {bool announce = true}) async {
    beats.add(lines);
    if (!announce) unannounced.add(lines);
    final generation = _stops;
    for (final line in lines) {
      if (generation != _stops) return;
      _events.add(NarrationEvent(line));
      await Future<void>.delayed(lineDuration);
    }
    if (generation != _stops) return;
    _events.add(const NarrationEvent(null));
  }

  /// The beats spoken without announcing who speaks.
  final List<List<StoryLine>> unannounced = [];

  /// How often [stopAll] was called: a beat in progress stops at its next line.
  int _stops = 0;

  /// Languages with an installed voice, as far as the briefing asks.
  Set<String> voices = {'en', 'es'};

  @override
  bool hasVoiceFor(String language) => voices.contains(language);

  /// What [checkSpeech] answers: all well, unless a test says otherwise.
  SpeechStatus Function(String language) speech = (language) =>
      SpeechStatus(package: const OfflineTranslator().package, language: language, voices: 8);

  int speechChecks = 0;

  @override
  Future<SpeechStatus> checkSpeech(String language, {bool again = false}) async {
    speechChecks++;
    return speech(language);
  }

  @override
  Future<void> sfx(String name) async => sfxPlayed.add(name);

  @override
  Future<void> setAmbientBed(bool on) async => ambientBed = on;

  bool musicStarted = false, musicPaused = false;

  @override
  Future<void> startMusic({List<String> queue = const []}) async {
    musicStarted = true;
    musicQueue = queue;
  }

  List<String> musicQueue = const [];

  @override
  Future<void> setMusicPaused(bool paused) async => musicPaused = paused;

  final List<(MusicLevel, bool)> musicLevels = [];

  @override
  Future<void> setMusicLevel(MusicLevel level, {bool atOnce = false}) async => musicLevels.add((level, atOnce));

  /// Each song a preview was asked for, and null for each stop.
  final List<String?> previews = [];

  @override
  Future<void> previewSong(String? songId) async => previews.add(songId);

  @override
  Future<void> stopAll() async {
    stopped = true;
    _stops++;
  }

  @override
  Future<void> dispose() async => _events.close();
}

/// A step counter whose running total a test moves on.
class FakeSteps implements StepSource {
  final _controller = StreamController<int>.broadcast();
  int total = 1000;
  bool listened = false;

  /// Takes [n] steps and reports the new total, as the sensor does.
  void take(int n) {
    total += n;
    _controller.add(total);
  }

  void fail() => _controller.addError(PlatformException(code: 'denied'));

  @override
  Stream<int> counts() {
    listened = true;
    return _controller.stream;
  }

  @override
  Future<void> stop() async {}
}

/// A throwaway directory that cleans itself up.
Directory tempRoot(String label) =>
    Directory.systemTemp.createTempSync('sprawlrun_$label');

/// Builds a run record with sensible defaults so tests only state what matters.
RunRecord run({
  required DateTime at,
  double meters = 5000,
  double seconds = 1800,
  RunOutcome outcome = RunOutcome.success,
  String? missionId,
  int chasesTotal = 0,
  int chasesEvaded = 0,
  double calories = 300,
  int beatsHeard = 0,
  int? steps,
  double estimatedMeters = 0,
  StrideSample? strides,
  Activity activity = Activity.run,
  List<StoryEvent> story = const [],
}) => RunRecord(
  id: at.microsecondsSinceEpoch.toString(),
  startedAt: at,
  endedAt: at.add(Duration(seconds: seconds.round())),
  elapsedSeconds: seconds,
  movingSeconds: seconds,
  distanceMeters: meters,
  calories: calories,
  goal: const RunGoal(GoalType.time, 1800),
  outcome: outcome,
  activity: activity,
  missionId: missionId,
  missionCodename: missionId?.toUpperCase(),
  chasesTotal: chasesTotal,
  chasesEvaded: chasesEvaded,
  beatsHeard: beatsHeard,
  steps: steps,
  estimatedMeters: estimatedMeters,
  strides: strides,
  story: story,
);
