import 'dart:async';

import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/user_profile.dart';
import 'package:afc_studymate/data/services/notification_service.dart';
import 'package:afc_studymate/features/onboarding/onboarding_providers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final onboardingControllerProvider =
    StateNotifierProvider<OnboardingController, OnboardingState>((ref) {
      return OnboardingController(
        database: ref.read(appDatabaseProvider),
        notificationService: ref.read(notificationServiceProvider),
        onCompleted: () {
          ref.read(onboardingCompletedProvider.notifier).state = true;
        },
      );
    });

class OnboardingState {
  const OnboardingState({
    this.name = '',
    this.role = Role.learner,
    this.track = Track.beginners,
    this.translation = Translation.kjv,
    this.sundayReminder = false,
    this.discoveryReminder = false,
    this.dailyReminder = false,
    this.completed = false,
  });

  final String name;
  final Role role;
  final Track track;
  final Translation translation;
  final bool sundayReminder;
  final bool discoveryReminder;
  final bool dailyReminder;
  final bool completed;

  OnboardingState copyWith({
    String? name,
    Role? role,
    Track? track,
    Translation? translation,
    bool? sundayReminder,
    bool? discoveryReminder,
    bool? dailyReminder,
    bool? completed,
  }) {
    return OnboardingState(
      name: name ?? this.name,
      role: role ?? this.role,
      track: track ?? this.track,
      translation: translation ?? this.translation,
      sundayReminder: sundayReminder ?? this.sundayReminder,
      discoveryReminder: discoveryReminder ?? this.discoveryReminder,
      dailyReminder: dailyReminder ?? this.dailyReminder,
      completed: completed ?? this.completed,
    );
  }
}

class OnboardingController extends StateNotifier<OnboardingState> {
  OnboardingController({
    required this.database,
    required this.notificationService,
    this.onCompleted,
  }) : super(const OnboardingState());

  final AppDatabase database;
  final NotificationService notificationService;
  final void Function()? onCompleted;

  void updateName(String name) => state = state.copyWith(name: name);

  void updateRole(Role role) => state = state.copyWith(role: role);

  void updateTrack(Track track) => state = state.copyWith(track: track);

  void updateTranslation(Translation translation) =>
      state = state.copyWith(translation: translation);

  void toggleSunday(bool value) =>
      state = state.copyWith(sundayReminder: value);

  void toggleDiscovery(bool value) =>
      state = state.copyWith(discoveryReminder: value);

  void toggleDaily(bool value) => state = state.copyWith(dailyReminder: value);

  Future<void> complete() async {
    if (state.completed) {
      return;
    }

    final snapshot = state;
    state = state.copyWith(completed: true);
    onCompleted?.call();

    unawaited(_finalizeSetup(snapshot));
  }

  Future<void> _finalizeSetup(OnboardingState snapshot) async {
    await _persistPreferences(snapshot);

    final profile = UserProfile(
      userId: 'local_user',
      name: snapshot.name.isEmpty ? 'Learner' : snapshot.name,
      role: snapshot.role,
      targetTrack: snapshot.track,
      translation: snapshot.translation,
      followedTracks: [snapshot.track, Track.daybreak, Track.discovery],
      followedSince: {for (final t in [snapshot.track, Track.daybreak, Track.discovery]) t.name: DateTime.now().toIso8601String()},
      showTeacherGuides: snapshot.role == Role.teacher,
    );

    try {
      await database.upsertProfile(profile).timeout(const Duration(seconds: 8));

      // Keep loose settings for compatibility.
      await database.upsertSetting('role', snapshot.role.name);
      await database.upsertSetting('track', snapshot.track.name);
      await database.upsertSetting('translation', snapshot.translation.name);
      await database.upsertSetting(
        'daily_reminder_enabled',
        snapshot.dailyReminder.toString(),
      );
      await database.upsertSetting(
        'sunday_reminder_enabled',
        snapshot.sundayReminder.toString(),
      );
      await database.upsertSetting(
        'discovery_reminder_enabled',
        snapshot.discoveryReminder.toString(),
      );
    } catch (_) {
      // Setup persistence should not block app entry.
    }

    final hasAnyReminder =
        snapshot.dailyReminder ||
        snapshot.sundayReminder ||
        snapshot.discoveryReminder;
    if (!hasAnyReminder) {
      return;
    }

    try {
      final granted = await notificationService.requestPermission().timeout(
        const Duration(seconds: 8),
      );
      if (!granted) {
        return;
      }

      if (snapshot.dailyReminder) {
        await notificationService.scheduleDaily(hour: 6, minute: 0);
      } else {
        await notificationService.cancelDaily();
      }
      if (snapshot.sundayReminder) {
        await notificationService.scheduleWeeklySundayReminder(
          hour: 8,
          minute: 0,
        );
      } else {
        await notificationService.cancelWeeklySundayReminder();
      }
      if (snapshot.discoveryReminder) {
        await notificationService.scheduleWeeklyDiscoveryReminder(
          hour: 18,
          minute: 0,
        );
      } else {
        await notificationService.cancelWeeklyDiscoveryReminder();
      }
    } catch (_) {
      // Notifications are best effort and non-blocking.
    }
  }

  Future<void> _persistPreferences(OnboardingState snapshot) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('hasCompletedSetup', true);
      await prefs.setBool('reminder_enabled', snapshot.dailyReminder);
      await prefs.setInt('reminder_hour', 6);
      await prefs.setInt('reminder_minute', 0);
      await prefs.setBool('sunday_reminder_enabled', snapshot.sundayReminder);
      await prefs.setInt('sunday_reminder_hour', 8);
      await prefs.setInt('sunday_reminder_minute', 0);
      await prefs.setBool(
        'discovery_reminder_enabled',
        snapshot.discoveryReminder,
      );
      await prefs.setInt('discovery_reminder_hour', 18);
      await prefs.setInt('discovery_reminder_minute', 0);
    } catch (_) {
      // Preference writes are best effort and must not block app entry.
    }
  }
}
