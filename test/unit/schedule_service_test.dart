import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/services/schedule_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeScheduleService extends ScheduleService {
  _FakeScheduleService(this._date);

  final DateTime _date;

  @override
  DateTime get today => _date;
}

void main() {
  group('ScheduleService weekly rollover', () {
    test('beginners planner anchor aligns current live schedule', () {
      final beforeAnchorWeek = _FakeScheduleService(
        DateTime(2025, 11, 1, 23, 59),
      );
      final firstPlannerSunday = _FakeScheduleService(DateTime(2025, 11, 2));
      final followingMonday = _FakeScheduleService(DateTime(2025, 11, 3));

      expect(beforeAnchorWeek.weekIndexForTrack(Track.beginners), 0);
      expect(firstPlannerSunday.weekIndexForTrack(Track.beginners), 0);
      expect(followingMonday.weekIndexForTrack(Track.beginners), 1);
    });

    test('week index changes at Monday midnight for Sunday School tracks', () {
      final sunday = _FakeScheduleService(DateTime(2026, 3, 8, 23, 59));
      final monday = _FakeScheduleService(DateTime(2026, 3, 9));

      final sundayIndex = sunday.weekIndexForTrack(Track.search);
      final mondayIndex = monday.weekIndexForTrack(Track.search);

      expect(mondayIndex, sundayIndex + 1);
    });

    test('Sunday prepares Discovery for the coming Wednesday', () {
      final service = ScheduleService();
      final index = ScheduleService.discoveryOrder('discovery_31');
      for (final day in [20, 21, 22, 23, 24, 25, 26]) {
        expect(
          service.discoveryWeekIndexForDate(DateTime(2026, 12, day)),
          index,
        );
      }
      expect(
        service.discoveryWeekIndexForDate(DateTime(2026, 12, 19)),
        index - 1,
      );
      expect(
        service.discoveryWeekIndexForDate(DateTime(2026, 12, 27)),
        index + 1,
      );
    });

    test('answer, search, and primary pals align to current live cycle', () {
      final service = _FakeScheduleService(DateTime(2026, 3, 20));

      expect(service.weekIndexForTrack(Track.answer), 80);
      expect(service.weekIndexForTrack(Track.search), 80);
      expect(service.weekIndexForTrack(Track.primaryPals), 80);
    });

    test('date-based week lookup uses the requested class date', () {
      final service = _FakeScheduleService(DateTime(2026, 3, 21));

      expect(
        service.weekIndexForTrackAt(Track.search, DateTime(2026, 3, 23)),
        81,
      );
      expect(
        service.weekIndexForTrackAt(Track.search, DateTime(2026, 3, 21)),
        80,
      );
    });
  });
}
