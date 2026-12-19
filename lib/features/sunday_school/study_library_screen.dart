import 'dart:async';
import 'dart:convert';

import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/data/providers/progress_providers.dart';
import 'package:afc_studymate/data/providers/user_providers.dart';
import 'package:afc_studymate/data/repositories/lesson_repository.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:afc_studymate/widgets/design_system_widgets.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final _currentIdsProvider = FutureProvider<Set<String>>((ref) async {
  ref.watch(publishedCalendarRevisionProvider);
  final now = DateTime.now();
  final timer = Timer(
    DateTime(now.year, now.month, now.day + 1).difference(now),
    ref.invalidateSelf,
  );
  ref.onDispose(timer.cancel);
  final day = DateTime.utc(now.year, now.month, now.day);
  final monday = day.subtract(Duration(days: day.weekday - 1));
  final entries = await PublishedCalendar(
    ref.watch(appDatabaseProvider),
  ).effectiveEntries();
  return {
    for (final row in entries)
      if (row['study_date'] ==
          (row['series'] == 'daybreak' ? day : monday)
              .toIso8601String()
              .substring(0, 10))
        row['lesson_id'] as String,
  };
});

final studyLibraryProvider = FutureProvider<List<Lesson>>((ref) async {
  ref.watch(publishedCalendarRevisionProvider);
  final repo = ref.read(lessonRepositoryProvider);
  final rows = <Lesson>[];
  for (final track in Track.values) {
    rows.addAll(await repo.getLessonsForTrack(track));
  }
  return rows
      .where(
        (l) => l.payload.values.any(
          (v) => v is String ? v.trim().isNotEmpty : v is List && v.isNotEmpty,
        ),
      )
      .toList();
});

class StudyLibraryScreen extends ConsumerStatefulWidget {
  const StudyLibraryScreen({
    this.catchUp = false,
    this.embedded = false,
    super.key,
  });
  final bool embedded;
  final bool catchUp;
  @override
  ConsumerState<StudyLibraryScreen> createState() => _LibraryState();
}

class _LibraryState extends ConsumerState<StudyLibraryScreen> {
  String _query = '';
  Track? _track;
  final _searchText = <Lesson, String>{};
  String _searchable(Lesson lesson) => _searchText.putIfAbsent(
    lesson,
    () => [
      lesson.title,
      if (lesson.displayNumber != null) 'Lesson ${lesson.displayNumber}',
      jsonEncode(lesson.payload),
      ...lesson.bibleReferences.map((r) => r.displayText),
    ].join(' ').toLowerCase(),
  );

  Future<Set<String>> _missed() async {
    final db = ref.read(appDatabaseProvider);
    final profile = await ref.read(userProfileProvider.future);
    final completed = (await db.getProgressForUser(
      profile.userId,
    )).map((p) => p.lessonId).toSet();
    final entries = await PublishedCalendar(db).effectiveEntries();
    final today = DateTime.now();
    final monday = DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(Duration(days: today.weekday - 1));
    final missed = <String>{};
    for (final row in entries) {
      final track = Track.values.firstWhere((t) => t.name == row['series']);
      if (!profile.effectiveFollowedTracks.contains(track)) continue;
      bool followedOn(DateTime date) => profile.periodsFor(track).any((period) {
        final start = DateTime.tryParse(period['start'] ?? '');
        if (start == null) return false;
        final day = DateTime(start.year, start.month, start.day);
        final first = track == Track.daybreak
            ? day
            : day.subtract(Duration(days: day.weekday - 1));
        final end = DateTime.tryParse(period['end'] ?? '');
        return !date.isBefore(first) && (end == null || date.isBefore(end));
      });
      final date = DateTime.parse(row['study_date'] as String);
      if (followedOn(date) &&
          date.isBefore(
            track == Track.daybreak
                ? DateTime(today.year, today.month, today.day)
                : monday,
          ) &&
          !completed.contains(row['lesson_id'])) {
        missed.add(row['lesson_id'] as String);
      }
    }
    return missed;
  }

  @override
  Widget build(BuildContext context) {
    final current =
        ref.watch(_currentIdsProvider).valueOrNull ?? const <String>{};
    final main = ref.watch(userProfileProvider).valueOrNull?.targetTrack;
    final complete =
        ref
            .watch(userProgressProvider(localUserId))
            .valueOrNull
            ?.map((p) => p.lessonId)
            .toSet() ??
        <String>{};
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(
                widget.catchUp ? 'Catch up at your pace' : 'Study library',
              ),
              actions: [
                IconButton(
                  tooltip: 'Teacher guides',
                  icon: const Icon(Icons.school_outlined),
                  onPressed: () => context.pushNamed('teacherGuides'),
                ),
                IconButton(
                  tooltip: 'Whole-unit downloads',
                  icon: const Icon(Icons.download),
                  onPressed: () => context.push('/study-downloads'),
                ),
              ],
            ),
      body: Column(
        children: [
          if (widget.embedded)
            ListTile(
              title: const Text('Study library'),
              subtitle: const Text('All six series · Read at your own pace'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Teacher guides',
                    icon: const Icon(Icons.school_outlined),
                    onPressed: () => context.pushNamed('teacherGuides'),
                  ),
                  IconButton(
                    tooltip: 'Downloads',
                    icon: const Icon(Icons.download_outlined),
                    onPressed: () => context.push('/study-downloads'),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              decoration: const InputDecoration(
                labelText: 'Search lesson title, text, or Scripture',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v.toLowerCase()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: DropdownButton<Track?>(
              isExpanded: true,
              value: _track,
              items: [
                const DropdownMenuItem<Track?>(child: Text('All series')),
                ...Track.values.map(
                  (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                ),
              ],
              onChanged: (v) => setState(() => _track = v),
            ),
          ),
          Expanded(
            child: ref
                .watch(studyLibraryProvider)
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(child: Text('$e')),
                  data: (all) => FutureBuilder<Set<String>>(
                    future: widget.catchUp
                        ? _missed()
                        : Future.value(all.map((l) => l.id).toSet()),
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return const Center(
                          child: Text('Could not load your study history.'),
                        );
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final rows = all
                          .where(
                            (l) =>
                                (snapshot.data ?? {}).contains(l.id) &&
                                (_track == null || l.track == _track) &&
                                (_query.isEmpty ||
                                    _searchable(l).contains(_query)),
                          )
                          .toList();
                      if (!widget.catchUp && current.isNotEmpty) {
                        final featured = rows
                            .where((l) => current.contains(l.id))
                            .toList();
                        rows.removeWhere((l) => current.contains(l.id));
                        rows.insertAll(0, [
                          ...featured.where((l) => l.track == main),
                          ...featured.where((l) => l.track != main),
                        ]);
                      }
                      if (rows.isEmpty) {
                        return Center(
                          child: Text(
                            widget.catchUp
                                ? 'No missed readings in your study calendar.'
                                : 'No matching lessons.',
                          ),
                        );
                      }
                      return ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (context, i) {
                          final l = rows[i];
                          return ListTile(
                            selected: current.contains(l.id),
                            title: Text(l.title),
                            leading: Icon(
                              complete.contains(l.id)
                                  ? Icons.check_circle_outline
                                  : Icons.menu_book_outlined,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            subtitle: Text(
                              [
                                if (current.contains(l.id)) 'This week',
                                l.track.label,
                                if ((l.track == Track.search ||
                                        l.track == Track.answer) &&
                                    l.displayNumber != null)
                                  'Lesson ${l.displayNumber}',
                                if (l.bibleReferences.isNotEmpty &&
                                    l.track != Track.daybreak)
                                  l.bibleReferences
                                      .map((r) => r.displayText)
                                      .join(' · '),
                              ].join('   /   '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => openStudyLesson(context, l),
                          );
                        },
                      );
                    },
                  ),
                ),
          ),
        ],
      ),
    );
  }
}

void openStudyLesson(BuildContext context, Lesson lesson) {
  if (lesson.track == Track.daybreak) {
    context.pushNamed(
      'daybreak',
      pathParameters: {'date': DateTime.now().toIso8601String()},
      queryParameters: {'lessonId': lesson.id},
    );
  } else if (lesson.track == Track.discovery) {
    context.pushNamed('discovery', queryParameters: {'lessonId': lesson.id});
  } else {
    context.pushNamed(
      'sundaySchoolLessonDetail',
      pathParameters: {'lessonId': lesson.id},
    );
  }
}
