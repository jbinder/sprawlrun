import 'package:flutter/widgets.dart' show Locale;

import '../l10n/l10n.dart';
import '../models/mission.dart';
import '../models/voice.dart';
import '../models/voice_cast.dart';

/// One character to hear: who, and the pack whose description of them is
/// heard (null for SYSTEM, the app's own voice).
typedef CastMember = ({String speaker, String? packId});

/// Everyone who speaks in [packs], each in capitals, the way the narrator
/// keys their voices: pack by pack, the characters a pack describes in the
/// order it lists them, then the ones it lets speak without describing, in
/// the order they first speak, and SYSTEM last. A character who sounds the
/// same in two packs — KESTREL, described alike in every shipped one — is
/// heard once; one a pack describes otherwise is heard again in that pack's
/// voice. Chase lines count; signals are never spoken.
List<CastMember> castOf(Iterable<MissionPack> packs, VoiceCast cast) {
  final heard = <(String, VoiceProfile)>{};
  return [
    for (final pack in packs)
      for (final speaker in _speakersOf(pack))
        if (heard.add((speaker, cast.resolve(speaker, packId: pack.id).voice))) (speaker: speaker, packId: pack.id),
    (speaker: 'SYSTEM', packId: null),
  ];
}

List<String> _speakersOf(MissionPack pack) {
  final speakers = <String>{
    for (final mission in pack.missions)
      for (final beat in mission.beats)
        for (final line in [...beat.lines, ...?beat.chase?.escapedLines, ...?beat.chase?.caughtLines])
          line.speaker.trim().toUpperCase(),
  }..removeWhere((s) => s.isEmpty || s == 'SYSTEM');
  return [
    for (final speaker in pack.voices.keys)
      if (speakers.contains(speaker)) speaker,
    for (final speaker in speakers)
      if (!pack.voices.containsKey(speaker)) speaker,
  ];
}

/// The line each of [members] says when the runner hears the voices, in
/// [language] as [said] words it, naming themselves as [cast] says their name.
/// A story line of their pack, so it is spoken as one is on a run: in the
/// character's own voice, and in English, which it carries, on a phone
/// without a voice of [language].
List<StoryLine> voiceCheckLines(
  List<CastMember> members,
  VoiceCast cast, {
  required L said,
  required String language,
}) {
  final english = language == 'en' ? null : lookupL(const Locale('en'));
  return [
    for (final (:speaker, :packId) in members)
      () {
        final name = cast.nameToSay(speaker, packId: packId);
        return StoryLine(
          speaker: speaker,
          text: said.spokenVoiceCheck(name),
          language: english == null ? null : language,
          original: english?.spokenVoiceCheck(name),
          fromPack: true,
          packId: packId,
        );
      }(),
  ];
}
