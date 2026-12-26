import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';

import '../audio/song.dart';
import '../data/backup.dart';
import '../data/migrations.dart';
import '../data/active_run_store.dart';
import '../data/mission_repository.dart';
import '../data/profile_repository.dart';
import '../data/run_repository.dart';
import '../data/signal_log_repository.dart';
import '../data/song_repository.dart';
import '../data/theme_repository.dart';
import '../models/achievement.dart';
import '../models/goal.dart';
import '../models/mission.dart';
import '../models/pack_strings.dart';
import '../models/profile.dart';
import '../models/release_notes.dart';
import '../models/run_record.dart';
import '../models/signal_log.dart';
import '../models/run_outcome.dart';
import '../models/stats.dart';
import '../models/stride.dart';
import '../models/voice.dart';
import '../models/voice_cast.dart';
import '../services/battery_optimization.dart';
import '../services/achievement_engine.dart';
import '../services/app_version.dart';
import '../services/music_director.dart';
import '../services/music_folder.dart';
import '../services/song_picker.dart';
import '../services/backup_folder.dart';
import '../services/backup_nudge.dart';
import '../services/narrator.dart';
import '../services/speech_check.dart';
import '../services/signal_library.dart';
import '../services/signal_planner.dart';
import '../services/signal_scheduler.dart';
import '../services/step_source.dart';
import '../services/stats_service.dart';
import '../theme/theme_draft.dart';
import '../theme/colour_theme.dart';
import '../theme/cyber_palette.dart';
import '../theme/season.dart';
import '../util/clock.dart';
import '../l10n/l10n.dart';

/// The single source of truth the UI reads from.
///
/// Holds the loaded profile, run log and mission packs, and keeps the derived
/// stats caches in step with them. Everything expensive is recomputed once per
/// mutation rather than per rebuild.
class AppState extends ChangeNotifier {
  AppState({
    required this.profiles,
    required this.runs,
    required this.missions,
    required this.narrator,
    SignalScheduler? signals,
    SignalLogRepository? signalLog,
    ThemeRepository? themeRepository,
    SongRepository? songRepository,
    MusicFolder? musicFolder,
    ActiveRunStore? activeRun,
    BackupFolder? backupFolder,
    StepSetup? stepSetup,
    BatteryOptimization? battery,
    List<Locale> Function()? systemLocales,
    Future<String?> Function()? appVersion,
  }) : _appVersion = appVersion ?? _installedVersion,
       _signals = signals ?? SignalScheduler.noop(),
       _battery = battery ?? BatteryOptimization.none,
       _backupFolder = backupFolder ?? BackupFolder.none(),
       _stepSetup = stepSetup ?? StepSetup.none(),
       _systemLocales = systemLocales ?? (() => PlatformDispatcher.instance.locales),
       activeRun = activeRun ?? ActiveRunStore(profiles.root),
       // Next to the profile by default, so every caller — tests included —
       // gets a working log without having to name a directory for it.
       signalLog = signalLog ?? SignalLogRepository(profiles.root),
       songRepository = songRepository ?? SongRepository(importDir: Directory('${profiles.root.path}/songs')),
       _musicFolder = musicFolder ?? MusicFolder.none(),
       themeRepository = themeRepository ?? ThemeRepository(importDir: Directory('${profiles.root.path}/themes'));

  final ProfileRepository profiles;

  final Future<String?> Function() _appVersion;
  static Future<String?> _installedVersion() async => (await AppVersion.load())?.version;

  /// The installed `versionName`, or null where the platform cannot say.
  String? appVersion;

  /// True once [load] has finished everything a launch does, a notification
  /// tap that started the app included. Anything that wants to pop up over
  /// the home screen waits for it, so it cannot land under that tap's screen.
  bool launchSettled = false;

  /// The release notes the runner has not seen yet, newest first.
  List<ReleaseNote> get releaseNotesDue {
    final current = appVersion;
    return current == null ? const [] : ReleaseNotes.since(profile.releaseNotesSeen, current);
  }

  /// How speech stands for the interface language: the engine, its voices,
  /// and what is wrong. Null until the first check after launch.
  SpeechStatus? speechStatus;

  /// Checks speech for the interface language. With [again], first catches up
  /// with what the runner changed in other apps: Settings asks that on opening
  /// and on coming back to it.
  Future<void> checkSpeech({bool again = false}) async {
    final status = await narrator.checkSpeech(locale.languageCode, again: again);
    speechStatus = status;
    final before = profile.speechEngine;
    // No engine is not a change: the same one may be back at the next check.
    final changed = status.package != null && status.package != before;
    if (changed) {
      profile = profile.copyWith(
        speechEngine: status.package,
        // Another engine starts afresh, an earlier one included, so its notices
        // come up again. The first one recorded is not a change of engine.
        speechNoticesDismissed: before == null ? null : const [],
      );
    }
    notifyListeners();
    if (changed) await profiles.save(profile);
  }

  /// The speech status to raise at launch, for its problem or its engine's
  /// notice, or null: nothing to say, voice off, or already dismissed since the
  /// runner last changed engine.
  SpeechStatus? get speechNoticeDue {
    final status = speechStatus;
    final key = status?.noticeKey;
    if (!profile.voiceEnabled || key == null || profile.speechNoticesDismissed.contains(key)) return null;
    return status;
  }

  /// Records the runner's answer to the notice [speechNoticeDue] gave.
  Future<void> dismissSpeechNotice() async {
    final key = speechStatus?.noticeKey;
    if (key == null || profile.speechNoticesDismissed.contains(key)) return;
    profile = profile.copyWith(speechNoticesDismissed: [...profile.speechNoticesDismissed, key]);
    await profiles.save(profile);
    notifyListeners();
  }

  /// Records that the notes for this version have been shown.
  Future<void> markReleaseNotesSeen() async {
    final current = appVersion;
    if (current == null || profile.releaseNotesSeen == current) return;
    profile = profile.copyWith(releaseNotesSeen: current);
    await profiles.save(profile);
    notifyListeners();
  }

  /// The phone's languages, most preferred first.
  final List<Locale> Function() _systemLocales;

  /// The run in progress, kept on disk while it is going. See [interruptedRun].
  final ActiveRunStore activeRun;

  /// A run a previous launch never finished — the app died mid-run. Offered
  /// back on the home screen to keep or discard; null when there is none.
  ActiveRunSnapshot? interruptedRun;
  final RunRepository runs;
  final MissionRepository missions;
  final ThemeRepository themeRepository;
  final SongRepository songRepository;
  final MusicFolder _musicFolder;

  /// The music folder's name, or null when none is chosen, and what is in it.
  String? musicFolderName;
  List<FolderTrack> folderTracks = const [];

  /// Looks at the folder again, since the runner can change it at any time.
  Future<void> refreshMusicFolder() async {
    try {
      musicFolderName = await _musicFolder.current();
      folderTracks = await _musicFolder.list();
    } on Object catch (e) {
      debugPrint('Music folder: $e');
      folderTracks = const [];
    }
    notifyListeners();
  }

  /// Opens the system picker. Whether a folder is chosen now, which backing out
  /// leaves as it was.
  Future<bool> chooseMusicFolder() async {
    try {
      await _musicFolder.choose();
    } on Object catch (e) {
      debugPrint('Music folder: $e');
    }
    await refreshMusicFolder();
    return musicFolderName != null;
  }
  final Narrator narrator;

  /// Delivers the between-run messages. Defaults to doing nothing, so tests
  /// and any platform without scheduling behave without special-casing.
  final SignalScheduler _signals;

  /// What the handlers have sent; the timeline's only stored ingredient.
  final SignalLogRepository signalLog;

  late final BackupService backups = BackupService(
    profiles: profiles,
    runs: runs,
    signalLog: signalLog,
    themes: themeRepository,
    songs: songRepository,
    packs: missions,
  );

  /// Whether this phone can count steps, and the permission for it.
  final StepSetup _stepSetup;

  final BatteryOptimization _battery;

  /// Whether Android may stop the app to save battery, which a vendor battery
  /// manager did to a run in its foreground service. Read at load and again
  /// whenever Settings or a briefing might act on it, since the runner can
  /// change it in system settings at any time.
  bool batteryOptimized = false;

  /// Asked once, before a run, and never again unprompted: the briefing's
  /// question is a suggestion, and Settings keeps the way back to it.
  bool get shouldAskBatteryExemption => batteryOptimized && !profile.batteryAsked;

  Future<void> recheckBattery() async {
    final now = await _battery.optimized();
    if (now == batteryOptimized) return;
    batteryOptimized = now;
    notifyListeners();
  }

  /// Shows Android's dialog and remembers that it was asked.
  Future<void> requestBatteryExemption() async {
    batteryOptimized = !await _battery.requestExemption();
    if (!profile.batteryAsked) {
      await updateProfile(profile.copyWith(batteryAsked: true));
    } else {
      notifyListeners();
    }
  }

  /// Remembers that the runner said not now, so the briefing does not ask again.
  Future<void> declineBatteryExemption() => updateProfile(profile.copyWith(batteryAsked: true));

  /// The phone has a step counter, so Settings offers to use it.
  bool stepCounterAvailable = false;

  /// Turns step counting on or off. Turning it on asks for the permission it
  /// needs, and stays off when that is refused. Returns whether it is on.
  Future<bool> setCountSteps(bool on) async {
    if (on && !await _stepSetup.request()) return false;
    await updateProfile(profile.copyWith(countSteps: on));
    return on;
  }

  /// The runner's stride, learned from the run log, for a run to turn steps
  /// into distance when the GPS has none. Derived on demand, like the stats.
  Stride get stride => Stride.of(runLog, heightCm: profile.heightCm);

  /// The songs a run should play, in order. Empty when it plays no song. A chosen
  /// song that has gone falls back to the best match rather than to silence.
  List<String> musicQueue({Mission? mission, required RunGoal goal, required Activity activity, Random? random}) {
    final dice = random ?? Random();
    if (profile.folderMusicOn) {
      final uris = [for (final track in folderTracks) track.uri];
      return profile.folderRandom ? (uris..shuffle(dice)) : uris;
    }
    if (!profile.generatedMusicOn || songs.isEmpty) return const [];
    final recent = SongPicker.recentSongs(runLog);
    if (profile.music != Profile.shuffleMusic &&
        profile.music != Profile.bestMatchMusic &&
        songs.any((s) => s.id == profile.music)) {
      return [profile.music];
    }
    // Everything left out would mean no music, which nobody asked for.
    final kept = [
      for (final song in songs)
        if (!profile.songsLeftOut.contains(song.id)) song,
    ];
    final pool = kept.isEmpty ? songs : kept;
    if (profile.music == Profile.shuffleMusic) return SongPicker.shuffle(pool, recent: recent, random: dice);
    return SongPicker.bestMatch(
      pool,
      setting: RunSetting.of(mission: mission, goal: goal, activity: activity),
      recent: recent,
      random: dice,
    );
  }

  /// A song's name in the interface language, or null if there is no such song.
  String? songName(String? id) {
    for (final track in folderTracks) {
      if (track.uri == id) return track.title;
    }
    for (final song in songs) {
      if (song.id == id) return song.nameIn(locale.languageCode);
    }
    return null;
  }

  /// The runner's usual speed, for the music to compare a run with.
  double? usualSpeed(Activity activity) => MusicDirector.usualSpeedOf(runLog, activity);

  /// Where automatic backups go. Defaults to none, so they are off everywhere
  /// a test or platform does not say otherwise.
  final BackupFolder _backupFolder;

  Profile profile = const Profile();
  List<RunRecord> runLog = const [];
  /// The packs as loaded, in English with their translations attached.
  List<MissionPack> _sourcePacks = const [];

  /// The loaded packs, in the interface language wherever a translation has
  /// it (see `localizePack`). Rebuilt only when the packs or the language
  /// change, so the identity is stable between — the signal library relies on
  /// that.
  List<MissionPack> get packs {
    final language = locale.languageCode;
    if (!identical(_localizedFrom, _sourcePacks) || _localizedLanguage != language) {
      _localizedFrom = _sourcePacks;
      _localizedLanguage = language;
      _localized = [
        for (final pack in _sourcePacks) localizePack(pack, language, pack.translations[language] ?? const {}),
      ];
    }
    return _localized;
  }

  /// Who speaks in the loaded packs and how each sounds; the narrator holds
  /// the same, and the screens colour a line by it ([voiceOf]).
  VoiceCast voiceCast = VoiceCast.empty;

  /// How [line]'s speaker sounds and is drawn.
  VoiceProfile voiceOf(StoryLine line) => voiceCast.of(line).voice;

  void _usePacks(List<MissionPack> packs) {
    _sourcePacks = packs;
    voiceCast = VoiceCast.of(packs);
    narrator.setCast(voiceCast);
  }

  /// Gives every loaded pack a translation into [language], for the overflow
  /// test, which shows story text grown the way translations grow it.
  @visibleForTesting
  void debugTranslatePacks(String language, Map<String, String> Function(MissionPack pack) strings) {
    _sourcePacks = [for (final pack in _sourcePacks) pack.withTranslations(language, strings(pack))];
  }

  List<MissionPack>? _localizedFrom;
  String? _localizedLanguage;
  List<MissionPack> _localized = const [];

  /// Signals already sent, newest first, with their words looked up. Empty
  /// until [loadSignalArchive] — the whole history is only read when THE WIRE
  /// asks for it, so launching never pays for years of it — and kept current
  /// after that whenever the plan changes.
  List<SentSignal> signalHistory = const [];
  bool _archiveRequested = false;

  /// Whether [signalHistory] holds the whole archive yet.
  bool get signalArchiveReady => _archiveReady;
  bool _archiveReady = false;

  /// Reads the whole signal archive, once per launch. THE WIRE calls this when
  /// it opens; everything after is answered from memory.
  Future<void> loadSignalArchive() async {
    if (_archiveRequested) return;
    _archiveRequested = true;
    signalHistory = _library.resolveAll(await signalLog.sent(appNow()));
    _archiveReady = true;
    notifyListeners();
  }

  /// Whether a signal has been sent since THE WIRE was last opened — the dot
  /// on its icon. See [Profile.wireReadAt].
  bool hasUnreadSignals = false;

  /// When the next scheduled signal is due, so the shell can look again the
  /// moment it fires: Android shows it without running any Dart, so nothing
  /// else would tell an app sitting open on the dashboard. Null with nothing
  /// scheduled.
  DateTime? nextSignalAt;
  List<DateTime> _plannedTimes = const [];

  /// Rechecks [hasUnreadSignals] against the archive and moves [nextSignalAt]
  /// on. Cheap: it reads only what the launch re-plan already holds.
  Future<void> refreshUnreadSignals() async {
    final now = DateTime.now();
    final readAt = profile.wireReadAt;
    final unread = readAt != null && await signalLog.anySent(after: readAt, now: now);
    // THE WIRE was opened while the archive was being read: its answer wins.
    if (profile.wireReadAt != readAt) return;
    final next = _plannedTimes.where((t) => t.isAfter(now)).firstOrNull;
    if (unread == hasUnreadSignals && next == nextSignalAt) return;
    hasUnreadSignals = unread;
    nextSignalAt = next;
    notifyListeners();
  }

  /// Marks every signal read, as opening THE WIRE does. Returns the moment it
  /// was last opened, so THE WIRE can mark what is new for this one visit.
  ///
  /// The profile changes in memory at once; only the save is awaited.
  Future<DateTime?> markSignalsRead() async {
    final before = profile.wireReadAt;
    profile = profile.copyWith(wireReadAt: DateTime.now());
    hasUnreadSignals = false;
    notifyListeners();
    await profiles.save(profile);
    return before;
  }

  /// Where the archive's references find their words. Rebuilt only when the
  /// packs change, which is once per launch.
  SignalLibrary get _library {
    if (!identical(_libraryPacks, packs)) {
      _libraryPacks = packs;
      _libraryCache = SignalLibrary.fromPacks(packs);
    }
    return _libraryCache!;
  }

  List<MissionPack>? _libraryPacks;
  SignalLibrary? _libraryCache;

  /// Everything the run log adds up to, walks included — what the stats show.
  LifetimeStats lifetime = LifetimeStats.empty;

  /// The same without walks, which earn only their own achievements. Every
  /// achievement card, progress bar and unlock reads this one.
  LifetimeStats achievementStats = LifetimeStats.empty;
  StreakStatus streak = StreakStatus.empty;
  PeriodStats week = PeriodStats.empty;

  bool loading = true;

  Future<void> load() async {
    profile = await profiles.load();
    runLog = await runs.loadAll();
    _usePacks(await missions.loadPacks());
    themes = await themeRepository.loadThemes();
    songs = await songRepository.songs();
    await refreshMusicFolder();
    interruptedRun = await activeRun.load();
    // Finished and recorded, but the app died before the copy was cleared:
    // nothing was lost, and offering it back would record it twice.
    if (interruptedRun case final saved? when runLog.any((r) => r.id == saved.record.id)) {
      await activeRun.clearIf(saved.record.id);
      interruptedRun = null;
    }
    await _migrateAndDateAchievements();
    appVersion = await _appVersion();
    // A fresh installation has nothing to catch up on. One from before release
    // notes existed has runs, and is told what this version brings.
    if (profile.releaseNotesSeen == null && runLog.isEmpty && appVersion != null) {
      profile = profile.copyWith(releaseNotesSeen: appVersion);
      await profiles.save(profile);
    }
    autoBackupFolder = await _backupFolder.current();
    stepCounterAvailable = await _stepSetup.available();
    batteryOptimized = await _battery.optimized();
    // A setting can outlive its permission: taken back in Android's settings,
    // or carried to another phone in a backup. Off, then, rather than on and
    // silently counting nothing.
    if (profile.countSteps && !(stepCounterAvailable && await _stepSetup.granted())) {
      profile = profile.copyWith(countSteps: false);
      await profiles.save(profile);
    }
    _applyLocale();
    _recompute();
    loading = false;
    await narrator.init(profile);
    notifyListeners();
    await _rescheduleSignals();
    launchSettled = true;
    notifyListeners();
    // After the launch settles: on SherpaTTS it takes a second.
    await checkSpeech();
  }

  /// Brings stored data up to date, then dates any achievement the runner has
  /// earned but that has no date yet.
  ///
  /// The second half is what keeps a catalogue addition honest: without it the
  /// next completed run sweeps up everything history already satisfied and
  /// reveals it as if that one run had earned it. It costs a stats pass per
  /// run, so it only happens when something is actually undated — a launch
  /// with nothing to do pays one [StatsService.lifetime] call, which
  /// [_recompute] would make anyway.
  Future<void> _migrateAndDateAchievements() async {
    var next = Migrations.apply(profile, runLog) ?? profile;
    next = _startWireReadAt(next);

    if (runLog.isNotEmpty) {
      final stats = StatsService.forAchievements(runLog, next.streakTargets);
      if (AchievementEngine.newlyEarned(stats, next.unlockedAchievements.keys.toSet()).isNotEmpty) {
        final earlier = AchievementEngine.backfill(runLog, next.streakTargets, next.unlockedAchievements);
        next = next.copyWith(
          unlockedAchievements: {...next.unlockedAchievements, ...earlier},
        );
      }
    }

    if (identical(next, profile)) return;
    profile = next;
    await profiles.save(profile);
  }

  /// Starts [Profile.wireReadAt] at now if it has never been set: on the first
  /// launch of a build that has it, and after restoring a backup from one
  /// that did not. Everything archived until then counts as read — otherwise
  /// the whole history would light up as new.
  ///
  /// Not a numbered migration because a restore bypasses those: a backup
  /// from 0.5.0 already carries the latest data version, and no `wireReadAt`.
  static Profile _startWireReadAt(Profile p) =>
      p.wireReadAt == null ? p.copyWith(wireReadAt: DateTime.now()) : p;

  // -- colours --------------------------------------------------------------

  /// Every colour theme on offer, NEON first. See [ThemeRepository].
  List<ColourTheme> themes = const [ColourTheme.neon];

  /// The songs Settings offers.
  List<Song> songs = const [];

  /// The theme the runner picked, or NEON when it is not loaded.
  ColourTheme get theme => themes.firstWhere((t) => t.id == profile.theme, orElse: () => ColourTheme.neon);

  /// The theme the selected pack brings, if it brings one the phone can
  /// draw and the runner lets packs choose. A pack naming a theme id this
  /// phone does not have brings nothing.
  ColourTheme? get packTheme {
    if (loading || !profile.packColours) return null;
    final pack = activePack;
    if (pack == null) return null;
    if (pack.ownTheme != null) return pack.ownTheme;
    for (final t in themes) {
      if (t.id == pack.themeId) return t;
    }
    return null;
  }

  /// The colours the app is drawn in: the season's while one is in force,
  /// then the selected pack's, then the runner's theme. The year-round one
  /// while loading.
  CyPalette get palette => season?.palette ?? (loading ? CyPalette.standard : (packTheme ?? theme).palette);

  /// Imports a theme from the text of a picked file and puts it on at once —
  /// the runner picked the file to see it. Throws [ThemeFormatException].
  Future<ColourTheme> importTheme(String source) async {
    final imported = await themeRepository.importTheme(source);
    themes = await themeRepository.loadThemes();
    await updateProfile(profile.copyWith(theme: imported.id));
    return imported;
  }

  /// Saves a theme made in the editor and puts it on: over the theme it
  /// was made from when it changes one in place, otherwise as a new one
  /// under the first free `custom-N` id. It goes through the same door as an
  /// imported file, so the same rules hold and a backup carries it.
  Future<ColourTheme> saveThemeDraft(ThemeDraft draft) {
    final taken = {for (final t in themes) t.id};
    var id = draft.id;
    for (var n = 1; id == null; n++) {
      if (!taken.contains('custom-$n')) id = 'custom-$n';
    }
    return importTheme(draft.toTheme(id).toJson());
  }

  /// Removes an imported theme, going back to NEON if it was the one on.
  Future<void> removeTheme(String id) async {
    await themeRepository.removeTheme(id);
    themes = await themeRepository.loadThemes();
    if (profile.theme == id) {
      await updateProfile(profile.copyWith(theme: ColourTheme.neon.id));
    } else {
      notifyListeners();
    }
  }

  // -- songs ----------------------------------------------------------------

  /// Imports a song from the text of a picked file. Throws
  /// [SongFormatException] for anything this version cannot play. The song
  /// joins the library and is in, like any song added later; how the library
  /// plays is left as it was.
  Future<Song> importSong(String source) async {
    final song = await songRepository.importSong(source);
    songs = await songRepository.songs();
    notifyListeners();
    return song;
  }

  /// Removes an imported song. A library set to play it goes back to Best
  /// match, which is what a run would fall back to anyway.
  Future<void> removeSong(String id) async {
    await songRepository.removeSong(id);
    songs = await songRepository.songs();
    final leftOut = [for (final s in profile.songsLeftOut) if (s != id) s];
    if (profile.music == id || leftOut.length != profile.songsLeftOut.length) {
      await updateProfile(
        profile.copyWith(music: profile.music == id ? Profile.bestMatchMusic : profile.music, songsLeftOut: leftOut),
      );
    } else {
      notifyListeners();
    }
  }

  // -- season ---------------------------------------------------------------

  /// The season the app is dressed for: whatever [appNow] falls in, unless
  /// the runner has turned seasonal events off. Null while loading, so the
  /// boot screen is always the year-round one.
  Season? get season => loading || !profile.seasonalEvents ? null : Season.at(appNow());

  /// The loaded packs the runner can play now: every campaign, plus the event
  /// pack of the season in force, less the ones they shelved. [packs] keeps
  /// the rest, since an old run's story and the codex still look things up in
  /// them.
  List<MissionPack> get visiblePacks => [
    for (final pack in _inSeason)
      if (!profile.packsShelved.contains(pack.id)) pack,
  ];

  /// The packs the runner took off OPS that would otherwise be on it, for
  /// OPS to offer back. An event pack out of season is not among them.
  List<MissionPack> get shelvedPacks => [
    for (final pack in _inSeason)
      if (profile.packsShelved.contains(pack.id)) pack,
  ];

  Iterable<MissionPack> get _inSeason {
    final id = season?.id;
    return packs.where((pack) => pack.season == null || pack.season == id);
  }

  /// Whether [id] may be shelved: OPS keeps at least one pack, so it never
  /// points at nothing while packs exist.
  bool canShelve(String id) => visiblePacks.length > 1 && visiblePacks.any((p) => p.id == id);

  /// Takes a pack off OPS, or puts it back. A shelved pack that was selected
  /// hands the selection on through [activePack]'s fallback; progress is
  /// untouched either way. Re-plans, since a shelved pack sends no signals.
  Future<void> shelvePack(String id, {required bool shelved}) async {
    if (shelved && !canShelve(id)) return;
    final rest = [for (final s in profile.packsShelved) if (s != id) s];
    await updateProfile(profile.copyWith(packsShelved: shelved ? [...rest, id] : rest));
  }

  /// The event pack of the season in force, if one is loaded and the runner
  /// has not shelved it.
  MissionPack? get seasonalPack {
    final id = season?.id;
    if (id == null) return null;
    for (final pack in packs) {
      if (pack.season == id && !profile.packsShelved.contains(pack.id)) return pack;
    }
    return null;
  }

  // -- campaign -------------------------------------------------------------

  /// The pack the ops screen is showing. Falls back to the first loaded pack
  /// when nothing is selected or the selected one has been removed — or is an
  /// event pack out of season — so the screen never points at nothing while
  /// packs exist.
  MissionPack? get activePack {
    final packs = visiblePacks;
    if (packs.isEmpty) return null;
    for (final pack in packs) {
      if (pack.id == profile.activePackId) return pack;
    }
    return packs.first;
  }

  /// The active pack's missions with their locked/available/completed state.
  /// Each pack is its own chain: finishing one never gates another.
  List<MissionProgress> get chain => chainFor(activePack);

  List<MissionProgress> chainFor(MissionPack? pack) =>
      pack == null
      ? const []
      : resolveChain(
          pack.missions,
          profile.completedMissions,
          profile.missionAttempts,
          opensOn: (m) => _opensOn(pack, m),
        );

  /// The day [mission] of [pack] opens, while that is still ahead in its
  /// season's window; null when it is open. Out of season the pack is hidden
  /// and nothing waits, so a finale never sits locked behind a date that
  /// cannot come.
  DateTime? _opensOn(MissionPack pack, Mission mission) {
    final date = mission.opensOn;
    final season = Season.byId(pack.season);
    if (date == null || season == null) return null;
    final now = appNow();
    if (!season.contains(now)) return null;
    final opens = season.dayInWindow(now, date);
    return DateTime(now.year, now.month, now.day).isBefore(opens) ? opens : null;
  }

  /// The next mission in the active pack — playable, or waiting for its day —
  /// or null once the pack is cleared.
  MissionProgress? get currentMission {
    for (final m in chain) {
      if (m.state == MissionState.available || m.state == MissionState.waiting) return m;
    }
    return null;
  }

  int get missionsCompleted => chain.where((m) => m.state == MissionState.completed).length;
  int get missionsTotal => chain.length;

  /// Every loaded pack with how far the runner is through it.
  List<PackProgress> get packProgress => [
    for (final pack in visiblePacks)
      PackProgress(pack: pack, chain: chainFor(pack), selected: pack.id == activePack?.id),
  ];

  /// The next pack worth switching to once the active one is cleared: the
  /// first after it in load order that still has missions open, wrapping
  /// round, or null if everything is done.
  MissionPack? get nextOpenPack {
    final active = activePack;
    if (active == null) return null;
    final packs = visiblePacks;
    final start = packs.indexWhere((p) => p.id == active.id);
    for (var i = 1; i < packs.length; i++) {
      final pack = packs[(start + i) % packs.length];
      if (!PackProgress(pack: pack, chain: chainFor(pack), selected: false).isDone) return pack;
    }
    return null;
  }

  Future<void> selectPack(String id) async {
    if (!visiblePacks.any((p) => p.id == id) || profile.activePackId == id) return;
    profile = profile.copyWith(activePackId: id);
    await profiles.save(profile);
    notifyListeners();
  }

  /// Every codex entry the runner has actually unlocked, newest pack last.
  List<CodexEntry> get unlockedCodex {
    final out = <CodexEntry>[];
    for (final pack in packs) {
      for (final mission in pack.missions) {
        for (final entry in mission.codex) {
          if (profile.unlockedCodex.contains(entry.id)) out.add(entry);
        }
      }
    }
    return out;
  }

  /// Looks a mission up across every loaded pack — for reading an old run's
  /// story back, where the mission may since have moved or gone.
  Mission? missionById(String id) {
    for (final pack in packs) {
      for (final mission in pack.missions) {
        if (mission.id == id) return mission;
      }
    }
    return null;
  }

  /// Looks a codex entry up across every loaded pack.
  CodexEntry? codexEntry(String id) {
    for (final pack in packs) {
      for (final mission in pack.missions) {
        for (final entry in mission.codex) {
          if (entry.id == id) return entry;
        }
      }
    }
    return null;
  }

  int get codexTotal =>
      packs.fold(0, (s, p) => s + p.missions.fold(0, (t, m) => t + m.codex.length));

  /// The goal to preselect on the brief screen: whatever the runner chose last
  /// time for this mission, otherwise the author's suggestion.
  RunGoal goalFor(Mission mission) {
    final stored = profile.lastGoalByMission[mission.id];
    if (stored == null) return mission.suggestedGoal;
    try {
      return RunGoal.fromJson(stored);
    } on Object {
      return mission.suggestedGoal;
    }
  }

  // -- mutations ------------------------------------------------------------

  Future<void> updateProfile(Profile next) async {
    final language = locale.languageCode;
    profile = next;
    await profiles.save(next);
    await narrator.applyProfile(next);
    _applyLocale();
    _recompute();
    notifyListeners();
    await _rescheduleSignals();
    if (locale.languageCode != language) await checkSpeech();
  }

  /// The interface language: the runner's choice, else the phone's.
  Locale get locale => resolveLocale(profile.languageCode, _systemLocales());

  /// Puts [locale] behind `l10n` before anything derived is computed or any
  /// notification is planned — their text is fixed in whatever language
  /// `l10n` speaks at that moment, and the widget tree only catches up on its
  /// next build.
  void _applyLocale() => useLocale(locale);

  /// The phone's language changed. Only matters to a runner following it,
  /// and then the planned notifications have to be rewritten in it.
  Future<void> systemLocalesChanged() async {
    if (profile.languageCode != null) return;
    _applyLocale();
    _recompute();
    notifyListeners();
    await _rescheduleSignals();
    await checkSpeech();
  }

  /// Re-plans the messages the handlers will send.
  ///
  /// The text of a notification is fixed when it is scheduled — no Dart runs
  /// when it fires — so the plan is rebuilt whenever anything it depends on
  /// moves: the settings, the campaign position, or the fact that the runner
  /// has now been out today.
  Future<void> _rescheduleSignals() async {
    final now = DateTime.now();
    final settings = profile.signals;
    final List<PlannedSignal> plan;
    if (!settings.anyEnabled) {
      plan = const [];
      await _signals.cancelAll();
    } else {
      plan = SignalPlanner.plan(
        now: now,
        settings: settings,
        runLog: runLog,
        pack: activePack,
        // A mission waiting for its day does not talk yet: its lines are
        // written for the night it opens.
        nextMission: currentMission?.state == MissionState.available ? currentMission?.mission : null,
        streak: streak,
        // The season's handlers talk over whatever campaign is running.
        seasonal: seasonalPack == activePack ? null : seasonalPack?.signals,
      );
      await _signals.schedule(plan);
    }

    // Recorded in the same breath as it is scheduled, so the log's idea of
    // what is pending can never drift from what Android actually holds.
    await signalLog.record([
      for (final p in plan) SignalLogEntry(at: p.at, kind: p.kind, from: p.from, ref: p.ref, figures: p.figures),
    ], now);
    if (_archiveReady) {
      signalHistory = _library.resolveAll(await signalLog.sent(now));
      notifyListeners();
    }
    _plannedTimes = [for (final p in plan) p.at]..sort();
    await refreshUnreadSignals();
  }

  Future<void> rememberGoal(Mission mission, RunGoal goal) async {
    await updateProfile(
      profile.copyWith(
        lastGoalByMission: {...profile.lastGoalByMission, mission.id: goal.toJson()},
      ),
    );
  }

  /// Files a finished run: stores it, advances the campaign, banks any codex
  /// entries heard along the way, and awards whatever that made true.
  /// Keeps a run the app died in the middle of, exactly as finishing it would
  /// have — streaks, achievements and intel included. Its end is when it was
  /// last saved, which is as far as anyone can know it went.
  Future<RunOutcomeReport?> keepInterruptedRun() async {
    final saved = interruptedRun;
    if (saved == null) return null;
    final id = saved.record.missionId;
    final report = await completeRun(
      saved.record,
      mission: id == null ? null : missionById(id),
      codexHeard: saved.codexHeard,
    );
    await discardInterruptedRun();
    return report;
  }

  /// How long after its last save an interrupted run can still be picked up.
  /// Past this the runner has long since stopped, and carrying the clock on
  /// from a cold start would be a different run wearing this one's name.
  static const Duration resumeWithin = Duration(minutes: 30);

  /// Whether [saved] can still be resumed: recent enough, and its mission
  /// (if any) still there to run.
  bool canResume(ActiveRunSnapshot saved) {
    if (appNow().difference(saved.record.endedAt) > resumeWithin) return false;
    final id = saved.record.missionId;
    return id == null || missionById(id) != null;
  }

  /// Hands the interrupted run over to be resumed, and takes it off offer.
  /// The file stays: it is the run's only copy until the resumed run saves
  /// over it under the same id, so dying again before that loses nothing.
  ActiveRunSnapshot? takeInterruptedRun() {
    final saved = interruptedRun;
    interruptedRun = null;
    notifyListeners();
    return saved;
  }

  Future<void> discardInterruptedRun() async {
    final saved = interruptedRun;
    if (saved == null) return;
    interruptedRun = null;
    await activeRun.clearIf(saved.record.id);
    notifyListeners();
  }

  Future<RunOutcomeReport> completeRun(
    RunRecord record, {
    Mission? mission,
    List<String> codexHeard = const [],
  }) async {
    if (record.countsForStats) {
      await runs.save(record);
      runLog = await runs.loadAll();
    }

    var next = profile;

    if (mission != null) {
      next = next.copyWith(
        missionAttempts: {...next.missionAttempts, mission.id: (next.missionAttempts[mission.id] ?? 0) + 1},
      );
      if (record.isSuccess) {
        next = next.copyWith(completedMissions: {...next.completedMissions, mission.id});
      }
    }
    // Intel is banked only by a successful operation. Only what was not
    // already known counts either way — a replayed mission hears the same
    // lines again.
    final fresh = [
      for (final id in codexHeard)
        if (!next.unlockedCodex.contains(id)) id,
    ];
    final recovered = record.isSuccess ? fresh : const <String>[];
    final lost = record.isSuccess ? const <String>[] : fresh;
    if (recovered.isNotEmpty) {
      next = next.copyWith(unlockedCodex: {...next.unlockedCodex, ...recovered});
    }

    // Achievements are evaluated against the stats the new run produces, using
    // the streak goal the runner has set right now.
    final stats = StatsService.forAchievements(runLog, next.streakTargets);
    final earned = AchievementEngine.newlyEarned(stats, next.unlockedAchievements.keys.toSet());
    if (earned.isNotEmpty) {
      final now = DateTime.now();
      next = next.copyWith(
        unlockedAchievements: {...next.unlockedAchievements, for (final a in earned) a.id: now},
      );
    }

    profile = next;
    await profiles.save(next);
    _recompute();
    notifyListeners();
    // Today's reminder is moot now, and the next mission may have changed.
    await _rescheduleSignals();
    // Not awaited: collecting every trace takes a moment, and the runner is
    // waiting for the summary, not for the copy.
    if (record.countsForStats) unawaited(autoBackup());

    // The mission that just became playable, if the campaign moved on.
    String? unlocked;
    if (mission != null && record.isSuccess) {
      final upcoming = currentMission;
      if (upcoming != null && upcoming.state == MissionState.available && upcoming.mission.order > mission.order) {
        unlocked = upcoming.mission.codename;
      }
    }

    return RunOutcomeReport(
      record: record,
      newAchievements: earned,
      codexRecovered: [for (final id in recovered) ?codexEntry(id)],
      codexLost: [for (final id in lost) ?codexEntry(id)],
      missionUnlocked: unlocked,
    );
  }

  Future<void> deleteRun(String id) async {
    await runs.delete(id);
    runLog = await runs.loadAll();
    _recompute();
    notifyListeners();
  }

  /// Wipes progress but keeps settings — used by the reset action in Settings.
  Future<void> resetProgress() async {
    await runs.deleteAll();
    runLog = const [];
    profile = profile.copyWith(
      completedMissions: const {},
      unlockedAchievements: const {},
      unlockedCodex: const {},
      missionAttempts: const {},
    );
    await profiles.save(profile);
    _recompute();
    notifyListeners();
  }

  // -- backup ---------------------------------------------------------------

  /// The whole device state as a JSON document, ready to be written out.
  Future<String> exportBackup() => backups.exportToJson();

  /// Records that a backup was handed to the system.
  ///
  /// Called whether or not the runner went on to save the file, because the app
  /// cannot tell — see `Profile.lastExportAt`.
  Future<void> noteBackupExported() =>
      updateProfile(profile.copyWith(lastExportAt: DateTime.now()));

  /// The folder automatic backups are written to, by name; null when they are
  /// off, which they are until the runner chooses one.
  String? autoBackupFolder;

  /// Why the last automatic backup failed, until one succeeds. Not stored: the
  /// next run tries again, and the backup nudge comes back on its own while
  /// they keep failing, since only a written backup counts as an export.
  String? autoBackupError;

  /// How many automatic backups are kept; older ones are deleted.
  static const autoBackupsKept = 3;

  Future<void>? _autoBackupInFlight;

  /// Asks the runner for a folder and, if they pick one, writes the first
  /// backup to it at once — so a folder that cannot be written is found out
  /// now, not after the next run. Returns whether automatic backups are on.
  Future<bool> chooseAutoBackupFolder() async {
    final chosen = await _backupFolder.choose();
    if (chosen == null) return autoBackupFolder != null;
    autoBackupFolder = chosen;
    autoBackupError = null;
    notifyListeners();
    await autoBackup();
    return true;
  }

  /// Turns automatic backups off. The files already written stay where they
  /// are; they are the runner's.
  Future<void> stopAutoBackup() async {
    await _backupFolder.forget();
    autoBackupFolder = null;
    autoBackupError = null;
    notifyListeners();
  }

  /// Writes a backup to the chosen folder, if there is one. Never throws: a
  /// failure is kept in [autoBackupError] for Settings to show. A call while
  /// one is being written waits for it instead of writing twice at once.
  Future<void> autoBackup() async {
    if (autoBackupFolder == null) return;
    final running = _autoBackupInFlight;
    if (running != null) return running;
    final write = _writeAutoBackup();
    _autoBackupInFlight = write;
    try {
      await write;
    } finally {
      _autoBackupInFlight = null;
    }
  }

  Future<void> _writeAutoBackup() async {
    try {
      await _backupFolder.write(
        BackupService.autoFileName(DateTime.now()),
        await exportBackup(),
        prefix: BackupService.autoPrefix,
        keep: autoBackupsKept,
      );
      autoBackupError = null;
      // An automatic backup is a kept one, which is more than a manual export
      // can say — so it quiets the nudge the same way.
      profile = profile.copyWith(lastExportAt: DateTime.now());
      await profiles.save(profile);
    } on Object catch (e) {
      autoBackupError = '$e';
    }
    notifyListeners();
  }

  /// Puts the backup nudge away until another ten runs or four weeks.
  Future<void> snoozeBackupNudge() =>
      updateProfile(profile.copyWith(backupNudgeSnoozedAt: DateTime.now()));

  /// Signals the runner tapped in the notification shade, for the app to show
  /// in full — the shade truncates, and a dismissed notification is gone.
  Stream<Signal> get signalTaps => _signals.taps;

  /// Whether to ask the runner to export, and how much is at stake.
  BackupNudge? get backupNudge =>
      BackupNudge.of(profile: profile, runLog: runLog, now: appNow());

  /// Restores [archive] and rebuilds everything derived from it.
  ///
  /// The profile is re-applied to the narrator because a replace can bring in
  /// different speech and interrupt settings.
  Future<ImportReport> importBackup(BackupArchive archive, ImportMode mode) async {
    final report = await backups.import(archive, mode);
    profile = await profiles.load();
    if (profile.wireReadAt == null) {
      profile = _startWireReadAt(profile);
      await profiles.save(profile);
    }
    runLog = await runs.loadAll();
    themes = await themeRepository.loadThemes();
    songs = await songRepository.songs();
    missions.invalidate();
    _usePacks(await missions.loadPacks());
    await narrator.applyProfile(profile);
    _recompute();
    notifyListeners();
    // A restore brings different settings and a different history; the plan
    // and the timeline both follow from those.
    await _rescheduleSignals();
    return report;
  }

  Future<void> reloadMissionPacks() async {
    missions.invalidate();
    _usePacks(await missions.loadPacks());
    notifyListeners();
  }

  /// Imports a pack from the text of a picked file. Throws
  /// [PackImportException] for anything that is not a playable pack.
  ///
  /// Re-plans the signals afterwards: a pack brings handler copy of its own,
  /// and one that replaces the active pack changes what the handlers say.
  /// Importing a shelved pack puts it back on OPS: bringing it in again
  /// says the runner wants to play it.
  Future<MissionPack> importMissionPack(String source) async {
    final pack = await missions.importPack(source);
    await reloadMissionPacks();
    if (profile.packsShelved.contains(pack.id)) {
      await shelvePack(pack.id, shelved: false);
    } else {
      await _rescheduleSignals();
    }
    return pack;
  }

  /// Removes an imported pack. Progress through it is kept, so importing it
  /// again later picks up where the runner left off.
  Future<void> removeMissionPack(String id) async {
    await missions.removePack(id);
    await reloadMissionPacks();
    await _rescheduleSignals();
  }

  List<AchievementView> get achievementWall =>
      AchievementEngine.wall(achievementStats, profile.unlockedAchievements);

  void _recompute() {
    lifetime = StatsService.lifetime(runLog, profile.streakTargets);
    achievementStats = StatsService.forAchievements(runLog, profile.streakTargets);
    streak = StatsService.streak(runLog, profile.streakTargets);
    week = StatsService.lastDays(runLog, 7, label: l10n.lastDays(7));
  }
}
