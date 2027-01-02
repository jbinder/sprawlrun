import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../theme/cyber_palette.dart';
import '../util/file_name.dart';
import '../util/format.dart';
import 'achievement.dart';
import 'profile.dart';
import 'run_record.dart';

/// A labelled number on a shared image.
class ShareFigure {
  const ShareFigure(this.label, this.value, {this.unit = '', this.selfEvident = true});

  final String label;
  final String value;
  final String unit;

  /// Whether the value says what it is without its label, as a clock or a
  /// pace does and a bare count does not.
  final bool selfEvident;
}

/// What a shared image says, whatever its [ShareStyle].
class ShareFacts {
  const ShareFacts({
    required this.heading,
    required this.date,
    required this.motto,
    required this.accent,
    required this.subject,
    this.title,
    this.main,
    this.figures = const [],
    this.icon,
    this.grade,
    this.description,
    this.stamp,
  });

  /// A run is named after its operation only when it completed it. One that
  /// fell short is shared as a logged run, so its distance still counts and
  /// nobody has to post a failure.
  factory ShareFacts.run(RunRecord run, UnitSystem units) {
    final completed = run.isSuccess && run.missionId != null;
    final distance = ShareFigure(
      l10n.goalDistance,
      Fmt.distance(run.distanceMeters, units, estimated: run.distanceEstimated),
      unit: Fmt.distanceUnit(units),
    );
    final time = ShareFigure(l10n.goalTime, Fmt.clock(run.elapsedSeconds));
    return ShareFacts(
      heading: completed ? l10n.shareOperationComplete : (run.isWalk ? l10n.walkLogged : l10n.runLogged),
      title: completed ? run.missionCodename : null,
      date: Fmt.fullDate(run.startedAt),
      main: run.isTimeOnly ? time : distance,
      figures: [
        if (!run.isTimeOnly) ...[
          time,
          ShareFigure(l10n.sharePace, Fmt.pace(run.paceSecondsPerKm, units), unit: Fmt.paceUnit(units)),
        ],
        if (run.chasesTotal > 0)
          ShareFigure(l10n.sectionPursuits, '${run.chasesEvaded}/${run.chasesTotal}', selfEvident: false),
      ],
      motto: l10n.shareMottoRun,
      accent: Cy.cyan,
      subject: [run.activity.name, if (completed) ?run.missionCodename].join(' '),
      stamp: completed ? l10n.tagSuccess : null,
    );
  }

  factory ShareFacts.achievement(AchievementDef def, {DateTime? earnedAt}) => ShareFacts(
    heading: l10n.revealAchievementKicker,
    title: def.title.toUpperCase(),
    date: earnedAt == null ? '' : Fmt.fullDate(earnedAt),
    // A feat done once has no number worth setting large.
    main: def.target <= 1 ? null : ShareFigure('', def.format(def.target).toUpperCase()),
    motto: l10n.shareMottoAchievement,
    accent: def.tier.litColor,
    subject: 'achievement ${achievementTitle(lookupL(const Locale('en')), def.id)}',
    icon: def.category.icon,
    grade: def.tier.label,
    description: def.description,
    stamp: l10n.revealAchievementStamp,
  );

  final String heading;

  /// The operation or achievement, or null for a run without one.
  final String? title;
  final String date;

  /// The number set largest, if there is one.
  final ShareFigure? main;
  final List<ShareFigure> figures;
  final String motto;
  final Color accent;

  /// What the image is of, for its file name: `walk`, `run DEAD DROP`. English
  /// in every language, as file names are, and it tells no more than the image.
  final String subject;

  /// `sprawlrun-2026-09-27-081530-run-dead-drop.png`. [at] is when it was
  /// shared, to the second, so the same run in another style is another file.
  String fileName(DateTime at) => 'sprawlrun-${fileStamp(at, seconds: true)}-${fileSlug(subject)}.png';

  /// An achievement's emblem, tier and description.
  final IconData? icon;
  final String? grade;
  final String? description;

  /// The word stamped across a case file.
  final String? stamp;
}
