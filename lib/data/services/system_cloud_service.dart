import 'dart:async';
import 'dart:convert';

import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/bible_ref.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/journal_entry.dart';
import 'package:afc_studymate/data/models/memory_verse.dart';
import 'package:afc_studymate/data/models/note.dart';
import 'package:afc_studymate/data/models/progress.dart';
import 'package:afc_studymate/data/models/user_profile.dart';
import 'package:afc_studymate/data/providers/user_providers.dart';
import 'package:afc_studymate/data/services/notification_service.dart';
import 'package:afc_studymate/data/services/schedule_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

final publishedCalendarRevisionProvider = StateProvider<int>((ref) => 0);

const studyMateWebUrl = String.fromEnvironment(
  'STUDYMATE_WEB_URL',
  defaultValue: 'https://afc-studymate.web.app',
);
const systemUrl = String.fromEnvironment('SUPABASE_URL');
const systemKey = String.fromEnvironment('SUPABASE_ANON_KEY');
final systemCloudProvider = FutureProvider<SystemCloudService?>((ref) async {
  final profile = await ref.watch(userProfileProvider.future);
  if (systemUrl.isEmpty || systemKey.isEmpty) return null;
  final service = SystemCloudService(
    database: ref.read(appDatabaseProvider),
    profileId: profile.userId,
    onCalendarUpdated: () async {
      ref.read(publishedCalendarRevisionProvider.notifier).state++;
      await ref.read(notificationServiceProvider).rearmReminders();
    },
  );
  await service.initialize();
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

class SystemCloudService {
  SystemCloudService({
    required this.database,
    required this.profileId,
    this.onCalendarUpdated,
  });
  final Future<void> Function()? onCalendarUpdated;
  final AppDatabase database;
  final String profileId;
  static const _secure = FlutterSecureStorage();
  final client = SupabaseClient(systemUrl, systemKey);
  StreamSubscription<AuthState>? _auth;
  Future<void> initialize() async {
    final stored = await _secure.read(key: 'system-session:$profileId');
    if (stored != null) {
      try {
        await client.auth.recoverSession(stored);
      } catch (_) {
        await _secure.delete(key: 'system-session:$profileId');
      }
    }
    _auth = client.auth.onAuthStateChange.listen((state) {
      final session = state.session;
      if (session == null) {
        unawaited(_secure.delete(key: 'system-session:$profileId'));
      } else {
        unawaited(
          _secure.write(
            key: 'system-session:$profileId',
            value: jsonEncode(session.toJson()),
          ),
        );
      }
    });
  }

  Future<void> persistSession() async {
    final session = client.auth.currentSession;
    if (session != null) await _staffGuideDefaults();
    if (session == null) {
      await _secure.delete(key: 'system-session:$profileId');
    } else {
      await _secure.write(
        key: 'system-session:$profileId',
        value: jsonEncode(session.toJson()),
      );
    }
  }

  Future<void> _staffGuideDefaults() async {
    final user = client.auth.currentUser;
    if (user == null || database.activeProfileId != profileId) return;
    if (await database.getSetting('guide-preference:$profileId') == 'chosen') {
      return;
    }
    final roles = await Future.wait(
      ['regional_staff', 'church_administrators', 'class_teachers'].map(
        (table) => client.from(table).select('user_id').eq('user_id', user.id),
      ),
    );
    if (!roles.any((r) => r.isNotEmpty)) return;
    final p = await database.getProfile(profileId);
    if (p != null && !p.showTeacherGuides) {
      await database.upsertProfile(p.copyWith(showTeacherGuides: true));
    }
  }

  Future<void> dispose() async {
    await _auth?.cancel();
    await client.dispose();
  }

  Future<String> cloudProfileId() async {
    final key = 'cloud-profile:$profileId';
    final existing = await database.getSetting(key);
    if (existing != null) return existing;
    final id = profileId == 'local_user' ? const Uuid().v4() : profileId;
    await database.upsertSetting(key, id);
    return id;
  }

  Future<List<Map<String, dynamic>>> _allRows(
    String table,
    String columns,
    List<String> order, {
    Map<String, Object> filter = const {},
  }) async {
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += 1000) {
      var selected = client.from(table).select(columns);
      for (final entry in filter.entries) {
        selected = selected.eq(entry.key, entry.value);
      }
      PostgrestTransformBuilder<List<Map<String, dynamic>>> request = selected;
      for (final key in order) {
        request = request.order(key);
      }
      final page = await request.range(offset, offset + 999);
      rows.addAll(page);
      if (page.length < 1000) return rows;
    }
  }

  Future<void> refreshCalendar() async {
    final rows = await _allRows('sear_schedule', '*', ['study_date', 'series']);
    final lessons = await _allRows('lessons', 'content', ['id']);
    await database.upsertSetting(
      'published_lessons',
      jsonEncode(lessons.map((l) => l['content']).toList()),
    );
    await database.upsertSetting('sear_calendar', jsonEncode(rows));
    await onCalendarUpdated?.call();
  }

  String _hash(dynamic value) {
    dynamic sorted(dynamic v) {
      if (v is Map) {
        final keys = v.keys.cast<String>().toList()..sort();
        return {for (final k in keys) k: sorted(v[k])};
      }
      if (v is List) return v.map(sorted).toList();
      if (v is num) return v.toDouble();
      return v;
    }

    return sha256.convert(utf8.encode(jsonEncode(sorted(value)))).toString();
  }

  Future<List<Map<String, dynamic>>> _records() async => [
    for (final p in await database.getProgressForUser(profileId))
      {
        'kind': 'completion',
        'id': p.lessonId,
        'data': {...p.toJson(), 'method': 'reading'},
      },
    for (final n in await database.getAllNotes(profileId))
      {
        'kind': 'note',
        'id': n.id,
        'data': {...n.toJson(), 'title': n.ref.displayText},
      },
    for (final j in await database.getJournalEntries(profileId))
      {
        'kind': 'journal',
        'id': j.id,
        'data': {...j.toJson(), 'text': j.response, 'title': j.prompt},
      },
    for (final v in await database.getMemoryVerses())
      {'kind': 'memoryVerse', 'id': v.id, 'data': v.toJson()},
  ];

  Future<void> _restorePreferences(Map<String, dynamic> data) async {
    if (data['guidePreferenceSet'] == true) {
      await database.upsertSetting('guide-preference:$profileId', 'chosen');
    }
    final current = await database.getProfile(profileId);
    if (current == null) return;
    final following = Map<String, String>.from(data['following'] as Map? ?? {});
    await database.upsertProfile(
      UserProfile.fromJson({
        'userId': profileId,
        'name': data['name'],
        'role': current.role.name,
        'targetTrack': data['main'],
        'translation': data['translation'],
        'showTeacherGuides': data['showGuides'],
        'followedTracks': following.keys.toList(),
        'followedSince': following,
        'followPeriods': data['periods'] ?? <String, dynamic>{},
      }),
    );
    await _restoreDeviceSettings(profileId, data);
  }

  Future<void> _restoreDeviceSettings(
    String id,
    Map<String, dynamic> data,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    String key(String k) => id == 'local_user' ? k : 'profile:$id:$k';
    await prefs.setString(
      key('theme_mode'),
      data['theme'] as String? ?? 'system',
    );
    await prefs.setString(
      '$id:study_colour',
      data['colour'] as String? ?? 'forest',
    );
    await prefs.setDouble(
      '$id:study_text_size',
      (data['textSize'] as num? ?? 1).toDouble(),
    );
    await prefs.setString(
      '$id:audio_preference',
      data['audio'] == 'device' ? 'device' : 'recorded',
    );
    final reminders = data['reminders'] as Map? ?? <String, dynamic>{};
    for (final pair in [
      ('daybreak', 'reminder'),
      (data['main'] as String? ?? 'search', 'sunday_reminder'),
      ('discovery', 'discovery_reminder'),
    ]) {
      final time = reminders[pair.$1] as String?;
      await prefs.setBool(key('${pair.$2}_enabled'), time != null);
      if (time != null) {
        final parts = time.split(':');
        await prefs.setInt(key('${pair.$2}_hour'), int.parse(parts[0]));
        await prefs.setInt(key('${pair.$2}_minute'), int.parse(parts[1]));
      }
    }
  }

  Future<void> sync() async {
    if (database.activeProfileId != profileId) {
      throw StateError('Open this profile before synchronising');
    }
    final user = client.auth.currentUser;
    if (user == null) throw StateError('Sign in to synchronise this profile');
    final previousOwner = await _secure.read(key: 'system-owner:$profileId');
    if (previousOwner != null && previousOwner != user.id) {
      throw StateError('This profile is linked to a different account');
    }
    final id = await cloudProfileId();
    final profile = await database.getProfile(profileId);
    if (profile == null) return;
    final remote = await client
        .from('study_profiles')
        .select()
        .eq('id', id)
        .maybeSingle();
    final prefs = await SharedPreferences.getInstance();
    String prefKey(String k) =>
        profileId == 'local_user' ? k : 'profile:$profileId:$k';
    // Browsers can schedule additional Sunday School series independently.
    final remoteReminders = (remote?['data'] as Map?)?['reminders'] as Map?;
    final reminders = <String, String>{
      for (final track in Track.values)
        if (track != Track.daybreak &&
            track != Track.discovery &&
            track != profile.targetTrack &&
            remoteReminders?[track.name] is String)
          track.name: remoteReminders![track.name] as String,
    };
    for (final pair in [
      ('daybreak', 'reminder'),
      (profile.targetTrack.name, 'sunday_reminder'),
      ('discovery', 'discovery_reminder'),
    ]) {
      if (prefs.getBool(prefKey('${pair.$2}_enabled')) ?? false) {
        reminders[pair.$1] =
            '${(prefs.getInt(prefKey('${pair.$2}_hour')) ?? 6).toString().padLeft(2, '0')}:${(prefs.getInt(prefKey('${pair.$2}_minute')) ?? 0).toString().padLeft(2, '0')}';
      }
    }
    final data = <String, dynamic>{
      'id': id,
      'name': profile.name,
      'main': profile.targetTrack.name,
      'following': {
        for (final t in profile.effectiveFollowedTracks)
          t.name:
              (profile.followedSince[t.name] ??
                      DateTime.now().toIso8601String())
                  .substring(0, 10),
      },
      'periods': {
        for (final t in Track.values)
          t.name: profile
              .periodsFor(t)
              .map(
                (p) => {
                  for (final e in p.entries) e.key: e.value.substring(0, 10),
                },
              )
              .toList(),
      },
      'showGuides': profile.showTeacherGuides,
      'guidePreferenceSet':
          await database.getSetting('guide-preference:$profileId') == 'chosen',
      'translation': profile.translation.name,
      'theme': prefs.getString(prefKey('theme_mode')) ?? 'system',
      'colour': prefs.getString('$profileId:study_colour') ?? 'forest',
      'textSize': prefs.getDouble('$profileId:study_text_size') ?? 1,
      'audio': prefs.getString('$profileId:audio_preference') ?? 'recorded',
      'reminders': reminders,
    };
    final profileMetaKey = 'profile-sync:$profileId';
    final oldMeta = await database.getSetting(profileMetaKey);
    final old = oldMeta == null
        ? <String, dynamic>{}
        : jsonDecode(oldMeta) as Map<String, dynamic>;
    var profileHash = _hash(data);
    int revision;
    if (remote == null) {
      await client.from('study_profiles').insert({
        'id': id,
        'owner_id': user.id,
        'data': data,
      });
      revision = 1;
    } else if (old.isEmpty ||
        (old['hash'] == profileHash && old['revision'] != remote['revision'])) {
      final remoteData = Map<String, dynamic>.from(remote['data'] as Map);
      await _restorePreferences(remoteData);
      // Hash the supported fields only; browser-only options remain intact.
      final supported = {
        for (final key in data.keys) key: remoteData[key] ?? data[key],
      };
      supported['id'] = id;
      profileHash = _hash(supported);
      revision = (remote['revision'] as num).toInt();
    } else if (old['hash'] != profileHash) {
      if (old['revision'] != remote['revision']) {
        throw StateError(
          'Preferences changed on another device. Both versions are retained; review in the browser.',
        );
      }
      revision = await client.rpc<int>(
        'update_study_profile',
        params: {
          'profile_id': id,
          'data': {
            ...Map<String, dynamic>.from(remote['data'] as Map),
            ...data,
          },
          'expected_revision': old['revision'],
        },
      );
    } else {
      revision = (remote['revision'] as num).toInt();
    }
    await database.upsertSetting(
      profileMetaKey,
      jsonEncode({'hash': profileHash, 'revision': revision}),
    );
    await _secure.write(key: 'system-owner:$profileId', value: user.id);
    final records = await _records();
    final deletionKey = 'sync-deleted:$profileId';
    final deletionRaw = await database.getSetting(deletionKey);
    final deletions = deletionRaw == null
        ? <String, dynamic>{}
        : jsonDecode(deletionRaw) as Map<String, dynamic>;
    for (final entry in deletions.entries.toList()) {
      if (database.activeProfileId != profileId) {
        throw StateError('Profile changed; synchronisation stopped');
      }
      final deletion = Map<String, dynamic>.from(entry.value as Map);
      final key = 'sync:$profileId:${deletion['kind']}:${deletion['id']}';
      final meta = await database.getSetting(key);
      if (meta != null) {
        final revision = await client.rpc<int>(
          'write_study_record',
          params: {
            'profile_id': id,
            'kind': deletion['kind'],
            'record_id': deletion['id'],
            'data': <String, dynamic>{},
            'deleted': true,
            'expected_revision': (jsonDecode(meta) as Map)['revision'],
          },
        );
        await database.upsertSetting(
          key,
          jsonEncode({
            'hash': _hash(<String, dynamic>{}),
            'revision': revision,
          }),
        );
      }
      deletions.remove(entry.key);
      await database.upsertSetting(deletionKey, jsonEncode(deletions));
    }
    for (final r in records) {
      if (database.activeProfileId != profileId) {
        throw StateError('Profile changed; synchronisation stopped');
      }
      final metaKey = 'sync:$profileId:${r['kind']}:${r['id']}';
      final hash = _hash(r['data']);
      final raw = await database.getSetting(metaKey);
      final previous = raw == null
          ? <String, dynamic>{}
          : jsonDecode(raw) as Map<String, dynamic>;
      if (previous['hash'] == hash) continue;
      try {
        final revision = await client.rpc<int>(
          'write_study_record',
          params: {
            'profile_id': id,
            'kind': r['kind'],
            'record_id': r['id'],
            'data': r['data'],
            'expected_revision': previous['revision'] ?? 0,
          },
        );
        await database.upsertSetting(
          metaKey,
          jsonEncode({'hash': hash, 'revision': revision}),
        );
      } on PostgrestException catch (e) {
        if (e.code != '40001') rethrow;
        if (r['kind'] == 'completion') {
          await database.upsertSetting(
            metaKey,
            jsonEncode({'hash': hash, 'revision': -1}),
          );
        }
        if (r['kind'] != 'completion') {
          throw StateError(
            'A private study record changed on another device. Both copies are retained; review it in the browser.',
          );
        }
      }
    }
    final remoteRecords = await _allRows(
      'study_records',
      '*',
      ['kind', 'record_id'],
      filter: {'profile_id': id},
    );
    for (final remoteRecord in remoteRecords) {
      if (database.activeProfileId != profileId) {
        throw StateError('Profile changed; synchronisation stopped');
      }
      final kind = remoteRecord['kind'] as String;
      final recordId = remoteRecord['record_id'] as String;
      final body = Map<String, dynamic>.from(remoteRecord['data'] as Map);
      final local = records
          .where((r) => r['kind'] == kind && r['id'] == recordId)
          .firstOrNull;
      final metaKey = 'sync:$profileId:$kind:$recordId';
      final savedMeta = await database.getSetting(metaKey);
      final saved = savedMeta == null
          ? <String, dynamic>{}
          : jsonDecode(savedMeta) as Map<String, dynamic>;
      if (local != null && saved['hash'] != _hash(local['data'])) continue;
      if (remoteRecord['deleted'] == true) {
        await database.applyCloudDeletion(kind, recordId);
        continue;
      }
      if (local != null && saved['revision'] == remoteRecord['revision']) {
        continue;
      }
      final now = DateTime.now();
      if (kind == 'completion') {
        await database.upsertProgress(
          Progress(
            userId: profileId,
            lessonId: recordId,
            completedAt:
                DateTime.tryParse(body['completedAt'] as String? ?? '') ?? now,
          ),
        );
      } else if (kind == 'journal') {
        final related = body['relatedLessonId'] as String? ?? recordId;
        final lesson = await database.getLesson(related);
        await database.upsertJournalEntry(
          JournalEntry(
            id: recordId,
            userId: profileId,
            relatedLessonId: related,
            sourceTrack: lesson?.track ?? Track.search,
            prompt:
                body['prompt'] as String? ??
                body['title'] as String? ??
                'Reflection',
            response:
                body['text'] as String? ?? body['response'] as String? ?? '',
            createdAt:
                DateTime.tryParse(body['createdAt'] as String? ?? '') ?? now,
            updatedAt:
                DateTime.tryParse(body['updatedAt'] as String? ?? '') ?? now,
          ),
        );
      } else if (kind == 'memoryVerse') {
        await database.upsertMemoryVerse(
          MemoryVerse.fromJson({...body, 'id': recordId}),
        );
      } else if (kind == 'note') {
        final rawRef = body['ref'];
        if (rawRef is Map<String, dynamic>) {
          await database.upsertNote(
            Note(
              id: recordId,
              userId: profileId,
              ref: BibleRef.fromJson(rawRef),
              text: body['text'] as String? ?? '',
              createdAt:
                  DateTime.tryParse(body['createdAt'] as String? ?? '') ?? now,
            ),
          );
        }
      }
      final updated = (await _records())
          .where((r) => r['kind'] == kind && r['id'] == recordId)
          .firstOrNull;
      if (updated != null) {
        await database.upsertSetting(
          'sync:$profileId:$kind:$recordId',
          jsonEncode({
            'hash': _hash(updated['data']),
            'revision': remoteRecord['revision'],
          }),
        );
      }
    }
    await refreshCalendar();
  }

  Future<void> restoreCloudProfiles() async {
    final user = client.auth.currentUser;
    if (user == null) throw StateError('Sign in to restore your profiles');
    final existing = (await database.getProfiles())
        .map((p) => p.userId)
        .toSet();
    final rows = await _allRows('study_profiles', '*', ['id']);
    for (final row in rows) {
      final id = row['id'] as String;
      if (existing.contains(id)) continue;
      final data = Map<String, dynamic>.from(row['data'] as Map);
      final following = Map<String, String>.from(
        data['following'] as Map? ?? {},
      );
      await database.upsertProfile(
        UserProfile.fromJson({
          'userId': id,
          'name': data['name'],
          'role': 'learner',
          'targetTrack': data['main'],
          'translation': data['translation'],
          'showTeacherGuides': data['showGuides'],
          'followedTracks': following.keys.toList(),
          'followedSince': following,
          'followPeriods': data['periods'] ?? <String, dynamic>{},
        }),
      );
      await _restoreDeviceSettings(id, data);
      if (data['guidePreferenceSet'] == true) {
        await database.upsertSetting('guide-preference:$id', 'chosen');
      }
      final session = client.auth.currentSession;
      if (session != null) {
        await _secure.write(
          key: 'system-session:$id',
          value: jsonEncode(session.toJson()),
        );
      }
      await _secure.write(key: 'system-owner:$id', value: user.id);
    }
  }

  Future<void> joinClass(String classId) async {
    await sync();
    await client
        .from('class_memberships')
        .upsert(
          {'class_id': classId, 'profile_id': await cloudProfileId()},
          onConflict: 'class_id,profile_id',
          ignoreDuplicates: true,
        );
  }

  Future<void> leaveClass(String classId) async {
    await client
        .from('class_memberships')
        .delete()
        .eq('class_id', classId)
        .eq('profile_id', await cloudProfileId());
  }
}

class PublishedCalendar {
  PublishedCalendar(this.database);
  final AppDatabase database;
  Future<List<Map<String, dynamic>>> entries() async {
    final raw = await database.getSetting('sear_calendar');
    return raw == null
        ? []
        : (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> effectiveEntries() async {
    final rows = await entries();
    final published = {for (final r in rows) (r['series'], r['study_date'])};
    return [
      ...rows,
      for (final r in ScheduleService.numberedWeeks())
        if (!published.contains((r['series'], r['study_date']))) r,
    ]..sort(
      (a, b) =>
          (a['study_date'] as String).compareTo(b['study_date'] as String),
    );
  }

  Future<String?> lessonFor(
    Track track,
    DateTime date, {
    bool includeSequence = false,
  }) async {
    final day = DateTime.utc(date.year, date.month, date.day);
    final keyDate = track == Track.daybreak
        ? day
        : day.subtract(Duration(days: day.weekday - 1));
    final key = keyDate.toIso8601String().substring(0, 10);
    for (final row
        in await (includeSequence ? effectiveEntries() : entries())) {
      if (row['series'] == track.name && row['study_date'] == key) {
        return row['lesson_id'] as String;
      }
    }
    return null;
  }
}
