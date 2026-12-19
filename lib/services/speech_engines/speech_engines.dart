import 'google.dart';
import 'offline_translator.dart';
import 'rhvoice.dart';
import 'sherpa_tts.dart';
import 'speech_engine.dart';

export 'google.dart';
export 'offline_translator.dart';
export 'rhvoice.dart';
export 'sherpa_tts.dart';
export 'speech_engine.dart';

/// Every speech engine the app knows, in the order it suggests them to a
/// runner, best first: the most and most varied voices, then fewer but quick
/// ones, then one that comes with many phones, and last the one with a single
/// voice a language. Supporting another engine is a file in this folder and a
/// line here.
const List<SpeechEngine> speechEngines = [OfflineTranslator(), RhVoice(), GoogleSpeech(), SherpaTts()];

/// The engine with [package], or an [UnknownEngine].
SpeechEngine speechEngine(String? package) =>
    speechEngines.where((e) => e.package == package).firstOrNull ?? UnknownEngine(package ?? '');

/// The gender of a voice by its [name], from whichever engine knows it, or
/// failing that from "female" or "male" in it; null where nothing says. Asked
/// across engines, as a voice does not say whose it is.
VoiceGender? voiceGender(String name) {
  name = name.toLowerCase();
  for (final engine in speechEngines) {
    if (engine.genderOf(name) case final gender?) return gender;
  }
  if (name.contains('female')) return VoiceGender.female;
  if (name.contains('male')) return VoiceGender.male;
  return null;
}

/// Whether some engine says the voice named [name] is slow.
bool isSlowVoice(String name) => speechEngines.any((e) => e.isSlow(name.toLowerCase()));
