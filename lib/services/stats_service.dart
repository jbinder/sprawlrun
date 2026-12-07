import 'dart:math';

import '../models/profile.dart';
import '../models/run_record.dart';
import '../models/stats.dart';
import '../theme/season.dart';
import '../util/format.dart';
import '../util/clock.dart';

/// Every derived number in the app is computed here, from the run log alone.
///
/// All functions are pure: given the same runs they return the same stats.
/// That is what lets the achievement wall be recomputed from scratch at any
/// time instead of maintaining counters that can drift.
abstract final class StatsService {
  /// Monday 00:00 local time for the week containing [d].
  static DateTime weekStart(DateTime d) {
    final day = DateTime(d.year, d.month, d.day);
    return addDays(day, DateTime.monday - day.weekday);
  }

  static DateTime monthStart(DateTime d) => DateTime(d.year, d.month);

  static DateTime dayStart(DateTime d) => DateTime(d.year, d.month, d.day);

  /// [d] shifted by whole calendar days. Goes through the constructor rather
  /// than `Duration` so a DST change never lands the result at 23:00.
  static DateTime addDays(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

  static DateTime addMonths(DateTime d, int months) => DateTime(d.year, d.month + months);

  /// Aggregates every scoring run in `[from, to)`.
  static PeriodStats period(
    List<RunRecord> runs, {
    required String label,
    required DateTime from,
    required DateTime to,
  }) {
    final inWindow = runs
        .where((r) => r.countsForStats && !r.startedAt.isBefore(from) && r.startedAt.isBefore(to))
        .toList();

    final buckets = <DateTime, DayBucket>{};
    for (var day = dayStart(from); day.isBefore(to); day = _nextDay(day)) {
      buckets[day] = DayBucket(day, 0, 0, 0);
    }
    for (final run in inWindow) {
      final key = dayStart(run.startedAt);
      final b = buckets[key];
      if (b == null) continue;
      buckets[key] = DayBucket(
        key,
        b.distanceMeters + run.distanceMeters,
        b.seconds + run.elapsedSeconds,
        b.runs + 1,
      );
    }

    return PeriodStats(
      label: label,
      runs: inWindow.length,
      missions: inWindow.where((r) => r.isMission && r.isSuccess).length,
      distanceMeters: inWindow.fold(0.0, (s, r) => s + r.distanceMeters),
      seconds: inWindow.fold(0.0, (s, r) => s + r.elapsedSeconds),
      calories: inWindow.fold(0.0, (s, r) => s + r.calories),
      perDay: buckets.values.toList()..sort((a, b) => a.day.compareTo(b.day)),
    );
  }

  /// Rolling window ending now — "the last 7 days", not "since Monday".
  static PeriodStats lastDays(List<RunRecord> runs, int days, {required String label, DateTime? now}) {
    final end = _nextDay(dayStart(now ?? appNow()));
    return period(runs, label: label, from: end.subtract(Duration(days: days)), to: end);
  }

  /// The calendar week starting on [start], a Monday from [weekStart].
  static PeriodStats calendarWeek(List<RunRecord> runs, DateTime start, {required String label}) =>
      period(runs, label: label, from: start, to: addDays(start, 7));

  /// The calendar month starting on [start], from [monthStart].
  static PeriodStats calendarMonth(List<RunRecord> runs, DateTime start, {required String label}) =>
      period(runs, label: label, from: start, to: addMonths(start, 1));

  /// One [PeriodStats] per calendar month from the first scoring run up to and
  /// including the month of [now], oldest first. Months without a run are
  /// present and empty, so the list is a gap-free timeline.
  static List<PeriodStats> monthlyHistory(List<RunRecord> runs, {DateTime? now}) {
    final scoring = runs.where((r) => r.countsForStats);
    if (scoring.isEmpty) return const [];
    final first = scoring.map((r) => r.startedAt).reduce((a, b) => a.isBefore(b) ? a : b);
    final last = monthStart(now ?? appNow());

    final out = <PeriodStats>[];
    for (var month = monthStart(first); !month.isAfter(last); month = addMonths(month, 1)) {
      out.add(calendarMonth(runs, month, label: Fmt.monthYear(month)));
    }
    return out;
  }

  /// Everything the run log adds up to. Walks count like runs, except for
  /// pace, unless [includeWalks] is false — see [forAchievements].
  static LifetimeStats lifetime(
    List<RunRecord> runs,
    WeeklyTargets goals, {
    DateTime? now,
    bool includeWalks = true,
  }) {
    final walks = runs.where((r) => r.countsForStats && r.isWalk).toList();
    final walked = walks.fold(0.0, (s, r) => s + r.distanceMeters);
    final scoring = runs.where((r) => r.countsForStats && (includeWalks || !r.isWalk)).toList();
    if (scoring.isEmpty) {
      return walks.isEmpty ? LifetimeStats.empty : LifetimeStats(walks: walks.length, walkedMeters: walked);
    }

    var bestPace = 0.0;
    for (final r in scoring) {
      // Only runs of 3 km+ qualify — a 400 m sprint is not a pace record —
      // and only measured ones: a stride guessed a little long is no record.
      // A walk is no pace record either; it is not trying to be one.
      if (r.distanceMeters >= 3000 && r.paceSecondsPerKm > 0 && !r.distanceEstimated && !r.isWalk) {
        bestPace = bestPace == 0 ? r.paceSecondsPerKm : min(bestPace, r.paceSecondsPerKm);
      }
    }

    final weekly = _weeklyTotals(scoring);
    final streak = _streakWeeks(weekly, goals, now: now ?? appNow());

    final sortedByDate = List<RunRecord>.from(scoring)..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    final completed = scoring.where((r) => r.isMission && r.isSuccess).map((r) => r.missionId!).toSet();
    final samhain = scoring.where((r) => Season.samhain.contains(r.startedAt)).toList();
    final rauhnacht = scoring.where((r) => Season.rauhnacht.contains(r.startedAt)).toList();

    return LifetimeStats(
      totalRuns: scoring.length,
      totalDistanceMeters: scoring.fold(0.0, (s, r) => s + r.distanceMeters),
      totalSeconds: scoring.fold(0.0, (s, r) => s + r.elapsedSeconds),
      totalCalories: scoring.fold(0.0, (s, r) => s + r.calories),
      missionsCompleted: completed.length,
      completedMissionIds: completed,
      missionsAttempted: scoring.where((r) => r.isMission).map((r) => r.missionId).toSet().length,
      chasesTotal: scoring.fold(0, (s, r) => s + r.chasesTotal),
      chasesEvaded: scoring.fold(0, (s, r) => s + r.chasesEvaded),
      beatsHeard: scoring.fold(0, (s, r) => s + r.beatsHeard),
      longestRunMeters: scoring.fold(0.0, (s, r) => max(s, r.distanceMeters)),
      longestRunSeconds: scoring.fold(0.0, (s, r) => max(s, r.elapsedSeconds)),
      bestPaceSecondsPerKm: bestPace,
      bestWeekMeters: weekly.values.fold(0.0, (s, w) => max(s, w.distanceMeters)),
      currentStreakWeeks: streak.$1,
      longestStreakWeeks: streak.$2,
      nightRuns: scoring.where((r) => _isNight(r.startedAt)).length,
      dawnRuns: scoring.where((r) => _isDawn(r.startedAt)).length,
      distinctDays: scoring.map((r) => dayStart(r.startedAt)).toSet().length,
      perfectMissions: scoring
          .where((r) => r.isMission && r.isSuccess && r.chasesTotal > 0 && r.chasesEvaded == r.chasesTotal)
          .map((r) => r.missionId)
          .toSet()
          .length,
      hallowsEveRuns: scoring.where((r) => r.startedAt.month == 10 && r.startedAt.day == 31).length,
      samhainRuns: samhain.length,
      samhainYears: samhain.map((r) => Season.samhain.seasonYear(r.startedAt)).toSet().length,
      christmasEveRuns: scoring.where((r) => r.startedAt.month == 12 && r.startedAt.day == 24).length,
      rauhnachtRuns: rauhnacht.length,
      rauhnachtYears: rauhnacht.map((r) => Season.rauhnacht.seasonYear(r.startedAt)).toSet().length,
      walks: walks.length,
      walkedMeters: walked,
      firstRunAt: sortedByDate.first.startedAt,
      lastRunAt: sortedByDate.last.startedAt,
    );
  }

  /// What the achievement wall is judged on: the runs alone, plus the walk
  /// totals the walking achievements need. Walks earn only their own —
  /// a 10 km walk is not a 10 km run, and a walked streak is not a run one.
  static LifetimeStats forAchievements(List<RunRecord> runs, WeeklyTargets goals, {DateTime? now}) =>
      lifetime(runs, goals, now: now, includeWalks: false);

  static StreakStatus streak(List<RunRecord> runs, WeeklyTargets goals, {DateTime? now}) {
    final at = now ?? appNow();
    final weekly = _weeklyTotals(runs.where((r) => r.countsForStats).toList());
    final (current, longest) = _streakWeeks(weekly, goals, now: at);

    final thisWeek = weekStart(at);
    final goal = goals.goalFor(thisWeek);
    final currentValue = _valueFor(weekly[thisWeek], goal);
    final nextWeek = addDays(thisWeek, 7);

    // Each past week lit by the target it had, not by today's.
    final recent = <bool>[];
    for (var i = 11; i >= 0; i--) {
      final week = addDays(thisWeek, -7 * i);
      recent.add(_met(weekly[week], goals.goalFor(week)));
    }

    return StreakStatus(
      weeks: current,
      longestWeeks: longest,
      currentValue: currentValue,
      target: goal.target,
      unitLabel: goal.unitLabel,
      weekEndsIn: nextWeek.difference(at),
      recentWeeks: recent,
    );
  }

  // -- internals ------------------------------------------------------------

  static DateTime _nextDay(DateTime d) => addDays(d, 1);

  static bool _isNight(DateTime d) => d.hour >= 22 || d.hour < 5;
  static bool _isDawn(DateTime d) => d.hour >= 4 && d.hour < 7;

  static Map<DateTime, _WeekTotal> _weeklyTotals(List<RunRecord> runs) {
    final out = <DateTime, _WeekTotal>{};
    for (final run in runs) {
      final key = weekStart(run.startedAt);
      final w = out[key] ?? const _WeekTotal(0, 0, 0);
      out[key] = _WeekTotal(
        w.seconds + run.elapsedSeconds,
        w.distanceMeters + run.distanceMeters,
        w.missions + (run.isMission && run.isSuccess ? 1 : 0),
      );
    }
    return out;
  }

  static double _valueFor(_WeekTotal? week, StreakGoal goal) {
    if (week == null) return 0;
    return switch (goal.metric) {
      StreakMetric.minutes => week.seconds / 60.0,
      StreakMetric.kilometres => week.distanceMeters / 1000.0,
      StreakMetric.missions => week.missions.toDouble(),
    };
  }

  static bool _met(_WeekTotal? week, StreakGoal goal) => _valueFor(week, goal) >= goal.target;

  /// Returns (current streak, longest streak) in weeks, each week judged
  /// against the target in force that week.
  ///
  /// Weeks are stepped with [addDays], never a 7-day `Duration`: across a
  /// clock change that lands an hour off the Monday-midnight keys, every
  /// earlier week reads as empty and the streak ends there.
  ///
  /// The current week is only *counted* once its target is met, but a week
  /// still in progress never breaks the streak — otherwise every Monday
  /// morning would wipe out months of work.
  static (int, int) _streakWeeks(Map<DateTime, _WeekTotal> weekly, WeeklyTargets goals, {required DateTime now}) {
    final thisWeek = weekStart(now);

    var current = 0;
    var cursor = thisWeek;
    if (_met(weekly[cursor], goals.goalFor(cursor))) {
      current = 1;
    }
    cursor = addDays(cursor, -7);
    while (_met(weekly[cursor], goals.goalFor(cursor))) {
      current++;
      cursor = addDays(cursor, -7);
    }

    if (weekly.isEmpty) return (current, current);

    final weeks = weekly.keys.toList()..sort();
    var longest = 0;
    var run = 0;
    var week = weeks.first;
    while (!week.isAfter(thisWeek)) {
      if (_met(weekly[week], goals.goalFor(week))) {
        run++;
        longest = max(longest, run);
      } else {
        run = 0;
      }
      week = addDays(week, 7);
    }

    return (current, max(longest, current));
  }
}

class _WeekTotal {
  const _WeekTotal(this.seconds, this.distanceMeters, this.missions);

  final double seconds;
  final double distanceMeters;
  final int missions;
}
