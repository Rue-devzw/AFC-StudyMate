import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/features/bible/bible_screen.dart';
import 'package:afc_studymate/features/daybreak/daybreak_screen.dart';
import 'package:afc_studymate/features/discovery/discovery_archive_screen.dart';
import 'package:afc_studymate/features/discovery/discovery_screen.dart';
import 'package:afc_studymate/features/home/home_shell.dart';
import 'package:afc_studymate/features/journal/journal_screen.dart';
import 'package:afc_studymate/features/memory_verse/memory_verse_screen.dart';
import 'package:afc_studymate/features/onboarding/onboarding_providers.dart';
import 'package:afc_studymate/features/onboarding/onboarding_screen.dart';
import 'package:afc_studymate/features/profile/church_directory_screen.dart';
import 'package:afc_studymate/features/profile/device_profiles_screen.dart';
import 'package:afc_studymate/features/profile/profile_screen.dart';
import 'package:afc_studymate/features/settings/settings_screen.dart';
import 'package:afc_studymate/features/sunday_school/all_lessons/sunday_school_all_lessons_screen.dart';
import 'package:afc_studymate/features/sunday_school/all_lessons/sunday_school_lesson_detail_screen.dart';
import 'package:afc_studymate/features/sunday_school/search/lesson_search_screen.dart';
import 'package:afc_studymate/features/sunday_school/study_downloads_screen.dart';
import 'package:afc_studymate/features/sunday_school/study_library_screen.dart';
import 'package:afc_studymate/features/sunday_school/sunday_school_screen.dart';
import 'package:afc_studymate/features/sunday_school/teacher_guides_screen.dart';
import 'package:afc_studymate/features/today/today_screen.dart';
import 'package:afc_studymate/widgets/pdf_viewer_screen.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

final appRouterProvider = Provider<GoRouter>((ref) {
  final routerRefreshNotifier = _RouterRefreshNotifier();
  ref.listen<bool>(onboardingCompletedProvider, (previous, next) {
    routerRefreshNotifier.refresh();
  });

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: ref.read(onboardingCompletedProvider)
        ? '/home/today'
        : '/onboarding',
    refreshListenable: routerRefreshNotifier,
    redirect: (context, state) {
      final isOnboardingComplete = ref.read(onboardingCompletedProvider);
      final isOnboardingRoute = state.matchedLocation == '/onboarding';

      if (!isOnboardingComplete) {
        return isOnboardingRoute ? null : '/onboarding';
      }

      if (isOnboardingRoute) {
        return '/home/today';
      }

      return null;
    },
    routes: <RouteBase>[
      GoRoute(
        path: '/study-downloads',
        builder: (context, state) => const StudyDownloadsScreen(),
      ),
      GoRoute(
        path: '/study-library',
        builder: (context, state) => const StudyLibraryScreen(),
      ),
      GoRoute(
        path: '/catch-up',
        builder: (context, state) => const StudyLibraryScreen(catchUp: true),
      ),
      GoRoute(
        path: '/churches',
        builder: (context, state) => const ChurchDirectoryScreen(),
      ),
      GoRoute(
        path: '/profiles',
        builder: (context, state) => const DeviceProfilesScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        name: OnboardingScreen.routeName,
        pageBuilder: (context, state) => const NoTransitionPage(
          child: OnboardingScreen(),
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder:
            (
              context,
              state,
              shell,
            ) {
              return HomeShell(shell: shell);
            },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/home/today',
                name: TodayScreen.routeName,
                pageBuilder: (context, state) =>
                    FadeTransitionPage(child: const TodayScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/home/sunday-school',
                name: SundaySchoolScreen.routeName,
                pageBuilder: (context, state) =>
                    FadeTransitionPage(child: const SundaySchoolScreen()),
                routes: <RouteBase>[
                  GoRoute(
                    path: 'all-lessons',
                    name: SundaySchoolAllLessonsScreen.routeName,
                    builder: (context, state) =>
                        const SundaySchoolAllLessonsScreen(),
                  ),
                  GoRoute(
                    path: 'lessons/:lessonId',
                    parentNavigatorKey: rootNavigatorKey,
                    name: SundaySchoolLessonDetailScreen.routeName,
                    builder: (context, state) {
                      final lessonId = state.pathParameters['lessonId'];
                      if (lessonId == null) {
                        return const SundaySchoolAllLessonsScreen();
                      }
                      return SundaySchoolLessonDetailScreen(lessonId: lessonId);
                    },
                  ),
                  GoRoute(
                    path: 'teacher-guides',
                    parentNavigatorKey: rootNavigatorKey,
                    name: TeacherGuidesScreen.routeName,
                    builder: (context, state) => const TeacherGuidesScreen(),
                  ),
                  GoRoute(
                    path: 'search',
                    name: LessonSearchScreen.routeName,
                    builder: (context, state) => const LessonSearchScreen(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/home/journal',
                name: JournalScreen.routeName,
                pageBuilder: (context, state) =>
                    FadeTransitionPage(child: const JournalScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/home/bible',
                name: BibleScreen.routeName,
                pageBuilder: (context, state) {
                  final params = state.uri.queryParameters;
                  final chapter = int.tryParse(params['chapter'] ?? '');
                  final verse = int.tryParse(params['verse'] ?? '');
                  final translationName = params['translation'];
                  Translation? translation;
                  for (final value in Translation.values) {
                    if (value.name == translationName) {
                      translation = value;
                      break;
                    }
                  }
                  return FadeTransitionPage(
                    child: BibleScreen(
                      key: ValueKey(state.uri.toString()),
                      initialBook: params['book'],
                      initialChapter: chapter,
                      highlightVerse: verse,
                      highlightEnd: int.tryParse(params['endVerse'] ?? ''),
                      highlightChapterEnd: int.tryParse(
                        params['endChapter'] ?? '',
                      ),
                      initialTranslation: translation,
                    ),
                  );
                },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/home/settings',
                name: SettingsScreen.routeName,
                pageBuilder: (context, state) =>
                    FadeTransitionPage(child: const SettingsScreen()),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/settings',
        redirect: (_, _) => '/home/settings',
      ),
      GoRoute(
        path: '/home/profile',
        name: ProfileScreen.routeName,
        builder: (context, state) => const ProfileScreen(),
      ),
      for (final section in SettingsSection.values)
        GoRoute(
          path: '/settings/${section.name}',
          builder: (context, state) => SettingsDetail(section: section),
        ),
      GoRoute(
        path: '/settings/reader',
        builder: (context, state) => const SeriesSettings(reader: true),
      ),
      GoRoute(
        path: '/settings/series',
        builder: (context, state) => const SeriesSettings(),
      ),
      GoRoute(
        path: '/daybreak/:date',
        name: DaybreakScreen.routeName,
        builder: (context, state) {
          final date =
              DateTime.tryParse(state.pathParameters['date'] ?? '') ??
              DateTime.now();
          return DaybreakScreen(
            date: date,
            lessonId: state.uri.queryParameters['lessonId'],
          );
        },
      ),
      GoRoute(
        path: '/discovery',
        name: DiscoveryScreen.routeName,
        builder: (context, state) => DiscoveryScreen(
          lessonId: state.uri.queryParameters['lessonId'],
        ),
      ),
      GoRoute(
        path: '/discovery/archive',
        name: DiscoveryArchiveScreen.routeName,
        builder: (context, state) => const DiscoveryArchiveScreen(),
      ),
      GoRoute(
        path: '/memory-verses',
        name: MemoryVerseScreen.routeName,
        builder: (context, state) => const MemoryVerseScreen(),
      ),
      GoRoute(
        path: '/pdf-viewer',
        name: PdfViewerScreen.routeName,
        builder: (context, state) {
          final pdfPath = state.uri.queryParameters['path'] ?? '';
          final title = state.uri.queryParameters['title'];
          final pageStr = state.uri.queryParameters['page'];
          final initialPage = int.tryParse(pageStr ?? '');
          return PdfViewerScreen(
            pdfPath: pdfPath,
            lesson: state.extra is Lesson ? state.extra! as Lesson : null,
            title: title,
            initialPage: initialPage,
          );
        },
      ),
    ],
  );

  ref.onDispose(() {
    router.dispose();
    routerRefreshNotifier.dispose();
  });
  return router;
});

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

class FadeTransitionPage extends CustomTransitionPage<void> {
  FadeTransitionPage({required super.child})
    : super(
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(
              opacity: animation,
              child: child,
            ),
      );
}
