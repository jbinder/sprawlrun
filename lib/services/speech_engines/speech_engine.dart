import '../../l10n/l10n.dart';
import '../../models/voice.dart';

export '../../models/voice.dart' show VoiceGender;

/// What the app knows about one speech engine (an Android TTS app): how to
/// read its voices, how far it can be pushed from its natural sound, and where
/// to get it.
///
/// Each engine the app knows is a subclass in a file of its own in this folder,
/// listed in `speech_engines.dart`; nothing else in the app names an engine.
/// One without an entry is an [UnknownEngine]: every character's pitch and
/// pace as written, and voices handed out without regard to gender.
abstract class SpeechEngine {
  const SpeechEngine();

  /// The engine's Android package, as `TTS voices:` in logcat names it.
  String get package;

  /// What the engine calls itself, as the runner finds it in an app store.
  /// A name, so never translated.
  String get name;

  /// Where to get it, or null for one that comes with many phones.
  Uri? get store => Uri.https('f-droid.org', '/packages/$package/');

  /// What it offers, in a line, for the list of recommended engines.
  String about(L l) => '';

  /// What to tell a runner once when they start using it, though it works: that
  /// it cannot give each character a voice of their own, and better ones can.
  /// Null for an engine that can.
  String? notice(L l) => null;

  /// What to do in it, step by step, so that it speaks [language] (the app's)
  /// with as many voices as it can. [installed] are the voices it has, by name.
  List<String> steps(L l, String language, {List<String> installed = const []}) => const [];

  /// The voices worth downloading in it for [language], by the names it shows
  /// them under, or empty where the app does not know them.
  List<String> voicesToGet(String language) => const [];

  /// Those of [voicesToGet] that none of the [installed] voices is. The engine
  /// may name a voice by more than its download list does: "Northern English"
  /// is `en|tts-piper-en-gb-northern-english-male-medium|…`. So a voice counts
  /// as there when its words stand together in an installed one's name.
  List<String> missingVoices(String language, List<String> installed) {
    String words(String name) => ' ${name.toLowerCase().split(RegExp('[^a-z0-9]+')).join(' ')} ';
    final have = installed.map(words).toList();
    return [
      for (final voice in voicesToGet(language))
        if (!have.any((name) => name.contains(words(voice)))) voice,
    ];
  }

  /// A step that names the [missingVoices] for [language], or asks for its
  /// voices in the app where there are none to name.
  String downloadStep(L l, String language, List<String> installed) {
    final voices = missingVoices(language, installed);
    return voices.isEmpty ? l.speechStepVoicesInApp : l.speechStepNamedVoices(voices.join(', '));
  }

  /// The gender of the voice named [name] (lower case), where it is one of
  /// this engine's and its name says. Each was read from the app's
  /// `TTS voices:` logcat line with the engine installed, not guessed: a name
  /// that never matches costs nothing, a wrong gender casts a man's voice for
  /// a woman.
  VoiceGender? genderOf(String name) => null;

  /// Whether the voice named [name] (lower case) is too slow to cast where a
  /// faster one of the same gender can stand in.
  bool isSlow(String name) => false;

  /// Whether it tells its voices apart by gender, so that more of them give
  /// more characters a voice of their own.
  bool get namesVoices => false;

  /// Whether it may ignore the pitch and pace asked of it, behind a setting
  /// of its own; the speech check then measures it.
  bool get mayIgnorePace => false;

  /// How much of a pitch above natural is kept, from 0 (none) to 1 (all).
  double get raisedPitch => 1;

  /// How much of a pitch below natural is kept, from 0 (none) to 1 (all).
  double get loweredPitch => 1;

  /// How much of a pace slower than natural is kept, from 0 (none) to 1 (all).
  double get slowPace => 1;

  /// [pitch] as this engine is asked for it, where 1 is natural.
  double fitPitch(double pitch) => _keep(pitch, pitch > 1 ? raisedPitch : loweredPitch);

  /// [pace] as this engine is asked for it, where 1 is natural.
  double fitPace(double pace) => _keep(pace, pace < 1 ? slowPace : 1);

  static double _keep(double value, double share) => share == 1 ? value : 1 + (value - 1) * share;
}

/// An engine the app has no entry for.
class UnknownEngine extends SpeechEngine {
  const UnknownEngine(this.package);

  @override
  final String package;

  @override
  String get name => package;

  @override
  Uri? get store => null;

  @override
  String notice(L l) => l.speechNoticeUnknown;
}
