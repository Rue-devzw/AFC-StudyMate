import 'dart:async';

import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/data/providers/app_refresh_providers.dart';
import 'package:afc_studymate/data/providers/progress_providers.dart';
import 'package:afc_studymate/data/providers/user_providers.dart';
import 'package:afc_studymate/data/repositories/lesson_repository.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:afc_studymate/features/sunday_school/study_library_screen.dart';
import 'package:afc_studymate/widgets/design_system_widgets.dart';
import 'package:afc_studymate/widgets/linked_verse.dart';
import 'package:afc_studymate/widgets/retry_error_card.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

typedef _Reading = ({
  Track track,
  Lesson? lesson,
  bool scheduled,
  bool studied,
});
final _readingsProvider = FutureProvider<List<_Reading>>((ref) async {
  final now = DateTime.now();
  final refresh = Timer(
    DateTime(now.year, now.month, now.day + 1).difference(now),
    ref.invalidateSelf,
  );
  ref.onDispose(refresh.cancel);
  ref.watch(appDataRefreshTickProvider);
  ref.watch(publishedCalendarRevisionProvider);
  final repo = ref.watch(lessonRepositoryProvider);
  final profileFuture = ref.watch(userProfileProvider.future);
  final history = ref.watch(userProgressProvider(localUserId).future);
  final profile = await profileFuture;
  final completed = (await history).map((row) => row.lessonId).toSet();
  final tracks = {profile.targetTrack, ...profile.effectiveFollowedTracks};
  final readings = <_Reading>[];
  for (final track in tracks) {
    final current = await switch (track) {
      Track.discovery => repo.getDiscoveryLesson(),
      Track.daybreak => repo.getDaybreakLesson(),
      _ => repo.getCurrentSundayLesson(track),
    };
    final library = current == null
        ? await repo.getLessonsForTrack(track)
        : <Lesson>[];
    final lesson =
        current ??
        library.where((l) => !completed.contains(l.id)).firstOrNull ??
        library.firstOrNull;
    readings.add((
      track: track,
      lesson: lesson,
      scheduled: current != null,
      studied: completed.contains(lesson?.id),
    ));
  }
  return readings;
});

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});
  static const routeName = 'today';
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final readings = ref.watch(_readingsProvider);
    Future<void> refresh() async {
      try {
        final cloud = await ref.read(systemCloudProvider.future);
        await cloud?.refreshCalendar();
        if (context.mounted) ref.invalidate(_readingsProvider);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Unable to refresh the calendar. Your library is available offline.',
              ),
            ),
          );
        }
      }
    }

    return Scaffold(
      appBar: AppBar(
        leading: Icon(
          Icons.auto_stories_rounded,
          color: theme.colorScheme.primary,
        ),
        titleSpacing: 0,
        title: const Text('AFM SEAR StudyMate', style: TextStyle(fontSize: 18)),
        actions: [
          IconButton(
            tooltip: 'Switch profile',
            onPressed: () => context.push('/profiles'),
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 850),
            child: readings.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => RetryErrorCard(
                message: 'Could not open your readings.',
                onRetry: () => ref.invalidate(_readingsProvider),
              ),
              data: (rows) => ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 40),
                children: [
                  Text(
                    DateFormat('EEEE, d MMMM').format(DateTime.now()),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Today’s study',
                    style: theme.textTheme.headlineLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: 18),
                  _Feature(rows.first),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Your week',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => context.push('/study-library'),
                        child: const Text('Study library'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final row in rows.skip(1))
                    _Shortcut(
                      icon: row.track == Track.daybreak
                          ? Icons.wb_twilight
                          : row.track == Track.discovery
                          ? Icons.explore_outlined
                          : Icons.menu_book_outlined,
                      title: switch (row.track) {
                        Track.daybreak => 'Daybreak · Daily',
                        Track.discovery => 'Discovery · Wednesday evening',
                        _ => '${row.track.label} · Sunday',
                      },
                      detail: row.lesson == null
                          ? 'Browse lessons'
                          : '${row.scheduled ? "" : "Suggested · "}${row.lesson!.title}',
                      onTap: () => row.lesson == null
                          ? context.push('/study-library')
                          : openStudyLesson(context, row.lesson!),
                    ),
                  _Shortcut(
                    icon: Icons.history,
                    title: 'Catch-up',
                    detail: 'Review missed readings from your series',
                    onTap: () => context.push('/catch-up'),
                  ),
                  _Shortcut(
                    icon: Icons.bookmark_outline,
                    title: 'Memory verses',
                    detail: 'Practise your saved Scripture',
                    onTap: () => context.pushNamed('memoryVerses'),
                  ),
                  _Shortcut(
                    icon: Icons.church_outlined,
                    title: 'Churches and classes',
                    detail: 'Find a local class and meeting time',
                    onTap: () => context.push('/churches'),
                  ),
                  if (ref.watch(systemCloudProvider).valueOrNull != null)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.sync),
                      label: const Text('Sync my study'),
                      onPressed: () async {
                        try {
                          await ref
                              .read(systemCloudProvider)
                              .valueOrNull
                              ?.sync();
                          if (!context.mounted) return;
                          ref.read(appDataRefreshTickProvider.notifier).state++;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Study history synced.'),
                            ),
                          );
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Could not sync. $e')),
                            );
                          }
                        }
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature(this.row);
  final _Reading row;
  @override
  Widget build(BuildContext context) {
    final lesson = row.lesson;
    final now = DateTime.now();
    final sunday = DateUtils.addDaysToDate(now, 7 - now.weekday);
    final number = row.track == Track.search || row.track == Track.answer
        ? lesson?.displayNumber
        : null;
    final theme = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        image: const DecorationImage(
          image: AssetImage('assets/images/bg_dashboard.png'),
          fit: BoxFit.cover,
          alignment: Alignment.centerRight,
          colorFilter: ColorFilter.mode(Color(0x33112e26), BlendMode.darken),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            colors: [Color(0xfa112f28), Color(0xe8112f28), Color(0x88112f28)],
            stops: [0, .45, 1],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SUNDAY SCHOOL   /   ${row.track.label.toUpperCase()}',
              style: theme.labelMedium?.copyWith(
                color: const Color(0xfff4d298),
                letterSpacing: 1.4,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              lesson?.title ?? 'Explore the library',
              style: theme.headlineMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                height: 1.15,
              ),
            ),
            if (lesson != null && lesson.bibleReferences.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  children: [
                    for (final passage in lesson.bibleReferences)
                      LinkedVerse(
                        reference: passage,
                        style: theme.bodyLarge?.copyWith(color: Colors.white),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            Text(
              row.scheduled
                  ? 'Sunday ${DateFormat('d MMMM').format(sunday)}${number == null ? '' : ' · Lesson $number'}'
                  : 'Suggested reading from your main series',
              style: theme.bodyMedium?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xfff6dbab),
                foregroundColor: const Color(0xff17352e),
              ),
              onPressed: () => lesson == null
                  ? context.push('/study-library')
                  : openStudyLesson(context, lesson),
              label: Text(
                lesson == null
                    ? 'Browse lessons'
                    : row.studied
                    ? 'Revisit lesson'
                    : 'Read lesson',
              ),
              icon: const Icon(Icons.arrow_forward_rounded),
              iconAlignment: IconAlignment.end,
            ),
          ],
        ),
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: scheme.primaryContainer,
          foregroundColor: scheme.onPrimaryContainer,
          child: Icon(icon),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(detail),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
