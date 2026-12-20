import 'dart:math';

import 'package:afc_studymate/data/models/enums.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final scheduleServiceProvider = Provider<ScheduleService>((ref) {
  return ScheduleService();
});

class ScheduleService {
  // Search 120 (God's Love) and Answer 120 share Sunday 20 December.
  // Calendar keys are the Monday of the study week. Use civil dates even
  // when a transition into daylight saving time shortens the week.
  static final DateTime cycleStart = DateTime.utc(2026, 12, 20).subtract(
    const Duration(days: 6 + 119 * 7),
  );

  // Discovery IDs reflect file import order. Each source starts with a
  // non-lesson row, followed by 13 lessons. Preserve IDs used by saved notes.
  static const _discoveryStarts = [
    43,
    85,
    127,
    71,
    57,
    113,
    1,
    141,
    99,
    29,
    15,
  ];
  static const _perUnit = 13;
  static final List<int> _discoveryIds = [
    for (final first in _discoveryStarts)
      for (var n = 0; n < _perUnit; n++) first + n,
  ];

  // Unit 10, lesson 3 is Judgment of Judah on Wednesday 23 December.
  static final DateTime _discoveryStart = DateTime.utc(2026, 12, 21).subtract(
    Duration(days: 7 * _discoveryIds.indexOf(31)),
  );

  // Regional weeks keep Monday keys. On Sunday, prepare for the coming
  // Wednesday while Sunday School still shows today's lesson.
  static DateTime studyDate(Track track, DateTime date) {
    final day = DateTime.utc(date.year, date.month, date.day);
    if (track == Track.daybreak) return day;
    if (track == Track.discovery && day.weekday == DateTime.sunday) {
      return day.add(const Duration(days: 1));
    }
    return day.subtract(Duration(days: day.weekday - DateTime.monday));
  }

  static int discoveryOrder(String id) {
    final index = _discoveryIds.indexOf(
      int.tryParse(id.replaceFirst('discovery_', '')) ?? -1,
    );
    return index < 0 ? _discoveryIds.length : index;
  }

  static Iterable<Map<String, dynamic>> numberedWeeks() sync* {
    for (var n = 1; n <= 208; n++) {
      final week = cycleStart
          .add(Duration(days: 7 * (n - 1)))
          .toIso8601String()
          .substring(0, 10);
      for (final track in [Track.search, Track.answer]) {
        yield {
          'series': track.name,
          'study_date': week,
          'lesson_id': track == Track.search ? 'lesson_$n' : 'answer_$n',
        };
      }
    }
    for (final (i, id) in _discoveryIds.indexed) {
      yield {
        'series': Track.discovery.name,
        'study_date': _discoveryStart
            .add(Duration(days: 7 * i))
            .toIso8601String()
            .substring(0, 10),
        'lesson_id': 'discovery_$id',
      };
    }
  }

  DateTime get today => DateTime.now();

  int get currentSundayWeekIndex => weekIndexForTrack(Track.beginners);

  int get discoveryWeekIndex {
    // Anchored so the current cycle aligns with live Discovery planning.
    return discoveryWeekIndexForDate(today);
  }

  int get daybreakIndex {
    return daybreakIndexForDate(today);
  }

  int daybreakIndexForDate(DateTime date) {
    final anchor = DateTime(2026, 2, 21);
    final normalized = DateTime(date.year, date.month, date.day);
    return max(0, normalized.difference(anchor).inDays);
  }

  Track trackForRole(Track preferred) => preferred;

  int weekIndexForTrack(Track track) {
    return weekIndexForTrackAt(track, today);
  }

  int discoveryWeekIndexForDate(DateTime date) {
    return _weekIndexFromAnchor(
      _discoveryStart,
      studyDate(Track.discovery, date),
    );
  }

  int weekIndexForTrackAt(Track track, DateTime date) {
    switch (track) {
      case Track.discovery:
        return discoveryWeekIndexForDate(date);
      case Track.beginners:
        // Adjusted to align current live planner position.
        return _weekIndexFromAnchor(DateTime(2025, 11, 2), date);
      case Track.answer:
      case Track.search:
      case Track.primaryPals:
        return _weekIndexFromAnchor(cycleStart, date);
      default:
        final anchor = DateTime(date.year);
        return _weekIndexFromAnchor(anchor, date);
    }
  }

  int _weekIndexFromAnchor(DateTime anchor, DateTime date) {
    final startOfCurrentWeek = _startOfWeek(date);
    final startOfAnchorWeek = _startOfWeek(anchor);
    final diffDays = startOfCurrentWeek.difference(startOfAnchorWeek).inDays;
    final weeks = diffDays ~/ DateTime.daysPerWeek;
    return max(0, weeks);
  }

  DateTime _startOfWeek(DateTime date) {
    final normalized = DateTime.utc(date.year, date.month, date.day);
    final daysFromMonday = (normalized.weekday + 6) % DateTime.daysPerWeek;
    return normalized.subtract(Duration(days: daysFromMonday));
  }
}
