import '../../l10n/l10n.dart';
import 'speech_engine.dart';

/// RHVoice (F-Droid): quick, with a few clear voices. Its voices are named
/// plainly: the CMU Arctic speakers and Alan. "English" is the language's own
/// entry, not a speaker, and stays unknown.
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
  List<String> steps(L l, String language) => [downloadStep(l, language)];

  @override
  List<String> voicesToGet(String language) => language == 'en' ? const ['Alan', 'BDL', 'CLB', 'SLT'] : const [];

  @override
  VoiceGender? genderOf(String name) => _speakers[name];

  static const _speakers = {
    'alan': VoiceGender.male,
    'bdl': VoiceGender.male,
    'clb': VoiceGender.female,
    'slt': VoiceGender.female,
  };
}
