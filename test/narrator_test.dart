import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sprawl_run/models/mission.dart';
import 'package:sprawl_run/data/mission_repository.dart';
import 'package:sprawl_run/models/profile.dart';
import 'package:sprawl_run/models/voice.dart';
import 'package:sprawl_run/models/voice_cast.dart';
import 'package:sprawl_run/services/music_resume.dart';
import 'package:sprawl_run/services/narrator.dart';
import 'package:sprawl_run/services/speech_engines/speech_engines.dart';

/// The shipped packs' cast, as the app builds it at launch.
final shipped = VoiceCast.of([
  for (final path in MissionRepository.bundledPacks)
    MissionPack.fromJson(Map<String, dynamic>.from(jsonDecode(File(path).readAsStringSync()) as Map)),
]);

/// The key [name] is cast under where a line of no pack in particular names
/// them: their first description.
String k(String name) => shipped.resolve(name).key;

/// The voice cast under [key].
VoiceProfile voiceOf(String key) => shipped.byKey(key)!;

/// Every character the shipped packs describe, by name.
final shippedNames = {for (final pack in shipped.packs) ...pack.voices.keys};

void main() {
  group('voices handed to characters', () {
    Map<String, String> voice(String name, {String locale = 'en-US', bool network = false, String features = ''}) => {
      'name': name,
      'locale': locale,
      'network_required': network ? '1' : '0',
      'features': features,
    };

    test('only English ones that work offline and are installed', () {
      final usable = AudioNarrator.usableVoices([
        voice('en-us-x-sfg-local'),
        voice('en-us-x-sfg-network', network: true),
        voice('en-gb-x-rjs-local', locale: 'en-GB', features: 'networkTimeoutMs\tnotInstalled'),
        voice('de-de-x-nfh-local', locale: 'de-DE'),
        voice('en-au-x-aub-local', locale: 'en-AU', features: 'networkTimeoutMs\tnetworkRetriesCount'),
      ]).map((v) => v['name']);
      expect(usable, ['en-us-x-sfg-local', 'en-au-x-aub-local']);
    });

    test('named for a report: the language\'s first, then English, each once', () {
      final voices = [
        voice('en-us-x-sfg-local'),
        voice('en-us-x-sfg-network', network: true),
        voice('en-gb-x-rjs-local', locale: 'en-GB', features: 'notInstalled'),
        voice('es-es-x-eea-local', locale: 'es-ES'),
        voice('de-de-x-nfh-local', locale: 'de-DE'),
      ];
      expect(AudioNarrator.voiceNames(voices, language: 'es'), ['es-es-x-eea-local (es-ES)', 'en-us-x-sfg-local (en-US)']);
      expect(AudioNarrator.voiceNames(voices, language: 'en'), ['en-us-x-sfg-local (en-US)']);
    });

    group('by gender, on a phone with Google\'s voices', () {
      // The offline English voices one real phone listed, in its order.
      final phone = [
        for (final (name, locale) in [
          ('en-gb-x-gba-local', 'en-GB'),
          ('en-us-x-tpf-local', 'en-US'),
          ('en-au-x-auc-local', 'en-AU'),
          ('en-gb-x-rjs-local', 'en-GB'),
          ('en-us-x-sfg-local', 'en-US'),
          ('en-gb-x-gbg-local', 'en-GB'),
          ('en-us-x-iob-local', 'en-US'),
          ('en-gb-x-gbd-local', 'en-GB'),
          ('en-in-x-enc-local', 'en-IN'),
          ('en-in-x-end-local', 'en-IN'),
          ('en-gb-x-gbb-local', 'en-GB'),
          ('en-au-x-aub-local', 'en-AU'),
          ('en-gb-x-gbc-local', 'en-GB'),
          ('en-us-x-iom-local', 'en-US'),
          ('en-in-x-ene-local', 'en-IN'),
          ('en-US-language', 'en-US'),
        ])
          voice(name, locale: locale),
      ];

      test('every character speaks in a voice of their own gender', () {
        final cast = AudioNarrator.castVoices(phone, cast: shipped).bySpeaker;
        expect(cast.keys, containsAll(['SYSTEM', for (final p in shipped.packs) for (final n in p.voices.keys) '${p.packId}/$n']));
        for (final MapEntry(key: speaker, value: v) in cast.entries) {
          expect(AudioNarrator.genderOf(v), voiceOf(speaker).gender, reason: '$speaker got ${v['name']}');
        }
      });

      test('a character shared between packs speaks in one voice in all of them', () {
        final cast = AudioNarrator.castVoices(phone, cast: shipped).bySpeaker;
        for (final name in shippedNames) {
          final voices = {
            for (final p in shipped.packs)
              if (p.voices.containsKey(name)) cast['${p.packId}/$name']!['name'],
          };
          expect(voices, hasLength(1), reason: name);
        }
      });

      test("RAUHNACHT's men and women each have a voice of their own", () {
        final cast = AudioNarrator.castVoices(phone, cast: shipped).bySpeaker;
        final men = ['POSTMASTER', 'PACHINKO', 'MARROW', 'VOSS', 'VANTAR', 'LEVEE'];
        final women = ['KESTREL', 'WREN', 'PERCHTA'];
        expect({for (final s in men) cast['rauhnacht/$s']!['name']}, hasLength(men.length));
        expect({for (final s in [...women, 'SYSTEM']) cast[s == 'SYSTEM' ? s : 'rauhnacht/$s']!['name']}, hasLength(women.length + 1));
      });

      test('of the gender the story gives them', () {
        // "She always kept odd hours." / "I didn't ask him. He came with the snow."
        for (final woman in ['KESTREL', 'SIX', 'WREN', 'LANTERN', 'PERCHTA']) {
          expect(voiceOf(k(woman)).gender, VoiceGender.female, reason: woman);
        }
        for (final man in ['PACHINKO', 'MARROW', 'VOSS']) {
          expect(voiceOf(k(man)).gender, VoiceGender.male, reason: man);
        }
      });

      test('the same whatever order the engine lists them in', () {
        final names = AudioNarrator.castVoices(phone, cast: shipped).bySpeaker.map((k, v) => MapEntry(k, v['name']));
        final reversed = AudioNarrator.castVoices(phone.reversed.toList(), cast: shipped).bySpeaker.map((k, v) => MapEntry(k, v['name']));
        expect(reversed, names);
      });

      test('a voice the names do not tell is taken by speakers outside the cast', () {
        expect(AudioNarrator.genderOf(voice('en-US-language')), isNull);
        expect(AudioNarrator.castVoices(phone, cast: shipped).fallback?['name'], 'en-US-language');
      });

      test('the engine\'s default voice is taken by speakers outside the cast, where it is one of them', () {
        final chosen = phone.firstWhere((v) => AudioNarrator.genderOf(v) != null);
        expect(AudioNarrator.castVoices(phone, cast: shipped, defaultVoice: chosen).fallback?['name'], chosen['name']);
        expect(AudioNarrator.castVoices(phone, cast: shipped, defaultVoice: voice('de-DE-elsewhere')).fallback?['name'], 'en-US-language');
      });
    });

    group('pitch', () {
      const postmaster = VoiceProfile(pitch: 0.8, rateScale: 1, gender: VoiceGender.male);
      const wren = VoiceProfile(pitch: 1.2, rateScale: 1, gender: VoiceGender.female);

      test('is as written in a voice of their own gender', () {
        expect(AudioNarrator.pitchFor(postmaster, voice('en-gb-x-rjs-local')), 0.8);
        expect(AudioNarrator.pitchFor(wren, voice('en-gb-x-gba-local')), 1.2);
      });

      test('is pushed apart by gender in a voice of unknown or the other gender', () {
        for (final v in [voice('en-us-SMTl01'), voice('en-gb-x-gba-local'), null]) {
          expect(AudioNarrator.pitchFor(postmaster, v), closeTo(0.68, 1e-9));
        }
        for (final v in [voice('en-us-SMTl01'), voice('en-gb-x-rjs-local'), null]) {
          expect(AudioNarrator.pitchFor(wren, v), closeTo(1.38, 1e-9));
        }
      });

      test('and pace stay near natural on SherpaTTS, and on no other engine', () {
        // TTS voices: 2 listed, 1 usable: en
        final sherpa = const SherpaTts().package;
        double of(String speaker, String? engine) =>
            AudioNarrator.pitchFor(voiceOf(k(speaker)), voice('en'), engine: engine);
        Iterable<String> cast(VoiceGender g) => [...shippedNames, 'SYSTEM'].where((s) => voiceOf(k(s)).gender == g);
        for (final woman in cast(VoiceGender.female)) {
          expect(of(woman, sherpa), lessThan(1.2), reason: woman);
          for (final man in cast(VoiceGender.male)) {
            expect(of(woman, sherpa), greaterThan(of(man, sherpa)), reason: '$woman over $man');
          }
        }
        expect(of('WREN', sherpa), greaterThan(of('HALCYON', sherpa)));
        expect(of('HALCYON', sherpa), greaterThan(of('SYSTEM', sherpa)));
        expect(of('POSTMASTER', sherpa), closeTo(0.706, 1e-9));
        final postmaster = voiceOf(k('POSTMASTER'));
        expect(AudioNarrator.rateFor(postmaster, engine: sherpa), closeTo(0.85, 1e-9));
        expect(AudioNarrator.rateFor(voiceOf(k('PACHINKO')), engine: sherpa), 1.3);
        for (final engine in [...speechEngines.map((e) => e.package).where((p) => p != sherpa), 'some.other.engine', null]) {
          expect(of('HALCYON', engine), closeTo(1.61, 1e-9));
          expect(of('POSTMASTER', engine), closeTo(0.51, 1e-9));
          expect(AudioNarrator.rateFor(postmaster, engine: engine), 0.7);
        }
      });

      test('is left alone for a voice with no gender', () {
        expect(AudioNarrator.pitchFor(const VoiceProfile(pitch: 1, rateScale: 1), voice('en-us-SMTl01')), 1);
      });
    });

    test('voices of another engine are handed out with pitch alone to tell them apart', () {
      final other = [voice('en-us-SMTl01'), voice('en-us-SMTl02')];
      final cast = AudioNarrator.castVoices(other, cast: shipped);
      expect(cast.bySpeaker[k('KESTREL')], isNotNull);
      expect(cast.bySpeaker[k('KESTREL')]!['name'], isNot(cast.bySpeaker['SYSTEM']!['name']));
      expect(cast.fallback?['name'], 'en-us-SMTl01');
    });

    test("RHVoice's voices are cast by gender too, as its logcat line lists them", () {
      // TTS voices: 5 listed, 5 usable: Alan, English, CLB, SLT, BDL
      final rhvoice = [for (final n in ['Alan', 'English', 'CLB', 'SLT', 'BDL']) voice(n)];
      expect(AudioNarrator.genderOf(voice('Alan')), VoiceGender.male);
      expect(AudioNarrator.genderOf(voice('BDL')), VoiceGender.male);
      expect(AudioNarrator.genderOf(voice('CLB')), VoiceGender.female);
      expect(AudioNarrator.genderOf(voice('SLT')), VoiceGender.female);
      expect(AudioNarrator.genderOf(voice('English')), isNull);
      final cast = AudioNarrator.castVoices(rhvoice, cast: shipped);
      for (final speaker in ['KESTREL', 'POSTMASTER', 'HALCYON', 'PERCHTA']) {
        expect(AudioNarrator.genderOf(cast.bySpeaker[k(speaker)]!), voiceOf(k(speaker)).gender, reason: speaker);
      }
      expect(cast.fallback?['name'], 'English');
      // Too few for one each, so some share, but nobody changes between packs.
      for (final name in shippedNames) {
        expect(
          {
            for (final p in shipped.packs)
              if (p.voices.containsKey(name)) cast.bySpeaker['${p.packId}/$name']!['name'],
          },
          hasLength(1),
          reason: '$name sounds the same in every story',
        );
      }
    });

    test("Offline Translator's Spanish voices are cast by gender too, without its slow ones", () {
      // TTS voices es: …
      const kokoro = 'es|tts-kokoro_mnn-es-es-ef-dora-kokoro-mnn-v1.0';
      final women = [
        for (final n in ['es-mx-claude-high|claude', 'es-ar-daniela-high|daniela', 'es-es-sharvard-medium|F'])
          voice('es|tts-piper-$n', locale: 'es'),
      ];
      final men = [
        for (final n in [
          'es-es-carlfm-x-low|carlfm',
          'es-mx-ald-medium|ald',
          'es-es-davefx-medium|davefx',
          'es-es-sharvard-medium|M',
        ])
          voice('es|tts-piper-$n', locale: 'es'),
      ];
      final slow = [for (final n in ['em_santa', 'em_alex', 'ef_dora']) voice('$kokoro|$n', locale: 'es')];
      expect(women.map(AudioNarrator.genderOf), everyElement(VoiceGender.female));
      expect(men.map(AudioNarrator.genderOf), everyElement(VoiceGender.male));
      final cast = AudioNarrator.castVoices([...slow, ...men, ...women], cast: shipped).bySpeaker;
      for (final MapEntry(key: speaker, value: v) in cast.entries) {
        expect(AudioNarrator.genderOf(v), voiceOf(speaker).gender, reason: speaker);
        expect(v['name'], isNot(contains('kokoro')), reason: speaker);
      }
      expect(cast.values.map((v) => v['name']).toSet(), hasLength(7));
    });

    test("Offline Translator's voices are cast by gender too, by the speaker after the model", () {
      // TTS voices: 24 listed, 24 usable: …
      const kokoroGb = 'en|tts-kokoro_mnn-en-gb-bf-emma-kokoro-mnn-v1.0';
      const kokoroUs = 'en|tts-kokoro_mnn-en-us-af-heart-kokoro-mnn-v1.0';
      final women = [
        for (final n in ['bf_emma', 'bf_isabella']) voice('$kokoroGb|$n', locale: 'en-GB'),
        for (final n in ['alloy', 'aoede', 'bella', 'heart', 'kore', 'nicole', 'nova', 'sarah', 'sky'])
          voice('$kokoroUs|af_$n', locale: 'en-US'),
        voice('en|tts-piper-en-gb-alba-medium|alba', locale: 'en-GB'),
        voice('en|tts-piper-en-gb-jenny-dioco-medium|jenny_dioco', locale: 'en-GB'),
        voice('en|tts-piper-en-us-amy-medium|amy', locale: 'en-US'),
        voice('en|tts-piper-en-us-hfc-female-medium|hfc_female', locale: 'en-US'),
      ];
      final men = [
        for (final n in ['bm_fable', 'bm_george']) voice('$kokoroGb|$n', locale: 'en-GB'),
        for (final n in ['fenrir', 'michael', 'puck']) voice('$kokoroUs|am_$n', locale: 'en-US'),
        voice('en|tts-piper-en-gb-alan-medium|alan', locale: 'en-GB'),
        voice('en|tts-piper-en-gb-northern-english-male-medium|northern_english_male', locale: 'en-GB'),
        voice('en|tts-piper-en-us-hfc-male-medium|hfc_male', locale: 'en-US'),
        voice('en|tts-piper-en-us-joe-medium|joe', locale: 'en-US'),
      ];
      for (final v in women) {
        expect(AudioNarrator.genderOf(v), VoiceGender.female, reason: v['name']);
      }
      for (final v in men) {
        expect(AudioNarrator.genderOf(v), VoiceGender.male, reason: v['name']);
      }
      final cast = AudioNarrator.castVoices([...women, ...men], cast: shipped);
      for (final speaker in ['KESTREL', 'POSTMASTER', 'HALCYON', 'PERCHTA']) {
        expect(AudioNarrator.genderOf(cast.bySpeaker[k(speaker)]!), voiceOf(k(speaker)).gender, reason: speaker);
      }
      for (final v in cast.bySpeaker.values) {
        expect(v['name'], contains('piper'), reason: 'Kokoro is slower than real time');
      }
      for (final name in shippedNames) {
        expect(
          {
            for (final p in shipped.packs)
              if (p.voices.containsKey(name)) cast.bySpeaker['${p.packId}/$name']!['name'],
          },
          hasLength(1),
          reason: '$name sounds the same in every story',
        );
      }
      final sprawlPrime = {for (final s in ['KESTREL', 'HALCYON', 'SIX', 'SYSTEM']) cast.bySpeaker[k(s)]!['name']};
      expect(sprawlPrime, hasLength(4), reason: "SPRAWL PRIME's women have a voice each");
      expect(cast.bySpeaker[k('LANTERN')], isNot(cast.bySpeaker[k('KESTREL')]));
    });

    test('a slow voice is cast where no faster one has its gender', () {
      final cast = AudioNarrator.castVoices([
        voice('en|tts-kokoro_mnn-en-us|af_heart', locale: 'en-US'),
        voice('en|tts-kokoro_mnn-en-us|am_puck', locale: 'en-US'),
        voice('en|tts-piper-en-us-joe-medium|joe', locale: 'en-US'),
      ], cast: shipped);
      expect(cast.bySpeaker[k('POSTMASTER')]!['name'], endsWith('|joe'));
      expect(cast.bySpeaker[k('VANTAR')]!['name'], endsWith('|joe'));
      expect(cast.bySpeaker[k('HALCYON')]!['name'], endsWith('|af_heart'));
    });

    for (final (file, language) in [('voice_check_pack.json', 'en'), ('voice_check_pack_es.json', 'es')]) {
      test('the voice check pack gives every character a line ($language)', () {
        final source = File('tool/$file').readAsStringSync();
        final pack = MissionPack.fromJson(jsonDecode(source) as Map<String, dynamic>);
        expect(pack.language, language);
        final opening = pack.missions.single.beats.first;
        expect(opening.trigger.fraction, 0);
        expect(opening.lines.map((l) => l.speaker), containsAll([...shippedNames, 'SYSTEM']));
      });
    }

    group('on a phone short of memory, one for all of them', () {
      final usable = [voice('es-us-x-sfb-local', locale: 'es-US'), voice('es-us-x-esd-local', locale: 'es-US')];

      test("is the engine's default, which it keeps loaded", () {
        final one = AudioNarrator.oneVoice(usable, {'name': 'es-us-x-esd-local', 'locale': 'es-US'});
        expect(one?['name'], 'es-us-x-esd-local');
      });

      test('or the first usable one when the default speaks another language or is not offline', () {
        expect(
          AudioNarrator.oneVoice(usable, {'name': 'en-us-x-sfg-local', 'locale': 'en-US'})?['name'],
          'es-us-x-sfb-local',
        );
        expect(AudioNarrator.oneVoice(usable, null)?['name'], 'es-us-x-sfb-local');
      });

      test('or none, leaving the engine to pick', () {
        expect(AudioNarrator.oneVoice(const [], {'name': 'es-us-x-esd-local'}), isNull);
      });
    });
  });

  group('how long a line may take', () {
    test('outlasts the line at the speech rate it is spoken at', () {
      const line =
          'Seven years on file under Ossuary Row, in case anybody wants to sue you. Then the purge takes you. Every October.';
      // Roughly 14 characters a second at the engine's normal rate of 0.5.
      expect(AudioNarrator.speechBudget(line, 0.5), greaterThan(Duration(milliseconds: line.length * 1000 ~/ 14)));
      // The slowest voice at a slow setting still gets its time.
      expect(
        AudioNarrator.speechBudget(line, 0.15),
        greaterThan(Duration(milliseconds: (line.length * 1000 / 14 * 0.5 / 0.15).round())),
      );
    });

    test('is not open-ended', () {
      expect(AudioNarrator.speechBudget('x' * 180, 0.5), lessThan(const Duration(seconds: 30)));
    });
  });

  group('a translated story line', () {
    const line = StoryLine(speaker: 'KESTREL', text: 'Canal limpio.', language: 'es', original: 'Channel is clean.');

    test('is spoken as it is shown when the phone has a voice for it', () {
      expect(AudioNarrator.spokenForm(line, hasVoiceFor: (_) => true), same(line));
    });

    test('is spoken in its English, by the same speaker, when it has none', () {
      final spoken = AudioNarrator.spokenForm(line, hasVoiceFor: (l) => l == 'en');
      expect((spoken.speaker, spoken.text, spoken.language), ('KESTREL', 'Channel is clean.', null));
    });

    test('falls back to the language its pack is written in, not to English', () {
      const fromSpanish = StoryLine(
        speaker: 'KESTREL',
        text: 'Clean channel.',
        language: 'en',
        original: 'Canal limpio.',
        originalLanguage: 'es',
        fromPack: true,
      );
      final spoken = AudioNarrator.spokenForm(
        const StoryLine(
          speaker: 'KESTREL',
          text: 'Canal propre.',
          language: 'fr',
          original: 'Canal limpio.',
          originalLanguage: 'es',
          fromPack: true,
        ),
        hasVoiceFor: (l) => l != 'fr',
      );
      expect((spoken.text, spoken.language, spoken.fromPack), ('Canal limpio.', 'es', true));
      expect(AudioNarrator.spokenForm(fromSpanish, hasVoiceFor: (_) => true), same(fromSpanish));
    });

    test('but a line the app wrote has no English to fall back to', () {
      const readout = StoryLine(speaker: 'SYSTEM', text: 'Kilómetro dos.', language: 'es');
      expect(AudioNarrator.spokenForm(readout, hasVoiceFor: (_) => false), same(readout));
    });
  });

  group('announcing the speaker', () {
    StoryLine line(String speaker, {bool fromPack = true}) => StoryLine(speaker: speaker, text: '…', fromPack: fromPack);

    test('names the first character of a beat', () {
      expect(AudioNarrator.announces(null, line('KESTREL')), isTrue);
    });

    test('names each change of speaker, and only a change', () {
      expect(AudioNarrator.announces(line('KESTREL'), line('HALCYON')), isTrue);
      expect(AudioNarrator.announces(line('KESTREL'), line('KESTREL')), isFalse);
      expect(AudioNarrator.announces(line('Kestrel'), line('KESTREL')), isFalse);
    });

    test('never names the system voice or a line the app wrote', () {
      expect(AudioNarrator.announces(null, line('SYSTEM')), isFalse);
      expect(AudioNarrator.announces(line('KESTREL'), line('SYSTEM')), isFalse);
      expect(AudioNarrator.announces(null, line('KESTREL', fromPack: false)), isFalse);
    });

    test('says the name in a way an engine does not spell out', () {
      expect(VoiceCast.titleCase('POSTMASTER'), 'Postmaster');
      expect(VoiceCast.titleCase('SIX'), 'Six');
      expect(VoiceCast.titleCase('OLD MAN'), 'Old Man');
    });
  });

  group('a run that is stopped', () {
    // No speech engine in the harness, so each line is held for its muted
    // length (at least 900 ms) — long enough to stop the beat mid-way.
    Future<(AudioNarrator, List<String?>)> narrator() async {
      final subject = AudioNarrator(
        resumeGuard: MusicResumeGuard(isMusicActive: () async => false, sendPlay: () async {}),
      );
      await subject.init(const Profile(sfxVolume: 0));
      final heard = <String?>[];
      subject.events.listen((e) => heard.add(e.line?.text));
      return (subject, heard);
    }

    const beat = [
      StoryLine(speaker: 'KESTREL', text: 'One.'),
      StoryLine(speaker: 'KESTREL', text: 'Two.'),
      StoryLine(speaker: 'KESTREL', text: 'Three.'),
    ];

    testWidgets('says nothing more of the beat in progress', (tester) async {
      await tester.runAsync(() async {
        final (subject, heard) = await narrator();
        final speaking = subject.speakBeat(beat);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(heard, ['One.']);

        await subject.stopAll();
        await speaking.timeout(const Duration(seconds: 5));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(heard, ['One.', null]);
      });
    });

    testWidgets('never starts a beat that was waiting behind it', (tester) async {
      await tester.runAsync(() async {
        final (subject, heard) = await narrator();
        final first = subject.speakBeat(beat.sublist(0, 1));
        final second = subject.speakBeat(const [StoryLine(speaker: 'HALCYON', text: 'Later.')]);
        await Future<void>.delayed(const Duration(milliseconds: 100));

        await subject.stopAll();
        await Future.wait([first, second]).timeout(const Duration(seconds: 5));
        expect(heard, isNot(contains('Later.')));
      });
    });

    testWidgets('a phone short of memory still hears every line', (tester) async {
      await tester.runAsync(() async {
        final subject = AudioNarrator(
          resumeGuard: MusicResumeGuard(isMusicActive: () async => false, sendPlay: () async {}),
          lowMemory: () async => true,
        );
        await subject.init(const Profile(sfxVolume: 0));
        final heard = <String?>[];
        subject.events.listen((e) => heard.add(e.line?.text));
        await subject.speakBeat(beat.sublist(0, 2)).timeout(const Duration(seconds: 5));
        expect(heard, ['One.', 'Two.', null]);
      });
    });

    testWidgets('a beat of the next run is spoken in full', (tester) async {
      await tester.runAsync(() async {
        final (subject, heard) = await narrator();
        unawaited(subject.speakBeat(beat));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await subject.stopAll();

        heard.clear();
        await subject.speakBeat(beat.sublist(0, 2)).timeout(const Duration(seconds: 5));
        expect(heard, ['One.', 'Two.', null]);
      });
    });
  });

  // just_audio plays assets from copies it never refreshes; without this an
  // update's changed sound effects went unheard until Android cleared the
  // cache. Read from the source, since start-up is not reachable from a test.
  test('the sound cache is cleared at start-up, before the narrator exists', () {
    final source = File('lib/main.dart').readAsStringSync();
    final cleared = source.indexOf('AudioNarrator.clearSoundCache()');
    expect(cleared, isNonNegative);
    expect(cleared, lessThan(source.indexOf('AudioNarrator(')));
  });
}
