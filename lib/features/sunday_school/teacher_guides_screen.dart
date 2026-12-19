import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/data/providers/app_refresh_providers.dart';
import 'package:afc_studymate/data/repositories/lesson_pdf_repository.dart';
import 'package:afc_studymate/data/repositories/lesson_repository.dart';
import 'package:afc_studymate/widgets/design_system_widgets.dart';
import 'package:afc_studymate/widgets/lesson_content.dart';
import 'package:afc_studymate/widgets/pdf_viewer_screen.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

typedef _Guide = ({Lesson lesson, LessonPdfDocument doc, bool current});
final AutoDisposeFutureProvider<List<_Guide>>
_guides = FutureProvider.autoDispose<List<_Guide>>((ref) async {
  ref.watch(appDataRefreshTickProvider);
  final repository = ref.watch(lessonRepositoryProvider);
  final files = ref.watch(lessonPdfRepositoryProvider);
  final rows = <_Guide>[];
  for (final track in [
    Track.search,
    Track.answer,
    Track.primaryPals,
    Track.discovery,
    Track.beginners,
  ]) {
    final current = track == Track.discovery
        ? await repository.getDiscoveryLesson()
        : await repository.getCurrentSundayLesson(track);
    for (final lesson in await repository.getLessonsForTrack(track)) {
      final doc = files.teacherGuideForLesson(lesson);
      if (doc != null) {
        rows.add((lesson: lesson, doc: doc, current: lesson.id == current?.id));
      }
    }
  }
  return [...rows.where((r) => r.current), ...rows.where((r) => !r.current)];
});

class TeacherGuidesScreen extends ConsumerStatefulWidget {
  const TeacherGuidesScreen({super.key});
  static const String routeName = 'teacherGuides';
  @override
  ConsumerState<TeacherGuidesScreen> createState() => _GuideState();
}

class _GuideState extends ConsumerState<TeacherGuidesScreen> {
  Track? _track;
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Teacher guides')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: ref
                .watch(_guides)
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Center(
                    child: TextButton(
                      onPressed: () => ref.invalidate(_guides),
                      child: const Text('Retry loading guides'),
                    ),
                  ),
                  data: (all) {
                    final rows = all
                        .where(
                          (r) =>
                              (_track == null || _track == r.lesson.track) &&
                              [
                                r.lesson.title,
                                lessonNumber(r.lesson),
                                ...r.lesson.bibleReferences.map(
                                  (b) => b.displayText,
                                ),
                              ].join(' ').toLowerCase().contains(_query),
                        )
                        .toList();
                    return CustomScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                TextField(
                                  decoration: const InputDecoration(
                                    prefixIcon: Icon(Icons.search),
                                    hintText: 'Lesson, title or Scripture',
                                  ),
                                  onChanged: (s) => setState(
                                    () => _query = s.toLowerCase().trim(),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      for (final t in <Track?>[
                                        null,
                                        ...all
                                            .map((r) => r.lesson.track)
                                            .toSet(),
                                      ])
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 8,
                                          ),
                                          child: ChoiceChip(
                                            label: Text(
                                              t?.label ?? 'All series',
                                            ),
                                            selected: t == _track,
                                            onSelected: (_) =>
                                                setState(() => _track = t),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                if (_track == null ||
                                    _track == Track.search ||
                                    _track == Track.answer)
                                  Text(
                                    'Search and Answer use the same teacher guide.',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (rows.isEmpty)
                          const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Text('No matching guides.'),
                            ),
                          ),
                        SliverList.builder(
                          itemCount: rows.length,
                          itemBuilder: (c, i) {
                            final row = rows[i];
                            final l = row.lesson;
                            return ListTile(
                              tileColor: row.current
                                  ? colors.primaryContainer.withValues(
                                      alpha: .3,
                                    )
                                  : null,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 5,
                              ),
                              leading: Icon(
                                row.current
                                    ? Icons.auto_stories
                                    : Icons.picture_as_pdf_outlined,
                                color: colors.primary,
                              ),
                              title: Text(
                                l.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                [
                                  if (row.current) 'This week',
                                  l.track.label,
                                  'Lesson ${lessonNumber(l)}',
                                ].join(' · '),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => context.pushNamed(
                                PdfViewerScreen.routeName,
                                extra: l,
                                queryParameters: {
                                  'path': row.doc.path,
                                  'title': row.doc.title,
                                  'page': '${row.doc.initialPage ?? 1}',
                                },
                              ),
                            );
                          },
                        ),
                      ],
                    );
                  },
                ),
          ),
        ),
      ),
    );
  }
}
