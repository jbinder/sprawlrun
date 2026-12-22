import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sprawl_run/data/mission_repository.dart';
import 'package:sprawl_run/models/achievement.dart';
import 'package:sprawl_run/models/mission.dart';
import 'package:sprawl_run/models/signal_log.dart';
import 'package:sprawl_run/models/voice.dart';
import 'package:sprawl_run/theme/colour_theme.dart';
import 'package:sprawl_run/theme/season.dart';

/// Guards the shipped campaign against the kinds of damage that only show up
/// twenty minutes into a run: a beat that never fires, a codex entry nothing
/// unlocks, a chase with no lines.
void main() {
  // Every bundled pack gets the same checks. A pack that only side-loads can
  // be added here temporarily to get them too.
  for (final path in MissionRepository.bundledPacks) {
    group(path.split('/').last, () => _checks(path));
  }

  final shipped = [
    for (final path in MissionRepository.bundledPacks)
      MissionPack.fromJson(Map<String, dynamic>.from(jsonDecode(File(path).readAsStringSync()) as Map)),
  ];

  test('a character sounds the same in every shipped pack, and no two share a voice', () {
    final byName = <String, VoiceProfile>{};
    for (final pack in shipped) {
      pack.voices.forEach((name, voice) {
        expect(byName.putIfAbsent(name, () => voice), voice, reason: '$name in ${pack.id} differs from another pack');
      });
    }
    // Cheap sanity on the cast itself: every profile is distinct enough to
    // tell apart in a pocket.
    final profiles = byName.values.map((v) => (v.pitch, v.rateScale)).toList();
    expect(profiles.toSet(), hasLength(profiles.length), reason: 'two speakers share a voice');
  });

  // Two characters of one gender in one story may end up on the same system
  // voice, and on a phone with few voices they will; then only pitch and pace
  // tell them apart. At about 40% and 35% two of them, tried side by side, were
  // only just told apart by ear, so a quarter is the floor.
  test('characters of one gender in one story are far apart in pitch or pace', () {
    for (final pack in shipped) {
      final speakers = pack.voices.keys.toList()..sort();
      for (var i = 0; i < speakers.length; i++) {
        for (final other in speakers.skip(i + 1)) {
          final a = pack.voices[speakers[i]]!;
          final b = pack.voices[other]!;
          if (a.gender != b.gender) continue;
          double apart(double x, double y) => (x - y).abs() / (x < y ? x : y);
          final gap = [apart(a.pitch, b.pitch), apart(a.rateScale, b.rateScale)].reduce((x, y) => x > y ? x : y);
          expect(gap, greaterThanOrEqualTo(0.25), reason: '${speakers[i]} and $other in ${pack.id}');
        }
      }
    }
  });
}

void _checks(String path) {
  late MissionPack pack;
  late Map<String, dynamic> json;

  setUpAll(() {
    final raw = File(path).readAsStringSync();
    json = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    pack = MissionPack.fromJson(json);
  });

  test('the pack holds its missions in unbroken order: ten, or a few for an event', () {
    // A campaign is ten runs. A seasonal event has a week or two to be played
    // in, so it is short enough to finish inside its window at a run a day.
    if (pack.season == null) {
      expect(pack.missions, hasLength(10));
    } else {
      expect(pack.missions.length, inInclusiveRange(3, 6));
    }
    for (var i = 0; i < pack.missions.length; i++) {
      expect(pack.missions[i].order, i + 1);
    }
  });

  test('the pack credits who wrote it', () => expect(pack.author, isNotNull));

  test('mission ids are unique', () {
    final ids = pack.missions.map((m) => m.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
  });

  test('the pack has its achievements: a registered id prefix every mission uses', () {
    // Pack-completion achievements recognise a pack's missions by this prefix,
    // so a pack without an entry here can never be "completed" on the wall.
    final prefix = kPackMissionPrefixes[pack.id];
    expect(prefix, isNotNull, reason: '${pack.id} is missing from kPackMissionPrefixes');
    for (final m in pack.missions) {
      expect(m.id, startsWith(prefix!), reason: '${m.id} does not carry the ${pack.id} prefix');
    }
    final others = kPackMissionPrefixes.entries.where((e) => e.key != pack.id && e.value == prefix);
    expect(others, isEmpty, reason: 'another pack shares the prefix $prefix');
  });

  test('every mission has the text the UI renders', () {
    for (final m in pack.missions) {
      expect(m.codename, isNotEmpty, reason: '${m.id} codename');
      expect(m.title, isNotEmpty, reason: '${m.id} title');
      expect(m.location, isNotEmpty, reason: '${m.id} location');
      expect(m.brief.length, greaterThan(80), reason: '${m.id} brief is too thin to be a briefing');
      expect(m.objective, isNotEmpty, reason: '${m.id} objective');
      expect(m.debrief.length, greaterThan(40), reason: '${m.id} debrief');
    }
  });

  test('every mission has a usable goal', () {
    for (final m in pack.missions) {
      expect(m.suggestedGoal.value, greaterThan(0), reason: m.id);
      if (m.suggestedGoal.isTime) {
        expect(m.suggestedGoal.value, inInclusiveRange(300, 7200), reason: '${m.id} time goal');
      } else {
        expect(m.suggestedGoal.value, inInclusiveRange(1000, 42200), reason: '${m.id} distance goal');
      }
    }
  });

  test('beats are ordered by trigger, so none can be skipped', () {
    for (final m in pack.missions) {
      var previous = -1.0;
      for (final beat in m.beats) {
        final fraction = beat.trigger.fraction;
        if (fraction == null) continue;
        expect(
          fraction,
          greaterThanOrEqualTo(previous),
          reason: '${m.id}/${beat.id} triggers before the beat above it',
        );
        expect(fraction, inInclusiveRange(0.0, 1.0), reason: '${m.id}/${beat.id}');
        previous = fraction;
      }
    }
  });

  test('beat ids are unique inside a mission', () {
    for (final m in pack.missions) {
      final ids = m.beats.map((b) => b.id).toList();
      expect(ids.toSet(), hasLength(ids.length), reason: m.id);
    }
  });

  test('every voice the pack describes is one the app can use', () {
    final voices = json['voices'] as Map;
    expect(voices, isNotEmpty);
    voices.forEach((speaker, voice) {
      expect(VoiceProfile.problem(voice), isNull, reason: '$speaker');
      expect(speaker, (speaker as String).toUpperCase(), reason: 'speakers are written in capitals');
    });
  });

  test('every beat says something, from a speaker the pack gives a voice', () {
    // The pack's own voices, so a new speaker cannot be added to a shipped
    // pack without also being described. SYSTEM is the app's own.
    final known = {...pack.voices.keys, 'SYSTEM'};
    for (final m in pack.missions) {
      for (final beat in m.beats) {
        expect(beat.lines, isNotEmpty, reason: '${m.id}/${beat.id}');
        for (final line in [...beat.chase?.escapedLines ?? <StoryLine>[], ...beat.chase?.caughtLines ?? <StoryLine>[]]) {
          expect(known, contains(line.speaker), reason: '${m.id}/${beat.id} unknown speaker in a chase');
        }
        for (final line in beat.lines) {
          expect(line.text.trim(), isNotEmpty, reason: '${m.id}/${beat.id}');
          expect(known, contains(line.speaker), reason: '${m.id}/${beat.id} unknown speaker');
          // Lines are spoken aloud mid-run; anything longer stops being a line
          // and starts being a paragraph.
          expect(line.text.length, lessThan(260), reason: '${m.id}/${beat.id} line is too long to speak');
        }
      }
    }
  });

  test('every mission opens at the start and resolves at the target', () {
    for (final m in pack.missions) {
      expect(
        m.beats.any((b) => b.trigger.fraction == 0.0),
        isTrue,
        reason: '${m.id} has no opening beat',
      );
      expect(
        m.beats.any((b) => b.trigger.fraction == 1.0),
        isTrue,
        reason: '${m.id} has nothing to say when the target is met',
      );
    }
  });

  test('every mission has at least one pursuit, fully specified', () {
    for (final m in pack.missions) {
      expect(m.chaseBeats, isNotEmpty, reason: '${m.id} has no pursuit');
      for (final beat in m.chaseBeats) {
        final chase = beat.chase!;
        expect(chase.duration.inSeconds, inInclusiveRange(30, 180), reason: '${m.id}/${beat.id}');
        expect(chase.paceFactor, inInclusiveRange(1.02, 1.5), reason: '${m.id}/${beat.id}');
        expect(chase.pursuer, isNot('unknown'), reason: '${m.id}/${beat.id}');
        expect(chase.escapedLines, isNotEmpty, reason: '${m.id}/${beat.id} has no escape lines');
        expect(chase.caughtLines, isNotEmpty, reason: '${m.id}/${beat.id} has no caught lines');
      }
    }
  });

  test('every codex entry is unlocked by exactly one beat, and vice versa', () {
    final defined = <String>{};
    for (final m in pack.missions) {
      for (final entry in m.codex) {
        expect(defined.add(entry.id), isTrue, reason: 'duplicate codex id ${entry.id}');
        expect(entry.title, isNotEmpty);
        expect(entry.body.length, greaterThan(60), reason: '${entry.id} body');
      }
    }

    final referenced = <String>[];
    for (final m in pack.missions) {
      for (final beat in m.beats) {
        if (beat.unlocksCodex != null) referenced.add(beat.unlocksCodex!);
      }
    }

    expect(referenced.toSet().difference(defined), isEmpty, reason: 'beats unlock codex entries that do not exist');
    expect(defined.difference(referenced.toSet()), isEmpty, reason: 'codex entries no beat ever unlocks');
    expect(referenced.toSet(), hasLength(referenced.length), reason: 'a codex entry is unlocked twice');
  });

  test('a codex entry is only unlocked by the mission that defines it', () {
    for (final m in pack.missions) {
      final own = m.codex.map((c) => c.id).toSet();
      final unlockedHere = m.beats.map((b) => b.unlocksCodex).whereType<String>().toSet();
      expect(unlockedHere, equals(own), reason: '${m.id} unlocks entries it does not define, or vice versa');
    }
  });

  test('every referenced sound effect is a file that ships', () {
    final available = Directory('assets/sfx')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.wav'))
        .map((f) => f.uri.pathSegments.last.replaceAll('.wav', ''))
        .toSet();

    for (final m in pack.missions) {
      for (final beat in m.beats) {
        for (final line in [...beat.lines, ...?beat.chase?.escapedLines, ...?beat.chase?.caughtLines]) {
          for (final sfx in [line.sfxBefore, line.sfxAfter].whereType<String>()) {
            expect(available, contains(sfx), reason: '${m.id}/${beat.id} references missing sfx "$sfx"');
          }
        }
      }
    }
  });

  test('a line names the runner only through {callsign}, and fits with the longest one', () {
    // A brace the app does not fill would be read out as it is.
    final placeholder = RegExp(r'\{[^}]*\}');
    for (final m in pack.missions) {
      for (final beat in m.beats) {
        for (final line in [...beat.lines, ...?beat.chase?.escapedLines, ...?beat.chase?.caughtLines]) {
          final where = '${m.id}/${beat.id}: "${line.text}"';
          expect(
            placeholder.allMatches(line.text).map((p) => p[0]).toSet().difference({StoryLine.callsign}),
            isEmpty,
            reason: '$where: only {callsign} is filled in',
          );
          // With the longest callsign Settings takes.
          expect(
            line.text.replaceAll(StoryLine.callsign, 'X' * 16).length,
            lessThan(260),
            reason: '$where is too long to speak with a long callsign',
          );
        }
      }
    }
  });

  test('a signal never names the runner', () {
    // Signals are fixed when scheduled, and archived by a hash of their text.
    final pools = [pack.signals, for (final m in pack.missions) m.signals];
    for (final pool in pools) {
      for (final s in [...pool.reminder, ...pool.ambient, ...pool.debrief.met, ...pool.debrief.missed, ...pool.debrief.idle]) {
        expect(s.text, isNot(contains('{')), reason: '"${s.text}"');
      }
    }
  });

  test('every signal is sendable: a known speaker, short, and never repeated', () {
    // Signals are notifications, never spoken — but the speaker still has to
    // be someone the pack actually uses, or the name on the notification is
    // a character who does not exist.
    final pools = <String, SignalPool>{
      'pack': pack.signals,
      for (final m in pack.missions)
        if (!m.signals.isEmpty) m.id: m.signals,
    };

    final seen = <String>{};
    pools.forEach((owner, pool) {
      for (final signal in [
        ...pool.reminder,
        ...pool.ambient,
        ...pool.debrief.met,
        ...pool.debrief.missed,
        ...pool.debrief.idle,
      ]) {
        expect(
          {...pack.voices.keys, 'SYSTEM'},
          contains(signal.from),
          reason: '$owner: unknown speaker ${signal.from}',
        );
        expect(signal.text.trim(), isNotEmpty, reason: owner);
        // Android truncates a long notification body; anything past this is
        // written for a screen the runner will not see.
        expect(signal.text.length, lessThan(180), reason: '$owner: "${signal.text}"');
        expect(seen.add(signal.text), isTrue, reason: 'duplicated signal: "${signal.text}"');
      }
    });
  });

  test('there is enough to say that nobody notices a loop', () {
    // Signal noise can run to two a day. A pool smaller than this is heard as
    // a repeating tape within the first week.
    expect(
      pack.signals.ambient.length,
      greaterThanOrEqualTo(14),
      reason: 'ambient pool repeats inside a week at the top frequency',
    );
    expect(pack.signals.reminder.length, greaterThanOrEqualTo(7), reason: 'a reminder a day for a week');
  });

  test('no two signal lines share an archive reference', () {
    // The archive stores a 32-bit reference to each line instead of its text.
    // Two lines hashing alike would show the wrong words for one of them; at a
    // few hundred lines that is vanishingly unlikely, and this makes sure.
    final lines = [
      ...pack.signals.reminder,
      ...pack.signals.ambient,
      ...pack.signals.debrief.met,
      ...pack.signals.debrief.missed,
      ...pack.signals.debrief.idle,
      for (final m in pack.missions) ...[...m.signals.reminder, ...m.signals.ambient],
    ].map((s) => s.text).toSet();
    final refs = lines.map(signalRef).toSet();
    expect(refs, hasLength(lines.length));
  });

  test('a debrief opener leaves room for the figures after it', () {
    // The sent text is the opener plus a generated sentence of numbers, which
    // runs to about seventy characters. An opener that fills the budget on its
    // own would push the whole thing past what a notification shows.
    for (final outcome in DebriefOutcome.values) {
      for (final signal in pack.signals.debrief.forOutcome(outcome)) {
        expect(signal.text.length, lessThan(90), reason: '${outcome.name}: "${signal.text}"');
      }
    }
  });

  test('the handler has something to say however the week went', () {
    // All three outcomes, or a runner who misses their target gets silence
    // exactly when a word would help most.
    for (final outcome in DebriefOutcome.values) {
      expect(
        pack.signals.debrief.forOutcome(outcome),
        isNotEmpty,
        reason: 'no debrief copy for a week that was ${outcome.name}',
      );
    }
  });

  test('the pack can always speak, whatever the runner has finished', () {
    // The generic pool is the fallback for a finished campaign and for a runner
    // who never starts one, so it has to exist.
    expect(pack.signals.reminder, isNotEmpty, reason: 'no generic reminders to fall back on');
  });

  test('every mission has something of its own to say while it is the one waiting', () {
    // The format allows a mission to carry no signals and fall back on the
    // generic pool, and a third-party pack may well do that. The shipped
    // campaigns do not: a signal that names the operation ahead of you is the
    // whole point of putting this copy in the pack, and a mission without any
    // is a mission the world goes quiet about.
    for (final m in pack.missions) {
      expect(m.signals.reminder, isNotEmpty, reason: '${m.id} has no reminder of its own');
      expect(m.signals.ambient, isNotEmpty, reason: '${m.id} has no ambient line of its own');
    }
  });

  test('the final mission carries an epilogue and nothing else does', () {
    for (final m in pack.missions) {
      if (m.order == pack.missions.length) {
        expect(m.epilogue, isNotNull);
        expect(m.epilogue!.length, greaterThan(100));
      } else {
        expect(m.epilogue, isNull, reason: '${m.id} should not end the campaign');
      }
    }
  });

  test('a seasonal pack names a season the app knows', () {
    if (pack.season == null) return;
    expect(Season.values.map((s) => s.id), contains(pack.season));
  });

  test('a mission that opens on a day is in a seasonal pack, on a day of its window, and not the first', () {
    for (final (i, m) in pack.missions.indexed) {
      final date = m.opensOn;
      if (date == null) continue;
      final season = Season.byId(pack.season);
      expect(season, isNotNull, reason: '${m.id}: only a seasonal pack has a calendar to open on');
      expect(i, greaterThan(0), reason: '${m.id}: the first mission waiting would leave the pack with nothing to run');
      // Any year will do: the window is the same every year.
      expect(season!.contains(DateTime(2030, date.month, date.day)), isTrue, reason: '${m.id} opens outside its season');
      expect(DateTime(2030, date.month, date.day).month, date.month, reason: '${m.id}: no such day');
    }
  });

  test('a pack\'s colours are a theme every phone has, or one that passes on its own', () {
    // A shipped pack can count only on the themes that ship with it: an
    // imported one may be on this phone and not the next.
    final theme = json['theme'];
    if (theme == null) return;
    if (theme is String) {
      final shipped = {
        ColourTheme.neon.id,
        for (final f in Directory('assets/themes').listSync().whereType<File>())
          (jsonDecode(f.readAsStringSync()) as Map)['id'],
      };
      expect(shipped, contains(theme));
    } else {
      expect(() => ColourTheme.parse(jsonEncode(theme)), returnsNormally);
    }
  });

  test('there is enough story to fill the run', () {
    for (final m in pack.missions) {
      // Ten beats across a 15-40 minute run is a transmission every few
      // minutes, which is the pacing the whole design rests on.
      expect(m.beats.length, greaterThanOrEqualTo(8), reason: '${m.id} is too quiet');
    }
  });
}
