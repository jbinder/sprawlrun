import '../../l10n/l10n.dart';
import 'speech_engine.dart';

/// SherpaTTS (F-Droid), the fallback. It has one voice a language, named only
/// by the language, so pitch and pace are all that tell its characters apart,
/// and it ignores both until its "Apply system settings" is on.
///
/// It changes pitch by playing the voice faster or slower: SYSTEM at 1.32
/// sounded like a child, HALCYON at 1.21 and POSTMASTER at 0.58 still
/// strained, and a slow pace on top of that drags. So both stay near natural.
class SherpaTts extends SpeechEngine {
  const SherpaTts();

  @override
  String get package => 'org.woheller69.ttsengine';

  @override
  String get name => 'SherpaTTS';

  @override
  bool get mayIgnorePace => true;

  @override
  String about(L l) => l.speechAboutSherpa;

  @override
  String notice(L l) => l.speechNoticeSherpa;

  @override
  List<String> steps(L l, String language, {List<String> installed = const []}) => [l.speechStepSherpa];

  @override
  double get raisedPitch => 0.25;

  @override
  double get loweredPitch => 0.6;

  @override
  double get slowPace => 0.5;
}
