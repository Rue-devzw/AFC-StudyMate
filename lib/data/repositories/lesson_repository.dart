import 'dart:convert';

import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/data/services/schedule_service.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:afc_studymate/utils/scripture_reference_parser.dart';
import 'package:collection/collection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final lessonRepositoryProvider = Provider<LessonRepository>((ref) {
  return LessonRepository(
    database: ref.read(appDatabaseProvider),
    scheduleService: ref.read(scheduleServiceProvider),
    publishedCalendar: PublishedCalendar(ref.read(appDatabaseProvider)),
  );
});

class LessonRepository {
  LessonRepository({
    required this.database,
    required this.scheduleService,
    this.publishedCalendar,
  });

  final PublishedCalendar? publishedCalendar;

  final AppDatabase database;
  final ScheduleService scheduleService;

  Future<Lesson?> getCurrentSundayLesson(Track track) async {
    return getSundayLessonForDate(track, scheduleService.today);
  }

  Future<Lesson?> getSundayLessonForDate(Track track, DateTime date) async {
    if (publishedCalendar != null) {
      final id = await publishedCalendar!.lessonFor(
        track,
        date,
        includeSequence: true,
      );
      return id == null ? null : getLessonById(id);
    }
    final lessons = await database.getLessonsByTrack(track);
    if (lessons.isEmpty) {
      return null;
    }

    final sortedLessons = lessons.toList()
      ..sort(
        (a, b) => (a.weekIndex ?? a.dayIndex ?? 0).compareTo(
          b.weekIndex ?? b.dayIndex ?? 0,
        ),
      );
    final targetWeek = scheduleService.weekIndexForTrackAt(track, date);

    if (track == Track.search || track == Track.answer) {
      return _currentLessonByDisplayNumber(sortedLessons, targetWeek);
    }

    final matchingLesson = sortedLessons.firstWhereOrNull(
      (lesson) => (lesson.weekIndex ?? -1) == targetWeek,
    );

    if (matchingLesson != null) {
      return matchingLesson;
    }

    return sortedLessons.firstWhereOrNull(
          (lesson) => (lesson.weekIndex ?? 0) > targetWeek,
        ) ??
        sortedLessons.last;
  }

  Lesson? _currentLessonByDisplayNumber(List<Lesson> lessons, int targetWeek) {
    final targetDisplayNumber = targetWeek + 1;
    final numberedLessons =
        lessons.where((lesson) => lesson.displayNumber != null).toList()..sort(
          (a, b) => (a.displayNumber ?? 0).compareTo(b.displayNumber ?? 0),
        );

    if (numberedLessons.isEmpty) {
      return lessons.firstOrNull;
    }

    final exact = numberedLessons.firstWhereOrNull(
      (lesson) => lesson.displayNumber == targetDisplayNumber,
    );
    if (exact != null) {
      return exact;
    }

    return numberedLessons.firstWhereOrNull(
          (lesson) => (lesson.displayNumber ?? -1) > targetDisplayNumber,
        ) ??
        numberedLessons.last;
  }

  Future<Lesson?> getDiscoveryLesson() async {
    if (publishedCalendar != null) {
      final id = await publishedCalendar!.lessonFor(
        Track.discovery,
        scheduleService.today,
      );
      return id == null ? null : getLessonById(id);
    }
    final lessons = await database.getLessonsByTrack(Track.discovery);
    if (lessons.isEmpty) {
      return null;
    }

    final sortedLessons = lessons.toList()
      ..sort(
        (a, b) => (a.weekIndex ?? a.dayIndex ?? 0).compareTo(
          b.weekIndex ?? b.dayIndex ?? 0,
        ),
      );
    final targetWeek = scheduleService.discoveryWeekIndex;

    final exactMatch = sortedLessons.firstWhereOrNull(
      (lesson) => lesson.weekIndex == targetWeek,
    );
    if (exactMatch != null && _isUsableDiscoveryLesson(exactMatch)) {
      return exactMatch;
    }

    final nextUsable = sortedLessons.firstWhereOrNull(
      (lesson) =>
          (lesson.weekIndex ?? -1) >= targetWeek &&
          _isUsableDiscoveryLesson(lesson),
    );
    if (nextUsable != null) {
      return nextUsable;
    }

    return sortedLessons.firstWhereOrNull(_isUsableDiscoveryLesson) ??
        sortedLessons.first;
  }

  bool _isUsableDiscoveryLesson(Lesson lesson) {
    if (lesson.track != Track.discovery) {
      return true;
    }
    final title = lesson.title.trim().toUpperCase();
    if (title == 'UNIT') {
      return false;
    }
    final payload = lesson.payload;
    final questions = payload['questions'] as List<dynamic>? ?? <dynamic>[];
    final hasAnyBodyContent =
        (payload['background'] as String? ?? '').trim().isNotEmpty ||
        (payload['conclusion'] as String? ?? '').trim().isNotEmpty ||
        (payload['keyVerse'] as String? ?? '').trim().isNotEmpty ||
        questions.isNotEmpty ||
        lesson.bibleReferences.isNotEmpty;
    return hasAnyBodyContent;
  }

  Future<Lesson?> getDaybreakLesson() async {
    return getDaybreakLessonForDate(DateTime.now());
  }

  Future<Lesson?> getDaybreakLessonForDate(DateTime date) async {
    if (publishedCalendar != null) {
      final id = await publishedCalendar!.lessonFor(Track.daybreak, date);
      return id == null ? null : getLessonById(id);
    }
    final lessons = await database.getLessonsByTrack(Track.daybreak);
    if (lessons.isEmpty) {
      return null;
    }
    final targetIndex =
        scheduleService.daybreakIndexForDate(date) % lessons.length;
    final matchingLesson = lessons.firstWhereOrNull(
      (lesson) => lesson.dayIndex == targetIndex,
    );

    if (matchingLesson != null) {
      return matchingLesson;
    }

    if (lessons.isEmpty) {
      return null;
    }

    return lessons.first;
  }

  static int? _numberForId(String id) {
    final match = RegExp(r'^(?:lesson|answer)_(\d+)$').firstMatch(id);
    return match == null ? null : int.tryParse(match[1]!);
  }

  Future<List<Lesson>> _published() async {
    final raw = await database.getSetting('published_lessons');
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .cast<Map<String, dynamic>>()
        .map(
          (data) => Lesson(
            id: data['id'] as String,
            track: Track.values.firstWhere((t) => t.name == data['series']),
            title: data['title'] as String,
            bibleReferences: ScriptureReferenceParser.parseReferenceList(
              (data['references'] as List? ?? []).join('; '),
            ),
            weekIndex: data['order'] as int?,
            displayNumber: _numberForId(data['id'] as String),
            payload: {...data, 'isPublished': true},
          ),
        )
        .toList();
  }

  Future<List<Lesson>> getLessonsForTrack(Track track) async {
    final original = await database.getLessonsByTrack(track);
    final regional = (await _published())
        .where((l) => l.track == track)
        .toList();
    final ids = regional.map((l) => l.id).toSet();
    return [...original.where((l) => !ids.contains(l.id)), ...regional]..sort(
      (a, b) => (a.weekIndex ?? a.dayIndex ?? 0).compareTo(
        b.weekIndex ?? b.dayIndex ?? 0,
      ),
    );
  }

  Future<Lesson?> getLessonById(String id) async =>
      (await _published()).where((l) => l.id == id).firstOrNull ??
      await database.getLesson(id);
}
