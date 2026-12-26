import 'dart:async';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sprawl_run/app.dart';
import 'package:sprawl_run/data/mission_repository.dart';
import 'package:sprawl_run/data/profile_repository.dart';
import 'package:sprawl_run/data/run_repository.dart';
import 'package:sprawl_run/l10n/generated/l10n_en.dart';
import 'package:sprawl_run/l10n/generated/l10n_es.dart';
import 'package:sprawl_run/l10n/l10n.dart';
import 'package:sprawl_run/models/mission.dart';
import 'package:sprawl_run/models/profile.dart';
import 'package:sprawl_run/models/release_notes.dart';
import 'package:sprawl_run/models/voice_cast.dart';
import 'package:sprawl_run/screens/speech_engine_screen.dart';
import 'package:sprawl_run/services/project_links.dart';
import 'package:sprawl_run/services/run_engine.dart';
import 'package:sprawl_run/services/speech_check.dart';
import 'package:sprawl_run/services/speech_engines/speech_engines.dart';
import 'package:sprawl_run/services/voice_preview.dart';
import 'package:sprawl_run/state/app_state.dart';
import 'package:sprawl_run/theme/cyber_theme.dart';

import 'support/fakes.dart';

/// What the phone's speech engine can do for the runner's language, and what
/// is said at launch when it cannot.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final offlineTranslator = const OfflineTranslator().package;
  final sherpa = const SherpaTts().package;

  SpeechStatus status({
    String? engine,
    List<String>? engines,
    String language = 'en',
    int voices = 8,
    int english = 8,
    bool? honoursRate,
  }) => SpeechStatus.of(
    engine: engine ?? offlineTranslator,
    engines: engines ?? [engine ?? offlineTranslator],
    language: language,
    voices: voices,
    englishVoices: english,
    honoursRate: honoursRate,
  );

  group('the status', () {
    test('is fine with offline voices of the language', () {
      expect(status().problem, isNull);
      expect(status().fewVoices, isFalse);
      expect(status().engine.name, 'Offline Translator');
    });

    test('says when there is no engine at all', () {
      final none = SpeechStatus.of(engine: null, engines: const [], language: 'en', voices: 0, englishVoices: 0);
      expect(none.problem, SpeechProblem.noEngine);
      expect(none.noticeKey, 'noEngine');
    });

    test('goes by the language: no voice of it, but English ones, is spoken in English', () {
      final spanish = status(language: 'es', voices: 0);
      expect(spanish.problem, SpeechProblem.englishOnly);
      expect(spanish.noticeKey, 'englishOnly:es');
      expect(status(language: 'es', voices: 0, english: 0).problem, SpeechProblem.noVoice);
      expect(status(voices: 0, english: 0).problem, SpeechProblem.noVoice);
    });

    test('says when SherpaTTS ignores pitch and pace, only once it was measured', () {
      expect(status(engine: sherpa, voices: 1, honoursRate: false).problem, SpeechProblem.pitchIgnored);
      expect(status(engine: sherpa, voices: 1, honoursRate: true).problem, isNull);
      expect(status(engine: sherpa, voices: 1).problem, isNull);
    });

    test('has few voices only on an engine that tells them apart', () {
      expect(status(voices: 2).fewVoices, isTrue);
      expect(status(engine: sherpa, voices: 1).fewVoices, isFalse, reason: 'one voice a language, by design');
      expect(status(engine: 'some.other.engine', voices: 1).fewVoices, isFalse);
    });

    test('of an engine without an entry keeps its package', () {
      final other = status(engine: 'some.other.engine');
      expect(other.package, 'some.other.engine');
      expect(other.engine, isA<UnknownEngine>());
      expect(other.engine.store, isNull);
    });
  });

  group('the engines', () {
    test('are suggested best first, SherpaTTS last as the fallback', () {
      expect(speechEngines.map((e) => e.name), [
        'Offline Translator',
        'RHVoice',
        'Speech Services by Google',
        'SherpaTTS',
      ]);
      expect({for (final e in speechEngines) e.package}, hasLength(speechEngines.length));
    });

    test('each reads its own voice names, and none claims another\'s', () {
      final voices = {
        'en-gb-x-rjs-local': (const GoogleSpeech(), VoiceGender.male),
        'clb': (const RhVoice(), VoiceGender.female),
        'mateo': (const RhVoice(), VoiceGender.male),
        'en|tts-piper-en-us-joe-medium|joe': (const OfflineTranslator(), VoiceGender.male),
        'en|tts-kokoro_mnn-en-us-af-heart-kokoro-mnn-v1.0|af_heart': (const OfflineTranslator(), VoiceGender.female),
      };
      for (final MapEntry(key: name, value: (owner, gender)) in voices.entries) {
        expect(owner.genderOf(name), gender, reason: name);
        for (final other in speechEngines.where((e) => e != owner)) {
          expect(other.genderOf(name), isNull, reason: '${other.name} on $name');
        }
        expect(voiceGender(name), gender);
      }
      expect(voiceGender('en-us-x-sfg-network-FEMALE'), VoiceGender.female);
      expect(voiceGender('English'), isNull);
      expect(voiceGender('Spanish'), isNull);
      expect(const RhVoice().voicesToGet('es'), ['Mateo']);
    });

    test('ask only for the voices that are not installed yet', () {
      final l = LEn();
      const alba = 'en|tts-piper-en-gb-alba-medium|alba (en-GB)';
      const northern = 'en|tts-piper-en-gb-northern-english-male-medium|northern_english_male (en-GB)';
      const hfcFemale = 'en|tts-piper-en-us-hfc-female-medium|hfc_female (en-US)';
      const others = [
        'en|tts-piper-en-us-amy-medium|amy (en-US)',
        'en|tts-piper-en-gb-jenny-dioco-medium|jenny_dioco (en-GB)',
        'en|tts-piper-en-gb-alan-medium|alan (en-GB)',
        'en|tts-piper-en-us-hfc-male-medium|hfc_male (en-US)',
        'en|tts-piper-en-us-joe-medium|joe (en-US)',
      ];
      const translator = OfflineTranslator();
      expect(translator.missingVoices('en', const []), translator.voicesToGet('en'));
      expect(translator.missingVoices('en', [alba, northern, ...others]), ['HFC female'], reason: 'HFC male is not her');
      expect(translator.missingVoices('en', [alba, northern, hfcFemale, ...others]), isEmpty);
      expect(
        translator.missingVoices('es', const [
          'es|tts-piper-es-ar-daniela-high|daniela (es)',
          'es|tts-piper-es-mx-claude-high|claude (es)',
          'es|tts-piper-es-es-sharvard-medium|M (es)',
          'es|tts-piper-es-es-carlfm-x-low|carlfm (es)',
          'es|tts-piper-es-es-davefx-medium|davefx (es)',
        ]),
        ['Ald'],
      );

      SpeechStatus of(SpeechEngine engine, List<String> names, {SpeechProblem? problem, bool few = false}) => SpeechStatus(
        package: engine.package,
        language: 'en',
        voices: names.length,
        voiceNames: names,
        problem: problem,
        fewVoices: few,
      );
      expect(of(translator, [alba, northern, ...others]).steps(l), [l.speechStepNamedVoices('HFC female')]);
      expect(of(translator, [alba, northern, hfcFemale, ...others]).steps(l), isEmpty);
      expect(of(const RhVoice(), ['Alan (en)', 'BDL (en)', 'CLB (en)', 'SLT (en)']).steps(l), isEmpty);
      // Those it names no voices for: only while something is amiss.
      expect(of(const GoogleSpeech(), ['en-gb-x-rjs-local (en-GB)'], few: true).steps(l), [l.speechStepVoicesInSettings]);
      expect(of(const GoogleSpeech(), ['en-gb-x-rjs-local (en-GB)']).steps(l), isEmpty);
      expect(of(const SherpaTts(), ['en (en)'], problem: SpeechProblem.pitchIgnored).steps(l), [l.speechStepSherpa]);
      expect(of(const SherpaTts(), ['en (en)']).steps(l), isEmpty);
    });

    test('are named nowhere else in the app', () {
      final packages = [for (final e in speechEngines) e.package];
      final outside = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart') && !f.path.contains('speech_engines${Platform.pathSeparator}'));
      for (final file in outside) {
        final source = file.readAsStringSync();
        for (final package in packages) {
          expect(source.contains(package), isFalse, reason: '${file.path} names $package');
        }
      }
    });
  });

  group('at launch', () {
    late Directory root;
    setUp(() => root = tempRoot('speech'));
    tearDown(() => root.deleteSync(recursive: true));

    ({AppState state, FakeNarrator narrator}) withSpeech(SpeechStatus Function(String language) speech) {
      final narrator = FakeNarrator()..speech = speech;
      final state = AppState(
        profiles: ProfileRepository(root),
        runs: RunRepository(Directory('${root.path}/runs')),
        missions: MissionRepository(externalDir: Directory('${root.path}/packs')),
        narrator: narrator,
      );
      return (state: state, narrator: narrator);
    }

    test('all well raises nothing', () async {
      final (:state, :narrator) = withSpeech((l) => status(language: l));
      await state.load();
      expect(narrator.speechChecks, 1);
      expect(state.speechStatus?.problem, isNull);
      expect(state.speechNoticeDue, isNull);
    });

    test('a problem is raised until the runner says not now, for that problem only', () async {
      var problem = SpeechProblem.pitchIgnored;
      final (:state, narrator: _) = withSpeech(
        (l) => problem == SpeechProblem.pitchIgnored
            ? status(engine: sherpa, voices: 1, language: l, honoursRate: false)
            : status(language: l, voices: 0, english: 0),
      );
      await state.load();
      expect(state.speechNoticeDue?.problem, SpeechProblem.pitchIgnored);

      await state.dismissSpeechNotice();
      expect(state.speechNoticeDue, isNull);
      expect(state.profile.speechNoticesDismissed, ['pitchIgnored']);

      problem = SpeechProblem.noVoice;
      await state.checkSpeech(again: true);
      expect(state.speechNoticeDue?.problem, SpeechProblem.noVoice);
    });

    test('an engine that works but limits the voices is raised once, and again after a change of engine', () async {
      const unknown = 'com.example.tts';
      var engine = unknown;
      final (:state, narrator: _) = withSpeech((l) => status(engine: engine, language: l));
      Future<void> use(String next) {
        engine = next;
        return state.checkSpeech(again: true);
      }

      await state.load();
      expect(state.speechStatus?.problem, isNull);
      expect(state.speechNoticeDue?.package, unknown);
      await state.dismissSpeechNotice();
      await state.checkSpeech(again: true);
      expect(state.speechNoticeDue, isNull);

      await use(sherpa);
      expect(state.speechNoticeDue?.package, sherpa);
      await state.dismissSpeechNotice();

      for (final known in [offlineTranslator, const RhVoice().package, const GoogleSpeech().package]) {
        await use(known);
        expect(state.speechNoticeDue, isNull, reason: known);
      }
      await use(unknown);
      expect(state.speechNoticeDue?.package, unknown, reason: 'back on an engine used before');
      expect(state.profile.speechEngine, unknown);
    });

    test('a problem comes up before the engine notice', () async {
      final (:state, narrator: _) = withSpeech((l) => status(engine: sherpa, voices: 1, language: l, honoursRate: false));
      await state.load();
      expect(state.speechNoticeDue?.noticeKey, 'pitchIgnored');
    });

    test('a notice dismissed before engines were recorded stays dismissed', () async {
      final (:state, narrator: _) = withSpeech((l) => status(engine: sherpa, voices: 1, language: l, honoursRate: false));
      await state.profiles.save(const Profile(speechNoticesDismissed: ['pitchIgnored']));
      await state.load();
      expect(state.profile.speechEngine, sherpa);
      expect(state.speechNoticeDue, isNull);
    });

    test('an engine missing for one check is not a change', () async {
      String? engine = sherpa;
      final (:state, narrator: _) = withSpeech(
        (l) => engine == null
            ? SpeechStatus.of(engine: null, engines: const [], language: l, voices: 0, englishVoices: 0)
            : status(engine: engine, language: l),
      );
      await state.load();
      await state.dismissSpeechNotice();
      engine = null;
      await state.checkSpeech(again: true);
      expect(state.speechNoticeDue?.problem, SpeechProblem.noEngine);
      engine = sherpa;
      await state.checkSpeech(again: true);
      expect(state.speechNoticeDue, isNull);
    });

    test('checks the interface language, and again when it changes', () async {
      final asked = <String>[];
      final (:state, narrator: _) = withSpeech((l) {
        asked.add(l);
        return status(language: l, voices: l == 'es' ? 0 : 8);
      });
      await state.load();
      await state.updateProfile(state.profile.copyWith(language: 'es'));
      expect(asked.last, 'es');
      expect(state.speechNoticeDue?.problem, SpeechProblem.englishOnly);
    });

    test('says nothing with the story voice off', () async {
      final (:state, narrator: _) = withSpeech((l) => status(language: l, voices: 0, english: 0));
      await state.load();
      await state.updateProfile(state.profile.copyWith(voiceEnabled: false));
      expect(state.speechNoticeDue, isNull);
    });

    test('a dismissed notice survives a restart', () {
      final profile = Profile.fromJson(const Profile(speechNoticesDismissed: ['englishOnly:es']).toJson());
      expect(profile.speechNoticesDismissed, ['englishOnly:es']);
      expect(Profile.fromJson(const {}).speechNoticesDismissed, isEmpty);
      expect(Profile.fromJson(const Profile(speechEngine: 'a.b').toJson()).speechEngine, 'a.b');
      expect(Profile.fromJson(const {}).speechEngine, isNull);
    });
  });

  group('hearing the voices', () {
    MissionPack pack(String id, List<List<String>> beats, {List<String> caught = const []}) => MissionPack.fromJson({
      'id': id,
      'title': id,
      'tagline': '',
      'missions': [
        {
          'id': '${id}01',
          'order': 1,
          'codename': 'OP',
          'title': 'Op',
          'suggestedGoal': {'type': 'time', 'value': 900},
          'beats': [
            for (final (i, speakers) in beats.indexed)
              {
                'id': '${id}_b$i',
                'at': {'fraction': 0.0},
                'lines': [for (final s in speakers) {'speaker': s, 'text': '…'}],
                if (i == 0 && caught.isNotEmpty)
                  'chase': {
                    'seconds': 60,
                    'caught': [for (final s in caught) {'speaker': s, 'text': '…'}],
                  },
              },
          ],
        },
      ],
    });

    test('brings every character of the packs once, pack by pack in the order they first speak, SYSTEM last', () {
      final packs = [
        pack('a', [
          ['SYSTEM', 'Grimwald', 'KESTREL'],
          ['GRIMWALD', 'ICE'],
        ], caught: ['the warden']),
        pack('b', [
          ['VOSS', 'HALCYON', 'Kestrel'],
        ]),
      ];
      final cast = castOf(packs, VoiceCast.of(packs));
      expect(cast.map((m) => m.speaker), ['GRIMWALD', 'KESTREL', 'THE WARDEN', 'ICE', 'VOSS', 'HALCYON', 'SYSTEM']);
      expect(cast.map((m) => m.packId), ['a', 'a', 'a', 'a', 'b', 'b', null]);
    });

    test('each says the line in the app\'s language, carrying its English for a phone without that voice', () {
      const postmaster = [(speaker: 'POSTMASTER', packId: null)];
      final es = voiceCheckLines(postmaster, VoiceCast.empty, said: LEs(), language: 'es').single;
      expect(es.text, 'Aquí Postmaster. Prueba de voz. ¿Sueno como yo?');
      expect(es.language, 'es');
      expect(es.original, 'Postmaster here. Voice check. Do I sound like myself?');
      expect(es.fromPack, isTrue);
      final en = voiceCheckLines(postmaster, VoiceCast.empty, said: LEn(), language: 'en').single;
      expect(en.text, 'Postmaster here. Voice check. Do I sound like myself?');
      expect((en.language, en.original), (null, null));
    });
  });

  group('on screen', () {
    late Directory root;
    setUp(() => root = tempRoot('speech_screen'));
    tearDown(() => root.deleteSync(recursive: true));

    final l = LEn();
    final current = ReleaseNotes.all.first.version;

    Future<AppState> boot(
      WidgetTester tester,
      SpeechStatus Function(String language) speech, {
      String? notesSeen,
      Widget home = const HomeShell(),
      FakeNarrator? narrator,
      bool settle = true,
    }) async {
      final state = AppState(
        profiles: ProfileRepository(root),
        runs: RunRepository(Directory('${root.path}/runs')),
        missions: MissionRepository(externalDir: Directory('${root.path}/packs')),
        narrator: (narrator ?? FakeNarrator())..speech = speech,
        appVersion: () async => current,
      );
      await tester.runAsync(() async {
        await ProfileRepository(root).save(Profile(releaseNotesSeen: notesSeen ?? current));
        await RunRepository(Directory('${root.path}/runs')).save(run(at: DateTime(2026, 10, 4, 9), meters: 5000, seconds: 1800));
        await state.load();
      });
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: state),
            ChangeNotifierProvider(create: (_) => RunEngine(narrator: FakeNarrator(), location: FakeLocation())),
          ],
          child: MaterialApp(
            localizationsDelegates: L.localizationsDelegates,
            theme: buildCyberTheme(),
            navigatorObservers: [appRouteObserver],
            home: home,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      if (settle) await tester.pump(SpeechNotice.settle);
      return state;
    }

    Future<void> tap(WidgetTester tester, String label) async {
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }

    SpeechStatus pitchIgnored(String language) =>
        status(engine: sherpa, voices: 1, language: language, honoursRate: false);

    testWidgets('a problem is raised at launch, and not again after not now', (tester) async {
      final state = await boot(tester, pitchIgnored);
      expect(find.text(l.speechPitchIgnored('SherpaTTS')), findsOneWidget);
      await tap(tester, l.speechNotNow.toUpperCase());
      expect(find.text(l.speechPitchIgnored('SherpaTTS')), findsNothing);
      expect(state.profile.speechNoticesDismissed, ['pitchIgnored']);
    });

    testWidgets('an engine the app does not know is raised with its options', (tester) async {
      final state = await boot(tester, (language) => status(engine: 'com.example.tts', language: language));
      expect(find.text(l.speechNoticeUnknown), findsOneWidget);
      expect(find.text(l.speechKeepEngine.toUpperCase()), findsOneWidget);
      await tap(tester, l.speechSeeOptions.toUpperCase());
      expect(find.text(l.speechRecommended.toUpperCase()), findsOneWidget);
      expect(state.profile.speechNoticesDismissed, ['engine:com.example.tts']);
    });

    testWidgets('a tap already on its way does not answer it, nor one beside it', (tester) async {
      final state = await boot(tester, pitchIgnored, settle: false);
      final notice = find.text(l.speechPitchIgnored('SherpaTTS'));
      await tester.tap(find.text(l.speechNotNow.toUpperCase()), warnIfMissed: false);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 300));
      expect(notice, findsOneWidget);

      await tester.pump(SpeechNotice.settle);
      await tester.tapAt(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 300));
      expect(notice, findsOneWidget);
      expect(state.profile.speechNoticesDismissed, isEmpty);

      await tap(tester, l.speechNotNow.toUpperCase());
      expect(notice, findsNothing);
      expect(state.profile.speechNoticesDismissed, ['pitchIgnored']);
    });

    testWidgets('it waits behind the release notes', (tester) async {
      await boot(tester, pitchIgnored, notesSeen: '0.1.0');
      expect(find.text(l.whatsNewTitle), findsOneWidget);
      expect(find.text(l.speechNotNow.toUpperCase()), findsNothing);
      await tap(tester, l.whatsNewClose.toUpperCase());
      expect(find.text(l.speechPitchIgnored('SherpaTTS')), findsOneWidget);
    });

    testWidgets('set up opens the page with the engine\'s steps', (tester) async {
      await boot(tester, pitchIgnored);
      await tap(tester, l.speechSetUp.toUpperCase());
      expect(find.text(l.speechEngine.toUpperCase()), findsOneWidget);
      expect(find.text(l.speechStepSherpa), findsOneWidget);
    });

    testWidgets('the page names the voices to get and the engines to suggest', (tester) async {
      var opened = false;
      await boot(
        tester,
        (language) => status(language: language, voices: 2),
        home: SpeechEngineScreen(openSettings: () async => opened = true),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(l.speechReady('Offline Translator', 2)), findsOneWidget);
      expect(find.text(l.speechFewVoices), findsOneWidget);
      expect(find.textContaining('Northern English'), findsOneWidget);
      expect(find.text(l.speechInUse.toUpperCase()), findsOneWidget);
      // Every engine but the one in use and Google's, which needs no download.
      expect(find.text(l.speechGetFdroid), findsNWidgets(2));
      await tap(tester, l.speechOpenSettings.toUpperCase());
      expect(opened, isTrue);
      expect(find.text(l.speechNoSettings), findsNothing);
    });

    testWidgets('an engine the app does not know can have its voice names sent in', (tester) async {
      const names = ['en-gb-x-rp (en-GB)', 'en-us (en-US)'];
      final opened = <Uri>[];
      Future<void> page(String engine, List<String> voiceNames) => boot(
        tester,
        (language) => SpeechStatus(package: engine, language: language, voices: 2, voiceNames: voiceNames),
        home: SpeechEngineScreen(
          key: UniqueKey(),
          openLink: (url) async {
            opened.add(url);
            return true;
          },
        ),
      );
      final button = find.text(l.speechSendVoices.toUpperCase());

      await page(offlineTranslator, names);
      expect(button, findsNothing, reason: 'its voices are known');
      await page('com.example.tts', const []);
      expect(button, findsNothing, reason: 'nothing to send');
      await page('com.example.tts', names);
      await tap(tester, l.speechSendVoices.toUpperCase());
      expect(opened, [ProjectLinks.voices(engine: 'com.example.tts', names: names)]);
    });

    testWidgets('without a browser, shows the short address of the form', (tester) async {
      await boot(
        tester,
        (language) => SpeechStatus(
          package: 'com.example.tts',
          language: language,
          voices: 300,
          voiceNames: [for (var i = 0; i < 300; i++) 'voice-$i (en-US)'],
        ),
        home: SpeechEngineScreen(openLink: (_) async => false),
      );
      await tap(tester, l.speechSendVoices.toUpperCase());
      expect(find.text(l.contributeNoBrowser('${ProjectLinks.voicesForm}')), findsOneWidget);
    });

    testWidgets('says where to look when the phone has no speech settings to open', (tester) async {
      await boot(tester, (language) => status(language: language), home: SpeechEngineScreen(openSettings: () async => false));
      await tap(tester, l.speechOpenSettings.toUpperCase());
      expect(find.text(l.speechNoSettings), findsOneWidget);
    });

    testWidgets('the voices play one after another, showing who speaks and how far, until stopped', (tester) async {
      final narrator = FakeNarrator();
      final state = await boot(
        tester,
        (language) => status(language: language),
        home: SpeechEngineScreen(openSettings: () async => true),
        narrator: narrator,
      );
      final cast = [for (final m in castOf(state.visiblePacks, state.voiceCast)) m.speaker];
      expect(cast.first, 'KESTREL');
      expect(find.text(l.speechHearVoicesNote), findsOneWidget);

      await tester.tap(find.text(l.speechHearVoices.toUpperCase()));
      await tester.pump();
      await tester.pump();
      expect(narrator.unannounced.single.map((line) => line.speaker), cast);
      expect(find.text('KESTREL'), findsOneWidget);
      expect(find.text(l.speechVoiceProgress(1, cast.length)), findsOneWidget);

      await tester.pump(narrator.lineDuration);
      expect(find.text(cast[1]), findsOneWidget);
      expect(find.text(l.speechVoiceProgress(2, cast.length)), findsOneWidget);

      await tester.tap(find.text(l.speechStopVoices.toUpperCase()));
      await tester.pump();
      expect(narrator.stopped, isTrue);
      expect(find.text(l.speechHearVoices.toUpperCase()), findsOneWidget);
      expect(find.text(l.speechVoiceProgress(2, cast.length)), findsNothing);
      await tester.pump(narrator.lineDuration * cast.length);
    });

    testWidgets('leaving the page stops the voices', (tester) async {
      final narrator = FakeNarrator();
      await boot(tester, (language) => status(language: language), narrator: narrator, home: const SizedBox());
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => SpeechEngineScreen(openSettings: () async => true))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text(l.speechHearVoices.toUpperCase()));
      await tester.pump();
      expect(narrator.unannounced, hasLength(1));
      expect(narrator.stopped, isFalse);
      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SpeechEngineScreen), findsNothing);
      expect(narrator.stopped, isTrue);
      await tester.pump(narrator.lineDuration * 20);
    });
  });
}
