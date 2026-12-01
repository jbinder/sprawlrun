import 'package:flutter_test/flutter_test.dart';
import 'package:sprawl_run/models/mission.dart';
import 'package:sprawl_run/models/pack_strings.dart';
import 'package:sprawl_run/models/profile.dart';
import 'package:sprawl_run/services/narrator.dart';

/// How a story line names the runner: by callsign where the pack wrote
/// `{callsign}`, said the way they spelled it, and "runner" when they keep
/// their callsign out of the story — what the story always called them.
void main() {
  MissionPack packWith(List<Map<String, dynamic>> lines) => MissionPack.fromJson({
    'id': 'p',
    'title': 'P',
    'missions': [
      {
        'id': 'm1',
        'order': 1,
        'codename': 'OP',
        'title': 'Op',
        'location': 'Here',
        'suggestedGoal': {'type': 'time', 'value': 600},
        'beats': [
          {'id': 'b0', 'at': {'fraction': 0}, 'lines': lines},
        ],
      },
    ],
  });

  final pack = packWith([
    {'speaker': 'KESTREL', 'text': 'Good work, {callsign}. {callsign}? Still there?'},
    {'speaker': 'KESTREL', 'text': 'Plain.'},
  ]);
  final named = pack.missions.first.beats.first.lines.first;
  final plain = pack.missions.first.beats.first.lines.last;

  group('Profile.address', () {
    test('fills every {callsign} with the callsign as written', () {
      final line = const Profile(callsign: 'JB').address(named);
      expect(line.text, 'Good work, JB. JB? Still there?');
      expect(line.spoken, line.text);
    });

    test('says it the way the runner spelled it, but shows it as written', () {
      final line = const Profile(callsign: 'JB', callsignSpoken: ' Jay Bee ').address(named);
      expect(line.text, 'Good work, JB. JB? Still there?');
      expect(line.spoken, 'Good work, Jay Bee. Jay Bee? Still there?');
    });

    test('says runner, capitalised where a sentence opens, when the runner turned it off', () {
      final line = const Profile(callsign: 'JB', callsignSpoken: 'Jay Bee', addressByCallsign: false).address(named);
      expect(line.text, 'Good work, runner. Runner? Still there?');
      expect(line.spoken, line.text, reason: 'the spelling belongs to the callsign');
    });

    test('says runner too for a runner who never chose a callsign', () {
      expect(const Profile().address(named).text, 'Good work, runner. Runner? Still there?');
    });

    test('opens a line with the callsign as written', () {
      final line = const Profile(callsign: 'zero').address(packWith([
        {'speaker': 'SIX', 'text': '{callsign}. Move.'},
      ]).missions.first.beats.first.lines.first);
      expect(line.text, 'Zero. Move.');
    });

    test('leaves a line without a callsign as it is', () {
      expect(identical(const Profile(callsign: 'JB').address(plain), plain), isTrue);
    });

    test('is on by default, and both settings survive a save', () {
      expect(const Profile().addressByCallsign, isTrue);
      final saved = Profile.fromJson(const Profile(callsignSpoken: 'Jay Bee', addressByCallsign: false).toJson());
      expect((saved.callsignSpoken, saved.addressByCallsign), ('Jay Bee', false));
      // A profile from before the setting existed.
      final old = Profile.fromJson(const {'callsign': 'JB'});
      expect((old.callsignSpoken, old.addressByCallsign), ('', true));
    });
  });

  group('a translated line', () {
    final strings = packStrings(pack);

    test('tells the translator to keep the placeholder, only where there is one', () {
      expect(strings['m1.b0.0']?.note, contains('{callsign}'));
      expect(strings['m1.b0.1']?.note, isNot(contains('{callsign}')));
    });

    final spanish = localizePack(pack, 'es', {
      for (final key in strings.keys) key: '[$key]',
      'm1.b0.0': 'Buen trabajo, {callsign}.',
    }).missions.first.beats.first.lines.first;

    test('names the runner in its language, and in the English it falls back to, in the spoken spelling', () {
      final line = const Profile(callsign: 'JB', callsignSpoken: 'Jay Bee').address(spanish);
      expect(line.text, 'Buen trabajo, JB.');
      expect(line.spoken, 'Buen trabajo, Jay Bee.');
      final english = AudioNarrator.spokenForm(line, hasVoiceFor: (_) => false);
      expect(english.spoken, 'Good work, Jay Bee. Jay Bee? Still there?');
    });

    test('says runner in both once the runner turned it off', () {
      final line = const Profile(callsign: 'JB', addressByCallsign: false).address(spanish);
      expect(line.text, 'Buen trabajo, runner.');
      expect(line.original, 'Good work, runner. Runner? Still there?');
    });
  });
}
