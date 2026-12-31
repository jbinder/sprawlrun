import 'dart:convert';

import '../theme/colour_theme.dart';
import 'goal.dart';
import 'signal_ref.dart';
import 'voice.dart';

/// A single spoken line inside a story beat.
///
/// [speaker] drives both the on-screen colour and the synthesised voice, so a
/// runner with the phone in their pocket can still tell who is talking.
class StoryLine {
  const StoryLine({
    required this.speaker,
    required this.text,
    this.sfxBefore,
    this.sfxAfter,
    this.pauseAfterMs = 260,
    this.language,
    this.original,
    this.originalLanguage,
    this.fromPack = false,
    this.speech,
    this.packId,
  });

  /// Where a pack line names the runner; see [addressTo].
  static const callsign = '{callsign}';

  /// What the runner is called when they keep their callsign out of the
  /// story, or never chose one: what the story always called them.
  static const anonymous = 'runner';

  final String speaker;

  /// The line as shown, and as said unless [speech] differs.
  final String text;

  /// What is said, when it differs from [text]: a callsign shown one way and
  /// pronounced another. Null to say [text].
  final String? speech;

  /// What the speech engine is given.
  String get spoken => speech ?? text;

  /// The language [text] is in, null for English: a line the app wrote
  /// itself — a split readout, an intel notice — in the interface language,
  /// a pack line from a translation, or a line of a pack written in another
  /// language (`MissionPack.language`). Never read from the line's JSON.
  final String? language;

  /// The text a translated pack line was made from, so a phone with no voice
  /// for [language] can still speak the line. Null otherwise.
  final String? original;

  /// The language [original] is in, null for English: the pack's own.
  final String? originalLanguage;

  /// Whether a pack wrote the line, as opposed to the app. A pack's speakers
  /// each keep a voice of their own in any language; a line the app wrote
  /// takes the language's first.
  final bool fromPack;

  /// The pack whose line it is, null for one the app wrote: its speaker is
  /// voiced as that pack describes them (`VoiceCast`).
  final String? packId;

  /// Sound effect filename (without extension) played before/after the line.
  final String? sfxBefore;
  final String? sfxAfter;

  final int pauseAfterMs;

  /// A line of a pack written in [language], null for English.
  factory StoryLine.fromJson(Map<String, dynamic> json, {String? language, String? packId}) => StoryLine(
    speaker: json['speaker'] as String? ?? 'SYSTEM',
    text: json['text'] as String? ?? '',
    sfxBefore: json['sfxBefore'] as String?,
    sfxAfter: json['sfxAfter'] as String?,
    pauseAfterMs: (json['pauseAfterMs'] as num?)?.toInt() ?? 260,
    language: language,
    fromPack: true,
    packId: packId,
  );

  /// [name] as the runner chose it, or null while it is still the default.
  static String? chosenName(String name) =>
      name.trim().isEmpty || name.toUpperCase() == 'RUNNER' ? null : name.trim();

  /// This line as played to a runner called [name], said as [spoken], with
  /// every [callsign] filled in. A null [name] — the runner keeps their
  /// callsign out of the story — and the default RUNNER both read [anonymous].
  StoryLine addressTo(String? name, {String? spoken}) {
    if (!text.contains(callsign) && !(original?.contains(callsign) ?? false)) return this;
    final shown = (name == null ? null : chosenName(name)) ?? anonymous;
    final said = name != null && spoken != null && spoken.trim().isNotEmpty ? spoken.trim() : shown;
    return StoryLine(
      speaker: speaker,
      text: fillCallsign(text, shown),
      speech: said == shown ? null : fillCallsign(text, said),
      sfxBefore: sfxBefore,
      sfxAfter: sfxAfter,
      pauseAfterMs: pauseAfterMs,
      language: language,
      // Only ever spoken, so in the spoken spelling.
      original: original == null ? null : fillCallsign(original!, said),
      originalLanguage: originalLanguage,
      fromPack: fromPack,
      packId: packId,
    );
  }

  /// [line] with [name] at every [callsign], capitalised where it opens a
  /// sentence: "runner" mid-line, "Runner" first.
  static String fillCallsign(String line, String name) => line.replaceAllMapped(callsign, (m) {
    final opens = RegExp(r'(^|[.!?…]\s+)$').hasMatch(line.substring(0, m.start));
    return opens ? '${name[0].toUpperCase()}${name.substring(1)}' : name;
  });

  Map<String, dynamic> toJson() => {
    'speaker': speaker,
    'text': text,
    if (sfxBefore != null) 'sfxBefore': sfxBefore,
    if (sfxAfter != null) 'sfxAfter': sfxAfter,
    'pauseAfterMs': pauseAfterMs,
  };
}

/// A timed chase attached to a beat: run harder for [duration] or lose ground.
///
/// Success is judged on distance covered during the window versus the runner's
/// own recent pace multiplied by [paceFactor] — never an absolute speed. A
/// 7 min/km jogger and a 4 min/km racer both get a chase that is hard for them
/// and neither gets one that is impossible.
class ChaseSpec {
  const ChaseSpec({
    required this.duration,
    this.paceFactor = 1.12,
    this.pursuer = 'unknown',
    this.escapedLines = const [],
    this.caughtLines = const [],
  });

  final Duration duration;
  final double paceFactor;

  /// Shown on the HUD during the chase ("VANTAR DRONE").
  final String pursuer;

  final List<StoryLine> escapedLines;
  final List<StoryLine> caughtLines;

  factory ChaseSpec.fromJson(Map<String, dynamic> json, {String? language, String? packId}) => ChaseSpec(
    duration: Duration(seconds: (json['seconds'] as num?)?.toInt() ?? 60),
    paceFactor: (json['paceFactor'] as num?)?.toDouble() ?? 1.12,
    pursuer: json['pursuer'] as String? ?? 'unknown',
    escapedLines: _lines(json['escaped'], language, packId),
    caughtLines: _lines(json['caught'], language, packId),
  );

  Map<String, dynamic> toJson() => {
    'seconds': duration.inSeconds,
    'paceFactor': paceFactor,
    'pursuer': pursuer,
    'escaped': escapedLines.map((l) => l.toJson()).toList(),
    'caught': caughtLines.map((l) => l.toJson()).toList(),
  };
}

List<StoryLine> _lines(Object? raw, String? language, String? packId) =>
    (raw as List?)
        ?.map((e) => StoryLine.fromJson(Map<String, dynamic>.from(e as Map), language: language, packId: packId))
        .toList() ??
    const [];

/// When a beat fires. A beat triggers as soon as *any* configured threshold is
/// crossed, so an author can pin an intro to t=0, space the middle of a mission
/// by goal fraction, and still force a line at a hard 5-minute mark.
class BeatTrigger {
  const BeatTrigger({this.fraction, this.seconds, this.meters});

  final double? fraction;
  final double? seconds;
  final double? meters;

  bool isReady({required double progress, required double elapsedSeconds, required double distanceMeters}) {
    if (fraction != null && progress >= fraction!) return true;
    if (seconds != null && elapsedSeconds >= seconds!) return true;
    if (meters != null && distanceMeters >= meters!) return true;
    return false;
  }

  factory BeatTrigger.fromJson(Map<String, dynamic> json) => BeatTrigger(
    fraction: (json['fraction'] as num?)?.toDouble(),
    seconds: (json['seconds'] as num?)?.toDouble(),
    meters: (json['meters'] as num?)?.toDouble(),
  );

  Map<String, dynamic> toJson() => {
    if (fraction != null) 'fraction': fraction,
    if (seconds != null) 'seconds': seconds,
    if (meters != null) 'meters': meters,
  };
}

/// One interlude: a burst of dialogue that ducks the runner's own music,
/// optionally followed by a chase.
class StoryBeat {
  const StoryBeat({
    required this.id,
    required this.trigger,
    required this.lines,
    this.chase,
    this.unlocksCodex,
    this.headline,
  });

  final String id;
  final BeatTrigger trigger;
  final List<StoryLine> lines;
  final ChaseSpec? chase;

  /// Codex entry id revealed once this beat plays.
  final String? unlocksCodex;

  /// Short banner flashed on the HUD while the beat plays.
  final String? headline;

  factory StoryBeat.fromJson(Map<String, dynamic> json, {String? language, String? packId}) => StoryBeat(
    id: json['id'] as String,
    trigger: BeatTrigger.fromJson(Map<String, dynamic>.from(json['at'] as Map)),
    lines: _lines(json['lines'], language, packId),
    chase: json['chase'] == null
        ? null
        : ChaseSpec.fromJson(Map<String, dynamic>.from(json['chase'] as Map), language: language, packId: packId),
    unlocksCodex: json['unlocksCodex'] as String?,
    headline: json['headline'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'at': trigger.toJson(),
    'lines': lines.map((l) => l.toJson()).toList(),
    if (chase != null) 'chase': chase!.toJson(),
    if (unlocksCodex != null) 'unlocksCodex': unlocksCodex,
    if (headline != null) 'headline': headline,
  };
}

/// A world-building entry unlocked by playing through the story.
class CodexEntry {
  const CodexEntry({required this.id, required this.title, required this.category, required this.body});

  final String id;
  final String title;
  final String category;
  final String body;

  factory CodexEntry.fromJson(Map<String, dynamic> json) => CodexEntry(
    id: json['id'] as String,
    title: json['title'] as String,
    category: json['category'] as String? ?? 'INTEL',
    body: json['body'] as String,
  );
}

/// One message a handler sends between runs, shown as a notification.
///
/// Deliberately not a [StoryLine]: a `StoryLine` can be handed to the narrator
/// and spoken aloud, and a signal never is. Keeping the types apart means no
/// future change can accidentally route one into text-to-speech — the only
/// path into TTS takes `StoryLine`s.
class Signal {
  const Signal({required this.from, required this.text, this.original});

  /// A speaker, as in a `StoryLine`. Used for the notification title
  /// and nothing else; no voice is ever selected from it.
  final String from;

  final String text;

  /// The English a translated signal was made from; null for one that is
  /// not translated.
  final String? original;

  /// The line as the pack authored it, in English; [text] is what is shown.
  String get source => original ?? text;

  /// What THE WIRE's archive stores for this signal: always of the English,
  /// so a translation — or a change of language — never orphans an entry.
  String get ref => signalRef(source);

  factory Signal.fromJson(Map<String, dynamic> json) => Signal(
    from: json['from'] as String? ?? 'SYSTEM',
    text: json['text'] as String? ?? '',
  );

  Map<String, dynamic> toJson() => {'from': from, 'text': text};
}

/// The signals a pack or a single mission can send.
///
/// A pack's pool is generic and always valid. A mission's pool belongs to that
/// mission *while it is the one waiting to be run*, so it may only lean on what
/// the brief already shows the runner — never on a beat they have not heard.
/// How a week went, which decides what the handler opens with.
enum DebriefOutcome {
  /// The weekly target was reached.
  met,

  /// Runs happened, but not enough of them.
  missed,

  /// Nothing was logged at all.
  idle,
}

/// What the handler says when the week closes.
///
/// Only the opening line is authored. The figures that follow are the app's,
/// because they are different every week and cannot be written in advance — see
/// `SignalPlanner.debriefFigures`.
class DebriefPool {
  const DebriefPool({this.met = const [], this.missed = const [], this.idle = const []});

  final List<Signal> met;
  final List<Signal> missed;
  final List<Signal> idle;

  bool get isEmpty => met.isEmpty && missed.isEmpty && idle.isEmpty;

  List<Signal> forOutcome(DebriefOutcome outcome) => switch (outcome) {
    DebriefOutcome.met => met,
    DebriefOutcome.missed => missed,
    DebriefOutcome.idle => idle,
  };

  factory DebriefPool.fromJson(Map<String, dynamic> json) => DebriefPool(
    met: SignalPool._signals(json['met']),
    missed: SignalPool._signals(json['missed']),
    idle: SignalPool._signals(json['idle']),
  );

  Map<String, dynamic> toJson() => {
    if (met.isNotEmpty) 'met': met.map((s) => s.toJson()).toList(),
    if (missed.isNotEmpty) 'missed': missed.map((s) => s.toJson()).toList(),
    if (idle.isNotEmpty) 'idle': idle.map((s) => s.toJson()).toList(),
  };
}

class SignalPool {
  const SignalPool({
    this.reminder = const [],
    this.ambient = const [],
    this.debrief = const DebriefPool(),
  });

  /// Nudges to go running, tied to the operation that is waiting.
  final List<Signal> reminder;

  /// Unprompted traffic that makes the city feel inhabited.
  final List<Signal> ambient;

  /// The weekly readout. Pack-level only — a debrief is about the runner's week,
  /// not about whichever operation happens to be waiting.
  final DebriefPool debrief;

  bool get isEmpty => reminder.isEmpty && ambient.isEmpty && debrief.isEmpty;

  static List<Signal> _signals(Object? raw) => (raw as List? ?? [])
      .map((e) => Signal.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();

  factory SignalPool.fromJson(Map<String, dynamic> json) => SignalPool(
    reminder: _signals(json['reminder']),
    ambient: _signals(json['ambient']),
    debrief: json['debrief'] == null
        ? const DebriefPool()
        : DebriefPool.fromJson(Map<String, dynamic>.from(json['debrief'] as Map)),
  );

  Map<String, dynamic> toJson() => {
    if (reminder.isNotEmpty) 'reminder': reminder.map((s) => s.toJson()).toList(),
    if (ambient.isNotEmpty) 'ambient': ambient.map((s) => s.toJson()).toList(),
    if (!debrief.isEmpty) 'debrief': debrief.toJson(),
  };
}

/// Parses an absent `signals` block as an empty pool, so no pack is obliged to
/// carry one.
SignalPool _pool(Object? raw) =>
    raw == null ? const SignalPool() : SignalPool.fromJson(Map<String, dynamic>.from(raw as Map));

class Mission {
  const Mission({
    required this.id,
    required this.packId,
    required this.order,
    required this.codename,
    required this.title,
    required this.location,
    required this.brief,
    required this.objective,
    required this.debrief,
    required this.suggestedGoal,
    required this.beats,
    this.codex = const [],
    this.epilogue,
    this.signals = const SignalPool(),
    this.opensOn,
  });

  final String id;
  final String packId;

  /// 1-based position in the campaign; drives the locked/unlocked chain.
  final int order;

  /// Short operation name, e.g. "DEAD DROP".
  final String codename;
  final String title;
  final String location;

  /// Pre-run mission text shown on the brief screen.
  final String brief;

  /// One-line statement of what the runner is doing.
  final String objective;

  /// Shown after a successful run.
  final String debrief;

  /// Shown after the final mission of a pack, if present.
  final String? epilogue;

  final RunGoal suggestedGoal;
  final List<StoryBeat> beats;
  final List<CodexEntry> codex;

  /// Messages sent while this mission is the one waiting to be run.
  final SignalPool signals;

  /// For a seasonal pack's mission: the day of the season's window it opens
  /// on, every year. Until then it is next in line but cannot be played
  /// (`MissionState.waiting`), so a finale can wait for the days it is set in.
  final ({int month, int day})? opensOn;

  /// Every beat that carries a chase, in trigger order.
  Iterable<StoryBeat> get chaseBeats => beats.where((b) => b.chase != null);

  /// The language this mission is shown in when it is translated, else null.
  /// A mission is translated whole or not at all, so one line answers.
  String? get translatedInto => [
    for (final b in beats) ...b.lines,
  ].where((l) => l.original != null).firstOrNull?.language;

  /// The language its pack is written in, null for English: what a
  /// translated line falls back to when the phone cannot speak the
  /// translation.
  String? get writtenIn => switch ([for (final b in beats) ...b.lines].firstOrNull) {
    final line? => line.original != null ? line.originalLanguage : line.language,
    null => null,
  };

  /// A mission of the pack [packId], its lines written in [language] (null
  /// for English).
  factory Mission.fromJson(Map<String, dynamic> json, {required String packId, String? language}) => Mission(
    id: json['id'] as String,
    packId: packId,
    order: (json['order'] as num).toInt(),
    codename: json['codename'] as String,
    title: json['title'] as String,
    location: json['location'] as String? ?? '',
    brief: json['brief'] as String? ?? '',
    objective: json['objective'] as String? ?? '',
    debrief: json['debrief'] as String? ?? '',
    epilogue: json['epilogue'] as String?,
    suggestedGoal: RunGoal.fromJson(Map<String, dynamic>.from(json['suggestedGoal'] as Map)),
    beats: (json['beats'] as List? ?? [])
        .map((e) => StoryBeat.fromJson(Map<String, dynamic>.from(e as Map), language: language, packId: packId))
        .toList(),
    codex: (json['codex'] as List? ?? [])
        .map((e) => CodexEntry.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    signals: _pool(json['signals']),
    opensOn: switch (json['opensOn']) {
      {'month': final num month, 'day': final num day} => (month: month.toInt(), day: day.toInt()),
      _ => null,
    },
  );
}

/// A shippable bundle of missions. The app loads the bundled pack plus any
/// packs dropped into the documents directory, which is how future story
/// content arrives without an app update.
class MissionPack {
  const MissionPack({
    required this.id,
    required this.title,
    required this.tagline,
    required this.missions,
    this.author,
    this.signals = const SignalPool(),
    this.season,
    this.translations = const {},
    this.themeId,
    this.ownTheme,
    this.language = 'en',
    this.voices = const {},
  });

  final String id;
  final String title;
  final String tagline;
  final List<Mission> missions;

  /// The language the pack is written in, as a code such as `es`: English
  /// unless the file says otherwise. Its story lines are spoken by a voice of
  /// it, and `translations` are into the other languages.
  final String language;

  /// Who wrote it, if the file says. A name, so never translated.
  final String? author;

  /// How its characters sound, by speaker in capitals, in the order the pack
  /// lists them, which is the order they are given voices in. A speaker left
  /// out borrows another pack's description, or is neutral (`VoiceCast`).
  /// Names, so never translated. See docs/MISSION_PACKS.md.
  final Map<String, VoiceProfile> voices;

  /// Its text in other languages: language code → key → text, keyed as
  /// `packStrings` offers it. Applied by `localizePack`, never read directly.
  final Map<String, Map<String, String>> translations;

  /// This pack with [translations] for [language] added, replacing any it had.
  MissionPack withTranslations(String language, Map<String, String> strings) =>
      _with(translations: {...translations, language: strings});

  /// This pack with its characters sounding as [voices] describes them.
  MissionPack withVoices(Map<String, VoiceProfile> voices) => _with(voices: voices);

  MissionPack _with({Map<String, Map<String, String>>? translations, Map<String, VoiceProfile>? voices}) => MissionPack(
    id: id,
    title: title,
    tagline: tagline,
    missions: missions,
    author: author,
    signals: signals,
    season: season,
    translations: translations ?? this.translations,
    themeId: themeId,
    ownTheme: ownTheme,
    language: language,
    voices: voices ?? this.voices,
  );

  /// The colours a pack asks to be drawn in while it is selected: a theme it
  /// names by id (`"theme": "glacier"`), resolved against the themes on the
  /// phone, or one it carries whole in the theme file format. At most one is
  /// set. The runner can refuse both (`Profile.packColours`), and a season in
  /// force overrides them. See docs/MISSION_PACKS.md.
  final String? themeId;
  final ColourTheme? ownTheme;

  /// Reads a pack's `theme` field leniently — a theme that would not pass
  /// the rules is left out, so a bad one costs the colours, never the pack.
  /// The importer refuses it with a reason instead; `campaign_test` checks
  /// the shipped packs.
  static (String?, ColourTheme?) _theme(Object? raw) {
    if (raw is String) return (raw, null);
    if (raw is Map) {
      try {
        return (null, ColourTheme.parse(jsonEncode(raw)));
      } on ThemeFormatException {
        return (null, null);
      }
    }
    return (null, null);
  }

  /// A seasonal event pack names its season (`samhain`), and is only offered
  /// — and only heard from — while that season is in force. Progress through
  /// it is kept off-season like any other, so next year carries on from it.
  final String? season;

  /// Generic messages, valid whatever the runner is playing — and the fallback
  /// once a campaign is finished.
  final SignalPool signals;

  factory MissionPack.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    final language = readLanguage(json['language']) ?? 'en';
    final missions = (json['missions'] as List? ?? [])
        .map(
          (e) => Mission.fromJson(
            Map<String, dynamic>.from(e as Map),
            packId: id,
            language: language == 'en' ? null : language,
          ),
        )
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    final (themeId, ownTheme) = _theme(json['theme']);
    return MissionPack(
      id: id,
      themeId: themeId,
      ownTheme: ownTheme,
      title: json['title'] as String? ?? id,
      tagline: json['tagline'] as String? ?? '',
      author: switch (json['author']) {
        final String name when name.trim().isNotEmpty => name.trim(),
        _ => null,
      },
      missions: missions,
      signals: _pool(json['signals']),
      season: json['season'] as String?,
      translations: _translations(json['translations'], language),
      language: language,
      voices: _voices(json['voices']),
    );
  }

  /// A pack's `voices` block, read leniently: an entry that is not an object
  /// is left out, and a bad field left at its default
  /// ([VoiceProfile.fromJson]). The importer refuses either, with a reason.
  static Map<String, VoiceProfile> _voices(Object? raw) => {
    if (raw is Map)
      for (final MapEntry(:key, :value) in raw.entries)
        if (key is String && key.trim().isNotEmpty && value is Map)
          key.trim().toUpperCase(): VoiceProfile.fromJson(Map<String, dynamic>.from(value)),
  };

  /// A pack's `language` as a lower-case code (`es` from `es`, `ES` or
  /// `es-AR`), or null when it is missing or not a language code. Read
  /// leniently here — a bad one leaves the pack English — and refused, with
  /// a reason, by the importer.
  static String? readLanguage(Object? raw) {
    if (raw is! String) return null;
    final code = raw.trim().split(RegExp('[-_]')).first.toLowerCase();
    return RegExp(r'^[a-z]{2,3}$').hasMatch(code) ? code : null;
  }

  /// A pack's own `translations` block — language code → key → text — read
  /// leniently: anything that is not a string is left out, and so is a block
  /// into the language the pack is written in ([own]). The importer is
  /// where a malformed block is refused, with a reason.
  static Map<String, Map<String, String>> _translations(Object? raw, String own) => {
    if (raw is Map)
      for (final MapEntry(:key, :value) in raw.entries)
        if (key is String && key != own && value is Map)
          key: {
            for (final e in value.entries)
              if (e.key is String && e.value is String) e.key as String: e.value as String,
          },
  };
}
