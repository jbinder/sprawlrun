import '../l10n/l10n.dart';
import 'speech_engines/speech_engines.dart';

/// What can stop the runner from hearing their handlers properly, worst first.
enum SpeechProblem {
  /// No speech engine on the phone: transmissions are only shown.
  noEngine,

  /// No offline voice of the runner's language, nor of English.
  noVoice,

  /// No offline voice of the runner's language, so lines are spoken in English.
  englishOnly,

  /// SherpaTTS with its "Apply system settings" off: every character sounds
  /// the same.
  pitchIgnored,
}

/// How speech stands on this phone, for the runner's language. Derived from
/// what the engine reports, never stored.
class SpeechStatus {
  const SpeechStatus({
    required this.package,
    required this.language,
    required this.voices,
    this.voiceNames = const [],
    this.problem,
    this.fewVoices = false,
  });

  /// The package of the engine in use, as Android names it, or null when
  /// there is none.
  final String? package;

  /// What the app knows of it: an [UnknownEngine] for one it has no entry for.
  SpeechEngine get engine => speechEngine(package);

  /// The language checked: the app's.
  final String language;

  /// Offline voices of [language] the engine has installed.
  final int voices;

  /// Its offline voices of [language], then of English, by name and locale:
  /// what the app needs to be told to support an engine it does not know.
  final List<String> voiceNames;

  final SpeechProblem? problem;

  /// Too few voices for each character to get one of their own: worth a word
  /// in Settings, not an interruption.
  final bool fewVoices;

  /// What is left to do in the engine, step by step: nothing once every voice
  /// the app would name is installed or, on an engine it names none for, once
  /// there is no [problem] and there are voices enough.
  List<String> steps(L l) {
    if (package == null) return const [];
    final done = engine.voicesToGet(language).isEmpty
        ? problem == null && !fewVoices
        : engine.missingVoices(language, voiceNames).isEmpty;
    return done ? const [] : engine.steps(l, language, installed: voiceNames);
  }

  /// Fewer voices than this is [fewVoices], on an engine with more to offer.
  static const enoughVoices = 4;

  /// What a dismissed notice is remembered by: the problem, and the language
  /// it was about, so a runner who switches language hears about it again.
  /// Without a problem, the engine, where it has a [SpeechEngine.notice].
  String? get noticeKey => switch (problem) {
    null => engine.notice(l10n) == null ? null : 'engine:$package',
    SpeechProblem.noEngine || SpeechProblem.pitchIgnored => problem!.name,
    final p => '${p.name}:$language',
  };

  /// The status from what the phone reports. [engines] are the packages of
  /// every engine installed, [engine] the one in use; [voices] and
  /// [englishVoices] count its offline voices of [language] and of English.
  /// [voiceNames] names them. [honoursRate] is whether it changed its pace when asked, null where that
  /// was not measured.
  static SpeechStatus of({
    required String? engine,
    required List<String> engines,
    required String language,
    required int voices,
    required int englishVoices,
    List<String> voiceNames = const [],
    bool? honoursRate,
  }) {
    if (engine == null || engine.isEmpty || engines.isEmpty) {
      return SpeechStatus(package: null, language: language, voices: 0, problem: SpeechProblem.noEngine);
    }
    final known = speechEngine(engine);
    final problem = switch (voices) {
      0 when language == 'en' || englishVoices == 0 => SpeechProblem.noVoice,
      0 => SpeechProblem.englishOnly,
      _ when honoursRate == false => SpeechProblem.pitchIgnored,
      _ => null,
    };
    return SpeechStatus(
      package: engine,
      language: language,
      voices: voices,
      voiceNames: voiceNames,
      problem: problem,
      fewVoices: voices > 0 && voices < enoughVoices && known.namesVoices,
    );
  }
}
