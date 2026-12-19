import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/progress.dart';
import 'package:afc_studymate/data/repositories/lesson_repository.dart';
import 'package:afc_studymate/data/services/analytics_service.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final progressServiceProvider = Provider<ProgressService>((ref) {
  return ProgressService(
    analyticsService: ref.read(analyticsServiceProvider),
    database: ref.read(appDatabaseProvider),
    lessonRepository: ref.read(lessonRepositoryProvider),
  );
});

class ProgressService {
  ProgressService({
    required this.analyticsService,
    required this.database,
    required this.lessonRepository,
  });

  final AnalyticsService analyticsService;
  final AppDatabase database;
  final LessonRepository lessonRepository;

  Future<void> recordCompletion({
    required String userId,
    required String lessonId,
    double? score,
  }) async {
    await recordComplete(
      userId: userId,
      lessonId: lessonId,
      track: trackFromId(lessonId) ?? Track.search,
      score: score,
    );
  }

  Future<void> recordComplete({
    required String userId,
    required String lessonId,
    required Track track,
    DateTime? completedAt,
    double? score,
  }) async {
    final now = DateTime.now();
    final owner = userId == 'local_user' ? database.activeProfileId : userId;
    final progressList = await database.getProgressForUser(
      owner,
      resolveAlias: false,
    );
    if (progressList.any((p) => p.lessonId == lessonId)) return;
    final completed = completedAt ?? now;
    final streak = _calculateStreak(progressList, completed);

    final progress = Progress(
      userId: owner,
      lessonId: lessonId,
      completedAt: completed,
      score: score,
      streakCount: streak,
    );
    await database.upsertProgress(progress, resolveAlias: false);
    await analyticsService.logLessonCompleted(
      lessonId: lessonId,
      track: track,
    );
  }

  Future<List<Progress>> getUserProgress(String userId) =>
      database.getProgressForUser(userId);

  Future<bool> isLessonCompleted(String userId, String lessonId) async {
    final progress = await getUserProgress(userId);
    return progress.any((p) => p.lessonId == lessonId);
  }

  int getStreak(List<Progress> progress) {
    return _calculateStreak(progress, DateTime.now());
  }

  int getBestStreak(List<Progress> progress) {
    if (progress.isEmpty) return 0;
    var maxStreak = 0;
    for (final p in progress) {
      if ((p.streakCount ?? 0) > maxStreak) {
        maxStreak = p.streakCount ?? 0;
      }
    }
    return maxStreak;
  }

  /// Returns the last [limit] progress entries sorted newest-first.
  List<Progress> getRecentActivity(List<Progress> progress, {int limit = 5}) {
    final sorted = List<Progress>.from(progress)
      ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
    return sorted.take(limit).toList();
  }

  /// Returns a map of Track → count of completed lessons.
  /// Uses lessonId prefix convention or falls back to a lookup.
  Future<Map<String, int>> getProgressCountByType(
    List<Progress> progress,
  ) async {
    final counts = <String, int>{};
    for (final p in progress) {
      // Attempt to look up the lesson to get its track name
      final lesson = await lessonRepository.getLessonById(p.lessonId);
      final label = (lesson?.track ?? trackFromId(p.lessonId))?.name ?? 'Other';
      counts[label] = (counts[label] ?? 0) + 1;
    }
    return counts;
  }

  /// Some titles were stored using workbook numbers before series prefixes.
  static Track? trackFromId(String lessonId) {
    if (lessonId.startsWith('lesson_') || lessonId.startsWith('search')) {
      return Track.search;
    }
    if (lessonId.startsWith('answer')) return Track.answer;
    if (lessonId.startsWith('beginners')) return Track.beginners;
    if (lessonId.startsWith('primary') ||
        RegExp(r'^\d+[a-e]$').hasMatch(lessonId)) {
      return Track.primaryPals;
    }
    if (lessonId.startsWith('discovery')) return Track.discovery;
    if (lessonId.startsWith('daybreak')) return Track.daybreak;
    return null;
  }

  int _calculateStreak(List<Progress> progress, DateTime relativeTo) {
    if (progress.isEmpty) return 0;

    final sorted = progress.toList()
      ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
    final uniqueDays =
        sorted
            .map(
              (p) => DateTime(
                p.completedAt.year,
                p.completedAt.month,
                p.completedAt.day,
              ),
            )
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));

    var streak = 0;
    var currentDay = DateTime(
      relativeTo.year,
      relativeTo.month,
      relativeTo.day,
    );

    for (final day in uniqueDays) {
      if (day == currentDay) {
        streak++;
        currentDay = currentDay.subtract(const Duration(days: 1));
      } else if (day.isAfter(currentDay)) {
        continue;
      } else {
        break;
      }
    }

    return streak;
  }
}
