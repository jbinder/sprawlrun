import '../../l10n/l10n.dart';
import 'speech_engine.dart';

/// Speech Services by Google, on many phones already. Its voices are named
/// `en-gb-x-rjs-local`, where the three letters name a fixed speaker.
class GoogleSpeech extends SpeechEngine {
  const GoogleSpeech();

  @override
  String get package => 'com.google.android.tts';

  @override
  String get name => 'Speech Services by Google';

  @override
  Uri? get store => null;

  @override
  bool get namesVoices => true;

  @override
  String about(L l) => l.speechAboutGoogle;

  /// Its voices are downloaded in Android's settings, not in an app.
  @override
  List<String> steps(L l, String language, {List<String> installed = const []}) => [l.speechStepVoicesInSettings];

  @override
  VoiceGender? genderOf(String name) {
    final code = RegExp(r'^[a-z]{2}-[a-z]{2}-x-([a-z]{3})').firstMatch(name)?.group(1);
    return code == null ? null : _speakers[code];
  }

  static const _speakers = {
    // English (US, UK, Australia, India, Nigeria)
    'iob': VoiceGender.female,
    'iog': VoiceGender.female,
    'iol': VoiceGender.male,
    'iom': VoiceGender.male,
    'sfg': VoiceGender.female,
    'tpc': VoiceGender.female,
    'tpd': VoiceGender.male,
    'tpf': VoiceGender.female,
    'gba': VoiceGender.female,
    'gbb': VoiceGender.male,
    'gbc': VoiceGender.female,
    'gbd': VoiceGender.male,
    'gbg': VoiceGender.female, 'rjs': VoiceGender.male,
    'afh': VoiceGender.female,
    'aua': VoiceGender.female,
    'aub': VoiceGender.male,
    'auc': VoiceGender.female,
    'aud': VoiceGender.male,
    'ahp': VoiceGender.female,
    'cxx': VoiceGender.female,
    'ena': VoiceGender.female,
    'end': VoiceGender.male,
    'ene': VoiceGender.female, 'tfn': VoiceGender.female,
    // Spanish (Spain, US)
    'eea': VoiceGender.female,
    'eec': VoiceGender.female,
    'eed': VoiceGender.male,
    'eee': VoiceGender.female,
    'eef': VoiceGender.male,
    'esc': VoiceGender.female,
    'esd': VoiceGender.male,
    'sfb': VoiceGender.female,
  };
}
