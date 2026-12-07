import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show IconData, Icons;

import 'cyber_palette.dart';

/// A stretch of the year when the city dresses differently: its own palette,
/// backdrop, text effect, sounds, greeting and — through a pack that names it
/// (`"season"` in docs/MISSION_PACKS.md) — its own operations and handler
/// traffic.
///
/// Which one is in force is worked out from [appNow] and the runner's
/// `Profile.seasonalEvents`; nothing about it is stored.
enum Season {
  samhain,
  rauhnacht;

  /// The id a pack names in its `season` field.
  String get id => name;

  String get title => switch (this) {
    Season.samhain => 'SAMHAIN PROTOCOL',
    Season.rauhnacht => 'RAUHNACHT',
  };

  /// Its mark on the season card and wherever else it is named.
  IconData get icon => switch (this) {
    Season.samhain => Icons.nights_stay_outlined,
    Season.rauhnacht => Icons.ac_unit,
  };

  CyPalette get palette => switch (this) {
    Season.samhain => CyPalette.samhain,
    Season.rauhnacht => CyPalette.rauhnacht,
  };

  /// Folder under `assets/sfx/` holding this season's versions of the shipped
  /// effects. A name with no version there plays the ordinary one.
  String get sfxFolder => name;

  /// Effects [sfxFolder] has a version of. Listed rather than probed, since
  /// asking the asset bundle costs a lookup per sound mid-run.
  Set<String> get sfxVariants => switch (this) {
    Season.samhain => const {
      'drone',
      'comm_open',
      'comm_close',
      'chase_start',
      'chase_clear',
      'goal_reached',
      'unlock',
      'mission_success',
    },
    Season.rauhnacht => const {
      'drone',
      'comm_open',
      'comm_close',
      'chase_start',
      'chase_clear',
      'goal_reached',
      'unlock',
      'mission_success',
    },
  };

  /// First and last day, inclusive, as month and day: the window recurs.
  ({int month, int day}) get from => switch (this) {
    // Three weeks and a bit: a runner out two or three times a week gets the
    // six to ten runs the four operations need with slack for a missed week.
    Season.samhain => (month: 10, day: 10),
    // Advent: five weeks, so six operations fit a runner out twice a week.
    Season.rauhnacht => (month: 12, day: 1),
  };

  ({int month, int day}) get until => switch (this) {
    // All Souls' Day: the dead get one more night after All Hallows.
    Season.samhain => (month: 11, day: 2),
    // Epiphany, the end of the twelve rough nights.
    Season.rauhnacht => (month: 1, day: 6),
  };

  static int _key(({int month, int day}) d) => d.month * 100 + d.day;

  /// Whether the window runs over New Year, as RAUHNACHT's does.
  bool get _wraps => _key(from) > _key(until);

  /// Whether [t] falls inside this season's window.
  bool contains(DateTime t) {
    final key = _key((month: t.month, day: t.day));
    return _wraps
        ? key >= _key(from) || key <= _key(until)
        : key >= _key(from) && key <= _key(until);
  }

  /// The year the window holding [t] opened in: [t]'s own, except in the
  /// January part of a window that began in December. Seasons are counted
  /// by it, so one RAUHNACHT is one season however it straddles New Year.
  int seasonYear(DateTime t) => _wraps && _key((month: t.month, day: t.day)) <= _key(until) ? t.year - 1 : t.year;

  /// The first day of the window [t] falls in, or of the next one if it falls
  /// in none: a date, at midnight local time.
  DateTime firstDay(DateTime t) {
    final year = contains(t) ? seasonYear(t) : (_key((month: t.month, day: t.day)) > _key(from) ? t.year + 1 : t.year);
    return DateTime(year, from.month, from.day);
  }

  /// The last day of the window [t] falls in (or the next one).
  DateTime lastDay(DateTime t) {
    final first = firstDay(t);
    return DateTime(first.year + (_wraps ? 1 : 0), until.month, until.day);
  }

  /// The day [date] (month and day) falls on in the window holding [t].
  DateTime dayInWindow(DateTime t, ({int month, int day}) date) {
    final first = firstDay(t);
    return DateTime(first.year + (_key(date) < _key(from) ? 1 : 0), date.month, date.day);
  }

  /// Whole days left after [t]'s, counting the last day as zero.
  int daysLeft(DateTime t) {
    final last = lastDay(t);
    return DateTime.utc(last.year, last.month, last.day).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
  }

  /// The season a pack names in its `season` field, if the app knows it.
  static Season? byId(String? id) {
    for (final s in Season.values) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// The season [t] falls in, if any.
  static Season? at(DateTime t) {
    for (final s in Season.values) {
      if (s.contains(t)) return s;
    }
    return null;
  }

  /// The season the app is drawn in right now. Null year-round.
  static Season? get active => _active;
  static Season? _active;

  /// Puts [season]'s palette in force, or [otherwise] — the runner's own
  /// look — when there is none. Returns whether anything changed; colours are
  /// read at build time, so whoever calls this rebuilds what lies beneath
  /// it — `SprawlRunApp` does.
  static bool apply(Season? season, {CyPalette otherwise = CyPalette.standard}) {
    final palette = season?.palette ?? otherwise;
    if (season == _active && identical(palette, Cy.palette)) return false;
    _active = season;
    Cy.use(palette);
    return true;
  }

  /// For tests: back to the year-round look without a widget tree.
  @visibleForTesting
  static void debugReset() {
    _active = null;
    Cy.use(CyPalette.standard);
  }
}
