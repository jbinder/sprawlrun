import '../l10n/l10n.dart';
import 'mission.dart' show StoryLine;
import 'run_record.dart' show Activity;
import 'share_style.dart';

enum UnitSystem { metric, imperial }

enum StreakMetric { minutes, kilometres, missions }

/// How the app treats whatever the runner is already listening to when a story
/// beat fires.
enum AudioInterrupt {
  /// Take full focus: Spotify and friends pause, then resume. Most dramatic.
  pause,

  /// Take transient focus: the other app drops to a low volume underneath.
  duck,
}

/// Which weekly target applied in a given week.
///
/// A streak is judged week by week, and each week against the target that was
/// in force *then*. Judging every past week against today's target meant that
/// raising it — once by accident, to 135 min — erased a whole streak with
/// every run still in the log.
///
/// A plain [StreakGoal] is the simplest answer: the same target every week.
abstract interface class WeeklyTargets {
  /// The target for the week starting [weekStart] (a Monday, midnight).
  StreakGoal goalFor(DateTime weekStart);

  /// The target in force now.
  StreakGoal get current;
}

/// One change of the weekly target: [goal] applies from the week starting
/// [from] until the next change.
class StreakGoalChange {
  const StreakGoalChange({required this.from, required this.goal});

  final DateTime from;
  final StreakGoal goal;

  Map<String, dynamic> toJson() => {'from': from.toIso8601String(), 'goal': goal.toJson()};

  /// Null for anything malformed, so one bad entry costs only itself.
  static StreakGoalChange? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final from = DateTime.tryParse(raw['from'] as String? ?? '');
    final goal = raw['goal'];
    if (from == null || goal is! Map) return null;
    return StreakGoalChange(from: from, goal: StreakGoal.fromJson(Map<String, dynamic>.from(goal)));
  }
}

/// The targets a runner has had, oldest first. Before the first recorded
/// change — and always, for a profile written before changes were recorded —
/// the earliest known target applies.
class StreakGoalHistory implements WeeklyTargets {
  const StreakGoalHistory({required this.current, required this.changes});

  @override
  final StreakGoal current;
  final List<StreakGoalChange> changes;

  @override
  StreakGoal goalFor(DateTime weekStart) {
    if (changes.isEmpty) return current;
    var goal = changes.first.goal;
    for (final c in changes) {
      if (c.from.isAfter(weekStart)) break;
      goal = c.goal;
    }
    return goal;
  }
}

/// The weekly commitment that keeps a streak alive.
class StreakGoal implements WeeklyTargets {
  const StreakGoal({this.metric = StreakMetric.minutes, this.target = 30});

  final StreakMetric metric;
  final double target;

  /// The target as Settings shows it, under the label "Weekly target" — so no
  /// "/ week" of its own, which only repeated the label.
  String get label => switch (metric) {
    StreakMetric.minutes => '${target.round()} min',
    StreakMetric.kilometres => '${target.toStringAsFixed(1)} km',
    StreakMetric.missions => l10n.streakGoalMissions(target.round()),
  };

  String get unitLabel => switch (metric) {
    StreakMetric.minutes => 'MIN',
    StreakMetric.kilometres => 'KM',
    StreakMetric.missions => 'OPS',
  };

  StreakGoal copyWith({StreakMetric? metric, double? target}) =>
      StreakGoal(metric: metric ?? this.metric, target: target ?? this.target);

  /// The same target every week.
  @override
  StreakGoal goalFor(DateTime weekStart) => this;

  @override
  StreakGoal get current => this;

  @override
  bool operator ==(Object other) => other is StreakGoal && other.metric == metric && other.target == target;

  @override
  int get hashCode => Object.hash(metric, target);

  Map<String, dynamic> toJson() => {'metric': metric.name, 'target': target};

  factory StreakGoal.fromJson(Map<String, dynamic> json) => StreakGoal(
    metric: StreakMetric.values.firstWhere((m) => m.name == json['metric'], orElse: () => StreakMetric.minutes),
    target: (json['target'] as num?)?.toDouble() ?? 30,
  );
}

/// Everything about the runner: identity, settings, and campaign progress.
///
/// When the handlers get in touch between runs.
///
/// Times are plain ints rather than `TimeOfDay` so that `models/` stays free of
/// Flutter imports and the whole thing is JSON-primitive.
class SignalSettings {
  const SignalSettings({
    this.remindersEnabled = false,
    this.weekdays = const {DateTime.monday, DateTime.wednesday, DateTime.friday},
    this.minutesFromMidnight = 7 * 60,
    this.ambientPerWeek = 0,
    this.debriefEnabled = true,
  });

  /// Off until the runner asks for it: an app that starts messaging you
  /// unprompted is an app that gets its notifications muted wholesale.
  final bool remindersEnabled;

  /// `DateTime.monday`..`DateTime.sunday`.
  final Set<int> weekdays;

  final int minutesFromMidnight;

  /// Ambient traffic, 0 for none. Quiet hours apply to these and not to
  /// reminders, which fire at the time the runner chose.
  final int ambientPerWeek;

  /// Whether the handlers send anything at all between runs. Gates the
  /// timeline as well as the schedule: with every signal off there is nothing
  /// of theirs to read back.
  bool get anyEnabled => remindersEnabled || ambientPerWeek > 0 || debriefEnabled;

  /// Whether the handler sends a readout when the week closes.
  ///
  /// On by default, deliberately unlike [remindersEnabled]. Reminders are
  /// several messages a week that an upgrade has no business starting unasked;
  /// a debrief is one, it reports the runner's own target back to them, and it
  /// is the kind of thing nobody goes looking for in settings. It can be
  /// switched off there, or silenced on its own Android channel.
  final bool debriefEnabled;

  int get hour => minutesFromMidnight ~/ 60;
  int get minute => minutesFromMidnight % 60;

  /// `07:00`, for the settings readout.
  String get label => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  SignalSettings copyWith({
    bool? remindersEnabled,
    Set<int>? weekdays,
    int? minutesFromMidnight,
    int? ambientPerWeek,
    bool? debriefEnabled,
  }) => SignalSettings(
    remindersEnabled: remindersEnabled ?? this.remindersEnabled,
    weekdays: weekdays ?? this.weekdays,
    minutesFromMidnight: minutesFromMidnight ?? this.minutesFromMidnight,
    ambientPerWeek: ambientPerWeek ?? this.ambientPerWeek,
    debriefEnabled: debriefEnabled ?? this.debriefEnabled,
  );

  Map<String, dynamic> toJson() => {
    'remindersEnabled': remindersEnabled,
    'weekdays': weekdays.toList()..sort(),
    'minutesFromMidnight': minutesFromMidnight,
    'ambientPerWeek': ambientPerWeek,
    'debriefEnabled': debriefEnabled,
  };

  factory SignalSettings.fromJson(Map<String, dynamic> json) => SignalSettings(
    remindersEnabled: json['remindersEnabled'] as bool? ?? false,
    weekdays: ((json['weekdays'] as List?) ?? const [])
        .map((e) => (e as num).toInt())
        .where((d) => d >= DateTime.monday && d <= DateTime.sunday)
        .toSet(),
    minutesFromMidnight: ((json['minutesFromMidnight'] as num?)?.toInt() ?? 7 * 60).clamp(0, 24 * 60 - 1),
    ambientPerWeek: ((json['ambientPerWeek'] as num?)?.toInt() ?? 0).clamp(0, 21),
    debriefEnabled: json['debriefEnabled'] as bool? ?? true,
  );
}

/// Immutable — mutations go through [copyWith] and are persisted as a whole,
/// which keeps the on-disk state consistent even if the app dies mid-run.
class Profile {
  const Profile({
    this.callsign = 'RUNNER',
    this.callsignSpoken = '',
    this.addressByCallsign = true,
    this.language = '',
    this.weightKg = 72,
    this.heightCm = 0,
    this.units = UnitSystem.metric,
    this.streakGoal = const StreakGoal(),
    this.streakGoalChanges = const [],
    this.audioInterrupt = AudioInterrupt.pause,
    this.resumeMusic = true,
    this.voiceEnabled = true,
    this.voicePerCharacter,
    this.announceSpeaker,
    this.speechRate = 0.52,
    this.sfxVolume = 0.9,
    this.music = noMusic,
    this.musicVolume = 0.7,
    this.musicFollowsEffort = true,
    this.folderRandom = false,
    this.songsLeftOut = const [],
    this.speechNoticesDismissed = const [],
    this.speechEngine,
    this.packsShelved = const [],
    this.seasonalEvents = true,
    this.theme = 'neon',
    this.shareStyle = ShareStyle.terminal,
    this.shareCallsign = true,
    this.packColours = true,
    this.chasesEnabled = true,
    this.autoPause = true,
    this.keepScreenOn = true,
    this.splitsEnabled = true,
    this.countSteps = false,
    this.batteryAsked = false,
    this.lastActivity = Activity.run,
    this.activePackId,
    this.completedMissions = const <String>{},
    this.unlockedAchievements = const <String, DateTime>{},
    this.unlockedCodex = const <String>{},
    this.missionAttempts = const <String, int>{},
    this.lastGoalByMission = const <String, Map<String, dynamic>>{},
    this.signals = const SignalSettings(),
    this.dataVersion = 0,
    this.lastExportAt,
    this.backupNudgeSnoozedAt,
    this.wireReadAt,
    this.releaseNotesSeen,
  });

  final String callsign;

  /// How [callsign] is pronounced, spelled for the speech engine, or empty to
  /// say it as written. Only ever spoken, never shown.
  final String callsignSpoken;

  /// Whether story lines may address the runner by [callsign]. Off, every
  /// line plays in its form that names nobody.
  final bool addressByCallsign;

  /// The callsign, or null for a runner who never chose one.
  String? get chosenCallsign => StoryLine.chosenName(callsign);

  /// [line] as this runner hears it: by callsign, or not at all.
  StoryLine address(StoryLine line) =>
      line.addressTo(addressByCallsign ? callsign : null, spoken: callsignSpoken);

  /// The interface language the runner picked, as a language code, or empty
  /// to follow the phone. Empty rather than null so [copyWith] can set it
  /// back. A code the app no longer ships falls back like an empty one.
  final String language;
  String? get languageCode => language.isEmpty ? null : language;

  final double weightKg;

  /// The runner's height, or 0 when not given — 0 rather than null so
  /// [copyWith] can set it back. Used only for a first guess at stride length
  /// (`Stride.of`) until the runner's own runs have measured it.
  final double heightCm;

  final UnitSystem units;
  final StreakGoal streakGoal;

  /// Every change of [streakGoal], oldest first, so each week of a streak is
  /// judged against the target of its own time — see [WeeklyTargets]. Empty
  /// for a profile from before changes were recorded, which then judges every
  /// week against [streakGoal] as it always did.
  final List<StreakGoalChange> streakGoalChanges;

  /// What stats and achievements judge the streak by.
  WeeklyTargets get streakTargets => StreakGoalHistory(current: streakGoal, changes: streakGoalChanges);

  /// Sets the weekly target from the week starting [thisWeek] on, leaving
  /// every earlier week judged against what applied then. Several changes in
  /// one week are one change; changing back undoes it.
  Profile withStreakGoal(StreakGoal next, {required DateTime thisWeek}) {
    if (next == streakGoal) return this;
    // The first change ever also records what came before, from the start of
    // time, or earlier weeks would fall back to the new target.
    final changes = streakGoalChanges.isEmpty
        ? [StreakGoalChange(from: DateTime(2000), goal: streakGoal)]
        : [...streakGoalChanges.where((c) => c.from.isBefore(thisWeek))];
    if (changes.isEmpty || changes.last.goal != next) {
      changes.add(StreakGoalChange(from: thisWeek, goal: next));
    }
    return copyWith(streakGoal: next, streakGoalChanges: changes);
  }

  final AudioInterrupt audioInterrupt;

  /// Whether to send a media-button PLAY when a music app fails to resume by
  /// itself after a transmission. See [MusicResumeGuard] for why that happens
  /// and how narrowly the nudge is aimed.
  final bool resumeMusic;

  final bool voiceEnabled;

  /// Whether each character speaks in a voice of their own, where the phone
  /// has several; otherwise all share one, told apart by pitch and rate. Null
  /// until the runner chooses, which means on, except on a phone Android
  /// marks as low on memory, where loading a voice per character is heard as
  /// a pause before each line (#14).
  final bool? voicePerCharacter;

  /// Whether the system voice names each character before they speak
  /// ("Incoming: Kestrel."), at every change of speaker in a story beat.
  /// Null until the runner chooses, which means off, except where one voice
  /// is the default for performance — there the name is what tells the
  /// characters apart.
  final bool? announceSpeaker;

  /// flutter_tts rate, 0..1. 0.5 is roughly natural on Android.
  final double speechRate;
  final double sfxVolume;

  /// What the app plays during a run: [noMusic], [ambientMusic], [shuffleMusic],
  /// [bestMatchMusic], [folderMusic], or the id of a song. One field because they exclude each other, and because later choices
  /// then need no migration.
  final String music;

  static const String noMusic = 'off';

  /// The low synth drone, for runners with no music of their own.
  static const String ambientMusic = 'ambient';

  bool get ambientBedOn => music == ambientMusic;

  /// Every song in turn, in a different order each run.
  static const String shuffleMusic = 'shuffle';

  /// Every song in turn, starting with the one that suits the run.
  static const String bestMatchMusic = 'best';

  /// The runner's own files, from a folder they chose.
  static const String folderMusic = 'folder';

  bool get folderMusicOn => music == folderMusic;

  bool get generatedMusicOn => music != noMusic && music != ambientMusic && music != folderMusic;

  /// Whether a run plays something that takes the place of the runner's own
  /// player, generated or not.
  bool get runMusicOn => generatedMusicOn || folderMusicOn;

  /// How loud [music] plays, whichever it is.
  final double musicVolume;

  /// Whether a song answers to the run: thinning out and slowing when the runner
  /// eases off, lifting for an effort, a chase or the goal. Off, it plays straight.
  final bool musicFollowsEffort;

  /// Whether a folder plays in random order, rather than by file name.
  final bool folderRandom;

  /// Songs Shuffle and Best match pass over. A list of what is left out rather
  /// than what is in, so that a song added later is in without asking.
  final List<String> songsLeftOut;

  /// The speech notices the runner dismissed at launch, by
  /// `SpeechStatus.noticeKey`; each is not raised again until they change
  /// engine. Settings still shows them.
  final List<String> speechNoticesDismissed;

  /// The package of the speech engine at the last check, to notice a change,
  /// or null before the first.
  final String? speechEngine;

  /// Mission packs taken off OPS: not offered, not selected, sending no
  /// signals. Their missions still resolve, so old runs keep their titles,
  /// and progress is kept for when one comes back. Ids rather than a flag on
  /// the pack, since a shipped pack's file is read-only.
  final List<String> packsShelved;

  /// Whether the city dresses for the season — Halloween's SAMHAIN PROTOCOL
  /// and whatever follows: palette, backdrop, sounds, the event pack and its
  /// handler traffic. See `theme/season.dart`.
  final bool seasonalEvents;

  /// Whether a mission pack that brings its own colours wears them while it
  /// is the selected pack. Off, the runner's [theme] stays on whatever pack is
  /// selected. A season in force overrides both.
  final bool packColours;

  /// The id of the colour theme the runner picked (`theme/colour_theme.dart`).
  /// A season in force overrides it for its window; it comes back when the
  /// season ends. An id no loaded theme has — an imported one removed, or a
  /// restore onto a phone without it — draws NEON.
  final String theme;

  /// How a shared image was last laid out, and whether it carries the
  /// callsign. Whether it carries the route is never remembered.
  final ShareStyle shareStyle;
  final bool shareCallsign;

  final bool chasesEnabled;
  final bool autoPause;
  final bool keepScreenOn;

  /// Whether each kilometre (or mile) is read out as it passes. On a mission
  /// the readout waits for any beat or pursuit to finish: a dry readout
  /// mid-scene would both delay the story and break the mood.
  final bool splitsEnabled;

  /// Whether runs count steps. Off unless the runner turns it on, because it
  /// needs Android's physical-activity permission, and the app asks for none it
  /// does not have to. `AppState.load` turns it back off where the permission
  /// is missing — a backup restored onto another phone carries the setting
  /// but not the grant.
  final bool countSteps;

  /// Whether the briefing has asked, once, for the app to be left out of
  /// battery optimisation. Settings offers it again whatever this says.
  final bool batteryAsked;

  /// What the briefing offers first: whatever the runner chose last time, so
  /// someone who always walks sets it once and a runner never sees it change.
  final Activity lastActivity;

  /// The mission pack the ops screen shows. Null means the first loaded pack,
  /// which is also what every profile from before packs were selectable
  /// resolves to.
  final String? activePackId;

  final Set<String> completedMissions;
  final Map<String, DateTime> unlockedAchievements;
  final Set<String> unlockedCodex;
  final Map<String, int> missionAttempts;

  /// Remembers the goal the runner last chose per mission, so a retry starts
  /// from what they already decided rather than the author's suggestion.
  final Map<String, Map<String, dynamic>> lastGoalByMission;

  /// When the handlers get in touch between runs.
  final SignalSettings signals;

  /// How far `Migrations` has brought this profile. 0 is anything written
  /// before migrations existed, which is the state that needs all of them.
  final int dataVersion;

  /// When a backup was last *attempted*, not when one was last kept.
  ///
  /// The export hands the file to the system share sheet, which cannot tell the
  /// app whether the runner saved it — Android reports a dismissal even after a
  /// real save with some file managers. Nagging somebody who did back up is
  /// worse than missing somebody who did not, so an attempt counts. Null means
  /// no export has ever been made from this device.
  final DateTime? lastExportAt;

  /// When the runner last dismissed the backup nudge. A dismissal older than
  /// [lastExportAt] is spent, since the export answered it.
  final DateTime? backupNudgeSnoozedAt;

  /// When THE WIRE was last opened. Every signal sent after it is new: it
  /// lights a dot on THE WIRE's icon and is marked on THE WIRE itself.
  ///
  /// One moment rather than a flag per signal, because opening THE WIRE reads
  /// everything at once. Null only until `AppState.load` first sees the
  /// profile — or a restored backup from before this existed — and starts it
  /// at that moment, so years of earlier signals never light up as new.
  final DateTime? wireReadAt;

  /// The version whose release notes the runner last saw. Null on an
  /// installation from before release notes existed; `AppState.load` sets it
  /// on a fresh one, which has nothing to catch up on.
  final String? releaseNotesSeen;

  bool get isMetric => units == UnitSystem.metric;

  Profile copyWith({
    String? callsign,
    String? callsignSpoken,
    bool? addressByCallsign,
    String? language,
    double? weightKg,
    double? heightCm,
    UnitSystem? units,
    StreakGoal? streakGoal,
    List<StreakGoalChange>? streakGoalChanges,
    AudioInterrupt? audioInterrupt,
    bool? resumeMusic,
    bool? voiceEnabled,
    bool? voicePerCharacter,
    bool? announceSpeaker,
    double? speechRate,
    double? sfxVolume,
    String? music,
    double? musicVolume,
    bool? musicFollowsEffort,
    bool? folderRandom,
    List<String>? songsLeftOut,
    List<String>? speechNoticesDismissed,
    String? speechEngine,
    List<String>? packsShelved,
    bool? seasonalEvents,
    String? theme,
    ShareStyle? shareStyle,
    bool? shareCallsign,
    bool? packColours,
    bool? chasesEnabled,
    bool? autoPause,
    bool? keepScreenOn,
    bool? splitsEnabled,
    bool? countSteps,
    bool? batteryAsked,
    Activity? lastActivity,
    String? activePackId,
    Set<String>? completedMissions,
    Map<String, DateTime>? unlockedAchievements,
    Set<String>? unlockedCodex,
    Map<String, int>? missionAttempts,
    Map<String, Map<String, dynamic>>? lastGoalByMission,
    SignalSettings? signals,
    int? dataVersion,
    DateTime? lastExportAt,
    DateTime? backupNudgeSnoozedAt,
    DateTime? wireReadAt,
    String? releaseNotesSeen,
  }) => Profile(
    callsign: callsign ?? this.callsign,
    callsignSpoken: callsignSpoken ?? this.callsignSpoken,
    addressByCallsign: addressByCallsign ?? this.addressByCallsign,
    language: language ?? this.language,
    weightKg: weightKg ?? this.weightKg,
    heightCm: heightCm ?? this.heightCm,
    units: units ?? this.units,
    streakGoal: streakGoal ?? this.streakGoal,
    streakGoalChanges: streakGoalChanges ?? this.streakGoalChanges,
    audioInterrupt: audioInterrupt ?? this.audioInterrupt,
    resumeMusic: resumeMusic ?? this.resumeMusic,
    voiceEnabled: voiceEnabled ?? this.voiceEnabled,
    voicePerCharacter: voicePerCharacter ?? this.voicePerCharacter,
    announceSpeaker: announceSpeaker ?? this.announceSpeaker,
    speechRate: speechRate ?? this.speechRate,
    sfxVolume: sfxVolume ?? this.sfxVolume,
    music: music ?? this.music,
    musicVolume: musicVolume ?? this.musicVolume,
    musicFollowsEffort: musicFollowsEffort ?? this.musicFollowsEffort,
    folderRandom: folderRandom ?? this.folderRandom,
    songsLeftOut: songsLeftOut ?? this.songsLeftOut,
    speechNoticesDismissed: speechNoticesDismissed ?? this.speechNoticesDismissed,
    speechEngine: speechEngine ?? this.speechEngine,
    packsShelved: packsShelved ?? this.packsShelved,
    seasonalEvents: seasonalEvents ?? this.seasonalEvents,
    theme: theme ?? this.theme,
    shareStyle: shareStyle ?? this.shareStyle,
    shareCallsign: shareCallsign ?? this.shareCallsign,
    packColours: packColours ?? this.packColours,
    chasesEnabled: chasesEnabled ?? this.chasesEnabled,
    autoPause: autoPause ?? this.autoPause,
    keepScreenOn: keepScreenOn ?? this.keepScreenOn,
    splitsEnabled: splitsEnabled ?? this.splitsEnabled,
    countSteps: countSteps ?? this.countSteps,
    batteryAsked: batteryAsked ?? this.batteryAsked,
    lastActivity: lastActivity ?? this.lastActivity,
    activePackId: activePackId ?? this.activePackId,
    completedMissions: completedMissions ?? this.completedMissions,
    unlockedAchievements: unlockedAchievements ?? this.unlockedAchievements,
    unlockedCodex: unlockedCodex ?? this.unlockedCodex,
    missionAttempts: missionAttempts ?? this.missionAttempts,
    lastGoalByMission: lastGoalByMission ?? this.lastGoalByMission,
    signals: signals ?? this.signals,
    dataVersion: dataVersion ?? this.dataVersion,
    lastExportAt: lastExportAt ?? this.lastExportAt,
    backupNudgeSnoozedAt: backupNudgeSnoozedAt ?? this.backupNudgeSnoozedAt,
    wireReadAt: wireReadAt ?? this.wireReadAt,
    releaseNotesSeen: releaseNotesSeen ?? this.releaseNotesSeen,
  );

  Map<String, dynamic> toJson() => {
    'callsign': callsign,
    if (callsignSpoken.isNotEmpty) 'callsignSpoken': callsignSpoken,
    'addressByCallsign': addressByCallsign,
    if (language.isNotEmpty) 'language': language,
    'weightKg': weightKg,
    if (heightCm > 0) 'heightCm': heightCm,
    'units': units.name,
    'streakGoal': streakGoal.toJson(),
    'streakGoalChanges': [for (final c in streakGoalChanges) c.toJson()],
    'audioInterrupt': audioInterrupt.name,
    'resumeMusic': resumeMusic,
    'voiceEnabled': voiceEnabled,
    if (voicePerCharacter != null) 'voicePerCharacter': voicePerCharacter,
    if (announceSpeaker != null) 'announceSpeaker': announceSpeaker,
    'speechRate': speechRate,
    'sfxVolume': sfxVolume,
    // Still written so an older build rolled back to keeps the runner's choice.
    'ambientBed': ambientBedOn,
    'music': music,
    'musicVolume': musicVolume,
    'musicFollowsEffort': musicFollowsEffort,
    'folderRandom': folderRandom,
    if (songsLeftOut.isNotEmpty) 'songsLeftOut': songsLeftOut,
    if (speechNoticesDismissed.isNotEmpty) 'speechNoticesDismissed': speechNoticesDismissed,
    'speechEngine': ?speechEngine,
    if (packsShelved.isNotEmpty) 'packsShelved': packsShelved,
    'seasonalEvents': seasonalEvents,
    'theme': theme,
    'shareStyle': shareStyle.name,
    'shareCallsign': shareCallsign,
    'packColours': packColours,
    'chasesEnabled': chasesEnabled,
    'autoPause': autoPause,
    'keepScreenOn': keepScreenOn,
    'splitsEnabled': splitsEnabled,
    'countSteps': countSteps,
    'batteryAsked': batteryAsked,
    'lastActivity': lastActivity.name,
    if (activePackId != null) 'activePackId': activePackId,
    'completedMissions': completedMissions.toList(),
    'unlockedAchievements': unlockedAchievements.map((k, v) => MapEntry(k, v.toIso8601String())),
    'unlockedCodex': unlockedCodex.toList(),
    'missionAttempts': missionAttempts,
    'lastGoalByMission': lastGoalByMission,
    'signals': signals.toJson(),
    'dataVersion': dataVersion,
    if (lastExportAt != null) 'lastExportAt': lastExportAt!.toIso8601String(),
    if (backupNudgeSnoozedAt != null) 'backupNudgeSnoozedAt': backupNudgeSnoozedAt!.toIso8601String(),
    if (wireReadAt != null) 'wireReadAt': wireReadAt!.toIso8601String(),
    if (releaseNotesSeen != null) 'releaseNotesSeen': releaseNotesSeen,
  };

  /// Up to 0.8.0 the drone had a switch of its own, `ambientBed`. Read here and
  /// not in a migration, so a backup from then converts as it loads, whatever
  /// `dataVersion` it carries.
  static String _musicFrom(Map<String, dynamic> json) {
    final music = json['music'] as String? ?? noMusic;
    return music == noMusic && json['ambientBed'] == true ? ambientMusic : music;
  }

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
    callsign: json['callsign'] as String? ?? 'RUNNER',
    callsignSpoken: json['callsignSpoken'] as String? ?? '',
    addressByCallsign: json['addressByCallsign'] as bool? ?? true,
    language: json['language'] as String? ?? '',
    weightKg: (json['weightKg'] as num?)?.toDouble() ?? 72,
    heightCm: (json['heightCm'] as num?)?.toDouble() ?? 0,
    units: UnitSystem.values.firstWhere((u) => u.name == json['units'], orElse: () => UnitSystem.metric),
    streakGoal: json['streakGoal'] == null
        ? const StreakGoal()
        : StreakGoal.fromJson(Map<String, dynamic>.from(json['streakGoal'] as Map)),
    streakGoalChanges: [
      for (final raw in json['streakGoalChanges'] as List? ?? const []) ?StreakGoalChange.tryParse(raw),
    ]..sort((a, b) => a.from.compareTo(b.from)),
    audioInterrupt: AudioInterrupt.values.firstWhere(
      (a) => a.name == json['audioInterrupt'],
      orElse: () => AudioInterrupt.pause,
    ),
    resumeMusic: json['resumeMusic'] as bool? ?? true,
    voiceEnabled: json['voiceEnabled'] as bool? ?? true,
    voicePerCharacter: json['voicePerCharacter'] as bool?,
    announceSpeaker: json['announceSpeaker'] as bool?,
    speechRate: (json['speechRate'] as num?)?.toDouble() ?? 0.52,
    sfxVolume: (json['sfxVolume'] as num?)?.toDouble() ?? 0.9,
    music: _musicFrom(json),
    musicVolume: (json['musicVolume'] as num?)?.toDouble() ?? 0.7,
    musicFollowsEffort: json['musicFollowsEffort'] as bool? ?? true,
    folderRandom: json['folderRandom'] as bool? ?? false,
    songsLeftOut: [for (final id in json['songsLeftOut'] as List? ?? const []) '$id'],
    speechNoticesDismissed: [for (final key in json['speechNoticesDismissed'] as List? ?? const []) '$key'],
    speechEngine: json['speechEngine'] as String?,
    packsShelved: [for (final id in json['packsShelved'] as List? ?? const []) '$id'],
    seasonalEvents: json['seasonalEvents'] as bool? ?? true,
    theme: json['theme'] as String? ?? 'neon',
    shareStyle: ShareStyle.parse(json['shareStyle']),
    shareCallsign: json['shareCallsign'] as bool? ?? true,
    packColours: json['packColours'] as bool? ?? true,
    chasesEnabled: json['chasesEnabled'] as bool? ?? true,
    autoPause: json['autoPause'] as bool? ?? true,
    keepScreenOn: json['keepScreenOn'] as bool? ?? true,
    splitsEnabled: json['splitsEnabled'] as bool? ?? true,
    countSteps: json['countSteps'] as bool? ?? false,
    batteryAsked: json['batteryAsked'] as bool? ?? false,
    lastActivity: Activity.parse(json['lastActivity']),
    activePackId: json['activePackId'] as String?,
    completedMissions: ((json['completedMissions'] as List?) ?? const []).map((e) => e as String).toSet(),
    unlockedAchievements: ((json['unlockedAchievements'] as Map?) ?? const {}).map(
      (k, v) => MapEntry(k as String, DateTime.parse(v as String)),
    ),
    unlockedCodex: ((json['unlockedCodex'] as List?) ?? const []).map((e) => e as String).toSet(),
    missionAttempts: ((json['missionAttempts'] as Map?) ?? const {}).map(
      (k, v) => MapEntry(k as String, (v as num).toInt()),
    ),
    lastGoalByMission: ((json['lastGoalByMission'] as Map?) ?? const {}).map(
      (k, v) => MapEntry(k as String, Map<String, dynamic>.from(v as Map)),
    ),
    signals: json['signals'] == null
        ? const SignalSettings()
        : SignalSettings.fromJson(Map<String, dynamic>.from(json['signals'] as Map)),
    // Absent in anything written before migrations existed, which is exactly
    // the state that still needs them.
    dataVersion: (json['dataVersion'] as num?)?.toInt() ?? 0,
    lastExportAt: DateTime.tryParse(json['lastExportAt'] as String? ?? ''),
    backupNudgeSnoozedAt: DateTime.tryParse(json['backupNudgeSnoozedAt'] as String? ?? ''),
    wireReadAt: DateTime.tryParse(json['wireReadAt'] as String? ?? ''),
    releaseNotesSeen: json['releaseNotesSeen'] as String?,
  );
}
