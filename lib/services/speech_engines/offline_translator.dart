import '../../l10n/l10n.dart';
import 'speech_engine.dart';

/// Offline Translator (F-Droid): the most and most varied voices. It names a
/// voice by its model, then the speaker: `en|tts-piper-en-gb-alan-medium|alan`.
///
/// Its Piper speakers are listed by name; Kokoro's say their accent and gender
/// in the name (`af_heart`, `bm_george`), but take 1.2 to 1.8 seconds to make
/// one second of speech on a 2021 phone, so every line opened on silence and
/// the long ones ran out of time. The "requested voice … was not found" it
/// logs for Piper's is harmless: each is a model of one speaker, which is the
/// one it falls back to.
class OfflineTranslator extends SpeechEngine {
  const OfflineTranslator();

  @override
  String get package => 'dev.davidv.translator';

  @override
  String get name => 'Offline Translator';

  @override
  bool get namesVoices => true;

  @override
  String about(L l) => l.speechAboutOfflineTranslator;

  @override
  List<String> steps(L l, String language, {List<String> installed = const []}) => [downloadStep(l, language, installed)];

  /// Its fast Piper voices, as its download list names them.
  @override
  List<String> voicesToGet(String language) => switch (language) {
    'en' => const ['Alba', 'Amy', 'Jenny', 'HFC female', 'Alan', 'HFC male', 'Northern English', 'Joe'],
    'es' => const ['Daniela', 'Claude', 'Sharvard', 'Ald', 'Carlfm', 'Davefx'],
    _ => const [],
  };

  @override
  VoiceGender? genderOf(String name) {
    if (!name.contains('|')) return null;
    final speaker = name.split('|').last;
    if (_speakers[speaker] case final gender?) return gender;
    return switch (RegExp(r'^[a-z]([fm])_').firstMatch(speaker)?.group(1)) {
      'f' => VoiceGender.female,
      'm' => VoiceGender.male,
      _ => null,
    };
  }

  @override
  bool isSlow(String name) => name.contains('kokoro');

  static const _speakers = {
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
  };
}
