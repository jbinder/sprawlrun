enum VoiceGender { male, female }

/// What the app knows about one speech engine (an Android TTS app): the
/// genders of its voices, and how far it can be pushed from its natural sound.
///
/// Supporting another engine is an entry in [known]. One without an entry
/// ([unknown]) gets every character's pitch and pace as written, and has its
/// voices handed out without regard to gender.
class SpeechEngine {
  const SpeechEngine({
    required this.package,
    this.voices = const {},
    this.raisedPitch = 1,
    this.loweredPitch = 1,
    this.slowPace = 1,
  });

  /// The engine's Android package, as `TTS voices:` in logcat names it.
  final String package;

  /// Its speakers by gender, lower case, matched whole. Each was read from the
  /// app's `TTS voices:` logcat line with the engine installed, not guessed: a
  /// name that never matches costs nothing, a wrong gender casts a man's voice
  /// for a woman. Speakers with "male" or "female" in the name need no entry.
  final Map<String, VoiceGender> voices;

  /// How much of a pitch above natural is kept, from 0 (none) to 1 (all).
  final double raisedPitch;

  /// How much of a pitch below natural is kept, from 0 (none) to 1 (all).
  final double loweredPitch;

  /// How much of a pace slower than natural is kept, from 0 (none) to 1 (all).
  final double slowPace;

  /// [pitch] as this engine is asked for it, where 1 is natural.
  double fitPitch(double pitch) => _keep(pitch, pitch > 1 ? raisedPitch : loweredPitch);

  /// [pace] as this engine is asked for it, where 1 is natural.
  double fitPace(double pace) => _keep(pace, pace < 1 ? slowPace : 1);

  static double _keep(double value, double share) => share == 1 ? value : 1 + (value - 1) * share;

  /// The entry for an engine's [package], or [unknown].
  static SpeechEngine of(String? package) =>
      known.where((e) => e.package == package).firstOrNull ?? unknown;

  /// The gender of a [speaker] that an engine other than [google] reports by
  /// name, or null. Asked across engines, as a voice does not say whose it is.
  static VoiceGender? genderOfSpeaker(String speaker) {
    for (final engine in known) {
      if (engine == google) continue;
      if (engine.voices[speaker] case final gender?) return gender;
    }
    return null;
  }

  static const known = [google, rhVoice, offlineTranslator, sherpaTts];

  static const unknown = SpeechEngine(package: '');

  /// Google's. Its voices are keyed by the three letters that name the speaker
  /// in `en-gb-x-rjs-local`.
  static const google = SpeechEngine(
    package: 'com.google.android.tts',
    voices: {
      // English (US, UK, Australia, India, Nigeria)
      'iob': VoiceGender.female, 'iog': VoiceGender.female, 'iol': VoiceGender.male, 'iom': VoiceGender.male,
      'sfg': VoiceGender.female, 'tpc': VoiceGender.female, 'tpd': VoiceGender.male, 'tpf': VoiceGender.female,
      'gba': VoiceGender.female, 'gbb': VoiceGender.male, 'gbc': VoiceGender.female, 'gbd': VoiceGender.male,
      'gbg': VoiceGender.female, 'rjs': VoiceGender.male,
      'afh': VoiceGender.female, 'aua': VoiceGender.female, 'aub': VoiceGender.male, 'auc': VoiceGender.female,
      'aud': VoiceGender.male,
      'ahp': VoiceGender.female, 'cxx': VoiceGender.female, 'ena': VoiceGender.female, 'end': VoiceGender.male,
      'ene': VoiceGender.female, 'tfn': VoiceGender.female,
      // Spanish (Spain, US)
      'eea': VoiceGender.female, 'eec': VoiceGender.female, 'eed': VoiceGender.male, 'eee': VoiceGender.female,
      'eef': VoiceGender.male, 'esc': VoiceGender.female, 'esd': VoiceGender.male, 'sfb': VoiceGender.female,
    },
  );

  /// RHVoice (F-Droid): the CMU Arctic speakers and Alan. "English" is the
  /// language's own entry, not a speaker, and stays unknown.
  static const rhVoice = SpeechEngine(
    package: 'com.github.olga_yakovleva.rhvoice.android',
    voices: {
      'alan': VoiceGender.male,
      'bdl': VoiceGender.male,
      'clb': VoiceGender.female,
      'slt': VoiceGender.female,
    },
  );

  /// Offline Translator (F-Droid): its Piper speakers. Kokoro's say their
  /// gender in the name. The "requested voice … was not found" it logs for
  /// Piper's is harmless: each is a model of one speaker, which is the one it
  /// falls back to.
  static const offlineTranslator = SpeechEngine(
    package: 'dev.davidv.translator',
    voices: {
      // English
      'alan': VoiceGender.male,
      'alba': VoiceGender.female,
      'amy': VoiceGender.female,
      'jenny_dioco': VoiceGender.female,
      'joe': VoiceGender.male,
      // Spanish; "M" and "F" are the two speakers of Sharvard. Claude's model
      // does not say, and is taken for a woman by its pitch (170 Hz, against
      // 114 to 133 for the men and 174 for Daniela).
      'ald': VoiceGender.male,
      'carlfm': VoiceGender.male,
      'davefx': VoiceGender.male,
      'm': VoiceGender.male,
      'claude': VoiceGender.female,
      'daniela': VoiceGender.female,
      'f': VoiceGender.female,
    },
  );

  /// SherpaTTS (F-Droid). It has one voice a language, named only by the
  /// language, so pitch and pace are all that tell its characters apart — and
  /// it ignores both until its "Apply system settings" is on. It changes pitch
  /// by playing the voice faster or slower: SYSTEM at 1.32 sounded like a
  /// child, HALCYON at 1.21 and POSTMASTER at 0.58 still strained, and a slow
  /// pace on top of that drags.
  static const sherpaTts = SpeechEngine(
    package: 'org.woheller69.ttsengine',
    raisedPitch: 0.25,
    loweredPitch: 0.6,
    slowPace: 0.5,
  );
}
