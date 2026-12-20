import 'dart:convert';
import 'dart:io';

import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/bible_book.dart';
import 'package:afc_studymate/data/models/bible_ref.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/journal_entry.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/data/models/note.dart';
import 'package:afc_studymate/data/models/progress.dart';
import 'package:afc_studymate/data/models/verse.dart';
import 'package:afc_studymate/data/providers/user_providers.dart';
import 'package:afc_studymate/data/repositories/lesson_pdf_repository.dart';
import 'package:afc_studymate/data/repositories/lesson_repository.dart';
import 'package:afc_studymate/data/services/bible_service.dart';
import 'package:afc_studymate/data/services/schedule_service.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:afc_studymate/features/bible/bible_screen.dart';
import 'package:afc_studymate/utils/scripture_reference_parser.dart';
import 'package:afc_studymate/widgets/lesson_content.dart';
import 'package:afc_studymate/widgets/linked_verse.dart';
import 'package:afc_studymate/widgets/pdf_viewer_screen.dart';
import 'package:afc_studymate/widgets/study_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' show PdfDocument;

class _TestDatabase extends AppDatabase {
  List<Lesson> series = [];
  @override
  Future<List<Lesson>> getLessonsByTrack(Track track) async => series;
  @override
  Future<String?> getSetting(String key) async => null;
  @override
  Future<List<JournalEntry>> getJournalEntries(
    String userId, {
    Track? track,
  }) async => [];
  @override
  Future<List<Progress>> getProgressForUser(
    String userId, {
    bool resolveAlias = true,
  }) async => [];

  @override
  Future<List<Note>> getNotes(String userId, BibleRef ref) async => [];
  @override
  Future<List<Note>> getAllNotes(String userId) async => [];
}

class _TestBible extends BibleService {
  @override
  Future<List<BibleBook>> getBooks(Translation translation) async => const [
    BibleBook(number: 43, name: 'John'),
    BibleBook(number: 44, name: 'Acts'),
    BibleBook(number: 19, name: 'Psalms'),
  ];

  @override
  Future<int> getChapterCount(String book, Translation translation) async => 21;

  @override
  Future<List<Verse>> getChapter(
    String book,
    int chapter,
    Translation translation,
  ) async {
    return [
      for (var i = 1; i <= (book == 'Psalms' ? 176 : 36); i++)
        Verse(book, chapter, i, 'Chapter verse $i'),
    ];
  }

  @override
  Future<List<Verse>> getPassage(BibleRef ref, Translation translation) async {
    expect(ref, const BibleRef(book: 'John', chapter: 3, verseStart: 16));
    return const [Verse('John', 3, 16, 'For God so loved the world')];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BibleService bible;
  setUp(() {
    bible = BibleService(
      supportDirectoryBuilder: () async => Directory('assets/db'),
    );
  });
  tearDown(() => bible.dispose());

  // When the browser export is present, exercise the Dart parser on the
  // identical paragraph boundaries and reference fields as the browser audit.
  final catalog = File('browser/public/catalog/index.json');
  test(
    'Dart resolves the shared interactive lesson corpus',
    () async {
      final index =
          jsonDecode(await catalog.readAsString()) as Map<String, dynamic>;
      final links = <String>{};
      final fingerprint = StringBuffer();
      var count = 0;
      for (final unit
          in (index['units'] as List).cast<Map<String, dynamic>>()) {
        final file = File('browser/public${unit['path']}');
        for (final row
            in (jsonDecode(await file.readAsString()) as List)
                .cast<Map<String, dynamic>>()) {
          final main = (row['references'] as List).join('; ');
          final reading = ScriptureReferenceParser.parseReferenceList(
            main,
          ).firstOrNull;
          for (final field in <String>[
            row['title'] as String,
            if (main != row['title']) main,
            for (final section
                in (row['sections'] as List).cast<Map<String, dynamic>>()) ...[
              section['title'] as String,
              ...(section['text'] as String).split(RegExp(r'\n\n+')),
            ],
            ...(row['questions'] as List).cast<String>(),
          ]) {
            for (final link in ScriptureReferenceParser.findInText(
              field,
              context: reading,
            )) {
              fingerprint.writeln(
                [
                  row['id'],
                  link.start,
                  link.end,
                  link.reference.displayText,
                ].join('|'),
              );
              links.add(link.reference.displayText);
              count++;
            }
          }
        }
      }
      expect(count, 27242);
      // Compare every link's lesson, text offsets and destination with the browser.
      expect(
        sha256.convert(utf8.encode(fingerprint.toString())).toString(),
        '4c1cbbbd8eaecfeec9b6e2861e8e4f05992707c7be11cb3d7bd96e7af556ec5c',
      );
      expect(links, hasLength(18153));
      for (final link in links) {
        final parsed = ScriptureReferenceParser.parseReferenceList(link);
        expect(parsed.single.displayText, link);
      }
    },
    skip: catalog.existsSync()
        ? false
        : 'Run python3 scripts/export_browser_catalog.py for the cross-platform audit.',
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('parses consecutive references and resolves local chapter context', () {
    final refs = ScriptureReferenceParser.findInText(
      'II Kings 1:1 through 8:15; John 3:16, 18; 4:1–3, 1 Peter 2:9. '
      'Compare chapter 13, verses 35 and 36. Jude 5–7. At 8:31 in the morning.',
      context: const BibleRef(book: 'Mark', chapter: 1),
    );
    expect(refs.map((m) => m.reference.displayText), [
      '2 Kings 1:1-8:15',
      'John 3:16',
      'John 3:18',
      'John 4:1-3',
      '1 Peter 2:9',
      'Mark 13',
      'Mark 13:35',
      'Mark 13:36',
      'Jude 1:5-7',
    ]);
    expect(
      ScriptureReferenceParser.parseReferenceList(
        'John 3:99; Job 0:1; Luke 3:5-2',
      ),
      isEmpty,
    );
  });

  test(
    'keeps numbered books, line breaks and local chapter qualifiers apart',
    () {
      final matches = ScriptureReferenceParser.findInText(
        'Joshua 5:13 — Joshua\n2 Samuel 11:2 — David\nJohn 3:1,2\nJohn 10:29,30. '
        'Read verses 16-24 of chapter 15. See Isaiah 51, verses 9 and 17.',
        context: const BibleRef(
          book: '1 Chronicles',
          chapter: 13,
          chapterEnd: 17,
        ),
      );
      expect(matches.map((m) => m.reference.displayText), [
        'Joshua 5:13',
        '2 Samuel 11:2',
        'John 3:1',
        'John 3:2',
        'John 10:29',
        'John 10:30',
        '1 Chronicles 15:16-24',
        '1 Chronicles 15',
        'Isaiah 51',
        'Isaiah 51:9',
        'Isaiah 51:17',
      ]);
    },
  );

  test('single verse and chapter boundaries in both bundled Bibles', () async {
    for (final t in Translation.values) {
      Future<List<String>> read(String value) async {
        final target = ScriptureReferenceParser.parseReferenceList(
          value,
        ).single;
        final rows = await bible.getPassage(
          BibleRef.fromJson(target.toJson()),
          t,
        );
        return rows.map((r) => [r.chapter, r.verse].join(':')).toList();
      }

      expect(await read('John 3:16'), ['3:16']);
      expect(await read('Genesis 1:31–2:3'), ['1:31', '2:1', '2:2', '2:3']);
      expect(await read('2 Kings 1:1 through 8:15'), hasLength(209));
      expect(await read('Genesis 1–2'), hasLength(56));
    }
  });

  test(
    'all bundled series seed, including repaired lessons and readings',
    () async {
      SharedPreferences.setMockInitialValues({});
      final dir = await Directory.systemTemp.createTemp('study-seed-');
      final db = AppDatabase(directoryBuilder: () async => dir);
      addTearDown(() async {
        await db.close();
        await dir.delete(recursive: true);
      });
      await db.seedFromAssets(textLoader: (path) => File(path).readAsString());
      final repo = LessonRepository(
        database: db,
        scheduleService: ScheduleService(),
        publishedCalendar: PublishedCalendar(db),
      );
      final sunday = await repo.getSundayLessonForDate(
        Track.search,
        DateTime(2026, 12, 20),
      );
      expect(sunday?.title, "God's Love");
      expect(sunday?.displayNumber, 120);
      final discovery = await repo.getDiscoveryLessonForDate(
        DateTime(2026, 12, 23),
      );
      expect(discovery?.title, 'Judgment of Judah');
      expect(discovery?.id, 'discovery_31');
      expect(discovery!.bibleReferences.first.displayText, 'Ezekiel 4:1-24:27');
      for (final translation in Translation.values) {
        final reading = await bible.getPassage(
          discovery.bibleReferences.first,
          translation,
        );
        expect((reading.first.chapter, reading.first.verse), (4, 1));
        expect((reading.last.chapter, reading.last.verse), (24, 27));
        expect(reading.map((v) => v.chapter).toSet(), hasLength(21));
      }
      expect(
        (await repo.getDiscoveryLessonForDate(DateTime(2026, 12, 20)))?.id,
        discovery.id,
      );
      expect(
        (await repo.getDiscoveryLessonForDate(DateTime(2026, 12, 30)))?.id,
        'discovery_32',
      );
      final sequence = (await repo.getLessonsForTrack(
        Track.discovery,
      )).map((l) => l.id).toList();
      expect(
        sequence,
        ScheduleService.numberedWeeks()
            .where((r) => r['series'] == 'discovery')
            .map((r) => r['lesson_id']),
      );
      expect(sequence[sequence.indexOf('discovery_41') + 1], 'discovery_15');
      final passages = lessonPassages(sunday!).map((r) => r.displayText);
      expect(
        passages,
        containsAll(['Matthew 1:21', 'John 16:27', '1 John 4:9']),
      );
      for (final track in Track.values) {
        for (final l in await db.getLessonsByTrack(track)) {
          final sections = lessonParts(l);
          expect(sections, isNotEmpty, reason: l.id);
          expect(
            sections.expand((s) => s.questions).every((q) => q.text.isNotEmpty),
            isTrue,
            reason: l.id,
          );
        }
      }
      expect(
        (await repo.getSundayLessonForDate(
          Track.answer,
          DateTime(2026, 12, 20),
        ))?.id,
        'answer_120',
      );
      final counts = {
        for (final t in Track.values) t: (await db.getLessonsByTrack(t)).length,
      };
      expect(counts, {
        Track.beginners: 86,
        Track.primaryPals: 156,
        Track.answer: 208,
        Track.search: 208,
        Track.discovery: 143,
        Track.daybreak: 1001,
      });
      expect(
        (await db.getLesson('1a'))!.bibleReferences.map((v) => v.displayText),
        [
          'Revelation 21:10-12',
          'Revelation 21:18-23',
          'Revelation 22:1',
          'Revelation 22:2',
        ],
      );
      final background =
          (await db.getLesson('daybreak_3'))!.payload['background'] as String;
      expect(background, isNot(contains('2 Kings 2:1-25')));
      expect(background, contains('also the watching sons'));
      const documents = LessonPdfRepository();
      final guides = <String>{};
      final student = <String>{};
      for (final lesson in await db.getLessonsByTrack(Track.discovery)) {
        final guide = documents.teacherGuideForLesson(lesson)!;
        final text = documents.studentPdfForLesson(lesson)!;
        guides.add([guide.path, guide.initialPage].join('#'));
        student.add([text.path, text.initialPage].join('#'));
      }
      expect(guides, hasLength(143));
      expect(student, hasLength(143));
      for (final t in [Track.discovery, Track.daybreak]) {
        for (final lesson in await db.getLessonsByTrack(t)) {
          expect(lesson.bibleReferences, isNotEmpty, reason: lesson.id);
        }
      }
    },
  );

  Future<String> firstPageText(LessonPdfDocument guide) async {
    final manifest =
        jsonDecode(
              await File('assets/data_packs/manifest.json').readAsString(),
            )
            as Map<String, dynamic>;
    final asset = (manifest['bundles'] as List)
        .cast<Map<String, dynamic>>()
        .singleWhere(
          (b) => b['logicalAssetPath'] == guide.path,
        );
    final bytes = gzip.decode(
      await File(asset['compressedAssetPath'] as String).readAsBytes(),
    );
    final pdf = PdfDocument(inputBytes: bytes);
    addTearDown(pdf.dispose);
    return guideReadingText(pdf, guide.initialPage!);
  }

  test(
    'Both Discovery editions open on the assigned Ezekiel reading',
    () async {
      const lesson = Lesson(
        id: 'discovery_31',
        track: Track.discovery,
        title: 'Judgment of Judah',
        bibleReferences: [],
        payload: {},
      );
      const pdfs = LessonPdfRepository();
      for (final edition in [
        pdfs.studentPdfForLesson(lesson)!,
        pdfs.teacherGuideForLesson(lesson)!,
      ]) {
        final text = await firstPageText(edition);
        final refs = ScriptureReferenceParser.parseReferenceList(text);
        expect(refs.map((r) => r.displayText), contains('Ezekiel 4:1-24:27'));
      }
    },
  );

  test(
    'The actual Search 120 guide opens on God’s Love with linked passages',
    () async {
      const lesson = Lesson(
        id: 'lesson_120',
        track: Track.search,
        displayNumber: 120,
        title: "God's Love",
        bibleReferences: [],
        payload: {},
      );
      final guide = const LessonPdfRepository().teacherGuideForLesson(lesson)!;
      final text = await firstPageText(guide);
      expect(text, contains('Lesson 120'));
      expect(text, contains(RegExp('God.s Love')));
      final refs = ScriptureReferenceParser.parseReferenceList(text);
      expect(
        refs.map((r) => r.displayText),
        containsAll([
          'John 16:27',
          'Matthew 1:21',
          'Matthew 2:1-15',
          '1 Peter 1:8',
          'John 3:16',
          '1 John 4:9',
        ]),
      );
    },
  );
  testWidgets(
    'Guide toolbar preserves the page through notes, Scripture and focus',
    (tester) async {
      // Use the actual PDF parser and viewer with only the native rasterizer stubbed.
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const channel = MethodChannel('syncfusion_flutter_pdfviewer');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'initializePdfRenderer':
            return '3';
          case 'getPagesHeight':
            return List<double>.filled(3, 792);
          case 'getPagesWidth':
            return List<double>.filled(3, 612);
          default:
            return null;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final file = await tester.runAsync(() async {
        final doc = PdfDocument();
        for (var i = 0; i < 3; i++) {
          doc.pages.add();
        }
        final temp = await Directory.systemTemp.createTemp('reader-guide-');
        final file = await File(
          '${temp.path}/sample.pdf',
        ).writeAsBytes(doc.saveSync());
        doc.dispose();
        return file;
      });
      addTearDown(() => file!.parent.delete(recursive: true));
      const lesson = Lesson(
        id: 'lesson_120',
        title: "God's Love",
        track: Track.search,
        bibleReferences: [BibleRef(book: 'John', chapter: 3, verseStart: 16)],
        payload: {},
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(_TestDatabase()),
            bibleServiceProvider.overrideWithValue(_TestBible()),
            userProfileProvider.overrideWith((ref) async => defaultUserProfile),
          ],
          child: MaterialApp(
            home: PdfViewerScreen(
              pdfPath: file!.path,
              lesson: lesson,
              initialPage: 2,
            ),
          ),
        ),
      );
      // No native bitmap arrives in this test, so the page loader continues
      // animating. Pump just the dialog and page transition frames.
      Future<void> transition() async {
        for (var frame = 0; frame < 8; frame++) {
          await tester.pump(const Duration(milliseconds: 90));
        }
      }

      for (var i = 0; i < 60 && find.text('2 / 3').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 80));
      }
      await transition();
      expect(find.text('2 / 3'), findsOneWidget);
      await tester.tap(find.byTooltip('Bookmark page'));
      await tester.pump();
      await tester.tap(find.text('Notes'));
      await transition();
      await tester.enterText(find.byType(TextField), 'Discuss John 3:16');
      await tester.tap(find.text('Save'));
      await transition();
      await tester.tap(find.text('Scripture'));
      await transition();
      await tester.tap(find.byType(LinkedVerse).first);
      await transition();
      expect(
        find.textContaining('For God so loved', findRichText: true),
        findsWidgets,
      );
      for (var i = 0; i < 2; i++) {
        await tester.binding.handlePopRoute();
        await transition();
      }
      await tester.tap(find.byType(PopupMenuButton<String>));
      await transition();
      await tester.tap(find.text('Focus mode'));
      await transition();
      await tester.tap(find.byTooltip('Exit focus mode'));
      await transition();
      expect(find.text('2 / 3'), findsOneWidget);
      await tester.tap(find.byTooltip('Next page'));
      await transition();
      expect(find.text('3 / 3'), findsOneWidget);
      await tester.tap(find.text('Saved'));
      await transition();
      expect(
        find.textContaining('Discuss', findRichText: true),
        findsOneWidget,
      );
      await tester.tap(find.text('Page 2'));
      await transition();
      expect(find.byTooltip('Remove bookmark'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await transition();
    },
  );
  test('PDF preparation persists by physical page and reopens where left', () {
    final s = DocumentStudy(9)..page = 11;
    s.bookmarks.addAll([10, 9]);
    s.notes[9] = 'John 3:16';
    s.excerpts[11] = ['God’s Love'];
    s.regions[(11, 'God’s Love')] = [const Rect.fromLTWH(10, 15, 20, 9)];
    final restored = DocumentStudy.read(s.encode(), 9);
    expect(restored.page, 11);
    expect(restored.regions, s.regions);
    expect(restored.savedPages, [9, 10, 11]);
    expect(restored.notes[9], 'John 3:16');
    expect(restored.excerpts[11], ['God’s Love']);
    expect(DocumentStudy.read(null, 9).savedPages, isEmpty);
    expect(DocumentStudy.read('bad data', 9).page, 9);
  });
  testWidgets(
    'A phone reader keeps its place across Scripture and adjacent lessons',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'local_user:audio_preference': 'device',
      });
      tester.view.physicalSize = const Size(320, 710);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final lesson = Lesson(
        id: 'lesson_120',
        track: Track.search,
        title: "God's Love",
        displayNumber: 120,
        bibleReferences: const [
          BibleRef(book: 'John', chapter: 3, verseStart: 16),
        ],
        payload: {
          'exposition': List.filled(55, 'A study of God’s love.').join(' '),
          'questions': const [
            {'id': 'q1', 'prompt': 'Read John 3:16.'},
          ],
        },
      );
      final db = _TestDatabase()
        ..series = [
          lesson,
          lesson.copyWith(
            id: 'lesson_121',
            title: 'Unity Among Believers',
            displayNumber: 121,
          ),
        ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bibleServiceProvider.overrideWithValue(_TestBible()),
            appDatabaseProvider.overrideWithValue(db),
            userProfileProvider.overrideWith((ref) async => defaultUserProfile),
          ],
          child: MaterialApp(home: StudyReader(lesson: lesson)),
        ),
      );
      await tester.pumpAndSettle();
      final scroll = find.byType(SingleChildScrollView).first;
      double offset() =>
          tester.widget<SingleChildScrollView>(scroll).controller!.offset;
      await tester.drag(scroll, const Offset(0, -430));
      await tester.pumpAndSettle();
      final spot = offset();
      expect(spot, greaterThan(0));
      await tester.tap(find.byTooltip('Scripture'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(LinkedVerse).last);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('For God so loved', findRichText: true),
        findsWidgets,
      );
      for (var i = 0; i < 2; i++) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expect(offset(), closeTo(spot, 1));
      await tester.tap(find.byTooltip('Next lesson'));
      await tester.pumpAndSettle();
      expect(
        find.text('Unity Among Believers', findRichText: true),
        findsOneWidget,
      );
      expect(offset(), 0);
      await tester.tap(find.byTooltip('Previous lesson'));
      await tester.pumpAndSettle();
      expect(offset(), closeTo(spot, 2));
      await tester.tap(find.text('Sections'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Study questions').last);
      await tester.pumpAndSettle();
      expect(offset(), greaterThan(spot));
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'A lesson opens Psalm 119:176 without changing the regular reading place',
    (tester) async {
      const key = 'bible:local_user:place';
      final place = jsonEncode(
        const BibleRef(book: 'John', chapter: 3, verseStart: 16).toJson(),
      );
      SharedPreferences.setMockInitialValues({key: place});
      tester.view.physicalSize = const Size(390, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bibleServiceProvider.overrideWithValue(_TestBible()),
            appDatabaseProvider.overrideWithValue(_TestDatabase()),
            userProfileProvider.overrideWith((ref) async => defaultUserProfile),
          ],
          child: const MaterialApp(
            home: BibleScreen(
              initialBook: 'Psalms',
              initialChapter: 119,
              highlightVerse: 176,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chapter verse 176').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Reading appearance'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Slider).first, const Offset(245, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Chapter verse 176').hitTestable(), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getString(key), place);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Bible navigation, history and reading controls on a narrow phone',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 690);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bibleServiceProvider.overrideWithValue(_TestBible()),
            appDatabaseProvider.overrideWithValue(_TestDatabase()),
            userProfileProvider.overrideWith((ref) async => defaultUserProfile),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(320, 690),
                textScaler: TextScaler.linear(1.5),
              ),
              child: BibleScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text('John 1').first);
      await tap(find.text('John'));
      await tap(find.text('21').hitTestable().last);
      await tap(find.byTooltip('Next chapter · Acts 1'));
      expect(find.text('Acts 1'), findsWidgets);
      await tap(find.byTooltip('Bible tools'));
      await tap(find.text('Back to John 21'));
      expect(find.text('John 21'), findsWidgets);
      await tap(find.text('Go to verse'));
      await tap(find.text('8').hitTestable().last);
      expect(find.text('Chapter verse 8').hitTestable(), findsOneWidget);
      await tap(find.byTooltip('Bible tools'));
      await tap(find.text('Reading appearance'));
      await tap(find.text('Sans serif'));
      await tester.ensureVisible(find.text('Done'));
      await tap(find.text('Done'));
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'bible:local_user:serif',
        ),
        isFalse,
      );
      await tap(find.byTooltip('Bible tools'));
      await tap(find.text('Scroll wheels'));
      await tap(find.text('Go'));
      expect(find.text('John 21'), findsWidgets);
      await tap(find.byTooltip('Bible tools'));
      await tap(find.text('Focus mode'));
      await tap(find.byTooltip('Exit focus mode'));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'a continuation inside a lesson opens the exact verse and closes',
    (tester) async {
      SharedPreferences.setMockInitialValues({'low_resource_mode': true});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bibleServiceProvider.overrideWithValue(_TestBible()),
            appDatabaseProvider.overrideWithValue(_TestDatabase()),
            userProfileProvider.overrideWith((ref) async => defaultUserProfile),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SafeArea(child: ScriptureText('Read John 3:15, 16.')),
            ),
          ),
        ),
      );
      expect(find.byType(LinkedVerse), findsNWidgets(2));
      await tester.tap(find.text('16'));
      await tester.pumpAndSettle();
      expect(find.text('John 3:16'), findsOneWidget);
      expect(
        find.textContaining('For God so loved', findRichText: true),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Close passage'));
      await tester.pumpAndSettle();
      expect(find.text('John 3:16'), findsNothing);
      await tester.tap(find.text('16'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Read in Bible'));
      await tester.pumpAndSettle();
      expect(find.text('Chapter verse 16').hitTestable(), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(LinkedVerse), findsNWidgets(2));
    },
  );
}
