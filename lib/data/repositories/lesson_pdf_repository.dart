import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/data/repositories/discovery_pdf_mappings.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:meta/meta.dart';

final lessonPdfRepositoryProvider = Provider<LessonPdfRepository>((ref) {
  return const LessonPdfRepository();
});

@immutable
class LessonPdfDocument {
  const LessonPdfDocument({
    required this.path,
    required this.title,
    this.initialPage,
  });

  final String path;
  final String title;
  final int? initialPage;
}

class LessonPdfRepository {
  const LessonPdfRepository();

  // Physical PDF pages, not the printed numbers. Some editions omit the
  // introductory pages. The browser catalog exporter reads the same table.
  static const answerGuideStarts = <int>[
    7,
    7,
    7,
    7,
    2,
    7,
    1,
    1,
    3,
    1,
    6,
    1,
    1,
    7,
    7,
    7,
  ];

  LessonPdfDocument? _published(Lesson lesson, String kind) {
    final doc = lesson.payload[kind];
    if (doc is! Map || doc['path'] is! String) return null;
    final path = doc['path'] as String;
    if (!path.startsWith('/catalog/')) return null;
    return LessonPdfDocument(
      path: path,
      title: kind == 'guide'
          ? 'Teacher guide · ${lesson.title}'
          : '${lesson.title} PDF',
      initialPage: doc['page'] as int?,
    );
  }

  LessonPdfDocument? teacherGuideForLesson(Lesson lesson) {
    if (lesson.payload.containsKey('guide')) return _published(lesson, 'guide');
    return switch (lesson.track) {
      Track.primaryPals => _primaryTeacherGuideForLesson(lesson),
      Track.answer => _answerTeacherGuideForLesson(lesson),
      Track.search => _searchTeacherGuideForLesson(lesson),
      Track.discovery => _discoveryTeacherGuideForLesson(lesson),
      _ => null,
    };
  }

  LessonPdfDocument? studentPdfForLesson(Lesson lesson) {
    if (lesson.payload.containsKey('studentPdf')) {
      return _published(lesson, 'studentPdf');
    }
    return switch (lesson.track) {
      Track.primaryPals => _primaryStudentPdfForLesson(lesson),
      Track.answer => _answerStudentPdfForLesson(lesson),
      Track.discovery => _discoveryStudentPdfForLesson(lesson),
      _ => null,
    };
  }

  LessonPdfDocument? _primaryTeacherGuideForLesson(Lesson lesson) {
    final unit = _primaryUnitFromLessonId(lesson.id);
    final lessonPosition = _primaryLessonPosition(lesson.id);
    if (unit == null || lessonPosition == null) {
      return null;
    }

    return LessonPdfDocument(
      path:
          "collections/Primary Pals/Teacher's Guides/Primary Pals Teacher's Guide Unit $unit.pdf",
      title: "Teacher's Guide: ${lesson.title}",
      initialPage: 3 + lessonPosition * (unit <= 12 ? 4 : 3),
    );
  }

  LessonPdfDocument? _primaryStudentPdfForLesson(Lesson lesson) {
    final unit = _primaryUnitFromLessonId(lesson.id);
    final lessonPosition = _primaryLessonPosition(lesson.id);
    if (unit == null || lessonPosition == null) {
      return null;
    }

    return LessonPdfDocument(
      path: 'collections/Primary Pals/Primary Pals Students/PP Unit $unit.pdf',
      title: '${lesson.title} PDF',
      initialPage: 1 + lessonPosition * 4,
    );
  }

  LessonPdfDocument? _answerTeacherGuideForLesson(Lesson lesson) {
    final lessonNumber = _lessonNumber(lesson);
    if (lessonNumber == null || lessonNumber < 1) {
      return null;
    }

    final unit = ((lessonNumber - 1) ~/ 13) + 1;
    if (unit > 16) {
      return null;
    }

    final lessonPosition = (lessonNumber - 1) % 13;
    return LessonPdfDocument(
      path:
          "collections/Answer/answer_teachers/Answer Teacher's Guide Unit $unit.pdf",
      title: "Teacher's Guide: ${lesson.title}",
      initialPage: answerGuideStarts[unit - 1] + lessonPosition * 4,
    );
  }

  LessonPdfDocument? _searchTeacherGuideForLesson(Lesson lesson) {
    final lessonNumber = _lessonNumber(lesson);
    if (lessonNumber == null || lessonNumber < 1) {
      return null;
    }

    final proxyLesson = lesson.copyWith(
      track: Track.answer,
      id: 'answer_$lessonNumber',
      displayNumber: lessonNumber,
    );
    return _answerTeacherGuideForLesson(proxyLesson);
  }

  LessonPdfDocument? _answerStudentPdfForLesson(Lesson lesson) {
    final lessonNumber = _lessonNumber(lesson);
    if (lessonNumber == null || lessonNumber < 1) {
      return null;
    }

    final unit = ((lessonNumber - 1) ~/ 13) + 1;
    if (unit > 16) {
      return null;
    }

    final lessonPosition = (lessonNumber - 1) % 13;
    final unitString = unit.toString().padLeft(2, '0');
    return LessonPdfDocument(
      path:
          'collections/Answer/Students_Materials/unit_$unitString-compressed.pdf',
      title: '${lesson.title} PDF',
      initialPage: 4 + (lessonPosition * 3),
    );
  }

  LessonPdfDocument? _discoveryTeacherGuideForLesson(Lesson lesson) {
    final location = _resolveDiscoveryLocation(
      lesson: lesson,
      locations: discoveryTeacherGuideLocations,
    );
    if (location == null) {
      return null;
    }

    return LessonPdfDocument(
      path: location.path,
      title: "Teacher's Guide: ${lesson.title}",
      initialPage: location.page,
    );
  }

  LessonPdfDocument? _discoveryStudentPdfForLesson(Lesson lesson) {
    final location = _resolveDiscoveryLocation(
      lesson: lesson,
      locations: discoveryStudentPdfLocations,
    );
    if (location == null) {
      return null;
    }

    return LessonPdfDocument(
      path: location.path,
      title: '${lesson.title} PDF',
      initialPage: location.page,
    );
  }

  DiscoveryPdfLocation? _resolveDiscoveryLocation({
    required Lesson lesson,
    required Map<String, DiscoveryPdfLocation> locations,
  }) {
    final normalizedTitle = lesson.title.trim().toLowerCase();
    if (normalizedTitle == 'unit' ||
        normalizedTitle.startsWith('apostolic faith church')) {
      return null;
    }

    return locations[lesson.id];
  }

  int? _lessonNumber(Lesson lesson) {
    final displayNumber = lesson.displayNumber;
    if (displayNumber != null) {
      return displayNumber;
    }

    final match = RegExp(r'(\d+)$').firstMatch(lesson.id);
    return int.tryParse(match?.group(1) ?? '');
  }

  int? _primaryUnitFromLessonId(String lessonId) {
    final match = RegExp(r'^(\d+)[a-z]$', caseSensitive: false).firstMatch(
      lessonId,
    );
    return int.tryParse(match?.group(1) ?? '');
  }

  int? _primaryLessonPosition(String lessonId) {
    final match = RegExp(r'^\d+([a-z])$', caseSensitive: false).firstMatch(
      lessonId,
    );
    final letter = match?.group(1)?.toLowerCase();
    if (letter == null || letter.isEmpty) {
      return null;
    }
    return letter.codeUnitAt(0) - 'a'.codeUnitAt(0);
  }
}
