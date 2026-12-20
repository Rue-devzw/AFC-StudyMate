import 'dart:convert';
import 'dart:io';

import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/bible_ref.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/note.dart';
import 'package:afc_studymate/data/models/progress.dart';
import 'package:afc_studymate/data/models/user_profile.dart';
import 'package:afc_studymate/data/repositories/lesson_repository.dart';
import 'package:afc_studymate/data/services/schedule_service.dart';
import 'package:afc_studymate/data/services/study_reading_session.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'reading requires active time and reaching the end, or finished narration',
    () {
      final s = StudyReadingSession(wordCount: 200)..reachedEnd = true;
      for (var i = 0; i < 100; i++) {
        s.tick(active: false);
      }
      expect(s.studied, false);
      for (var i = 0; i < 60; i++) {
        s.tick(active: true);
      }
      expect(s.studied, true);
      expect(
        StudyReadingSession(wordCount: 200)..narrationFinished = true,
        isA<StudyReadingSession>().having((s) => s.studied, 'studied', true),
      );
    },
  );
  test(
    'migrates the legacy snapshot once, preserves recovery, and isolates profiles',
    () async {
      SharedPreferences.setMockInitialValues({});
      final directory = await Directory.systemTemp.createTemp(
        'studymate-test-',
      );
      const old = UserProfile(
        userId: 'local_user',
        name: 'Ruth',
        role: Role.teacher,
        targetTrack: Track.search,
        translation: Translation.shona,
      );
      await File('${directory.path}/user_data.json').writeAsString(
        jsonEncode({
          'profile': old.toJson(),
          'progress': [
            Progress(
              userId: 'local_user',
              lessonId: 'lesson_1',
              completedAt: DateTime(2026, 10),
            ).toJson(),
          ],
        }),
      );
      final db = AppDatabase(directoryBuilder: () async => directory);
      expect((await db.getProfile('local_user'))!.name, 'Ruth');
      expect(
        await File('${directory.path}/user_data.pre-system.json').exists(),
        true,
      );
      await db.upsertProfile(old.copyWith(userId: 'other', name: 'Other'));
      await db.switchProfile('other');
      expect(await db.getProgressForUser('local_user'), isEmpty);
      await db.upsertProgress(
        Progress(
          userId: 'local_user',
          lessonId: 'lesson_2',
          completedAt: DateTime(2026, 10, 10),
        ),
      );
      expect(
        (await db.getProgressForUser('other')).single.lessonId,
        'lesson_2',
      );
      // A reader's captured owner must remain exact after profile switching.
      await db.upsertProgress(
        Progress(
          userId: 'local_user',
          lessonId: 'lesson_1',
          completedAt: DateTime(2026, 10, 10),
        ),
        resolveAlias: false,
      );
      expect(
        (await db.getProgressForUser('other')).single.lessonId,
        'lesson_2',
      );
      expect(
        (await db.getProgressForUser(
          'local_user',
          resolveAlias: false,
        )).single.lessonId,
        'lesson_1',
      );
      await db.close();
      final reopened = AppDatabase(directoryBuilder: () async => directory);
      expect((await reopened.getProfiles()).length, 2);
      expect(reopened.activeProfileId, 'other');
      expect(
        (await reopened.getProgressForUser('local_user')).single.lessonId,
        'lesson_2',
      );
      await reopened.switchProfile('local_user');
      expect(
        (await reopened.getProgressForUser('local_user')).single.lessonId,
        'lesson_1',
      );
      await reopened.close();
      await directory.delete(recursive: true);
    },
  );
  test(
    'published calendar uses central dates and returns no invented lesson',
    () async {
      SharedPreferences.setMockInitialValues({});
      final directory = await Directory.systemTemp.createTemp(
        'studymate-calendar-',
      );
      final db = AppDatabase(directoryBuilder: () async => directory);
      final c = PublishedCalendar(db);
      expect(await c.lessonFor(Track.search, DateTime(2026, 10, 11)), null);
      for (final (day, n) in [
        (13, 119),
        (14, 120),
        (20, 120),
        (21, 121),
        (27, 121),
      ]) {
        final date = DateTime(2026, 12, day, 23, 59);
        expect(
          await c.lessonFor(Track.search, date, includeSequence: true),
          'lesson_$n',
        );
        expect(
          await c.lessonFor(Track.answer, date, includeSequence: true),
          'answer_$n',
        );
      }
      await db.upsertSetting(
        'sear_calendar',
        jsonEncode([
          {
            'series': 'search',
            'study_date': '2026-10-05',
            'lesson_id': 'lesson_1',
          },
          {
            'series': 'discovery',
            'study_date': '2026-12-21',
            'lesson_id': 'special',
          },
        ]),
      );
      expect(
        await c.lessonFor(Track.search, DateTime(2026, 10, 11)),
        'lesson_1',
      );
      expect(
        await c.lessonFor(
          Track.search,
          DateTime(2026, 10, 11),
          includeSequence: true,
        ),
        'lesson_1',
      );
      expect(await c.lessonFor(Track.discovery, DateTime(2026, 10, 7)), null);
      expect(
        await c.lessonFor(
          Track.discovery,
          DateTime(2026, 12, 23),
          includeSequence: true,
        ),
        'special',
      );
      expect(
        await c.lessonFor(
          Track.discovery,
          DateTime(2026, 12, 30),
          includeSequence: true,
        ),
        'discovery_32',
      );
      await db.close();
      await directory.delete(recursive: true);
    },
  );
  test(
    'private deletion stays scoped and creates a durable sync marker',
    () async {
      SharedPreferences.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp('studymate-delete-');
      final db = AppDatabase(directoryBuilder: () async => dir);
      const a = UserProfile(
        userId: 'local_user',
        name: 'A',
        role: Role.learner,
        targetTrack: Track.search,
        translation: Translation.kjv,
      );
      await db.upsertProfile(a);
      await db.upsertProfile(a.copyWith(userId: 'b', name: 'B'));
      await db.upsertNote(
        Note(
          id: 'private-a',
          userId: 'local_user',
          ref: const BibleRef(book: 'Genesis', chapter: 1),
          text: 'A note',
          createdAt: DateTime(2026),
        ),
      );
      final backup = await db.exportActiveProfile();
      await db.switchProfile('b');
      await db.deleteNote('private-a');
      expect(await db.getAllNotes('b'), isEmpty);
      await db.restoreActiveProfile(backup);
      expect((await db.getAllNotes('b')).single.id, 'b:private-a');
      final exported = await db.exportActiveProfile();
      expect((exported['notes'] as Map).length, 1);
      expect((exported['profile'] as Map)['userId'], 'b');
      await db.switchProfile('local_user');
      expect(await db.getAllNotes('local_user'), hasLength(1));
      await db.deleteNote('private-a');
      expect(await db.getAllNotes('local_user'), isEmpty);
      expect(
        Map<String, dynamic>.from(
          (jsonDecode((await db.getSetting('sync-deleted:local_user'))!)
                  as Map)['note:private-a']
              as Map,
        )['kind'],
        'note',
      );
      await db.close();
      await dir.delete(recursive: true);
    },
  );
  test(
    'two profiles can sync the same lesson reflection id without overwriting',
    () async {
      SharedPreferences.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp('studymate-same-id-');
      final db = AppDatabase(directoryBuilder: () async => dir);
      const p = UserProfile(
        userId: 'local_user',
        name: 'A',
        role: Role.learner,
        targetTrack: Track.search,
        translation: Translation.kjv,
      );
      await db.upsertProfile(p);
      await db.upsertProfile(p.copyWith(userId: 'b'));
      final note = Note(
        id: 'lesson_1',
        userId: 'local_user',
        ref: const BibleRef(book: 'Genesis', chapter: 1),
        text: 'A',
        createdAt: DateTime(2026),
      );
      await db.upsertNote(note);
      await db.switchProfile('b');
      await db.upsertNote(note.copyWith(text: 'B'));
      expect((await db.getAllNotes('b')).single.text, 'B');
      await db.deleteNote('lesson_1');
      await db.switchProfile('local_user');
      expect((await db.getAllNotes('local_user')).single.text, 'A');
      await db.close();
      await dir.delete(recursive: true);
    },
  );
  test(
    'mobile reads the approved regional lesson and retains it offline',
    () async {
      SharedPreferences.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp('studymate-published-');
      final db = AppDatabase(directoryBuilder: () async => dir);
      await db.upsertSetting(
        'published_lessons',
        jsonEncode([
          {
            'id': 'regional',
            'series': 'discovery',
            'title': 'Approved lesson',
            'order': 1,
            'sections': [
              {'title': 'Study', 'text': 'Approved source content'},
            ],
            'questions': <String>[],
            'references': ['Genesis 1'],
          },
        ]),
      );
      final repo = LessonRepository(
        database: db,
        scheduleService: ScheduleService(),
        publishedCalendar: PublishedCalendar(db),
      );
      final lesson = await repo.getLessonById('regional');
      expect(lesson!.payload['isPublished'], true);
      expect(
        (await repo.getLessonsForTrack(Track.discovery)).single.title,
        'Approved lesson',
      );
      await db.close();
      final reopened = AppDatabase(directoryBuilder: () async => dir);
      final offline = LessonRepository(
        database: reopened,
        scheduleService: ScheduleService(),
      );
      expect(
        (await offline.getLessonById('regional'))!.title,
        'Approved lesson',
      );
      await reopened.close();
      await dir.delete(recursive: true);
    },
  );
}
