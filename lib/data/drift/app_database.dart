import 'dart:convert';
import 'dart:io';

import 'package:afc_studymate/data/models/attendance_record.dart';
import 'package:afc_studymate/data/models/attendance_session_summary.dart';
import 'package:afc_studymate/data/models/bible_ref.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/journal_entry.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/data/models/memory_verse.dart';
import 'package:afc_studymate/data/models/note.dart';
import 'package:afc_studymate/data/models/progress.dart';
import 'package:afc_studymate/data/models/student.dart';
import 'package:afc_studymate/data/models/user_profile.dart';
import 'package:afc_studymate/utils/scripture_reference_parser.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  return AppDatabase();
});

const Map<String, String> _discoveryQuestionLessonTitles = <String, String>{
  'discovery_2': 'Kings of Israel and Judah',
  'discovery_8': 'The Continued Sermons of the Prophet',
  'discovery_9': 'The Conflicts of the Prophet',
  'discovery_11': 'The Circumstances of the Prophet',
  'discovery_12': 'The Pronouncement of Judgment on the Nations',
  'discovery_13': 'The Lamentations of Jeremiah',
  'discovery_17': 'David’s Reign, Part 3',
  'discovery_19': 'Solomon’s Reign',
  'discovery_21': 'Kings of Judah, Part 2',
  'discovery_22': 'Final Kings of Judah and Captivity',
  'discovery_25': 'The Book of Haggai',
  'discovery_27': 'The Book of Malachi',
  'discovery_32':
      'Inserted Lesson: Old Testament Prophecies Fulfilled in Christ',
  'discovery_33': 'Judgment for Enemy Nations',
  'discovery_34': 'Inserted Lesson: Prophecies of End Times',
  'discovery_35': 'Israel’s Restoration Prophesied',
  'discovery_37': 'Daniel Used by God',
  'discovery_46': 'Abraham, Man of Faith',
  'discovery_47': 'Isaac, Son of Promise',
  'discovery_48': 'Jacob, Heir to the Promises of God',
  'discovery_51': 'The Deliverance',
  'discovery_53': 'The Establishing of Israel’s Worship',
  'discovery_59': 'The Prophecy of Amos',
  'discovery_67': 'The Prophetic Consolation',
  'discovery_72': '2nd Era of Judges: Gideon',
  'discovery_73': '3rd Era of Judges: Samson',
  'discovery_75': 'Samuel',
  'discovery_79': 'David’s Sin',
  'discovery_80': 'David’s Struggles',
  'discovery_81': 'Solomon’s Reign',
  'discovery_86': 'Lessons from the Levitical Priesthood',
  'discovery_94': 'Last Instructions from a Faithful Leader',
  'discovery_97': 'Committing to Faithful Service',
  'discovery_100': 'Jesus’ Public Ministry',
  'discovery_110': 'Part 2 of Paul’s Letter to the Romans',
  'discovery_120': 'Paul’s Second Letter to the Corinthians',
  'discovery_128': 'Proclamation and Proof of Kingship',
  'discovery_129': 'Instructions of the King',
  'discovery_139': 'Paul’s Second Letter to the Thessalonians',
};

class AppDatabase {
  AppDatabase({Future<Directory> Function()? directoryBuilder})
    : _directoryBuilder = directoryBuilder ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _directoryBuilder;
  Future<void> close() async {
    await _writes;
    _store?.dispose();
  }

  final Map<String, Lesson> _lessons = <String, Lesson>{};
  final List<Progress> _progress = <Progress>[];
  final Map<String, Note> _notes = <String, Note>{};
  final Map<String, JournalEntry> _journalEntries = <String, JournalEntry>{};
  final Map<String, String> _settings = <String, String>{};
  final Map<String, Student> _students = <String, Student>{};
  final Map<String, AttendanceRecord> _attendance =
      <String, AttendanceRecord>{};
  final Map<String, UserProfile> _profiles = {};
  late String _activeProfileId = 'local_user';
  String get activeProfileId => _activeProfileId;
  sqlite.Database? _store;
  Future<void>? _initializing;
  late Future<void> _writes = Future<void>.value();
  String _resolveUser(String id) => id == 'local_user' ? _activeProfileId : id;
  final Map<String, MemoryVerse> _memoryVerses = <String, MemoryVerse>{};
  Future<void>? _seedFuture;
  late SharedPreferences _prefs;
  late File? _dataFile;

  Future<void> _ensureInitialized() =>
      _initializing ??= _initialize().catchError((Object error) {
        _initializing = null;
        Error.throwWithStackTrace(error, StackTrace.current);
      });

  Future<void> _initialize() async {
    final directory = await _directoryBuilder();
    _dataFile = File('${directory.path}/user_data.json');
    _prefs = await SharedPreferences.getInstance();
    _store = sqlite.sqlite3.open('${directory.path}/studymate.sqlite');
    _store!.execute(
      'CREATE TABLE IF NOT EXISTS records (bucket TEXT NOT NULL, id TEXT NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(bucket,id))',
    );
    final rows = _store!.select('SELECT bucket,id,payload FROM records');
    if (rows.isNotEmpty) {
      final data = <String, dynamic>{};
      for (final row in rows) {
        final bucket = row['bucket'] as String;
        final value = jsonDecode(row['payload'] as String);
        if (bucket == 'meta') {
          data[row['id'] as String] = value;
        } else {
          final entries =
              (data[bucket] ??= <String, dynamic>{}) as Map<String, dynamic>;
          entries[row['id'] as String] = value;
        }
      }
      data['progress'] = (data['progress'] as Map? ?? {}).values.toList();
      _applyUserData(data, clearExisting: true);
    } else if (await _dataFile!.exists()) {
      // Preserve a recovery snapshot before the transactional migration.
      final raw = await _dataFile!.readAsString();
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final recovery = File('${directory.path}/user_data.pre-system.json');
      if (!await recovery.exists()) {
        await recovery.writeAsString(raw, flush: true);
      }
      _applyUserData(data, clearExisting: true);
      _persistSnapshot(data);
    }
  }

  void _persistSnapshot(Map<String, dynamic> data) {
    final db = _store!;
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('DELETE FROM records');
      void put(String bucket, String id, Object? value) => db.execute(
        'INSERT INTO records VALUES(?,?,?)',
        [bucket, id, jsonEncode(value)],
      );
      for (final entry in data.entries) {
        if (entry.value is Map && entry.key != 'profile') {
          for (final value in (entry.value as Map).entries) {
            put(entry.key, value.key.toString(), value.value);
          }
        } else if (entry.key == 'progress') {
          for (final raw in entry.value as List) {
            final p = raw as Map<String, dynamic>;
            put('progress', '${p['userId']}|${p['lessonId']}', p);
          }
        } else {
          put('meta', entry.key, entry.value);
        }
      }
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<void> _saveToDisk() async {
    await _ensureInitialized();
    final snapshot = await exportUserData();
    final next = _writes.catchError((Object _) {}).then((_) {
      _persistSnapshot(snapshot);
    });
    _writes = next;
    await next;
  }

  Future<Map<String, dynamic>> exportUserData() async {
    await _ensureInitialized();
    return <String, dynamic>{
      'progress': _progress.map((e) => e.toJson()).toList(),
      'notes': _notes.map((k, v) => MapEntry(k, v.toJson())),
      'memoryVerses': _memoryVerses.map((k, v) => MapEntry(k, v.toJson())),
      'journalEntries': _journalEntries.map((k, v) => MapEntry(k, v.toJson())),
      'students': _students.map((k, v) => MapEntry(k, v.toJson())),
      'attendance': _attendance.map((k, v) => MapEntry(k, v.toJson())),
      'schemaVersion': 2,
      'settings': _settings,
      'profiles': _profiles.map((k, v) => MapEntry(k, v.toJson())),
      'activeProfileId': _activeProfileId,
      'profile': _profiles[_activeProfileId]?.toJson(),
      'exportedAt': DateTime.now().toIso8601String(),
    };
  }

  Future<Map<String, dynamic>> exportActiveProfile() async {
    await _ensureInitialized();
    final id = _activeProfileId;
    return {
      'schemaVersion': 2,
      'scope': 'profile',
      'profile': _profiles[id]?.toJson(),
      'progress': (await getProgressForUser(
        id,
      )).map((p) => p.toJson()).toList(),
      'notes': {for (final n in await getAllNotes(id)) n.id: n.toJson()},
      'journalEntries': {
        for (final j in await getJournalEntries(id)) j.id: j.toJson(),
      },
      'memoryVerses': {
        for (final v in await getMemoryVerses()) v.id: v.toJson(),
      },
      'exportedAt': DateTime.now().toIso8601String(),
    };
  }

  Future<void> restoreActiveProfile(Map<String, dynamic> snapshot) async {
    await _ensureInitialized();
    final id = _activeProfileId;
    final profile = snapshot['profile'] as Map<String, dynamic>?;
    if (profile == null) {
      throw StateError('Backup does not contain a study profile');
    }
    final originalId = profile['userId'] as String;
    String recordId(String old) => originalId == id ? old : '$id:$old';
    _progress.removeWhere((p) => p.userId == id);
    _notes.removeWhere((_, n) => n.userId == id);
    _journalEntries.removeWhere((_, j) => j.userId == id);
    _memoryVerses.removeWhere(
      (key, _) =>
          key.startsWith('$id|') || (id == 'local_user' && !key.contains('|')),
    );
    _profiles[id] = UserProfile.fromJson({...profile, 'userId': id});
    for (final raw in snapshot['progress'] as List? ?? []) {
      final data = Map<String, dynamic>.from(raw as Map);
      if (data['userId'] != originalId) continue;
      _progress.add(Progress.fromJson({...data, 'userId': id}));
    }
    for (final raw in (snapshot['notes'] as Map? ?? {}).values) {
      final data = Map<String, dynamic>.from(raw as Map);
      if (data['userId'] != originalId) continue;
      final note = Note.fromJson({
        ...data,
        'userId': id,
        'id': recordId(data['id'] as String),
      });
      _notes['$id|${note.id}'] = note;
    }
    for (final raw in (snapshot['journalEntries'] as Map? ?? {}).values) {
      final data = Map<String, dynamic>.from(raw as Map);
      if (data['userId'] != originalId) continue;
      final journal = JournalEntry.fromJson({
        ...data,
        'userId': id,
        'id': recordId(data['id'] as String),
      });
      _journalEntries['$id|${journal.id}'] = journal;
    }
    for (final entry in (snapshot['memoryVerses'] as Map? ?? {}).entries) {
      final key = entry.key as String;
      if (key.contains('|') && !key.startsWith('$originalId|')) continue;
      if (!key.contains('|') &&
          snapshot['scope'] != 'profile' &&
          originalId != 'local_user') {
        continue;
      }
      final verse = MemoryVerse.fromJson(
        Map<String, dynamic>.from(entry.value as Map),
      );
      _memoryVerses['$id|${verse.id}'] = verse;
    }
    await _saveToDisk();
  }

  Future<void> importUserDataSnapshot(
    Map<String, dynamic> data, {
    bool merge = false,
  }) async {
    await _ensureInitialized();
    _applyUserData(data, clearExisting: !merge);
    await _saveToDisk();
  }

  void _applyUserData(
    Map<String, dynamic> data, {
    required bool clearExisting,
  }) {
    if (clearExisting) {
      _progress.clear();
      _notes.clear();
      _memoryVerses.clear();
      _journalEntries.clear();
      _students.clear();
      _attendance.clear();
      _profiles.clear();
    }

    final progressList = data['progress'] as List<dynamic>? ?? <dynamic>[];
    _progress.addAll(
      progressList.whereType<Map<String, dynamic>>().map(Progress.fromJson),
    );

    final notesMap =
        data['notes'] as Map<String, dynamic>? ?? <String, dynamic>{};
    _notes.addAll(
      notesMap.map(
        (k, v) => MapEntry(k, Note.fromJson(v as Map<String, dynamic>)),
      ),
    );

    final memoryVersesMap =
        data['memoryVerses'] as Map<String, dynamic>? ?? <String, dynamic>{};
    _memoryVerses.addAll(
      memoryVersesMap.map(
        (k, v) => MapEntry(k, MemoryVerse.fromJson(v as Map<String, dynamic>)),
      ),
    );

    final journalEntriesMap =
        data['journalEntries'] as Map<String, dynamic>? ?? <String, dynamic>{};
    _journalEntries.addAll(
      journalEntriesMap.map(
        (k, v) => MapEntry(k, JournalEntry.fromJson(v as Map<String, dynamic>)),
      ),
    );

    final studentsMap =
        data['students'] as Map<String, dynamic>? ?? <String, dynamic>{};
    _students.addAll(
      studentsMap.map(
        (k, v) => MapEntry(k, Student.fromJson(v as Map<String, dynamic>)),
      ),
    );

    final attendanceMap =
        data['attendance'] as Map<String, dynamic>? ?? <String, dynamic>{};
    _attendance.addAll(
      attendanceMap.map(
        (k, v) =>
            MapEntry(k, AttendanceRecord.fromJson(v as Map<String, dynamic>)),
      ),
    );

    _settings.addAll(Map<String, String>.from(data['settings'] as Map? ?? {}));
    final profiles = data['profiles'] as Map<String, dynamic>? ?? {};
    for (final entry in profiles.entries) {
      _profiles[entry.key] = UserProfile.fromJson(
        Map<String, dynamic>.from(entry.value as Map),
      );
    }
    _activeProfileId = data['activeProfileId'] as String? ?? 'local_user';
    if (data['profile'] case final Map<String, dynamic> profileData) {
      final profile = UserProfile.fromJson(profileData);
      _profiles[profile.userId] = profile;
    }
  }

  Map<String, dynamic> _readingRepairs = {};

  Future<void> importLessonsFromAsset(
    String assetPath,
    Track track, {
    Future<String> Function(String assetPath)? textLoader,
  }) async {
    final raw = textLoader == null
        ? await rootBundle.loadString(assetPath)
        : await textLoader(assetPath);
    final dynamic decoded = jsonDecode(raw);
    final rows =
        (decoded is List ? decoded : (decoded as Map)['primary_pals_lessons'])
            as List;
    if (track == Track.answer && _readingRepairs.isNotEmpty) {
      final existing = {
        for (final row in rows.cast<Map<String, dynamic>>())
          row['lesson_id']: row,
      };
      rows.clear();
      for (var n = 1; n <= 208; n++) {
        final key = 'answer_$n';
        final source = existing[key] ?? _readingRepairs[key];
        if (source != null) rows.add(source);
      }
      rows.addAll(existing.values.where((r) => !rows.contains(r)));
    }
    for (final row in rows.cast<Map<String, dynamic>>()) {
      final patch = _readingRepairs[row['id'] ?? row['lesson_id']];
      if (patch == null) continue;
      row.addAll(patch as Map<String, dynamic>);
      // The Daybreak PDF header was embedded mid-sentence by the old importer.
      if (row.remove('pageHeader') case final Map<String, dynamic> header) {
        final field = header['field'] as String;
        final value = row[field];
        final pattern = RegExp(
          r'\s*' + RegExp.escape(header['text'] as String) + r'\s*',
        );
        String relocate(String text) => text.replaceFirst(pattern, ' ').trim();
        row[field] = value is List
            ? value.cast<String>().map(relocate).toList()
            : relocate(value as String);
      }
    }
    final lessons = _parseLessonsForTrack(decoded, track);

    for (final lesson in lessons) {
      if (lesson.id == 'theme_thoughts' ||
          ((track == Track.daybreak || track == Track.discovery) &&
              lesson.bibleReferences.isEmpty &&
              lesson.payload['background'] == '')) {
        continue;
      }
      _lessons[lesson.id] = lesson;
    }
  }

  List<Lesson> _parseLessonsForTrack(dynamic decoded, Track track) {
    switch (track) {
      case Track.beginners:
        if (decoded is! List) {
          return <Lesson>[];
        }
        final entries = decoded.whereType<Map<String, dynamic>>().toList();
        return <Lesson>[
          for (var index = 0; index < entries.length; index++)
            _mapBeginnersLesson(entries[index], index),
        ];
      case Track.primaryPals:
        if (decoded is! Map<String, dynamic>) {
          return <Lesson>[];
        }
        final entries =
            (decoded['primary_pals_lessons'] as List<dynamic>? ?? <dynamic>[])
                .whereType<Map<String, dynamic>>()
                .toList();
        return <Lesson>[
          for (var index = 0; index < entries.length; index++)
            _mapPrimaryPalsLesson(entries[index], index),
        ];
      case Track.answer:
        if (decoded is! List) {
          return <Lesson>[];
        }
        final entries = decoded.whereType<Map<String, dynamic>>().toList();
        return <Lesson>[
          for (var index = 0; index < entries.length; index++)
            _mapAnswerLesson(entries[index], index),
        ];
      case Track.search:
        if (decoded is! List) {
          return <Lesson>[];
        }
        final entries = decoded.whereType<Map<String, dynamic>>().toList();
        return <Lesson>[
          for (var index = 0; index < entries.length; index++)
            _mapSearchLesson(entries[index], index),
        ];
      case Track.discovery:
        if (decoded is! List) {
          return <Lesson>[];
        }
        final entries = decoded.whereType<Map<String, dynamic>>().toList();
        return <Lesson>[
          for (var index = 0; index < entries.length; index++)
            _mapDiscoveryLesson(entries[index], index),
        ];
      case Track.daybreak:
        if (decoded is! List) {
          return <Lesson>[];
        }
        final entries = decoded.whereType<Map<String, dynamic>>().toList();
        return <Lesson>[
          for (var index = 0; index < entries.length; index++)
            _mapDaybreakLesson(entries[index], index),
        ];
    }
  }

  Lesson _mapBeginnersLesson(Map<String, dynamic> raw, int index) {
    final sections = (raw['lessonSections'] as List<dynamic>? ?? <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(
          (section) => <String, dynamic>{
            'sectionTitle': section['sectionTitle'] ?? 'Story moment',
            'sectionContent': section['sectionContent'] ?? '',
            'sectionType': section['sectionType'] ?? 'text',
            'imagePath': section['imagePath'],
          },
        )
        .toList();

    final payload = <String, dynamic>{
      'sections': sections,
      'ageCategory': raw['ageCategory'],
    };

    return Lesson(
      id: _coerceString(raw['id'] ?? raw['lesson_id'], 'beginners_lesson'),
      track: Track.beginners,
      title: _coerceString(raw['title'] ?? raw['lessonTitle'], 'Lesson'),
      bibleReferences: _parseBibleReferences(raw['bibleReference']),
      payload: payload,
      weekIndex: (raw['weekIndex'] as int?) ?? index,
      dayIndex: raw['dayIndex'] as int?,
      displayNumber: _parseLessonNumber(raw['id'] ?? raw['lesson_id']),
    );
  }

  Lesson _mapPrimaryPalsLesson(Map<String, dynamic> raw, int index) {
    final activities = (raw['activities'] as List<dynamic>? ?? <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(
          (activity) => <String, dynamic>{
            'type': activity['type'] ?? 'Activity',
            'title': activity['title'],
            'instructions': activity['instructions'] ?? '',
            'data': activity,
          },
        )
        .toList();

    final parentGuideRaw =
        raw['parent_guide'] as Map<String, dynamic>? ?? <String, dynamic>{};
    final parentCorner =
        (parentGuideRaw['parents_corner'] as Map<String, dynamic>? ??
        <String, dynamic>{})['text'];
    final familyDevotions =
        parentGuideRaw['family_devotions'] as Map<String, dynamic>? ??
        <String, dynamic>{};
    final devotions =
        (familyDevotions['verses'] as List<dynamic>? ?? <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(
              (devotion) => <String, dynamic>{
                'day': devotion['day'] ?? '',
                'prompt': devotion['reference'] ?? '',
              },
            )
            .toList();

    final payload = <String, dynamic>{
      'story': (raw['story'] as List<dynamic>? ?? <dynamic>[]).cast<String>(),
      'activities': activities,
      'memoryVerse': (parentGuideRaw['memory_verse'] as Map?)?['text'] ?? '',
      'parentGuide': <String, dynamic>{
        'parentsCorner': parentCorner ?? '',
        'familyDevotions': devotions,
      },
    };

    return Lesson(
      id: _coerceString(raw['id'] ?? raw['lesson_id'], 'primary_pals_lesson'),
      track: Track.primaryPals,
      title: _coerceString(raw['title'], 'Lesson'),
      bibleReferences: _parseBibleReferences(
        (parentGuideRaw['bible_text'] as Map?)?['reference'] ??
            raw['bibleReference'],
      ),
      payload: payload,
      weekIndex: (raw['weekIndex'] as int?) ?? index,
      dayIndex: raw['dayIndex'] as int?,
      displayNumber: _parseLessonNumber(raw['id'] ?? raw['lesson_id']),
    );
  }

  Lesson _mapAnswerLesson(Map<String, dynamic> raw, int index) {
    final activities = (raw['activities'] as List<dynamic>? ?? <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(
          (activity) => <String, dynamic>{
            'type': activity['type'] ?? 'Activity',
            'title': activity['title'],
            'instructions': activity['instructions'] ?? '',
            'data': activity,
          },
        )
        .toList();

    final keyVerseRaw = raw['key_verse'];
    Map<String, dynamic>? keyVerse;
    if (keyVerseRaw is Map<String, dynamic>) {
      keyVerse = keyVerseRaw;
    } else if (keyVerseRaw is String) {
      keyVerse = {'title': 'KEY VERSE', 'text': keyVerseRaw};
    }

    final payload = <String, dynamic>{
      'story': (raw['story'] as List<dynamic>? ?? <dynamic>[]).cast<String>(),
      'keyVerse': ?keyVerse,
      'quarterReadings': ?raw['quarterReadings'],
      'topic': raw['topic'] ?? raw['title'] ?? '',
      'activities': activities,
    };

    return Lesson(
      id: _coerceString(raw['id'] ?? raw['lesson_id'], 'answer_lesson_$index'),
      track: Track.answer,
      title: _coerceString(raw['title'], 'The Answer Lesson'),
      bibleReferences: _parseBibleReferences(raw['bible_text']),
      payload: payload,
      weekIndex: (raw['weekIndex'] as int?) ?? index,
      dayIndex: raw['dayIndex'] as int?,
      displayNumber: _parseLessonNumber(raw['id'] ?? raw['lesson_id']),
    );
  }

  Lesson _mapSearchLesson(Map<String, dynamic> raw, int index) {
    final sections = (raw['lessonSections'] as List<dynamic>? ?? <dynamic>[])
        .whereType<Map<String, dynamic>>();

    final exposition = <String>[];
    final questions = <Map<String, dynamic>>[];

    for (final section in sections) {
      final type = (section['sectionType'] as String? ?? 'text').toLowerCase();
      final content = section['sectionContent'] as String? ?? '';
      if (type == 'question') {
        final number = section['questionNumber'];
        final id = number != null ? 'q$number' : 'q${questions.length + 1}';
        questions.add(<String, dynamic>{
          'id': id,
          'prompt': content,
        });
      } else if (content.isNotEmpty) {
        exposition.add(content);
      }
    }

    final payload = <String, dynamic>{
      'keyVerse': raw['keyVerse'] ?? '',
      'supplementalScripture': raw['supplementalScripture'],
      'quarterReadings': ?raw['quarterReadings'],
      'exposition': exposition,
      'questions': questions,
      'resourceMaterial': raw['resourceMaterial'],
    };

    return Lesson(
      id: _coerceString(raw['id'] ?? raw['lesson_id'], 'search_lesson'),
      track: Track.search,
      title: _coerceString(raw['title'] ?? raw['lessonTitle'], 'Lesson'),
      bibleReferences: _parseBibleReferences(raw['bibleReference']),
      payload: payload,
      weekIndex: (raw['weekIndex'] as int?) ?? index,
      dayIndex: raw['dayIndex'] as int?,
      displayNumber: _parseLessonNumber(raw['id'] ?? raw['lesson_id']),
    );
  }

  Lesson _mapDiscoveryLesson(Map<String, dynamic> raw, int index) {
    final bibleReferences = _parseBibleReferences(raw['bibleReference']);
    final lessonId = _coerceString(raw['id'], 'discovery_lesson_$index');
    final payload = <String, dynamic>{
      'background': raw['background'] ?? '',
      'conclusion': raw['conclusion'] ?? '',
      'keyVerse': raw['keyVerse'] ?? '',
      'questions': raw['questions'] ?? <dynamic>[],
    };

    return Lesson(
      id: lessonId,
      track: Track.discovery,
      title: _resolveDiscoveryTitle(
        raw['title'],
        lessonId,
        bibleReferences,
        raw['questions'],
      ),
      bibleReferences: bibleReferences,
      payload: payload,
      weekIndex: (raw['weekIndex'] as int?) ?? index,
      dayIndex: raw['dayIndex'] as int?,
      displayNumber: _parseLessonNumber(raw['id']),
    );
  }

  String _resolveDiscoveryTitle(
    dynamic rawTitle,
    String lessonId,
    List<BibleRef> bibleReferences,
    dynamic rawQuestions,
  ) {
    final title = _coerceString(rawTitle, 'Discovery Lesson');
    if (title.trim().toUpperCase() != 'QUESTIONS') {
      return title;
    }
    final canonicalTitle = _discoveryQuestionLessonTitles[lessonId];
    if (canonicalTitle != null) {
      return canonicalTitle;
    }
    if (bibleReferences.isNotEmpty) {
      return 'Study Questions: ${bibleReferences.first.displayText}';
    }
    final questions = rawQuestions as List<dynamic>? ?? <dynamic>[];
    if (questions.isNotEmpty) {
      final firstQuestion = questions.first.toString().replaceAll(
        RegExp(r'\s+'),
        ' ',
      );
      if (firstQuestion.isNotEmpty) {
        final snippet = firstQuestion.length > 64
            ? '${firstQuestion.substring(0, 64).trimRight()}...'
            : firstQuestion;
        return 'Study Questions: $snippet';
      }
    }
    return 'Study Questions';
  }

  Lesson _mapDaybreakLesson(Map<String, dynamic> raw, int index) {
    final payload = <String, dynamic>{
      'devotion': raw['devotion'] ?? '',
      'background': raw['background'] ?? '',
      'amplifiedOutline': raw['amplifiedOutline'] ?? '',
      'aCloserLook': raw['aCloserLook'] ?? <dynamic>[],
      'conclusion': raw['conclusion'] ?? '',
    };

    return Lesson(
      id: _coerceString(raw['id'], 'daybreak_lesson_$index'),
      track: Track.daybreak,
      title: _coerceString(raw['title'], 'Daybreak Devotion'),
      bibleReferences: _parseBibleReferences(raw['bibleReference']),
      payload: payload,
      weekIndex: raw['weekIndex'] as int?,
      dayIndex: (raw['dayIndex'] as int?) ?? index,
      displayNumber: _parseLessonNumber(raw['id']),
    );
  }

  List<BibleRef> _parseBibleReferences(dynamic value) {
    if (value is List) return value.expand(_parseBibleReferences).toList();
    if (value is Map) {
      final verses = value['verses'] ?? value['verse'] ?? '';
      if (value['book'] != null && value['chapter'] != null) {
        final suffix = '$verses'.trim().isEmpty ? '' : ':$verses';
        return ScriptureReferenceParser.parseReferenceList(
          "${value['book']} ${value['chapter']}$suffix",
        );
      }
      return _parseBibleReferences(verses);
    }
    return ScriptureReferenceParser.parseReferenceList(value?.toString());
  }

  String _coerceString(dynamic value, String fallback) {
    if (value is String && value.isNotEmpty) {
      return value;
    }
    return fallback;
  }

  int? _parseLessonNumber(dynamic id) {
    if (id is! String) return null;
    final match = RegExp(r'(\d+)').firstMatch(id);
    if (match != null) {
      return int.tryParse(match.group(1)!);
    }
    return null;
  }

  Future<void> seedFromAssets({
    Future<String> Function(String assetPath)? textLoader,
  }) {
    return _seedFuture ??= _performSeed(textLoader: textLoader);
  }

  Future<void> _performSeed({
    Future<String> Function(String assetPath)? textLoader,
  }) async {
    await _ensureInitialized();
    if (_lessons.isNotEmpty) {
      return;
    }
    const repairsPath = 'assets/data/reading_repairs.json';
    final repairs = await (textLoader == null
        ? rootBundle.loadString(repairsPath)
        : textLoader(repairsPath));
    _readingRepairs = jsonDecode(repairs) as Map<String, dynamic>;
    await importLessonsFromAsset(
      'assets/data/beginners_lessons.json',
      Track.beginners,
      textLoader: textLoader,
    );
    await importLessonsFromAsset(
      'assets/data/primary_pals_lessons.json',
      Track.primaryPals,
      textLoader: textLoader,
    );
    await importLessonsFromAsset(
      'assets/data/the_answer_lessons.json',
      Track.answer,
      textLoader: textLoader,
    );
    await importLessonsFromAsset(
      'assets/data/search_lessons.json',
      Track.search,
      textLoader: textLoader,
    );
    await importLessonsFromAsset(
      'assets/data/discovery_lessons.json',
      Track.discovery,
      textLoader: textLoader,
    );
    await importLessonsFromAsset(
      'assets/data/daybreak_lessons.json',
      Track.daybreak,
      textLoader: textLoader,
    );
  }

  Future<List<Lesson>> getLessonsByTrack(Track track) async {
    return _lessons.values.where((lesson) => lesson.track == track).toList()
      ..sort(
        (a, b) => (a.weekIndex ?? a.dayIndex ?? 0).compareTo(
          b.weekIndex ?? b.dayIndex ?? 0,
        ),
      );
  }

  Future<Lesson?> getLesson(String id) async => _lessons[id];

  Future<void> upsertProgress(
    Progress progress, {
    bool resolveAlias = true,
  }) async {
    final capturedUser = resolveAlias && _store != null
        ? _resolveUser(progress.userId)
        : null;
    await _ensureInitialized();
    final resolved = progress.copyWith(
      userId:
          capturedUser ??
          (resolveAlias ? _resolveUser(progress.userId) : progress.userId),
    );
    _progress.removeWhere(
      (item) =>
          item.lessonId == resolved.lessonId && item.userId == resolved.userId,
    );
    _progress.add(resolved);
    await _saveToDisk();
  }

  Future<List<Progress>> getProgressForUser(
    String userId, {
    bool resolveAlias = true,
  }) async {
    final capturedUser = resolveAlias && _store != null
        ? _resolveUser(userId)
        : null;
    await _ensureInitialized();
    final resolvedUser =
        capturedUser ?? (resolveAlias ? _resolveUser(userId) : userId);
    return _progress.where((item) => item.userId == resolvedUser).toList();
  }

  Future<void> upsertNote(Note note) async {
    await _ensureInitialized();
    final resolved = note.copyWith(userId: _resolveUser(note.userId));
    _notes.removeWhere(
      (_, n) => n.userId == resolved.userId && n.id == resolved.id,
    );
    _notes['${resolved.userId}|${resolved.id}'] = resolved;
    await _saveToDisk();
  }

  Future<List<Note>> getNotes(String userId, BibleRef ref) async {
    await _ensureInitialized();
    return _notes.values
        .where(
          (note) =>
              note.userId == _resolveUser(userId) &&
              note.ref.book == ref.book &&
              note.ref.chapter == ref.chapter,
        )
        .toList();
  }

  Future<List<Note>> getAllNotes(String userId) async {
    await _ensureInitialized();
    final list =
        _notes.values
            .where((note) => note.userId == _resolveUser(userId))
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  Future<void> deleteNote(String noteId, {bool fromCloud = false}) async {
    await _ensureInitialized();
    if (_notes.values.any(
      (n) => n.userId == _activeProfileId && n.id == noteId,
    )) {
      _notes.removeWhere(
        (_, n) => n.userId == _activeProfileId && n.id == noteId,
      );
      if (!fromCloud) await _queueStudyDeletion('note', noteId);
    }
    await _saveToDisk();
  }

  Future<void> _queueStudyDeletion(String kind, String id) async {
    final key = 'sync-deleted:$_activeProfileId';
    final raw = await getSetting(key);
    final pending = raw == null
        ? <String, dynamic>{}
        : jsonDecode(raw) as Map<String, dynamic>;
    pending['$kind:$id'] = {'kind': kind, 'id': id};
    await upsertSetting(key, jsonEncode(pending));
  }

  Future<void> applyCloudDeletion(String kind, String id) async {
    await _ensureInitialized();
    if (kind == 'note') await deleteNote(id, fromCloud: true);
    if (kind == 'journal') await deleteJournalEntry(id, fromCloud: true);
    if (kind == 'completion') {
      _progress.removeWhere(
        (p) => p.userId == _activeProfileId && p.lessonId == id,
      );
    }
    if (kind == 'memoryVerse') _memoryVerses.remove('$_activeProfileId|$id');
    await _saveToDisk();
  }

  Future<void> upsertSetting(String key, String value) async {
    await _ensureInitialized();
    await _prefs.setString(key, value);
    _settings[key] = value;
  }

  Future<String?> getSetting(String key) async {
    await _ensureInitialized();
    return _prefs.getString(key) ?? _settings[key];
  }

  Future<void> upsertMemoryVerse(MemoryVerse verse) async {
    await _ensureInitialized();
    if (_activeProfileId == 'local_user') _memoryVerses.remove(verse.id);
    _memoryVerses['$_activeProfileId|${verse.id}'] = verse;
    await _saveToDisk();
  }

  Future<List<MemoryVerse>> getMemoryVerses() async {
    await _ensureInitialized();
    return _memoryVerses.entries
        .where(
          (e) =>
              e.key.startsWith('$_activeProfileId|') ||
              (_activeProfileId == 'local_user' && !e.key.contains('|')),
        )
        .map((e) => e.value)
        .toList();
  }

  Future<void> upsertJournalEntry(JournalEntry entry) async {
    await _ensureInitialized();
    final resolved = entry.copyWith(userId: _resolveUser(entry.userId));
    _journalEntries.removeWhere(
      (_, j) => j.userId == resolved.userId && j.id == resolved.id,
    );
    _journalEntries['${resolved.userId}|${resolved.id}'] = resolved;
    await _saveToDisk();
  }

  Future<void> deleteJournalEntry(
    String entryId, {
    bool fromCloud = false,
  }) async {
    await _ensureInitialized();
    if (_journalEntries.values.any(
      (j) => j.userId == _activeProfileId && j.id == entryId,
    )) {
      _journalEntries.removeWhere(
        (_, j) => j.userId == _activeProfileId && j.id == entryId,
      );
      if (!fromCloud) await _queueStudyDeletion('journal', entryId);
    }
    await _saveToDisk();
  }

  Future<List<JournalEntry>> getJournalEntries(
    String userId, {
    Track? track,
  }) async {
    await _ensureInitialized();
    var entries = _journalEntries.values.where(
      (e) => e.userId == _resolveUser(userId),
    );
    if (track != null) {
      entries = entries.where((e) => e.sourceTrack == track);
    }
    final sorted = entries.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return sorted;
  }

  Future<void> upsertProfile(UserProfile profile) async {
    await _ensureInitialized();
    _profiles[profile.userId] = profile;
    await _saveToDisk();
  }

  Future<UserProfile?> getProfile(String userId) async {
    await _ensureInitialized();
    return _profiles[_resolveUser(userId)];
  }

  Future<List<UserProfile>> getProfiles() async {
    await _ensureInitialized();
    return _profiles.values.toList();
  }

  Future<void> switchProfile(String id) async {
    await _ensureInitialized();
    if (!_profiles.containsKey(id)) throw StateError('Unknown profile');
    _activeProfileId = id;
    await _saveToDisk();
  }

  Future<void> upsertStudent(Student student) async {
    await _ensureInitialized();
    _students[student.id] = student;
    await _saveToDisk();
  }

  Future<List<Student>> getStudents() async {
    await _ensureInitialized();
    final list = _students.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  Future<void> deleteStudent(String studentId) async {
    await _ensureInitialized();
    _students.remove(studentId);
    _attendance.removeWhere((_, value) => value.studentId == studentId);
    await _saveToDisk();
  }

  Future<void> upsertAttendance(AttendanceRecord record) async {
    await _ensureInitialized();
    _attendance[record.id] = record;
    await _saveToDisk();
  }

  Future<Map<String, AttendanceRecord>> getAttendanceForSession({
    required String lessonId,
    required String dateKey,
  }) async {
    await _ensureInitialized();
    final entries = _attendance.entries.where(
      (entry) =>
          entry.value.lessonId == lessonId && entry.value.dateKey == dateKey,
    );
    return Map<String, AttendanceRecord>.fromEntries(entries);
  }

  Future<List<AttendanceSessionSummary>> getAttendanceSessionHistory({
    required Track track,
    int limit = 8,
  }) async {
    await _ensureInitialized();
    final grouped = <String, List<AttendanceRecord>>{};

    for (final record in _attendance.values) {
      if (!_trackMatchesLessonId(record.lessonId, track)) {
        continue;
      }
      final sessionKey = '${record.dateKey}|${record.lessonId}';
      grouped.putIfAbsent(sessionKey, () => <AttendanceRecord>[]).add(record);
    }

    final summaries =
        grouped.values.map((records) {
          final presentCount = records.where((record) => record.present).length;
          final latestUpdate = records
              .map((record) => record.updatedAt)
              .reduce((a, b) => a.isAfter(b) ? a : b);
          return AttendanceSessionSummary(
            lessonId: records.first.lessonId,
            dateKey: records.first.dateKey,
            presentCount: presentCount,
            absentCount: records.length - presentCount,
            markedCount: records.length,
            updatedAt: latestUpdate,
          );
        }).toList()..sort((a, b) {
          final dateComparison = b.dateKey.compareTo(a.dateKey);
          if (dateComparison != 0) {
            return dateComparison;
          }
          return b.updatedAt.compareTo(a.updatedAt);
        });

    if (summaries.length <= limit) {
      return summaries;
    }
    return summaries.take(limit).toList();
  }

  bool _trackMatchesLessonId(String lessonId, Track track) {
    final lowercaseLessonId = lessonId.toLowerCase();
    return switch (track) {
      Track.primaryPals =>
        lowercaseLessonId.startsWith('primary_') ||
            lowercaseLessonId.startsWith('${track.name.toLowerCase()}_'),
      _ => lowercaseLessonId.startsWith('${track.name.toLowerCase()}_'),
    };
  }
}
