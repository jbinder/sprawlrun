import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sprawl_run/data/mission_repository.dart';
import 'package:sprawl_run/models/mission.dart';
import 'package:sprawl_run/models/voice.dart';
import 'package:sprawl_run/models/voice_cast.dart';
import 'package:sprawl_run/services/narrator.dart';
import 'package:sprawl_run/services/voice_preview.dart';
import 'package:sprawl_run/l10n/generated/l10n_en.dart';

MissionPack pack(String id, Map<String, Object?> voices, {List<String> speakers = const []}) => MissionPack.fromJson({
  'id': id,
  'voices': voices,
  'missions': [
    {
      'id': '${id}_1',
      'order': 1,
      'codename': 'X',
      'title': 'X',
      'suggestedGoal': {'type': 'time', 'value': 600},
      'beats': [
        {
          'id': 'b0',
          'at': {'fraction': 0.0},
          'lines': [for (final s in speakers) {'speaker': s, 'text': '…'}],
        },
      ],
    },
  ],
});

void main() {
  group('a pack describes a voice', () {
    test('by words', () {
      final v = VoiceProfile.fromJson({'gender': 'male', 'pitch': 'very low', 'pace': 'Fast'});
      expect((v.pitch, v.rateScale, v.gender), (0.6, 1.15, VoiceGender.male));
      expect(VoiceProfile.fromJson({'pitch': 'very-high', 'pace': 'very_slow'}).pitch, 1.4);
    });

    test('or by numbers, from 0.5 to 2', () {
      final v = VoiceProfile.fromJson({'pitch': 0.91, 'pace': 2});
      expect((v.pitch, v.rateScale), (0.91, 2.0));
      expect(VoiceProfile.problem({'pitch': 0.5, 'pace': 2.0}), isNull);
    });

    test('neutral, written or left out, takes any voice', () {
      expect(VoiceProfile.fromJson({'gender': 'neutral'}).gender, isNull);
      expect(VoiceProfile.fromJson({}).gender, isNull);
      expect(VoiceProfile.problem({'gender': 'neutral'}), isNull);
      expect(VoiceProfile.fromJson({'gender': 'neutral'}), VoiceProfile.fromJson({}));
    });

    test('with an accent, the way to say the name and a colour', () {
      final v = VoiceProfile.fromJson({'accent': 'GB', 'say': ' Peer-chta ', 'colour': 'Cyan'});
      expect((v.accent, v.say, v.colour), ('gb', 'Peer-chta', 'cyan'));
    });

    test('leniently where it is read: a bad field is left at its default', () {
      final v = VoiceProfile.fromJson({'gender': 'robot', 'pitch': 7, 'pace': 'brisk', 'accent': 'british', 'say': ' ', 'colour': '#ff0000'});
      expect(v, VoiceProfile.neutral);
    });

    test('and names the first field the importer must refuse', () {
      expect(VoiceProfile.problem('female'), '');
      expect(VoiceProfile.problem({'gender': 'robot'}), 'gender');
      expect(VoiceProfile.problem({'pitch': 0.4}), 'pitch');
      expect(VoiceProfile.problem({'pitch': 'medium'}), 'pitch');
      expect(VoiceProfile.problem({'pace': 2.5}), 'pace');
      expect(VoiceProfile.problem({'accent': 'en-gb'}), 'accent');
      expect(VoiceProfile.problem({'say': ''}), 'say');
      expect(VoiceProfile.problem({'colour': '#ff0000'}), 'colour');
      expect(VoiceProfile.problem({'pich': 'low'}), 'pich');
    });

    test('in a pack, by speaker in capitals and in the order written', () {
      final p = pack('p', {
        'zed': {'pitch': 'low'},
        'ADA': {'gender': 'female'},
      });
      expect(p.voices.keys, ['ZED', 'ADA']);
    });
  });

  group('a line is voiced', () {
    final a = pack('a', {
      'ECHO': {'gender': 'female', 'pitch': 'high'},
      'KESTREL': {'gender': 'female', 'pitch': 0.91},
    });
    final b = pack('b', {
      'ECHO': {'gender': 'male', 'pitch': 'low', 'say': 'Ekko'},
    });
    final cast = VoiceCast.of([a, b]);

    test("as its own pack describes the speaker, though another pack has the name", () {
      expect(cast.resolve('ECHO', packId: 'b'), (key: 'b/ECHO', voice: b.voices['ECHO']!));
      expect(cast.resolve('Echo', packId: 'a').voice.gender, VoiceGender.female);
    });

    test('as the first pack describes them, where its own does not', () {
      expect(cast.resolve('KESTREL', packId: 'b'), (key: 'a/KESTREL', voice: a.voices['KESTREL']!));
      expect(cast.resolve('ECHO').key, 'a/ECHO');
    });

    test('neutral for a speaker nobody describes, and SYSTEM in the app\'s own voice', () {
      expect(cast.resolve('STRANGER', packId: 'a'), (key: 'STRANGER', voice: VoiceProfile.neutral));
      expect(cast.resolve('SYSTEM', packId: 'a'), (key: 'SYSTEM', voice: VoiceProfile.system));
    });

    test('by the pack a parsed line comes from', () {
      final parsed = pack('b', {}, speakers: ['ECHO']);
      expect(parsed.missions.single.beats.single.lines.single.packId, 'b');
      expect(cast.of(parsed.missions.single.beats.single.lines.single).key, 'b/ECHO');
    });

    test("with its name said as the pack's say gives it", () {
      expect(cast.nameToSay('ECHO', packId: 'b'), 'Ekko');
      expect(cast.nameToSay('ECHO', packId: 'a'), 'Echo');
      expect(cast.nameToSay('OLD MAN'), 'Old Man');
    });

    test('and found again by the key it is cast under', () {
      expect(cast.byKey('b/ECHO'), b.voices['ECHO']);
      expect(cast.byKey('SYSTEM'), VoiceProfile.system);
      expect(cast.byKey('c/ECHO'), isNull);
    });
  });

  group('the phone\'s voices are dealt', () {
    Map<String, String> voice(String name, String locale) => {'name': name, 'locale': locale};
    // Google's: gba, gbc, sfg women; rjs, gbb, gbd men.
    final phone = [
      voice('en-gb-x-gba-local', 'en-GB'),
      voice('en-gb-x-gbc-local', 'en-GB'),
      voice('en-us-x-sfg-local', 'en-US'),
      voice('en-gb-x-rjs-local', 'en-GB'),
      voice('en-gb-x-gbb-local', 'en-GB'),
      voice('en-us-x-iom-local', 'en-US'),
    ];

    test("within a pack, each character a voice of their own and not SYSTEM's", () {
      final cast = VoiceCast.of([
        pack('p', {
          'ANA': {'gender': 'female'},
          'BEA': {'gender': 'female'},
          'CAL': {'gender': 'male'},
          'DAN': {'gender': 'male'},
        }),
      ]);
      final dealt = AudioNarrator.castVoices(phone, cast: cast).bySpeaker;
      expect(dealt.keys, ['SYSTEM', 'p/ANA', 'p/BEA', 'p/CAL', 'p/DAN']);
      expect(dealt.values.map((v) => v['name']).toSet(), hasLength(5));
    });

    test('a character keeps the voice an earlier pack gave them', () {
      final cast = VoiceCast.of([
        pack('one', {
          'ANA': {'gender': 'female'},
        }),
        pack('two', {
          'BEA': {'gender': 'female'},
          'ANA': {'gender': 'female'},
        }),
      ]);
      final dealt = AudioNarrator.castVoices(phone, cast: cast).bySpeaker;
      expect(dealt['two/ANA'], dealt['one/ANA']);
      expect(dealt['two/BEA'], isNot(dealt['two/ANA']));
    });

    test('an accent picks a voice from that region where there is one free', () {
      final us = VoiceCast.of([
        pack('p', {
          'ANA': {'gender': 'female', 'accent': 'us'},
        }),
      ]);
      expect(AudioNarrator.castVoices(phone, cast: us).bySpeaker['p/ANA']!['name'], 'en-us-x-sfg-local');
      final nowhere = VoiceCast.of([
        pack('p', {
          'ANA': {'gender': 'female', 'accent': 'nz'},
        }),
      ]);
      expect(AudioNarrator.castVoices(phone, cast: nowhere).bySpeaker['p/ANA'], isNotNull);
      expect(AudioNarrator.regionOf(voice('x', 'en_GB')), 'gb');
      expect(AudioNarrator.regionOf(voice('x', 'en')), isNull);
    });
  });

  test('the preview hears each pack\'s own version of a name, and the same character once', () {
    final a = pack('a', {
      'ECHO': {'gender': 'female'},
      'KESTREL': {'gender': 'female', 'pitch': 0.91},
    }, speakers: ['KESTREL', 'ECHO', 'GHOST']);
    final b = pack('b', {
      'ECHO': {'gender': 'male', 'say': 'Ekko'},
      'KESTREL': {'gender': 'female', 'pitch': 0.91},
    }, speakers: ['ECHO', 'KESTREL', 'SYSTEM']);
    final cast = VoiceCast.of([a, b]);
    final members = castOf([a, b], cast);
    expect(members, [
      (speaker: 'ECHO', packId: 'a'),
      (speaker: 'KESTREL', packId: 'a'),
      (speaker: 'GHOST', packId: 'a'),
      (speaker: 'ECHO', packId: 'b'),
      (speaker: 'SYSTEM', packId: null),
    ]);
    final lines = voiceCheckLines(members, cast, said: LEn(), language: 'en');
    expect(lines[3].text, startsWith('Ekko here.'));
    expect(lines[3].packId, 'b');
  });

  // Moving the shipped cast out of the code and into the packs must not
  // change how anyone sounds: these are the values the narrator held, with
  // the reasons it held them.
  test('the shipped characters sound as they did before they moved into the packs', () {
    final cast = VoiceCast.of([
      for (final path in MissionRepository.bundledPacks)
        MissionPack.fromJson(Map<String, dynamic>.from(jsonDecode(File(path).readAsStringSync()) as Map)),
    ]);
    const f = VoiceGender.female, m = VoiceGender.male;
    const before = {
      // Dry, unhurried, two decades of not being surprised by anything.
      'KESTREL': (0.91, 1.0, f, 'amber'),
      // Precise, slightly high, translating from something with more tenses.
      'HALCYON': (1.4, 0.8, f, 'cyan'),
      // Clipped. Rations words.
      'SIX': (0.88, 1.3, f, 'magenta'),
      // Talks too fast because standing still is how you get caught.
      'PACHINKO': (1.18, 1.3, m, 'green'),
      // Corporate, cold, plural.
      'VANTAR': (0.66, 1.0, m, 'red'),
      // Ex-Dredge diver turned salvage broker. Low, unhurried, counts everything.
      'MARROW': (0.88, 1.2, m, null),
      // Sixteen, runs a pirate station from a water tower, never finishes a
      // sentence at the speed she started it.
      'WREN': (1.44, 0.98, f, null),
      // The tide-control intelligence. Deep, slow, speaks in measurements.
      'LEVEE': (0.86, 0.74, m, null),
      // Harbour Authority security. Procedural, flat, plural.
      'DREDGE': (0.7, 1.26, m, null),
      // A courier three years dead, speaking through a retention server. Soft,
      // a little slow, as if every word had to be fetched from somewhere.
      'LANTERN': (1.2, 0.78, f, 'green'),
      // The city's identity-retention archive. Lowest voice in the app; reads
      // everything like an inscription.
      'OSSUARY': (0.56, 0.78, m, 'red'),
      // The dead letter office's caretaker. Polite, tired, exact. An old man's
      // voice, well below PACHINKO's and slower, so the two are never confused
      // even where they end up on the same system voice. Lowered from 0.68 and
      // 0.76 once he lost Alan to PACHINKO and sounded too young.
      'POSTMASTER': (0.6, 0.7, m, null),
      // Leads the Hunt. Calm, courteous, slower than anyone chasing you should be.
      'PERCHTA': (1.16, 0.76, f, null),
      // The old grid controller. Slow, and out of practice at talking.
      'VOSS': (1.14, 0.74, m, null),
      // The app's own readout voice.
      'SYSTEM': (1.15, 1.02, f, 'dim'),
    };
    for (final MapEntry(key: name, value: (pitch, pace, gender, colour)) in before.entries) {
      final voice = cast.resolve(name).voice;
      expect((voice.pitch, voice.rateScale, voice.gender, voice.colour), (pitch, pace, gender, colour), reason: name);
    }
    expect({for (final p in cast.packs) ...p.voices.keys, 'SYSTEM'}, before.keys.toSet());
  });
}
