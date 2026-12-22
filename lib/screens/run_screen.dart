import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../audio/song.dart' show MusicLevel;
import '../models/goal.dart';
import '../models/mission.dart';
import '../data/active_run_store.dart';
import '../models/profile.dart';
import '../models/run_record.dart' show Activity;
import '../services/location_service.dart';
import '../services/mission_notice.dart';
import '../services/music_player.dart' show SongProgress;
import '../services/notification_permission.dart';
import '../services/run_engine.dart';
import '../state/app_state.dart';
import '../theme/cyber_palette.dart';
import '../widgets/speaker_colour.dart';
import '../theme/cyber_theme.dart';
import '../util/format.dart';
import '../widgets/scrolling_text.dart';
import '../widgets/backdrop.dart';
import '../widgets/glitch_text.dart';
import '../widgets/panels.dart';
import '../widgets/progress.dart';
import 'run_summary_screen.dart';
import '../l10n/l10n.dart';

/// The live run. Everything on this screen is legible at arm's length while
/// moving, which drives the type sizes and the very small number of controls.
class RunScreen extends StatefulWidget {
  const RunScreen({super.key, required this.mission, required this.goal, this.activity = Activity.run, this.resumeFrom});

  /// A run the process died in, to carry on from where it was last saved.
  /// [mission], [goal] and [activity] are its own.
  factory RunScreen.resume(ActiveRunSnapshot saved, {Key? key, required Mission? mission}) => RunScreen(
    key: key,
    mission: mission,
    goal: saved.record.goal,
    activity: saved.record.activity,
    resumeFrom: saved,
  );

  final Mission? mission;
  final RunGoal goal;
  final Activity activity;
  final ActiveRunSnapshot? resumeFrom;

  @override
  State<RunScreen> createState() => _RunScreenState();
}

class _RunScreenState extends State<RunScreen> {
  StreamSubscription<RunEvent>? _events;
  String? _banner;
  Timer? _bannerTimer;
  LocationReadiness? _locationTrouble;
  bool _finishing = false;
  MissionNotice? _notice;
  String? _noticeText;
  // Held rather than read from the context: the listener has to be removed in
  // dispose, where looking the engine up again is not safe.
  RunEngine? _engine;
  AppState? _app;

  /// Elapsed seconds at the last save of the run in progress, and whether
  /// one is being written right now.
  double _savedAt = -1;
  bool _saving = false;
  bool _savedGoal = false;

  static const _saveEvery = 15.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
  }

  Future<void> _begin() async {
    final engine = context.read<RunEngine>();
    final app = context.read<AppState>();
    _engine = engine;
    _app = app;

    if (app.profile.keepScreenOn) {
      unawaited(WakelockPlus.enable());
    }

    // First, before anything that can block. engine.start() waits on the GPS
    // readiness check and on loading the ambient bed, which is seconds the
    // runner spends looking at a mission with no notification behind it.
    // Claiming `location` has to wait for the readiness answer, so this opens
    // as a plain timer and is promoted below the moment that is known.
    _notice = MissionNotice.platform();
    _noticeText = _describeGoal(app);
    unawaited(_notice!.start(_noticeText!, tracking: false));

    // The service above starts either way; without this grant Android just
    // suppresses its notification. Asking here, awaited, keeps the two dialogs
    // sequential — Android drops a permission request made while another is
    // still on screen — and the first tick reposts the notice a second later,
    // so a grant given now shows up without waiting for the next run.
    await NotificationPermission.platform().request();
    if (!mounted) return;

    // Read now and not earlier, since the runner may have changed the folder.
    if (app.profile.folderMusicOn) {
      await app.refreshMusicFolder();
      if (!mounted) return;
    }

    _events = engine.events.listen(_onEvent);
    final readiness = await engine.start(
      mission: widget.mission,
      goal: widget.goal,
      profile: app.profile,
      activity: widget.activity,
      stride: app.stride,
      usualSpeed: app.usualSpeed(widget.activity),
      musicQueue: app.musicQueue(mission: widget.mission, goal: widget.goal, activity: widget.activity),
      resumeFrom: widget.resumeFrom?.record,
      codexHeard: widget.resumeFrom?.codexHeard ?? const [],
    );
    // Disposed mid-start: dispose has already stopped the service, so there is
    // nothing left to promote or listen to.
    if (!mounted) return;

    // Now the readiness is known, claim the type that matches it. `location` is
    // what keeps fixes arriving once the screen goes off; the plain timer the
    // service opened with would have Android throttle them.
    if (readiness == LocationReadiness.ready) {
      unawaited(_notice!.start(_noticeText!, tracking: true));
    } else {
      setState(() => _locationTrouble = readiness);
    }
    engine.addListener(_pushNotice);
    engine.addListener(_saveProgress);
    _notice!.onAction(_onNoticeAction);
  }

  /// The notification's buttons. They do exactly what the run screen's own
  /// controls do: Stop goes through [_end], so short of the goal it asks first
  /// — which is why the Stop button opens the app.
  void _onNoticeAction(NoticeAction action) {
    final engine = _engine;
    if (engine == null || _finishing) return;
    switch (action) {
      case NoticeAction.pause:
        engine.pause();
      case NoticeAction.resume:
        engine.resume();
      case NoticeAction.stop:
        unawaited(_end(confirmed: engine.goalReached));
    }
  }

  /// Keeps the run on disk while it goes, so the process dying — which no
  /// longer happens on a swipe, but still can — costs at most the last few
  /// seconds rather than the whole run. Driven by the engine, not a timer of
  /// its own, so it carries on while the app runs with no screen attached.
  void _saveProgress() {
    final engine = _engine;
    final app = _app;
    if (engine == null || app == null || _finishing || _saving) return;
    if (engine.phase != RunPhase.running && engine.phase != RunPhase.autoPaused && engine.phase != RunPhase.paused) {
      return;
    }
    final goalJustMet = engine.goalReached && !_savedGoal;
    if (!goalJustMet && engine.elapsedSeconds - _savedAt < _saveEvery) return;

    _saving = true;
    _savedAt = engine.elapsedSeconds;
    _savedGoal = engine.goalReached;
    final snapshot = ActiveRunSnapshot(record: engine.snapshot(), codexHeard: List.of(engine.codexUnlocked));
    unawaited(
      app.activeRun.save(snapshot).catchError((Object e) => debugPrint('Saving the run in progress failed: $e')).whenComplete(
        () => _saving = false,
      ),
    );
  }

  /// The notice's opening line, from the goal alone — the engine has not
  /// started yet and its counters still belong to the last run.
  String _describeGoal(AppState app) => l10n.noticeLeft(
    widget.goal.isTime
        ? Fmt.clock(widget.goal.value)
        : Fmt.distanceWithUnit(widget.goal.value, app.profile.units),
  );

  /// What the notification says: how much of the target is left, in whichever
  /// unit the runner chose it in.
  String _describeProgress(RunEngine engine, AppState app) {
    if (engine.phase == RunPhase.paused) return l10n.noticePaused(_describeLeft(engine, app));
    if (engine.phase == RunPhase.autoPaused) return l10n.noticeAutoPaused(_describeLeft(engine, app));
    if (engine.goalReached) return l10n.noticeTargetReached;
    return _describeLeft(engine, app);
  }

  String _describeLeft(RunEngine engine, AppState app) {
    final left = engine.remaining;
    return l10n.noticeLeft(
      widget.goal.isTime ? Fmt.clock(left) : Fmt.distanceWithUnit(left, app.profile.units),
    );
  }

  /// Called on every engine tick. The notification is only rewritten when the
  /// text actually changes, so a second that rounds to the same string costs
  /// nothing.
  void _pushNotice() {
    final notice = _notice;
    final engine = _engine;
    final app = _app;
    if (notice == null || engine == null || app == null) return;
    final text = _describeProgress(engine, app);
    if (text == _noticeText) return;
    _noticeText = text;
    // As on screen: an auto-pause offers Resume too.
    final paused = engine.phase == RunPhase.paused || engine.phase == RunPhase.autoPaused;
    unawaited(notice.update(text, paused: paused, goalReached: engine.goalReached));
  }

  void _onEvent(RunEvent event) {
    if (!mounted) return;
    switch (event) {
      case BeatEvent(:final beat):
        if (beat.headline != null) _flash(beat.headline!);
      case ChaseStarted(:final chase):
        _flash(L.of(context).storyPursuit(chase.spec.pursuer));
      case ChaseEnded(:final escaped, :final pursuer):
        _flash(escaped ? L.of(context).storyEvaded(pursuer) : L.of(context).storyCaught(pursuer));
      case GoalReached():
        _flash(L.of(context).storyTargetReached);
      case SplitReached(:final count, :final splitSeconds, :final metric):
        // The voice carries the detail; the flash is for a glance down.
        _flash('${metric ? L.of(context).splitKm(count) : L.of(context).splitMile(count)} · ${Fmt.clock(splitSeconds)}');
      case CodexUnlocked(:final entryId):
        // The voice carries this one; the flash is for whoever glances down.
        final title = widget.mission?.codex.where((e) => e.id == entryId).firstOrNull?.title;
        _flash(title == null ? L.of(context).intelIntercepted : L.of(context).storyIntel(title.toUpperCase()));
      case LocationTrouble(:final readiness):
        setState(() => _locationTrouble = readiness);
      case LocationRestored():
        setState(() => _locationTrouble = null);
    }
  }

  void _flash(String text) {
    _bannerTimer?.cancel();
    setState(() => _banner = text);
    _bannerTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _banner = null);
    });
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    _events?.cancel();
    _engine?.removeListener(_pushNotice);
    _engine?.removeListener(_saveProgress);
    _notice?.onAction(null);
    // Covers every way off this screen: finishing, abandoning, or backing out.
    unawaited(_notice?.stop() ?? Future<void>.value());
    unawaited(WakelockPlus.disable());
    super.dispose();
  }

  Future<void> _end({required bool confirmed}) async {
    if (_finishing) return;
    final engine = context.read<RunEngine>();

    if (!confirmed && !engine.goalReached) {
      final abandon = await showDialog<bool>(
        context: context,
        builder: (context) => _AbortDialog(mission: widget.mission, tooShort: engine.tooShortToLog),
      );
      if (abandon != true || !mounted) return;
    }

    _finishing = true;
    final app = context.read<AppState>();
    final codex = List<String>.from(engine.codexUnlocked);
    final record = await engine.finish();
    final report = await app.completeRun(record, mission: widget.mission, codexHeard: codex);
    // Recorded for good now; the copy kept against a crash has done its job.
    // A save still in flight could land after this and leave it behind, so
    // wait it out first.
    while (_saving) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await app.activeRun.clearIf(record.id);

    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => RunSummaryScreen(report: report, mission: widget.mission),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<RunEngine>();
    final units = context.select<AppState, UnitSystem>((s) => s.profile.units);
    final chase = engine.activeChase;
    final accent = chase != null ? Cy.magenta : (engine.goalReached ? Cy.green : Cy.cyan);

    return PopScope(
      // Backing out of a live run by accident would lose it. The only ways out
      // are the explicit controls at the bottom of the screen.
      canPop: false,
      child: Scaffold(
        body: GridBackdrop(
          accent: accent,
          intensity: 0.55,
          child: SafeArea(
            child: Column(
              children: [
                _RunHeader(
                  engine: engine,
                  mission: widget.mission,
                  activity: widget.activity,
                  song: context.read<AppState>().songName(engine.currentSong),
                ),
                if (_locationTrouble != null)
                  _LocationWarning(readiness: _locationTrouble!, countingSteps: engine.steps != null)
                else if (engine.gpsQuiet)
                  _LocationBox(
                    message: engine.steps != null ? L.of(context).gpsQuietSteps : L.of(context).gpsQuiet,
                    color: Cy.inkDim,
                  ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
                    child: Column(
                      children: [
                        if (_banner != null) ...[
                          _Banner(text: _banner!, accent: accent),
                          const SizedBox(height: 14),
                        ],
                        _PrimaryReadout(engine: engine, units: units, accent: accent),
                        const SizedBox(height: 18),
                        if (chase != null) ...[
                          ChaseBar(
                            pursuer: chase.spec.pursuer,
                            progress: chase.progress,
                            secondsLeft:
                                (chase.spec.duration.inSeconds -
                                        (engine.elapsedSeconds - chase.startedAtElapsed))
                                    .clamp(0, 999)
                                    .round(),
                            winning: chase.isWinning,
                          ),
                          const SizedBox(height: 16),
                        ],
                        _Telemetry(engine: engine, units: units),
                        const SizedBox(height: 16),
                        _TransmissionPanel(engine: engine),
                      ],
                    ),
                  ),
                ),
                _Controls(engine: engine, onEnd: _end),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A hairline under the song's name: how far through it is, in the colour of the
/// level being heard. Dimmer when the song eases off, the theme's second accent
/// when it lifts, and changing as the sound does.
class _SongProgress extends StatelessWidget {
  const _SongProgress({required this.progress});

  final SongProgress? progress;

  static Color colourOf(MusicLevel? level) => switch (level) {
    MusicLevel.low => Cy.cyanDim,
    MusicLevel.high => Cy.magenta.withValues(alpha: 0.85),
    MusicLevel.normal || null => Cy.cyan.withValues(alpha: 0.7),
  };

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 2,
    child: DecoratedBox(
      decoration: BoxDecoration(color: Cy.inkDim.withValues(alpha: 0.18)),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: (progress?.share ?? 0).clamp(0.0, 1.0),
        child: AnimatedContainer(
          key: const ValueKey('songProgressFill'),
          duration: const Duration(milliseconds: 600),
          color: colourOf(progress?.level),
        ),
      ),
    ),
  );
}

/// An arrow after the song's name while it has eased off or lifted, so the
/// change can be read at a glance and not only by the line's colour. Nothing at
/// the song's own level, or for a recording, which has no levels.
class _LevelArrow extends StatelessWidget {
  const _LevelArrow({required this.level});

  final MusicLevel? level;

  @override
  Widget build(BuildContext context) {
    final (icon, colour, why) = switch (level) {
      MusicLevel.low => (Icons.keyboard_double_arrow_down, Cy.cyan, L.of(context).musicEasingOff),
      MusicLevel.high => (Icons.keyboard_double_arrow_up, Cy.magenta, L.of(context).musicLifted),
      MusicLevel.normal || null => (null, null, null),
    };
    if (icon == null) return const SizedBox.shrink();
    return Tooltip(
      message: why,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 4),
      child: Icon(icon, size: 14, color: colour, semanticLabel: why),
    );
  }
}

/// The note beside the song's name, or a warning in its place once the phone
/// has fallen behind and the song is held back for the rest of the run.
class _SongMark extends StatelessWidget {
  const _SongMark({required this.limited});

  final bool limited;

  @override
  Widget build(BuildContext context) {
    if (!limited) return Icon(Icons.music_note, size: 12, color: Cy.inkDim);
    final why = L.of(context).musicHeldBack;
    return Tooltip(
      message: why,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 6),
      child: Icon(Icons.warning_amber_rounded, size: 12, color: Cy.amber, semanticLabel: why),
    );
  }
}

class _RunHeader extends StatelessWidget {
  const _RunHeader({required this.engine, required this.mission, required this.activity, this.song});

  final RunEngine engine;
  final Mission? mission;
  final Activity activity;

  /// The name of the song being heard, if any.
  final String? song;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (engine.phase) {
      RunPhase.running => (L.of(context).phaseTracking, Cy.green),
      RunPhase.paused => (L.of(context).phasePaused, Cy.amber),
      RunPhase.autoPaused => (L.of(context).phaseAutoPaused, Cy.amber),
      RunPhase.finished => (L.of(context).phaseClosed, Cy.ghost),
      RunPhase.idle => (L.of(context).phaseStandby, Cy.ghost),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mission == null ? L.of(context).freeRun : L.of(context).opNumber(mission!.order.toString().padLeft(2, '0')),
                  style: CyType.label(size: 9),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    // As in the run log: a walk is marked beside its name.
                    if (activity == Activity.walk) ...[
                      Icon(Icons.directions_walk, size: 15, color: Cy.cyan, semanticLabel: L.of(context).tagWalk),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        mission?.codename ?? L.of(context).unlogged,
                        overflow: TextOverflow.ellipsis,
                        style: CyType.display(size: 14, color: Cy.ink),
                      ),
                    ),
                  ],
                ),
                if (song != null) ...[
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      ValueListenableBuilder<SongProgress?>(
                        valueListenable: engine.songProgress,
                        builder: (context, progress, _) => _SongMark(limited: progress?.limited ?? false),
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ScrollingText(song!, style: CyType.body(size: 12, color: Cy.inkDim)),
                            const SizedBox(height: 2),
                            ValueListenableBuilder<SongProgress?>(
                              valueListenable: engine.songProgress,
                              builder: (context, progress, _) => _SongProgress(progress: progress),
                            ),
                          ],
                        ),
                      ),
                      // Always there, so the name does not shift when an arrow comes.
                      SizedBox(
                        width: 18,
                        child: ValueListenableBuilder<SongProgress?>(
                          valueListenable: engine.songProgress,
                          builder: (context, progress, _) => Align(
                            alignment: Alignment.centerRight,
                            child: _LevelArrow(level: progress?.level),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: glow(color, blur: 8, opacity: 0.8),
            ),
          ),
          const SizedBox(width: 7),
          Text(label, style: CyType.label(size: 10, color: color)),
        ],
      ),
    );
  }
}

class _LocationWarning extends StatelessWidget {
  const _LocationWarning({required this.readiness, required this.countingSteps});

  final LocationReadiness readiness;
  final bool countingSteps;

  @override
  Widget build(BuildContext context) {
    // Counting steps, the run still has a distance, just an estimated one —
    // which is what the runner needs to hear instead of "none".
    final message = countingSteps ? L.of(context).locationFromSteps : switch (readiness) {
      LocationReadiness.serviceDisabled => L.of(context).locationServiceOff,
      LocationReadiness.denied => L.of(context).locationDenied,
      LocationReadiness.deniedForever => L.of(context).locationDeniedForever,
      // Usually battery-saver location mode, which leaves network location on.
      // Naming the setting is the difference between a runner fixing it and a
      // runner assuming the app is broken.
      LocationReadiness.gpsDisabled => L.of(context).locationGpsOff,
      LocationReadiness.ready => '',
    };
    return _LocationBox(
      message: countingSteps ? message : '$message ${L.of(context).locationTimeStillWorks}',
      color: Cy.amber,
    );
  }
}

/// The strip under the header that says how location is doing: amber when
/// something is switched off ([_LocationWarning]), the dim text colour when
/// it is only quiet — no signal indoors is not something to fix, and a box
/// shaped like a warning would say otherwise.
class _LocationBox extends StatelessWidget {
  const _LocationBox({required this.message, required this.color});

  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), border: Border.all(color: color)),
      child: Row(
        children: [
          Icon(Icons.satellite_alt_outlined, size: 15, color: color),
          const SizedBox(width: 9),
          Expanded(child: Text(message, style: CyType.body(size: 13, color: color))),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.accent});

  final String text;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        border: Border(left: BorderSide(color: accent, width: 3)),
      ),
      child: GlitchText(
        text,
        alwaysOn: true,
        style: CyType.display(size: 13, color: accent, letterSpacing: 2.4),
      ),
    );
  }
}

/// The ring. Shows whichever quantity the goal is measured in, big, with the
/// other one underneath.
class _PrimaryReadout extends StatelessWidget {
  const _PrimaryReadout({required this.engine, required this.units, required this.accent});

  final RunEngine engine;
  final UnitSystem units;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final isTime = engine.goal.isTime;
    final primary = isTime
        ? Fmt.clock(engine.elapsedSeconds)
        : Fmt.distance(engine.distanceMeters, units, estimated: engine.distanceEstimated);
    final primaryUnit = isTime ? '' : Fmt.distanceUnit(units);
    final secondary = isTime
        ? Fmt.distanceWithUnit(engine.distanceMeters, units, estimated: engine.distanceEstimated)
        : Fmt.clock(engine.elapsedSeconds);

    return GoalRing(
      progress: engine.progress,
      accent: accent,
      size: 250,
      overtime: engine.goalReached,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            engine.goalReached ? L.of(context).targetMet : L.of(context).targetTag(engine.goal.toString()),
            style: CyType.label(size: 9, color: engine.goalReached ? Cy.green : Cy.inkDim),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(primary, style: CyType.readout(50, Cy.ink)),
              if (primaryUnit.isNotEmpty) ...[
                const SizedBox(width: 5),
                Text(primaryUnit, style: CyType.mono(size: 15, color: Cy.inkDim)),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(secondary, style: CyType.mono(size: 15, color: Cy.inkDim)),
          const SizedBox(height: 10),
          Text(
            '${(engine.progress * 100).clamp(0, 100).round()}%',
            style: CyType.mono(size: 12, color: accent, letterSpacing: 2),
          ),
        ],
      ),
    );
  }
}

class _Telemetry extends StatelessWidget {
  const _Telemetry({required this.engine, required this.units});

  final RunEngine engine;
  final UnitSystem units;

  @override
  Widget build(BuildContext context) {
    final steps = engine.steps;
    // With steps the row holds four figures. The paces carry a unit and need
    // the room; kcal and steps are bare numbers, so they take less of it —
    // equal quarters ran each pace into the figure beside it.
    final paceFlex = steps == null ? 1 : 3;
    final countFlex = steps == null ? 1 : 2;
    const gap = SizedBox(width: 8);
    return NeonPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          Expanded(
            flex: paceFlex,
            child: StatTile(
              label: L.of(context).statPaceNow,
              value: Fmt.pace(engine.currentPaceSecondsPerKm, units),
              unit: Fmt.paceUnit(units),
              size: 20,
              accent: Cy.cyan,
            ),
          ),
          gap,
          Expanded(
            flex: paceFlex,
            child: StatTile(
              label: L.of(context).statAvgPace,
              value: Fmt.pace(engine.paceSecondsPerKm, units),
              unit: Fmt.paceUnit(units),
              size: 20,
            ),
          ),
          gap,
          Expanded(
            flex: countFlex,
            child: StatTile(
              label: L.of(context).statKcal,
              value: Fmt.calories(engine.calories),
              size: 20,
              accent: Cy.amber,
            ),
          ),
          if (steps != null) ...[
            gap,
            Expanded(
              flex: countFlex,
              child: StatTile(label: L.of(context).statSteps, value: '$steps', size: 20, accent: Cy.green),
            ),
          ],
        ],
      ),
    );
  }
}

/// What a free run promises about the runner's own audio. Splits are the one
/// thing that speaks on a free run, so silence is only promised without them.
String freeRunAudioNote(Profile profile) => profile.splitsEnabled
    ? (profile.isMetric ? l10n.freeRunAudioSplitsKm : l10n.freeRunAudioSplitsMile)
    : l10n.freeRunAudioSilent;

/// The story, on screen, for anyone running without headphones — and as a
/// transcript for anything missed while the wind was loud.
class _TransmissionPanel extends StatelessWidget {
  const _TransmissionPanel({required this.engine});

  final RunEngine engine;

  @override
  Widget build(BuildContext context) {
    final line = engine.currentLine;
    final history = engine.transcript.reversed.take(6).toList();

    if (engine.mission == null) {
      return NeonPanel(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        child: Row(
          children: [
            Icon(Icons.music_note_outlined, size: 16, color: Cy.ghost),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                freeRunAudioNote(engine.profile),
                style: CyType.body(size: 14, color: Cy.ghost),
              ),
            ),
          ],
        ),
      );
    }

    // The panel only has room for the last few lines, and a single beat can
    // be five — so after the goal's beat, everything before it had scrolled
    // out of reach. Tapping opens the whole run's transcript.
    final hidden = engine.transcript.length > (line != null ? 0 : 3);

    final panel = NeonPanel(
      accent: line != null ? speakerColour(context, line) : Cy.rule,
      lit: line != null,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                line != null ? Icons.graphic_eq : Icons.podcasts_outlined,
                size: 14,
                color: line != null ? speakerColour(context, line) : Cy.ghost,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  line != null ? line.speaker.toUpperCase() : L.of(context).channelIdle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: CyType.label(size: 10, color: line != null ? speakerColour(context, line) : Cy.ghost),
                ),
              ),
              const SizedBox(width: 8),
              Text(L.of(context).beatsReceived(engine.beatsHeard), style: CyType.mono(size: 9, color: Cy.ghost)),
              if (hidden) ...[
                const SizedBox(width: 10),
                Text(L.of(context).transcriptAll(engine.transcript.length), style: CyType.mono(size: 9, color: Cy.cyanDim)),
              ],
            ],
          ),
          const SizedBox(height: 10),
          if (line != null)
            TypewriterText(
              line.text,
              key: ValueKey(line.text),
              style: CyType.body(size: 16, height: 1.4, color: Cy.ink),
            )
          else if (history.isEmpty)
            Text(
              L.of(context).waitingFirstTransmission,
              style: CyType.body(size: 15, color: Cy.ghost),
            )
          else
            for (final past in history.take(3))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RichText(
                  text: TextSpan(
                    style: CyType.body(size: 13, color: Cy.ghost, height: 1.3),
                    children: [
                      TextSpan(
                        text: '${past.speaker.toUpperCase()}  ',
                        style: CyType.mono(size: 11, color: speakerColour(context, past).withValues(alpha: 0.7)),
                      ),
                      TextSpan(text: past.text),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );

    if (!hidden) return panel;
    return Semantics(
      button: true,
      label: L.of(context).showAllTransmissions(engine.transcript.length),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showDialog<void>(context: context, builder: (_) => _TranscriptDialog(engine: engine)),
        child: panel,
      ),
    );
  }
}

/// Every line heard this run, newest at the bottom, and still updating if a
/// beat arrives while it is open.
class _TranscriptDialog extends StatelessWidget {
  const _TranscriptDialog({required this.engine});

  final RunEngine engine;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 40),
      child: NeonPanel(
        lit: true,
        child: ListenableBuilder(
          listenable: engine,
          builder: (context, _) {
            final lines = engine.transcript.reversed.toList();
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(L.of(context).transcript, style: CyType.display(size: 16, color: Cy.cyan)),
                    const Spacer(),
                    Text(L.of(context).lineCount(lines.length), style: CyType.mono(size: 10, color: Cy.ghost)),
                  ],
                ),
                const SizedBox(height: 12),
                Flexible(
                  // Reversed, so it opens on the newest line rather than the
                  // first one of the run.
                  child: ListView.builder(
                    reverse: true,
                    shrinkWrap: true,
                    itemCount: lines.length,
                    itemBuilder: (context, i) {
                      final l = lines[i];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: RichText(
                          text: TextSpan(
                            style: CyType.body(size: 14, color: Cy.ink, height: 1.35),
                            children: [
                              TextSpan(
                                text: '${l.speaker.toUpperCase()}  ',
                                style: CyType.mono(size: 11, color: speakerColour(context, l)),
                              ),
                              TextSpan(text: l.text),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                CyberButton(
                  label: L.of(context).backToRun,
                  style: CyberButtonStyle.ghost,
                  dense: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.engine, required this.onEnd});

  final RunEngine engine;
  final Future<void> Function({required bool confirmed}) onEnd;

  @override
  Widget build(BuildContext context) {
    final paused = engine.phase == RunPhase.paused || engine.phase == RunPhase.autoPaused;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
      decoration: BoxDecoration(
        color: Cy.v0id,
        border: Border(top: BorderSide(color: Cy.rule)),
      ),
      child: Column(
        children: [
          if (engine.goalReached) ...[
            CyberButton(
              label: engine.mission == null ? L.of(context).finishRun : L.of(context).completeOperation,
              icon: Icons.check_rounded,
              onPressed: () => onEnd(confirmed: true),
            ),
            const SizedBox(height: 10),
            Text(
              L.of(context).targetMetKeepRunning,
              textAlign: TextAlign.center,
              style: CyType.body(size: 13, color: Cy.green),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: CyberButton(
                  label: paused ? L.of(context).resume : L.of(context).pause,
                  icon: paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  style: CyberButtonStyle.ghost,
                  onPressed: paused ? engine.resume : engine.pause,
                ),
              ),
              // Past the goal there is nothing left to abort. The red button
              // used to stay, relabelled "End", and did exactly what Complete
              // does — a second, alarming way to finish a run that read as if
              // a finished run could be cancelled.
              if (!engine.goalReached) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: CyberButton(
                    label: L.of(context).abort,
                    icon: Icons.stop_rounded,
                    style: CyberButtonStyle.danger,
                    onPressed: () => onEnd(confirmed: false),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _AbortDialog extends StatelessWidget {
  const _AbortDialog({required this.mission, required this.tooShort});

  final Mission? mission;

  /// Ending now saves nothing, which is what the runner needs to be told
  /// rather than that the run will be logged as failed.
  final bool tooShort;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: NeonPanel(
        accent: Cy.magenta,
        lit: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(L.of(context).abortTitle, style: CyType.display(size: 18, color: Cy.magenta)),
            const SizedBox(height: 12),
            Text(
              tooShort
                  ? L.of(context).abortBodyTooShort(
                      Fmt.distanceWithUnit(100, context.read<AppState>().profile.units),
                    )
                  : mission == null
                  ? L.of(context).abortBodyFree
                  : L.of(context).abortBodyMission(mission!.codename),
              style: CyType.body(size: 15, color: Cy.inkDim, height: 1.35),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: CyberButton(
                    label: L.of(context).keepGoing,
                    style: CyberButtonStyle.ghost,
                    dense: true,
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: CyberButton(
                    label: L.of(context).abort,
                    style: CyberButtonStyle.danger,
                    dense: true,
                    onPressed: () => Navigator.of(context).pop(true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
