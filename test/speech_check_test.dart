import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sprawl_run/app.dart';
import 'package:sprawl_run/data/mission_repository.dart';
import 'package:sprawl_run/data/profile_repository.dart';
import 'package:sprawl_run/data/run_repository.dart';
import 'package:sprawl_run/l10n/generated/l10n_en.dart';
import 'package:sprawl_run/l10n/l10n.dart';
import 'package:sprawl_run/models/profile.dart';
import 'package:sprawl_run/models/release_notes.dart';
import 'package:sprawl_run/screens/speech_engine_screen.dart';
import 'package:sprawl_run/services/run_engine.dart';
import 'package:sprawl_run/services/speech_check.dart';
import 'package:sprawl_run/services/speech_engines/speech_engines.dart';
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
    }) async {
      final state = AppState(
        profiles: ProfileRepository(root),
        runs: RunRepository(Directory('${root.path}/runs')),
        missions: MissionRepository(externalDir: Directory('${root.path}/packs')),
        narrator: FakeNarrator()..speech = speech,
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

    testWidgets('says where to look when the phone has no speech settings to open', (tester) async {
      await boot(tester, (language) => status(language: language), home: SpeechEngineScreen(openSettings: () async => false));
      await tap(tester, l.speechOpenSettings.toUpperCase());
      expect(find.text(l.speechNoSettings), findsOneWidget);
    });
  });
}
