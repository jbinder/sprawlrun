import 'mission.dart';
import 'voice.dart';

/// One character's voice and the key it is cast under: `<pack>/<NAME>` for a
/// pack's own character, `SYSTEM` for the app's voice, and the bare name for
/// a speaker nobody described, who is cast no voice of their own.
typedef CastVoice = ({String key, VoiceProfile voice});

/// Every character the packs describe, by the pack that describes them.
///
/// A line is spoken in its own pack's description of its speaker; a pack that
/// lets a character speak without describing them borrows the first
/// description of that name, the shipped packs' before an imported one's, so
/// a fan pack's KESTREL still sounds like her. Pure, so the narrator and the
/// screens resolve a line the same way.
class VoiceCast {
  VoiceCast._(this.packs, this._byName);

  /// The packs' `voices` blocks, in [packs]' order, each in the order the
  /// pack lists its characters — the order they are given voices in.
  final List<({String packId, Map<String, VoiceProfile> voices})> packs;

  final Map<String, CastVoice> _byName;

  static final empty = VoiceCast._(const [], const {});

  factory VoiceCast.of(Iterable<MissionPack> packs) {
    final described = [
      for (final pack in packs)
        if (pack.voices.isNotEmpty) (packId: pack.id, voices: pack.voices),
    ];
    final byName = <String, CastVoice>{};
    for (final (:packId, :voices) in described) {
      for (final MapEntry(key: name, value: voice) in voices.entries) {
        byName.putIfAbsent(name, () => (key: '$packId/$name', voice: voice));
      }
    }
    return VoiceCast._(described, byName);
  }

  /// The voice [speaker] speaks in on a line of the pack [packId] (null for
  /// a line the app wrote).
  CastVoice resolve(String speaker, {String? packId}) {
    final name = speaker.trim().toUpperCase();
    if (packId != null) {
      for (final pack in packs) {
        if (pack.packId == packId && pack.voices[name] != null) {
          return (key: '$packId/$name', voice: pack.voices[name]!);
        }
      }
    }
    if (name == 'SYSTEM') return (key: 'SYSTEM', voice: VoiceProfile.system);
    return _byName[name] ?? (key: name, voice: VoiceProfile.neutral);
  }

  /// The voice cast under [key], or null for a key nobody is cast under.
  VoiceProfile? byKey(String key) {
    if (key == 'SYSTEM') return VoiceProfile.system;
    for (final pack in packs) {
      if (key.startsWith('${pack.packId}/')) return pack.voices[key.substring(pack.packId.length + 1)];
    }
    return null;
  }

  /// [line]'s voice.
  CastVoice of(StoryLine line) => resolve(line.speaker, packId: line.packId);

  /// How the app says [speaker]'s name on a line of the pack [packId]: as the
  /// pack's `say` spells it, or else the name with each word capitalised —
  /// "POSTMASTER" in capitals can be read letter by letter.
  String nameToSay(String speaker, {String? packId}) =>
      resolve(speaker, packId: packId).voice.say ?? titleCase(speaker);

  /// "OLD MAN" as "Old Man".
  static String titleCase(String name) => name
      .split(' ')
      .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');
}
