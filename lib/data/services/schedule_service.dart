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
    // Anchored so the current cycle aligns with live Discovery planning.
    return _weekIndexFromAnchor(DateTime(2026, 2, 23), date);
  }

  int weekIndexForTrackAt(Track track, DateTime date) {
    switch (track) {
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
