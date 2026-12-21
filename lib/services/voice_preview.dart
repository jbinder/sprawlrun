import 'package:flutter/widgets.dart' show Locale;

import '../l10n/l10n.dart';
import '../models/mission.dart';
import 'narrator.dart';

/// Everyone who speaks in [packs], each once and in capitals, the way the
/// narrator keys their voices: the shipped cast first, in
/// [VoiceProfile.castOrder], then the packs' own characters in the order they
/// first speak, and SYSTEM last. Chase lines count; signals are never spoken.
List<String> castOf(Iterable<MissionPack> packs) {
  final speakers = <String>{
    for (final pack in packs)
      for (final mission in pack.missions)
        for (final beat in mission.beats)
          for (final line in [...beat.lines, ...?beat.chase?.escapedLines, ...?beat.chase?.caughtLines])
            line.speaker.trim().toUpperCase(),
  }..removeWhere((s) => s.isEmpty || s == 'SYSTEM');
  return [
    for (final speaker in VoiceProfile.castOrder)
      if (speakers.contains(speaker)) speaker,
    for (final speaker in speakers)
      if (!VoiceProfile.castOrder.contains(speaker)) speaker,
    'SYSTEM',
  ];
}

/// The line each of [cast] says when the runner hears the voices, in
/// [language] as [said] words it. A story line, so it is spoken as one is on a
/// run: in the character's own voice, and in English, which it carries, on a
/// phone without a voice of [language].
List<StoryLine> voiceCheckLines(List<String> cast, {required L said, required String language}) {
  final english = language == 'en' ? null : lookupL(const Locale('en'));
  return [
    for (final speaker in cast)
      StoryLine(
        speaker: speaker,
        text: said.spokenVoiceCheck(AudioNarrator.spokenName(speaker)),
        language: english == null ? null : language,
        original: english?.spokenVoiceCheck(AudioNarrator.spokenName(speaker)),
        fromPack: true,
      ),
  ];
}
