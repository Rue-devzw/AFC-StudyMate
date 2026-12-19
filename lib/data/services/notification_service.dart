import 'dart:convert';

import 'package:afc_studymate/app_router.dart';
import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/providers/app_refresh_providers.dart';
import 'package:afc_studymate/data/repositories/lesson_repository.dart';
import 'package:afc_studymate/data/services/profile_lock_service.dart';
import 'package:afc_studymate/data/services/schedule_service.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:logger/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService(
    database: ref.read(appDatabaseProvider),
    onProfileChanged: () {
      ref.read(profileUnlockedProvider.notifier).state = false;
      ref.read(appDataRefreshTickProvider.notifier).state++;
    },
  );
});

class NotificationService {
  NotificationService({this.database, this.onProfileChanged});
  final AppDatabase? database;
  final void Function()? onProfileChanged;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();
  final Logger _logger = Logger();

  static const String _channelId = 'studymate_reminders';
  static const String _channelName = 'Daily Reminders';
  static const String _androidIcon = '@drawable/ic_stat_notify';
  static const int _dailyReminderId = 0;
  static const int _sundayReminderId = 1;
  static const int _discoveryReminderId = 2;

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: 'Daily study and devotion reminders',
      importance: Importance.high,
      priority: Priority.high,
      icon: _androidIcon,
    ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    ),
  );

  Future<void> initialise() async {
    const initSettings = InitializationSettings(
      android: AndroidInitializationSettings(_androidIcon),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    try {
      await _notifications.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload != null && payload.isNotEmpty) {
            _logger.i('Notification tapped: $payload');
            if (payload.startsWith('{')) {
              final data = jsonDecode(payload) as Map<String, dynamic>;
              database?.switchProfile(data['profileId'] as String).then((_) {
                onProfileChanged?.call();
                rootNavigatorKey.currentContext?.go(data['route'] as String);
              });
            } else {
              rootNavigatorKey.currentContext?.go(payload);
            }
          }
        },
      );
    } catch (error, stackTrace) {
      _logger.w(
        'Notification initialise failed. Continuing without notifications.',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<bool> requestPermission() async {
    final android = _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final ios = _notifications
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();

    final androidGranted =
        await android?.requestNotificationsPermission() ?? true;
    final iosGranted =
        await ios?.requestPermissions(alert: true, badge: true, sound: true) ??
        true;

    return androidGranted && iosGranted;
  }

  /// Schedule a daily repeating reminder at [hour]:[minute] local time.
  Future<void> scheduleDaily({
    required int hour,
    required int minute,
    String title = 'AFM SEAR StudyMate',
    String body = 'Time for your daily devotion and study! 📖',
  }) async {
    if (database != null) {
      await _schedulePublished(Track.daybreak, hour, minute);
      return;
    }
    await _notifications.cancel(id: _dailyReminderId);

    final now = tz.TZDateTime.now(tz.local);
    var scheduledDate = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    if (scheduledDate.isBefore(now)) {
      scheduledDate = scheduledDate.add(const Duration(days: 1));
    }

    await _notifications.zonedSchedule(
      id: _dailyReminderId,
      scheduledDate: scheduledDate,
      notificationDetails: _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: title,
      body: body,
      matchDateTimeComponents: DateTimeComponents.time,
    );
    _logger.i('Daily reminder scheduled at $hour:$minute');
  }

  /// Schedule a weekly Sunday School reminder.
  Future<void> scheduleWeeklySundayReminder({
    required int hour,
    required int minute,
  }) async {
    if (database != null) {
      final p = await database!.getProfile(database!.activeProfileId);
      await _schedulePublished(p?.targetTrack ?? Track.search, hour, minute);
      return;
    }
    await _scheduleWeeklyReminder(
      id: _sundayReminderId,
      weekday: DateTime.sunday,
      hour: hour,
      minute: minute,
      title: 'Sunday School Today!',
      body: 'Your weekly lesson is ready. Tap to study! 🎓',
    );
    _logger.i('Weekly Sunday reminder scheduled at $hour:$minute');
  }

  Future<void> scheduleWeeklyDiscoveryReminder({
    required int hour,
    required int minute,
  }) async {
    if (database != null) {
      await _schedulePublished(Track.discovery, hour, minute);
      return;
    }
    await _scheduleWeeklyReminder(
      id: _discoveryReminderId,
      weekday: DateTime.wednesday,
      hour: hour,
      minute: minute,
      title: 'Discovery Reminder',
      body: 'Your mid-week Discovery lesson is ready. Tap to reflect.',
    );
    _logger.i('Weekly Discovery reminder scheduled at $hour:$minute');
  }

  Future<void> _scheduleWeeklyReminder({
    required int id,
    required int weekday,
    required int hour,
    required int minute,
    required String title,
    required String body,
  }) async {
    await _notifications.cancel(id: id);
    final now = tz.TZDateTime.now(tz.local);
    var scheduledDate = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    while (scheduledDate.weekday != weekday) {
      scheduledDate = scheduledDate.add(const Duration(days: 1));
    }
    if (scheduledDate.isBefore(now)) {
      scheduledDate = scheduledDate.add(const Duration(days: 7));
    }

    await _notifications.zonedSchedule(
      id: id,
      scheduledDate: scheduledDate,
      notificationDetails: _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: title,
      body: body,
      matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
    );
  }

  Future<void> cancelAll() async {
    if (database != null) {
      await _cancelProfile();
      return;
    }
    await _notifications.cancelAll();
    _logger.i('All notifications cancelled');
  }

  Future<void> cancelDaily() async {
    if (database != null) {
      await _cancelProfile(track: Track.daybreak);
      return;
    }
    await _notifications.cancel(id: _dailyReminderId);
    _logger.i('Daily reminder cancelled');
  }

  Future<void> cancelWeeklySundayReminder() async {
    if (database != null) {
      final p = await database!.getProfile(database!.activeProfileId);
      await _cancelProfile(track: p?.targetTrack ?? Track.search);
      return;
    }
    await _notifications.cancel(id: _sundayReminderId);
    _logger.i('Weekly Sunday reminder cancelled');
  }

  Future<void> cancelWeeklyDiscoveryReminder() async {
    if (database != null) {
      await _cancelProfile(track: Track.discovery);
      return;
    }
    await _notifications.cancel(id: _discoveryReminderId);
    _logger.i('Weekly Discovery reminder cancelled');
  }

  Future<void> rearmReminders() async {
    if (database == null) return;
    final prefs = await SharedPreferences.getInstance();
    final id = database!.activeProfileId;
    String key(String value) =>
        id == 'local_user' ? value : 'profile:$id:$value';
    final profile = await database!.getProfile(id);
    if (profile == null) return;
    // A different main series must not leave the old Sunday's alerts behind.
    if (prefs.getBool(key('sunday_reminder_enabled')) ?? false) {
      await _cancelProfile(sundayExcept: profile.targetTrack);
    }
    for (final pair in [
      (Track.daybreak, 'reminder'),
      (profile.targetTrack, 'sunday_reminder'),
      (Track.discovery, 'discovery_reminder'),
    ]) {
      if (prefs.getBool(key('${pair.$2}_enabled')) ?? false) {
        await _schedulePublished(
          pair.$1,
          prefs.getInt(key('${pair.$2}_hour')) ?? 6,
          prefs.getInt(key('${pair.$2}_minute')) ?? 0,
        );
      }
    }
  }

  Future<void> _cancelProfile({Track? track, Track? sundayExcept}) async {
    final id = database!.activeProfileId;
    for (final pending in await _notifications.pendingNotificationRequests()) {
      final payload = pending.payload;
      if (payload == null || !payload.startsWith('{')) continue;
      final data = jsonDecode(payload) as Map<String, dynamic>;
      if (sundayExcept != null &&
          [
            Track.daybreak.name,
            Track.discovery.name,
            sundayExcept.name,
          ].contains(data['track'])) {
        continue;
      }
      if (data['profileId'] == id &&
          (track == null || data['track'] == track.name)) {
        await _notifications.cancel(id: pending.id);
      }
    }
  }

  Future<void> _schedulePublished(Track track, int hour, int minute) async {
    await _cancelProfile(track: track);
    if (database!.activeProfileId == 'local_user') {
      await _notifications.cancel(
        id: track == Track.daybreak
            ? 0
            : track == Track.discovery
            ? 2
            : 1,
      );
    }
    final db = database!;
    final profile = await db.getProfile(db.activeProfileId);
    if (profile == null || !profile.effectiveFollowedTracks.contains(track)) {
      return;
    }
    final rows = await PublishedCalendar(db).effectiveEntries();
    final now = tz.TZDateTime.now(tz.local);
    for (final row in rows) {
      if (row['series'] != track.name) continue;
      final date = DateTime.parse(row['study_date'] as String);
      final offset = track == Track.daybreak
          ? 0
          : track == Track.discovery
          ? 2
          : 6;
      final meeting = date.add(Duration(days: offset));
      final when = tz.TZDateTime(
        tz.local,
        meeting.year,
        meeting.month,
        meeting.day,
        hour,
        minute,
      );
      if (when.isBefore(now) || when.difference(now).inDays > 30) continue;
      final lesson = await LessonRepository(
        database: db,
        scheduleService: ScheduleService(),
      ).getLessonById(row['lesson_id'] as String);
      if (lesson == null) continue;
      final bytes = sha256
          .convert(
            utf8.encode('${profile.userId}|${track.name}|${row['study_date']}'),
          )
          .bytes;
      final id =
          ((bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3]) &
          0x7fffffff;
      final route = track == Track.daybreak
          ? '/daybreak/${meeting.toIso8601String()}?lessonId=${lesson.id}'
          : track == Track.discovery
          ? '/discovery?lessonId=${lesson.id}'
          : '/home/sunday-school/lessons/${lesson.id}';
      await _notifications.zonedSchedule(
        id: id,
        scheduledDate: when,
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: '${profile.name} · ${lesson.title}',
        body: 'Your study reminder',
        payload: jsonEncode({
          'profileId': profile.userId,
          'track': track.name,
          'route': route,
        }),
      );
    }
  }
}
