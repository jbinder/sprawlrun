import '../../l10n/l10n.dart';
import 'speech_engine.dart';

/// RHVoice (F-Droid): quick, with a few clear voices. Its voices are named
/// plainly: the CMU Arctic speakers and Alan, and Mateo, its one Spanish voice.
/// "English" and "Spanish" are the languages' own entries, not speakers, and
/// stay unknown.
class RhVoice extends SpeechEngine {
  const RhVoice();

  @override
  String get package => 'com.github.olga_yakovleva.rhvoice.android';

  @override
  String get name => 'RHVoice';

  @override
  bool get namesVoices => true;

  @override
  String about(L l) => l.speechAboutRhVoice;

  @override
  List<String> steps(L l, String language, {List<String> installed = const []}) => [downloadStep(l, language, installed)];

  @override
  List<String> voicesToGet(String language) => switch (language) {
        'en' => const ['Alan', 'BDL', 'CLB', 'SLT'],
        'es' => const ['Mateo'],
        _ => const [],
      };

  @override
  VoiceGender? genderOf(String name) => _speakers[name];

  static const _speakers = {
    'alan': VoiceGender.male,
    'bdl': VoiceGender.male,
    'clb': VoiceGender.female,
    'slt': VoiceGender.female,
    'mateo': VoiceGender.male,
  };
}
