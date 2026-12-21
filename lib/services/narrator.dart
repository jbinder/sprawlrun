import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../audio/song.dart';
import '../l10n/l10n.dart';

import '../models/mission.dart';
import '../models/profile.dart';
import '../theme/season.dart';
import 'music_player.dart';
import 'music_resume.dart';
import 'speech_check.dart';
import 'speech_engines/speech_engines.dart';

/// Voice colouring per character. Real device voices vary wildly between
/// phones, so identity is carried primarily by pitch and rate — which every
/// TTS engine supports — and only secondarily by picking distinct system
/// voices where enough of them exist.
class VoiceProfile {
  const VoiceProfile({required this.pitch, required this.rateScale, this.gender});

  final double pitch;

  /// Whose voice it is: a character is given a system voice of their own
  /// gender where the phone's voices can be told apart (see
  /// [AudioNarrator.genderOf]). Null for a voice that is neither, which takes
  /// whatever is left.
  final VoiceGender? gender;

  /// Multiplied against the runner's configured speech rate.
  final double rateScale;

  static const Map<String, VoiceProfile> bySpeaker = {
    // Dry, unhurried, two decades of not being surprised by anything.
    'KESTREL': VoiceProfile(pitch: 0.91, rateScale: 1.0, gender: VoiceGender.female),
    // Precise, slightly high, translating from something with more tenses.
    'HALCYON': VoiceProfile(pitch: 1.4, rateScale: 0.8, gender: VoiceGender.female),
    // Clipped. Rations words.
    'SIX': VoiceProfile(pitch: 0.88, rateScale: 1.3, gender: VoiceGender.female),
    // Talks too fast because standing still is how you get caught.
    'PACHINKO': VoiceProfile(pitch: 1.18, rateScale: 1.3, gender: VoiceGender.male),
    // Corporate, cold, plural.
    'VANTAR': VoiceProfile(pitch: 0.66, rateScale: 1.0, gender: VoiceGender.male),

    // -- NULL TIDE ------------------------------------------------------------
    // Ex-Dredge diver turned salvage broker. Low, unhurried, counts everything.
    'MARROW': VoiceProfile(pitch: 0.88, rateScale: 1.2, gender: VoiceGender.male),
    // Sixteen, runs a pirate station from a water tower, never finishes a
    // sentence at the speed she started it.
    'WREN': VoiceProfile(pitch: 1.44, rateScale: 0.98, gender: VoiceGender.female),
    // The tide-control intelligence. Deep, slow, speaks in measurements.
    'LEVEE': VoiceProfile(pitch: 0.86, rateScale: 0.74, gender: VoiceGender.male),
    // Harbour Authority security. Procedural, flat, plural.
    'DREDGE': VoiceProfile(pitch: 0.7, rateScale: 1.26, gender: VoiceGender.male),

    // -- SAMHAIN PROTOCOL ----------------------------------------------------
    // A courier three years dead, speaking through a retention server. Soft,
    // a little slow, as if every word had to be fetched from somewhere.
    'LANTERN': VoiceProfile(pitch: 1.2, rateScale: 0.78, gender: VoiceGender.female),
    // The city's identity-retention archive. Lowest voice in the app; reads
    // everything like an inscription.
    'OSSUARY': VoiceProfile(pitch: 0.56, rateScale: 0.78, gender: VoiceGender.male),

    // -- RAUHNACHT -------------------------------------------------------------
    // The dead letter office's caretaker. Polite, tired, exact; never hurried,
    // because nobody has hurried the post in twenty-two years. An old man's
    // voice, well below PACHINKO's and slower, so the two are never confused
    // even where they end up on the same system voice.
    'POSTMASTER': VoiceProfile(pitch: 0.68, rateScale: 0.76, gender: VoiceGender.male),
    // Leads the Hunt. Calm, courteous, slower than anyone chasing you should be.
    'PERCHTA': VoiceProfile(pitch: 1.16, rateScale: 0.76, gender: VoiceGender.female),
    // The old grid controller. Slow, and out of practice at talking.
    'VOSS': VoiceProfile(pitch: 1.14, rateScale: 0.74, gender: VoiceGender.male),

    // The app's own readout voice.
    'SYSTEM': VoiceProfile(pitch: 1.15, rateScale: 1.02, gender: VoiceGender.female),
  };

  /// Who is given a voice first. Within a gender, voices are handed out in
  /// this order and wrap round when the phone has fewer than the cast, so the
  /// characters who share a story come first and get voices of their own:
  /// RAUHNACHT's six men take six different voices before anyone repeats.
  /// With only four voices to a gender, or two, the ones who talk to each
  /// other most still differ, KESTREL and LANTERN above all.
  static const List<String> castOrder = [
    'KESTREL',
    'HALCYON',
    'SIX',
    'SYSTEM',
    'PERCHTA',
    'LANTERN',
    'WREN',
    'POSTMASTER',
    'PACHINKO',
    'MARROW',
    'VOSS',
    'VANTAR',
    'LEVEE',
    'OSSUARY',
    'DREDGE',
  ];

  static VoiceProfile of(String speaker) =>
      bySpeaker[speaker.toUpperCase()] ?? const VoiceProfile(pitch: 1.0, rateScale: 1.0);
}

/// Emitted while a beat plays so the HUD can show what is being said.
class NarrationEvent {
  const NarrationEvent(this.line);

  final StoryLine? line;

  bool get isEnd => line == null;
}

/// Speaks the story and interrupts whatever else is playing to do it.
abstract class Narrator {
  Future<void> init(Profile profile);

  /// Applies changed audio settings without a restart.
  Future<void> applyProfile(Profile profile);

  /// Plays a full interlude: takes audio focus, speaks every line in order,
  /// then hands focus back. Completes when the last line has finished.
  /// Without [announce], no line is announced, as for lines that say who is
  /// speaking themselves.
  Future<void> speakBeat(List<StoryLine> lines, {bool announce = true});

  /// Whether characters share one voice unless the runner says otherwise:
  /// true on a phone Android marks as low on memory. Settings shows
  /// [Profile.voicePerCharacter] from it while the runner has not chosen.
  /// Only meaningful once [init] has run.
  bool get oneVoiceByDefault;

  /// Whether a line in [language] would be spoken in a voice of it. Without
  /// one, a translated story line is spoken in its English original — what
  /// the briefing warns about. Only meaningful once [init] has run.
  bool hasVoiceFor(String language);

  /// How speech stands for a runner reading [language]: the engine, its
  /// voices, and what is wrong, if anything. With [again], first catches up
  /// with what the runner changed meanwhile — another engine chosen in
  /// Android's settings, voices downloaded, a switch turned on. Waits for any
  /// beat in progress. Only meaningful once [init] has run.
  Future<SpeechStatus> checkSpeech(String language, {bool again = false});

  /// One-off effect, without taking exclusive focus.
  Future<void> sfx(String name);

  Future<void> setAmbientBed(bool on);

  /// Starts the song the profile asks for, if any. Takes the run's audio from
  /// the runner's own player, and [stopAll] gives it back.
  ///
  /// [queue] is the songs to play, in order, when the choice is more than one
  /// song. Empty means the one song the profile names.
  Future<void> startMusic({List<String> queue = const []});

  /// Holds or lets go of the music for a paused run. It keeps its place.
  Future<void> setMusicPaused(bool paused);

  /// How much of the song plays, from its next phrase or with [atOnce] its next bar.
  Future<void> setMusicLevel(MusicLevel level, {bool atOnce = false});

  /// Plays [songId] from its start outside a run, for a listen before choosing
  /// it, or stops it when null. Takes the runner's audio as a run's music does
  /// and gives it back. Ignored while a run's music plays; a run's music, when
  /// it starts, ends a preview.
  Future<void> previewSong(String? songId);

  /// Cuts everything immediately — used when the runner ends a mission.
  Future<void> stopAll();

  Stream<NarrationEvent> get events;

  /// The song being heard, as each one starts, and null once there is none.
  Stream<String?> get songPlaying;

  /// How far through it and at what level, and null once there is none.
  Stream<SongProgress?> get songProgress;

  Future<void> dispose();
}

/// Production implementation: flutter_tts for speech, just_audio for effects,
/// audio_session for focus.
class AudioNarrator implements Narrator {
  AudioNarrator({
    MusicResumeGuard? resumeGuard,
    MusicPlayer? music,
    @visibleForTesting AudioPlayer? bedPlayer,
    @visibleForTesting Future<bool> Function()? lowMemory,
  }) : _resume = resumeGuard ?? MusicResumeGuard.platform(),
       _music = music ?? const SilentMusicPlayer(),
       _bedPlayer = bedPlayer ?? AudioPlayer(handleAudioSessionActivation: false),
       _lowMemory = lowMemory ?? _isLowRamDevice;

  /// Empties just_audio's copies of the app's sound files. just_audio plays an
  /// asset from a copy it extracts into the cache on first use and never
  /// checks again, so after an update that changes a sound, the old one played
  /// until Android happened to clear the cache. Call once at start-up, before
  /// any player is given an asset: the copies are made again, a few
  /// milliseconds each, the first time each sound plays.
  static Future<void> clearSoundCache() async {
    try {
      await AudioPlayer.clearAssetCache();
    } on Object catch (e) {
      // Nothing cached yet: no folder to list.
      debugPrint('Sound cache not cleared: $e');
    }
  }

  /// Asks Android whether this is a phone short of memory (Android Go and the
  /// like). False anywhere else, or if the question cannot be put.
  static Future<bool> _isLowRamDevice() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await const MethodChannel('io.github.jbinder.sprawlrun/audio').invokeMethod<bool>('isLowRamDevice') ??
          false;
    } on Object {
      return false;
    }
  }

  final Future<bool> Function() _lowMemory;

  @override
  bool oneVoiceByDefault = false;

  /// One voice for every character, told apart by pitch and rate alone. On a
  /// phone short of memory the engine loads a voice afresh whenever another
  /// character speaks, heard as a pause before each line: a Galaxy A03 Core on
  /// Android Go with 2 GB, reading a Spanish pack (#14).
  bool get _oneVoice => !(_profile.voicePerCharacter ?? !oneVoiceByDefault);

  /// Whether each change of speaker is announced ("Incoming: Kestrel."):
  /// [Profile.announceSpeaker], or where the runner has not chosen, on only
  /// where one voice is the default and the name is what tells them apart.
  bool get _announce => _profile.announceSpeaker ?? oneVoiceByDefault;

  /// The engine's own default voice, which it keeps loaded; the one voice of
  /// [_oneVoice] where it speaks the language wanted.
  Map<String, String>? _defaultVoice;

  /// The package of the speech engine in use, or null where it is not known.
  String? _engine;

  /// The name of the voice last given to the engine, so a line by the same
  /// voice does not set it again; null when unknown. A language change or a
  /// cleared voice resets the engine's voice, and this with it.
  String? _engineVoice;

  final FlutterTts _tts = FlutterTts();

  // Both players are built with session activation *off*. just_audio otherwise
  // calls setActive(true) on every play() and never calls setActive(false) —
  // so a bare sound effect would take audio focus under the configured gain
  // type, pause the runner's music, and never give it back. Focus in this
  // class is taken and released in exactly one place.
  final AudioPlayer _sfxPlayer = AudioPlayer(handleAudioSessionActivation: false);
  final AudioPlayer _bedPlayer;
  final StreamController<NarrationEvent> _events = StreamController<NarrationEvent>.broadcast();

  final MusicResumeGuard _resume;
  final MusicPlayer _music;

  /// True for a whole run with generated music. Focus is then taken once, at
  /// the start, and story lines only lower the music: giving focus back after
  /// each would start the runner's own player underneath the song.
  bool _musicHoldsFocus = false;

  bool _runPaused = false, _interrupted = false, _unplugged = false;
  bool _bedOn = false;

  bool get _musicHeld => _runPaused || _interrupted || _unplugged;
  bool _speaking = false, _askedToDuck = false;
  final List<StreamSubscription<Object?>> _sessionEvents = [];

  AudioSession? _session;
  Profile _profile = const Profile();
  bool _ready = false;

  /// Mirrors the session's active state so take/release stay balanced even when
  /// a beat is cut short.
  bool _focusHeld = false;

  /// Distinct system voices assigned to speakers, when the device has enough.
  final Map<String, Map<String, String>> _voiceAssignments = {};

  /// The voice for every speaker without one of their own. Without it they
  /// spoke in whichever voice the previous line had left set, so a character
  /// changed voice depending on who had spoken before them.
  Map<String, String>? _fallbackVoice;

  /// Every voice the engine listed, kept for lines in another language.
  List<Map<String, String>> _allVoices = const [];

  /// The voice for each non-English language a line has asked for; null where
  /// the device has no usable one, so the engine picks.
  final Map<String, Map<String, String>?> _languageVoices = {};

  /// What `setLanguage` last told the engine, which keeps it.
  String _engineLanguage = 'en-US';

  /// Completed when the engine reports the line in progress failed or was
  /// stopped, which the plugin otherwise never passes back to `speak`.
  Completer<void>? _utteranceEnded;

  /// Whether the line in progress ended in an engine error, as opposed to
  /// finishing or being stopped.
  bool _utteranceFailed = false;

  // Error and cancel can both arrive for one line.
  void _endUtterance() {
    final ended = _utteranceEnded;
    if (ended != null && !ended.isCompleted) ended.complete();
  }

  /// Serialises beats: a chase result arriving mid-interlude queues up behind
  /// it rather than talking over it.
  Future<void> _queue = Future.value();

  /// Bumped by [stopAll]. A beat checks it between lines, and one queued
  /// before the bump never starts: stopping the engine only cuts the line in
  /// progress, and the rest of an aborted run's beat was being spoken anyway.
  int _beatGeneration = 0;

  @override
  Stream<NarrationEvent> get events => _events.stream;

  @override
  Stream<String?> get songPlaying => _music.nowPlaying;

  @override
  Stream<SongProgress?> get songProgress => _music.progress;

  @override
  Future<void> init(Profile profile) async {
    _profile = profile;
    try {
      _session = await AudioSession.instance;
      await _configureSession();
      _watchSession();

      await _tts.awaitSpeakCompletion(true);
      // flutter_tts completes `speak` only from onDone. An utterance the engine
      // fails or stops never answers, so these end the wait instead — see
      // [_speak].
      _tts
        ..setErrorHandler((message) {
          debugPrint('TTS error: $message');
          _utteranceFailed = true;
          _endUtterance();
        })
        ..setCancelHandler(_endUtterance);
      await _tts.setLanguage('en-US');
      await _tts.setVolume(1.0);
      oneVoiceByDefault = await _lowMemory();
      await _assignVoices();

      await _bedPlayer.setLoopMode(LoopMode.all);
      _ready = true;
    } on Object catch (e, s) {
      // A device with no TTS engine must still be able to run missions; the
      // HUD keeps showing the lines as text.
      debugPrint('Narrator init failed, continuing muted: $e\n$s');
      _ready = false;
    }
  }

  Future<void> _configureSession() async {
    final session = _session;
    if (session == null) return;
    // Music for a whole run can't sit on top of the runner's own, so it always
    // asks their player to pause, whatever the setting says for a story line.
    final duck = _profile.audioInterrupt == AudioInterrupt.duck && !_musicHoldsFocus;
    await session.configure(
      AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playback,
        avAudioSessionCategoryOptions: duck
            ? AVAudioSessionCategoryOptions.duckOthers
            : AVAudioSessionCategoryOptions.interruptSpokenAudioAndMixWithOthers,
        avAudioSessionMode: AVAudioSessionMode.spokenAudio,
        androidAudioAttributes: const AndroidAudioAttributes(
          contentType: AndroidAudioContentType.speech,
          usage: AndroidAudioUsage.assistanceNavigationGuidance,
        ),
        // gainTransient asks the music app to *pause* and resume afterwards;
        // gainTransientMayDuck asks it to drop under us instead.
        androidAudioFocusGainType: duck
            ? AndroidAudioFocusGainType.gainTransientMayDuck
            : AndroidAudioFocusGainType.gainTransient,
        androidWillPauseWhenDucked: false,
      ),
    );
  }

  /// Hands out up to four distinct English voices so characters do not all
  /// sound like the same synthesiser at different pitches. Silently does
  /// nothing when the device has too few.
  Future<void> _assignVoices() async {
    _engine = await _readEngine();
    try {
      final raw = await _tts.getVoices;
      if (raw is! List) return;
      final all = raw.whereType<Map<Object?, Object?>>().map((v) => v.map((k, v) => MapEntry('$k', '$v'))).toList();
      _allVoices = all;
      _defaultVoice = await _readDefaultVoice();
      _handOutVoices();
    } on Object catch (e) {
      debugPrint('Voice enumeration unavailable: $e');
    }
  }

  /// Gives each speaker their voice from what [_assignVoices] found, one each
  /// or [_oneVoice] for all, forgetting what was handed out before.
  void _handOutVoices() {
    _voiceAssignments.clear();
    _fallbackVoice = null;
    _languageVoices.clear();
    _speakerVoices.clear();
    final all = _allVoices;
    final voices = usableVoices(all);
    // In logcat, so a report of slow or missing speech can be read against
    // what the device actually offered: a summary, then a line per language
    // the app ships.
    debugPrint(
      'TTS voices: ${_engine ?? 'unknown engine'}, ${all.length} listed, ${voices.length} usable in English'
      '${_oneVoice ? '; one voice for all: ${_defaultVoice?['name'] ?? 'none'} by default' : ''}',
    );
    for (final locale in L.supportedLocales) {
      final language = locale.languageCode;
      final listed = all.where((v) => (v['locale'] ?? '').toLowerCase().startsWith(language));
      // Wrapped, as logcat cuts a long line short.
      debugPrint(
        'TTS voices $language: ${listed.map((v) => '${v['name']}${v['network_required'] == '1' ? ' (network)' : ''}${(v['features'] ?? '').contains('notInstalled') ? ' (not installed)' : ''}').join(', ')}',
        wrapWidth: 900,
      );
    }
    if (_oneVoice) {
      _fallbackVoice = oneVoice(voices, _defaultVoice);
      return;
    }
    if (voices.length < 2) return;

    final cast = castVoices(voices, defaultVoice: _defaultVoice);
    _voiceAssignments.addAll(cast.bySpeaker);
    _fallbackVoice = cast.fallback;
    debugPrint(
      'TTS cast: ${cast.bySpeaker.entries.map((e) => '${e.key}=${e.value['name']}').join(', ')}; '
      'anyone else=${cast.fallback?['name']}',
      wrapWidth: 900,
    );
  }

  /// The pitch [profile] is spoken at in [voice]: as written in a voice of the
  /// character's own gender, and pushed apart by gender in any other — one
  /// whose gender is unknown (another engine, or the engine's default), or of
  /// the other gender (a phone with no voice of theirs, or one voice for all).
  /// Pitch is then all that tells a man from a woman, and the written pitches,
  /// tuned for matching voices, are too close to neutral to do it.
  ///
  /// The result is then fitted to the [engine]'s ([SpeechEngine.fitPitch]).
  @visibleForTesting
  static double pitchFor(VoiceProfile profile, Map<String, String>? voice, {String? engine}) {
    final gender = profile.gender;
    if (gender == null || (voice != null && genderOf(voice) == gender)) return profile.pitch;
    return speechEngine(engine).fitPitch(profile.pitch * (gender == VoiceGender.male ? 0.85 : 1.15));
  }

  /// How fast [profile] speaks against the runner's speech rate, fitted to the
  /// [engine] ([SpeechEngine.fitPace]).
  @visibleForTesting
  static double rateFor(VoiceProfile profile, {String? engine}) =>
      speechEngine(engine).fitPace(profile.rateScale);

  /// The gender of one of the engine's voices, where its name says so
  /// ([voiceGender]), or null. Android's voice list has no gender field. An
  /// unknown engine's voices come back null and are handed out as before,
  /// with pitch alone telling the characters apart.
  @visibleForTesting
  static VoiceGender? genderOf(Map<String, String> voice) => voiceGender(voice['name'] ?? '');

  /// [voices] without the slow ones ([isSlowVoice]), wherever a faster voice
  /// of the same gender can stand in.
  static List<Map<String, String>> _preferFast(List<Map<String, String>> voices) {
    bool slow(Map<String, String> v) => isSlowVoice(v['name'] ?? '');
    final covered = {for (final v in voices) if (!slow(v)) genderOf(v)};
    return [for (final v in voices) if (!slow(v) || !covered.contains(genderOf(v))) v];
  }

  /// Hands [voices] out to the cast, in [VoiceProfile.castOrder]: each
  /// character a voice of their own gender, varied by accent before any
  /// accent repeats, wrapping round when there are fewer voices than
  /// characters. A gender the phone has no known voice of takes the voices
  /// of unknown gender, and failing those any voice. The fallback, for a
  /// speaker outside the cast, is the engine's [defaultVoice] where it is one
  /// of [voices] — the runner may have chosen it, slow or not — else the
  /// first voice of unknown gender, or the first voice. Slow voices are cast
  /// only where nothing else will do ([_preferFast]).
  @visibleForTesting
  static ({Map<String, Map<String, String>> bySpeaker, Map<String, String>? fallback}) castVoices(
    List<Map<String, String>> voices, {
    Map<String, String>? defaultVoice,
  }) {
    if (voices.isEmpty) return (bySpeaker: const {}, fallback: null);
    final chosen = voices.where((v) => v['name'] == defaultVoice?['name']).firstOrNull;
    voices = _preferFast(voices);
    final unknown = _byAccent(voices.where((v) => genderOf(v) == null));
    final pools = {for (final g in VoiceGender.values) g: _byAccent(voices.where((v) => genderOf(v) == g))};
    final everyone = _byAccent(voices);
    final next = <List<Map<String, String>>, int>{};
    final bySpeaker = <String, Map<String, String>>{};
    for (final speaker in VoiceProfile.castOrder) {
      final gender = VoiceProfile.of(speaker).gender;
      final own = gender == null ? const <Map<String, String>>[] : pools[gender]!;
      final pool = own.isNotEmpty ? own : (unknown.isNotEmpty ? unknown : everyone);
      final at = next[pool] ?? 0;
      bySpeaker[speaker] = pool[at % pool.length];
      next[pool] = at + 1;
    }
    return (bySpeaker: bySpeaker, fallback: chosen ?? unknown.firstOrNull ?? everyone.first);
  }

  /// [voices] by name, then interleaved by accent (`en-us`, `en-gb`, …) so
  /// that consecutive characters sound from different places.
  static List<Map<String, String>> _byAccent(Iterable<Map<String, String>> voices) {
    final sorted = voices.toList()..sort((a, b) => (a['name'] ?? '').compareTo(b['name'] ?? ''));
    final byLocale = <String, List<Map<String, String>>>{};
    for (final v in sorted) {
      byLocale.putIfAbsent((v['locale'] ?? '').toLowerCase(), () => []).add(v);
    }
    final queues = byLocale.values.toList();
    return [
      for (var i = 0; queues.any((q) => i < q.length); i++)
        for (final q in queues)
          if (i < q.length) q[i],
    ];
  }

  @override
  Future<SpeechStatus> checkSpeech(String language, {bool again = false}) {
    final check = _queue.then((_) => _checkSpeechNow(language, again: again));
    _queue = check.then((_) {}, onError: (_) {});
    return check;
  }

  /// Whether the engine changes its pace when asked, measured once per engine
  /// and on [checkSpeech] again; only for an engine that may ignore it behind
  /// a switch of its own ([SpeechEngine.mayIgnorePace]).
  bool? _honoursRate;
  String? _honoursRateOf;

  Future<SpeechStatus> _checkSpeechNow(String language, {required bool again}) async {
    var engines = const <String>[];
    try {
      engines = [for (final e in await _tts.getEngines as List? ?? const []) '$e'];
      if (again) {
        final chosen = await _readEngine();
        // Android binds an app to the engine it had when the app started; one
        // chosen since is only heard once the app asks for it.
        if (chosen != null && chosen != _engine) {
          await _tts.setEngine(chosen);
          // The new engine was told neither, whatever was told the old one.
          _engineLanguage = '';
          _engineVoice = null;
        }
        await _assignVoices();
        _honoursRateOf = null;
      }
      if (speechEngine(_engine).mayIgnorePace && _honoursRateOf != _engine) {
        _honoursRate = await _measureRate(language);
        _honoursRateOf = _engine;
      }
    } on Object catch (e) {
      debugPrint('Speech check incomplete: $e');
    }
    final status = SpeechStatus.of(
      engine: _engine,
      engines: engines,
      language: language,
      voices: usableVoices(_allVoices, language: language).length,
      englishVoices: usableVoices(_allVoices).length,
      honoursRate: _honoursRateOf == _engine ? _honoursRate : null,
    );
    debugPrint('TTS check: ${status.package}, $language, ${status.voices} voices, ${status.problem?.name ?? 'fine'}');
    return status;
  }

  /// Whether a line written to a file at a slow pace comes out clearly longer
  /// than at a fast one, null where that cannot be told. Nothing is heard.
  /// SherpaTTS with its switch off made both the same length, 85 and 92 KB;
  /// with it on, 151 and 65, as other engines do.
  Future<bool?> _measureRate(String language) async {
    final dir = await getTemporaryDirectory();
    final sizes = <int>[];
    await _tts.awaitSynthCompletion(true);
    try {
      await _setEngineLanguage(hasVoiceFor(language) ? language : 'en-US');
      for (final rate in const [0.25, 0.75]) {
        await _tts.setSpeechRate(rate);
        final file = File('${dir.path}/speech_check_$rate.wav');
        if (file.existsSync()) file.deleteSync();
        await _tts
            .synthesizeToFile('One, two, three, four, five, six, seven.', file.path, true)
            .timeout(const Duration(seconds: 10));
        if (!file.existsSync()) return null;
        sizes.add(file.lengthSync());
        file.deleteSync();
      }
    } finally {
      await _tts.awaitSynthCompletion(false);
    }
    return sizes[1] > 0 && sizes[0] / sizes[1] > 1.5;
  }

  Future<String?> _readEngine() async {
    try {
      final raw = await _tts.getDefaultEngine;
      return raw is String ? raw : null;
    } on Object catch (e) {
      debugPrint('Speech engine unknown: $e');
      return null;
    }
  }

  Future<Map<String, String>?> _readDefaultVoice() async {
    try {
      final raw = await _tts.getDefaultVoice;
      if (raw is! Map) return null;
      return raw.map((k, v) => MapEntry('$k', '$v'));
    } on Object catch (e) {
      debugPrint('Default voice unavailable: $e');
      return null;
    }
  }

  /// The voice every character shares on a phone short of memory: the
  /// engine's default where it is one of [usable] — it is already loaded, and
  /// the runner may have chosen it in Android's settings — or else the first.
  @visibleForTesting
  static Map<String, String>? oneVoice(List<Map<String, String>> usable, Map<String, String>? defaultVoice) =>
      usable.where((v) => v['name'] == defaultVoice?['name']).firstOrNull ??
      _preferFast(usable).firstOrNull;

  /// Voices in [language] (English unless said) that can speak with no
  /// connection and are on the device.
  ///
  /// The engine lists every voice it could offer, including ones it streams
  /// from a server and ones not yet downloaded. Given one of those mid-run,
  /// on a patchy signal, it either waits on the network — silence after the
  /// squelch — or fails the line.
  @visibleForTesting
  static List<Map<String, String>> usableVoices(Iterable<Map<String, String>> voices, {String language = 'en'}) => [
    for (final v in voices)
      if ((v['locale'] ?? '').toLowerCase().startsWith(language.toLowerCase()) &&
          v['network_required'] != '1' &&
          !(v['features'] ?? '').split('\t').contains('notInstalled'))
        v,
  ];

  /// The longest a line may take before it is given up on: generous enough
  /// for the slowest voice at the slowest speech rate, with room for the
  /// engine waking up.
  @visibleForTesting
  static Duration speechBudget(String text, double rate) =>
      Duration(milliseconds: 8000 + (text.length * 90 * 0.5 / rate.clamp(0.1, 1.0)).round());

  @override
  Future<void> applyProfile(Profile profile) async {
    final interruptChanged = profile.audioInterrupt != _profile.audioInterrupt;
    final wasOneVoice = _oneVoice;
    _profile = profile;
    if (interruptChanged) await _configureSession();
    if (_oneVoice != wasOneVoice) _handOutVoices();
    await _music.setVolume(profile.musicVolume);
    if (_musicHoldsFocus && !profile.runMusicOn) await _stopMusic();
    await _bedPlayer.setVolume(_bedVolume);
    await _sfxPlayer.setVolume(profile.sfxVolume);
    // Only ever turns it off: the bed belongs to a run, which starts it, and a
    // change in Settings must not start a drone with no run to stop it.
    if (!profile.ambientBedOn) await setAmbientBed(false);
  }

  @override
  Future<void> speakBeat(List<StoryLine> lines, {bool announce = true}) {
    if (lines.isEmpty) return Future.value();
    // Chain onto the queue so overlapping triggers never overlap in the ear.
    final generation = _beatGeneration;
    final next = _queue
        .then((_) => generation == _beatGeneration ? _speakBeatNow(lines, generation, announce: announce) : null)
        .catchError((Object e, StackTrace s) {
      debugPrint('Beat playback failed: $e\n$s');
    });
    _queue = next;
    return next;
  }

  Future<void> _speakBeatNow(List<StoryLine> lines, int generation, {required bool announce}) async {
    bool cut() => generation != _beatGeneration;
    await _takeFocus();
    if (cut()) {
      // Stopped while focus was being taken: stopAll may have released it
      // before this caught up, so it is given back here.
      if (_focusHeld && !_musicHoldsFocus) await _releaseFocus();
      return;
    }
    _speaking = true;
    await _applyDuck();
    try {
      await _playSfx('comm_open');
      StoryLine? previous;
      for (final line in lines) {
        if (cut()) return;
        _events.add(NarrationEvent(line));
        if (announce && _announce && _profile.voiceEnabled && announces(previous, line)) {
          await _speak(
            StoryLine(
              speaker: 'SYSTEM',
              text: l10n.spokenIncoming(spokenName(line.speaker)),
              language: l10n.localeName,
            ),
            cut,
          );
          if (cut()) return;
        }
        previous = line;
        if (line.sfxBefore != null) await _playSfx(line.sfxBefore!);
        if (cut()) return;
        await _speak(line, cut);
        if (cut()) return;
        if (line.sfxAfter != null) await _playSfx(line.sfxAfter!);
        if (line.pauseAfterMs > 0) {
          await Future<void>.delayed(Duration(milliseconds: line.pauseAfterMs));
        }
      }
      if (!cut()) await _playSfx('comm_close');
    } finally {
      // A cut beat leaves the rest to stopAll, which has already handed focus
      // back: a second release here would cancel the guard's nudge, and the
      // rest could clobber a beat of the next run.
      if (!cut()) {
        _events.add(const NarrationEvent(null));
        _speaking = false;
        await _applyDuck();
        await _releaseFocus();
      }
    }
  }

  /// Whether [line] is announced before it is said: a story character's line
  /// whose speaker differs from the one before it in the beat ([previous],
  /// null for the first). Lines the app writes — splits, a resumed run — and
  /// the system voice itself never are.
  @visibleForTesting
  static bool announces(StoryLine? previous, StoryLine line) {
    final speaker = line.speaker.toUpperCase();
    return line.fromPack && speaker != 'SYSTEM' && speaker != previous?.speaker.toUpperCase();
  }

  /// A speaker's name as the engine should say it: "POSTMASTER" in capitals
  /// can be read letter by letter, so it is given as "Postmaster".
  static String spokenName(String speaker) => speaker
      .split(' ')
      .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');

  @override
  bool hasVoiceFor(String language) =>
      language == 'en' || usableVoices(_allVoices, language: language).isNotEmpty;

  Future<void> _speak(StoryLine line, bool Function() cut) async {
    if (!_ready || !_profile.voiceEnabled) {
      // Muted: still hold the line on screen for about as long as it would
      // have taken to say, so the HUD paces the same way.
      final ms = (line.text.length * 55).clamp(900, 9000);
      await Future<void>.delayed(Duration(milliseconds: ms));
      return;
    }
    final voice = VoiceProfile.of(line.speaker);
    line = spokenForm(line, hasVoiceFor: hasVoiceFor);
    final language = _languageOf(line);
    final foreign = language != null && language != 'en';
    try {
      await _setEngineLanguage(foreign ? language : 'en-US');
      final key = line.speaker.toUpperCase();
      final own = foreign ? null : _voiceAssignments[key];
      // A story line is spread across the language's voices by speaker, the
      // way English ones are; a line the app wrote takes the first.
      final assigned = foreign
          ? (line.fromPack && !_oneVoice ? _voiceIn(language, speaker: key) : _voiceIn(language))
          : own ?? _fallbackVoice;
      // Always set one way or the other: the engine keeps the last voice it
      // was given, which is somebody else's.
      if (assigned == null) {
        await _clearVoice();
      } else if (assigned['name'] != _engineVoice) {
        await _tts.setVoice(assigned);
        _engineVoice = assigned['name'];
      }
      await _tts.setPitch(pitchFor(voice, assigned, engine: _engine).clamp(0.5, 2.0));
      final rate = (_profile.speechRate * rateFor(voice, engine: _engine)).clamp(0.1, 1.0);
      await _tts.setSpeechRate(rate);
      // Setting up a voice takes a moment (a language switch most of all); a
      // stop that landed meanwhile found nothing to cut, so the line would
      // otherwise be said in full after the run had ended.
      if (cut()) return;
      // A line cut by stopAll is not a failed voice, and is not said again.
      if (await _say(line, rate) || assigned == null || cut()) return;
      // The voice failed. Say it again in the engine's default, and keep that
      // for the rest of the session rather than paying for the same failure on
      // every line.
      debugPrint('Voice ${assigned['name']} failed for ${line.speaker}; using the default');
      if (foreign) {
        _languageVoices[language] = null;
        _speakerVoices.removeWhere((k, _) => k.startsWith('$language/'));
      } else if (own != null) {
        _voiceAssignments.remove(key);
      } else {
        _fallbackVoice = null;
      }
      await _clearVoice();
      if (cut()) return;
      await _say(line, rate);
    } on Object catch (e) {
      debugPrint('TTS failed for ${line.speaker}: $e');
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
  }

  /// What is actually said for [line]: the line itself, or — for a
  /// translated story line with no voice of its language on the phone — the
  /// line it was made from, in the pack's own language and the speaker's own
  /// voice, rather than the translation read by whatever the engine falls
  /// back to. The screen still shows the translation, and the briefing said
  /// why.
  @visibleForTesting
  static StoryLine spokenForm(StoryLine line, {required bool Function(String language) hasVoiceFor}) {
    final language = _languageOf(line);
    if (line.original case final source? when language != null && !hasVoiceFor(language)) {
      return StoryLine(
        speaker: line.speaker,
        text: source,
        sfxBefore: line.sfxBefore,
        sfxAfter: line.sfxAfter,
        pauseAfterMs: line.pauseAfterMs,
        language: line.originalLanguage,
        fromPack: line.fromPack,
      );
    }
    return line;
  }

  static String? _languageOf(StoryLine line) => line.language?.split(RegExp('[-_]')).first.toLowerCase();

  /// A voice of [language], or null to let the engine pick. With a
  /// [speaker], each speaker keeps one of the language's voices, so two
  /// characters differ by more than pitch where the phone has several.
  Map<String, String>? _voiceIn(String language, {String? speaker}) {
    final first = _languageVoices.putIfAbsent(language, () {
      final usable = usableVoices(_allVoices, language: language);
      return _oneVoice ? oneVoice(usable, _defaultVoice) : _preferFast(usable).firstOrNull;
    });
    // Null after a voice failed: the engine's default from then on.
    if (first == null || speaker == null) return first;
    return _speakerVoices.putIfAbsent('$language/$speaker', () {
      final cast = castVoices(usableVoices(_allVoices, language: language), defaultVoice: _defaultVoice);
      return cast.bySpeaker[speaker] ?? cast.fallback!;
    });
  }

  final Map<String, Map<String, String>> _speakerVoices = {};

  Future<void> _setEngineLanguage(String language) async {
    if (language == _engineLanguage) return;
    _engineLanguage = language;
    _engineVoice = null;
    await _tts.setLanguage(language);
  }

  Future<void> _clearVoice() async {
    _engineVoice = null;
    await _tts.clearVoice();
  }

  /// Speaks [line] and waits for it, never unbounded: a line the engine
  /// fails, stops or simply never finishes would otherwise hold its beat open
  /// for the rest of the run — no further beats or splits, and the music never
  /// handed back. Returns whether it was spoken; false when the engine
  /// reported an error.
  Future<bool> _say(StoryLine line, double rate) async {
    _utteranceFailed = false;
    final ended = _utteranceEnded = Completer<void>();
    await Future.any([_tts.speak(line.spoken), ended.future]).timeout(
      speechBudget(line.spoken, rate),
      onTimeout: () async {
        debugPrint('TTS gave no answer for ${line.speaker}; moving on');
        await _tts.stop();
      },
    );
    return !_utteranceFailed;
  }

  @override
  Future<void> sfx(String name) => _playSfx(name);

  Future<void> _playSfx(String name) async {
    if (_profile.sfxVolume <= 0) return;
    try {
      await _sfxPlayer.setAsset(sfxAsset(name, Season.active));
      await _sfxPlayer.setVolume(_profile.sfxVolume);
      // Every effect is a few seconds at most; the bound only matters if the
      // player never reports the end, which would stall the beat behind it.
      await _sfxPlayer.play().timeout(const Duration(seconds: 8), onTimeout: () {});
      await _sfxPlayer.stop();
    } on Object catch (e) {
      debugPrint('SFX $name failed: $e');
    }
  }

  String? _bedAsset;

  /// Where an effect is played from: the season's own version when it has
  /// one, the ordinary one otherwise. Story packs name effects plainly and
  /// get the seasonal sound for free.
  static String sfxAsset(String name, Season? season) => season != null && season.sfxVariants.contains(name)
      ? 'assets/sfx/${season.sfxFolder}/$name.wav'
      : 'assets/sfx/$name.wav';

  /// The drone is run music like a song, so it answers to the same slider. It
  /// sits well under it, being a bed rather than something to listen to.
  double get _bedVolume => _profile.musicVolume * 0.45;

  double get _bedVolumeUnderSpeech => _profile.musicVolume * 0.1;

  @override
  Future<void> setAmbientBed(bool on) async {
    try {
      if (on) {
        if (!_bedOn) _runPaused = _interrupted = _unplugged = false;
        // Reloaded when the season has changed since, so the bed follows it.
        final asset = sfxAsset('drone', Season.active);
        if (_bedAsset != asset) {
          await _bedPlayer.setAsset(asset);
          _bedAsset = asset;
        }
        await _bedPlayer.setVolume(_bedVolume);
      }
      _bedOn = on;
      await _syncBed();
    } on Object catch (e) {
      debugPrint('Ambient bed failed: $e');
    }
  }

  /// Plays the bed only while it is the choice and nothing is holding the music.
  Future<void> _syncBed() async {
    final play = _bedOn && !_musicHeld;
    if (play && !_bedPlayer.playing) {
      // Not awaited: play() completes when playback ends, and a loop never
      // does. Awaiting it left every caller hanging for as long as it played.
      unawaited(_bedPlayer.play().catchError((Object e) => debugPrint('Ambient bed failed: $e')));
    } else if (!play && _bedPlayer.playing) {
      await _bedPlayer.pause();
    }
  }

  Future<void> _takeFocus() async {
    if (_focusHeld) return;
    // Recorded before the music stops, so the guard knows there was something
    // to put back. Either call also invalidates a nudge still pending from the
    // previous beat, which must not land in the middle of this one.
    if (_profile.resumeMusic) {
      await _resume.beforeInterrupt();
    } else {
      _resume.cancel();
    }
    try {
      await _session?.setActive(true);
      _focusHeld = true;
      if (_bedPlayer.playing) await _bedPlayer.setVolume(_bedVolumeUnderSpeech);
    } on Object catch (e) {
      debugPrint('Audio focus request failed: $e');
    }
  }

  Future<void> _releaseFocus() async {
    if (_musicHoldsFocus) return;
    if (!_focusHeld) {
      _resume.cancel();
      return;
    }
    _focusHeld = false;
    try {
      if (_bedPlayer.playing) await _bedPlayer.setVolume(_bedVolume);
      // Let the last effect's tail finish before abandoning focus. Handing it
      // back while audio is still coming out of us is what makes some players
      // miss the AUDIOFOCUS_GAIN entirely.
      await Future<void>.delayed(const Duration(milliseconds: 250));
      // Handing focus back is what tells the music app to resume.
      await _session?.setActive(false);
    } on Object catch (e) {
      debugPrint('Audio focus release failed: $e');
    }
    // Deliberately not awaited: the guard sits watching for a couple of
    // seconds, and the next beat must not be held up behind it.
    if (_profile.resumeMusic) {
      unawaited(_resume.afterInterrupt());
    } else {
      _resume.cancel();
    }
  }

  /// Whether the music playing is a preview, not a run's.
  bool _previewing = false;

  @override
  Future<void> previewSong(String? songId) async {
    if (_musicHoldsFocus && !_previewing) return;
    if (songId == null) {
      await _stopMusic();
      return;
    }
    if (!_previewing) {
      _runPaused = _interrupted = _unplugged = _askedToDuck = false;
      _previewing = _musicHoldsFocus = true;
      try {
        await _music.setVolume(_profile.musicVolume);
        await _configureSession();
        await _takeFocus();
      } on Object catch (e) {
        debugPrint('Preview failed to start: $e');
      }
    }
    try {
      if (await _music.start(songId)) return;
    } on Object catch (e) {
      debugPrint('Preview failed to start: $e');
    }
    await _stopMusic();
  }

  @override
  Future<void> startMusic({List<String> queue = const []}) async {
    if (_previewing) await _stopMusic();
    if (!_profile.runMusicOn || _musicHoldsFocus) return;
    // Shuffle or a folder with nothing in it. Taking focus now would pause the
    // runner's own player for a run with nothing to play instead.
    if (queue.isEmpty && reservedSongIds.contains(_profile.music)) return;
    _runPaused = _interrupted = _unplugged = _askedToDuck = false;
    _musicHoldsFocus = true;
    await _music.setVolume(_profile.musicVolume);
    try {
      await _configureSession();
      // Before the song starts, so the guard records the runner's player and
      // not our own.
      await _takeFocus();
      final started = queue.isEmpty
          ? await _music.start(_profile.music)
          : await _music.start(queue.first, then: queue.sublist(1));
      if (started) return;
    } on Object catch (e) {
      debugPrint('Music failed to start: $e');
    }
    await _stopMusic();
  }

  /// Our own track is released first, so that whatever the guard then sees
  /// playing is the runner's player coming back.
  Future<void> _stopMusic() async {
    if (!_musicHoldsFocus) return;
    await _music.stop();
    _musicHoldsFocus = _previewing = false;
    await _releaseFocus();
    try {
      await _configureSession();
    } on Object catch (e) {
      debugPrint('Audio session reset failed: $e');
    }
  }

  @override
  Future<void> setMusicPaused(bool paused) async {
    _runPaused = paused;
    await _applyMusicHold();
  }

  @override
  Future<void> setMusicLevel(MusicLevel level, {bool atOnce = false}) async {
    if (_musicHoldsFocus) await _music.setLevel(level, atOnce: atOnce);
  }

  Future<void> _applyMusicHold() async {
    try {
      await _syncBed();
    } on Object catch (e) {
      debugPrint('Ambient bed failed: $e');
    }
    if (!_musicHoldsFocus) return;
    await _music.setPaused(_musicHeld);
  }

  Future<void> _applyDuck() async {
    if (_musicHoldsFocus) await _music.setDucked(_speaking || _askedToDuck);
  }

  /// A phone call, another app taking over, and headphones coming out: Android
  /// tells us, and playing on would be wrong in each case.
  void _watchSession() {
    final session = _session;
    if (session == null) return;
    _sessionEvents
      ..add(
        session.interruptionEventStream.listen((event) {
          if (event.type == AudioInterruptionType.duck) {
            _askedToDuck = event.begin;
            unawaited(_applyDuck());
          } else {
            _interrupted = event.begin;
            unawaited(_applyMusicHold());
          }
        }),
      )
      ..add(
        session.becomingNoisyEventStream.listen((_) {
          _unplugged = true;
          unawaited(_applyMusicHold());
        }),
      )
      ..add(
        session.devicesChangedEventStream.listen((event) {
          // The speaker is always there, so anything added is what came back.
          if (_unplugged && event.devicesAdded.any((d) => d.isOutput)) {
            _unplugged = false;
            unawaited(_applyMusicHold());
          }
        }),
      );
  }

  @override
  Future<void> stopAll() async {
    _queue = Future.value();
    _beatGeneration++;
    if (_speaking) {
      _speaking = false;
      _events.add(const NarrationEvent(null));
    }
    _bedOn = false;
    // Each on its own: a phone with no speech engine must still lose the drone.
    for (final stop in [_tts.stop, _sfxPlayer.stop, _bedPlayer.stop]) {
      try {
        await stop();
      } on Object catch (e) {
        debugPrint('Narrator stop failed: $e');
      }
    }
    // One or the other. A second release finds nothing held and cancels the
    // guard's nudge, which is what the first has just set going.
    if (_musicHoldsFocus) {
      await _stopMusic();
    } else {
      await _releaseFocus();
    }
  }

  @override
  Future<void> dispose() async {
    await stopAll();
    for (final sub in _sessionEvents) {
      await sub.cancel();
    }
    await _sfxPlayer.dispose();
    await _bedPlayer.dispose();
    await _events.close();
  }
}
