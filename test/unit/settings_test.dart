import 'package:afc_studymate/app_router.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/providers/user_providers.dart';
import 'package:afc_studymate/data/services/progress_service.dart';
import 'package:afc_studymate/features/onboarding/onboarding_providers.dart';
import 'package:afc_studymate/features/profile/profile_screen.dart';
import 'package:afc_studymate/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'profile history recognises workbook identifiers from earlier versions',
    () {
      expect(ProgressService.trackFromId('lesson_32'), Track.search);
      expect(ProgressService.trackFromId('1a'), Track.primaryPals);
      expect(ProgressService.trackFromId('36e'), Track.primaryPals);
      expect(ProgressService.trackFromId('other-id'), isNull);
    },
  );

  test('changing main series preserves the gap between follow periods', () {
    final first = defaultUserProfile.setFollowing(
      Track.answer,
      true,
      now: DateTime(2026),
    );
    final left = first.setFollowing(
      Track.answer,
      false,
      now: DateTime(2026, 2),
    );
    final main = left
        .setFollowing(Track.answer, true, now: DateTime(2026, 3))
        .copyWith(targetTrack: Track.answer);
    expect(main.periodsFor(Track.answer), [
      {'start': '2026-01-01', 'end': '2026-02-01'},
      {'start': '2026-03-01'},
    ]);
    expect(main.setFollowing(Track.answer, false), main);
    expect(main.effectiveFollowedTracks, contains(Track.search));
  });

  Widget app(Widget page) => ProviderScope(
    overrides: [
      userProfileProvider.overrideWith(
        (ref) async =>
            defaultUserProfile.copyWith(userId: 'other', name: 'Ruth'),
      ),
    ],
    child: MaterialApp(home: page),
  );

  testWidgets('settings groups keep controls on their own pages', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(app(const SettingsScreen()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Ruth · Learner'), 180);
    expect(find.text('Ruth · Learner'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Study series'), -180);
    expect(find.text('Study series'), findsOneWidget);
    expect(find.text('Show teacher guides'), findsNothing);
    expect(find.byType(Slider), findsNothing);
    await tester.pumpWidget(app(const SeriesSettings()));
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNWidgets(6));
    expect(find.text('Main series'), findsOneWidget);
    expect(find.text('Show teacher guides'), findsNothing);
    await tester.pumpWidget(app(const SeriesSettings(reader: true)));
    await tester.pumpAndSettle();
    expect(find.text('Show teacher guides'), findsOneWidget);
    await tester.tap(find.text('Use device narration'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('other:audio_preference'), 'device');
    expect(prefs.getString('local_user:audio_preference'), isNull);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('reminder switches use the active profile’s saved values', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'reminder_enabled': true,
      'profile:other:discovery_reminder_enabled': true,
    });
    await tester.pumpWidget(
      app(const SettingsDetail(section: SettingsSection.reminders)),
    );
    await tester.pumpAndSettle();
    final switches = tester.widgetList<SwitchListTile>(
      find.byType(SwitchListTile),
    );
    expect(switches.map((w) => w.value), [false, false, true]);
  });

  testWidgets('display controls fit narrow screens and large text', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        const MediaQuery(
          data: MediaQueryData(
            size: Size(320, 720),
            textScaler: TextScaler.linear(1.6),
          ),
          child: SettingsDetail(section: SettingsSection.appearance),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings route opens each shelf and returns to the same menu', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        onboardingCompletedProvider.overrideWith((ref) => true),
        userProfileProvider.overrideWith((ref) async => defaultUserProfile),
      ],
    );
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider)..go('/settings');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/home/settings');
    for (final title in [
      'Study series',
      'Lesson reader',
      'Reminders',
      'Appearance',
      'Backgrounds',
      'Privacy & licences',
    ]) {
      final tile = find.widgetWithText(ListTile, title);
      await tester.scrollUntilVisible(
        tile,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      if (tile.hitTestable().evaluate().isEmpty) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -190));
        await tester.pumpAndSettle();
      }
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, title), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
    }
  });
}
