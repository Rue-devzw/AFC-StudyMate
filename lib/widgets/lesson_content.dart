import 'package:afc_studymate/data/models/bible_ref.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/utils/scripture_reference_parser.dart';

String lessonNumber(Lesson lesson) => lesson.track == Track.primaryPals
    ? lesson.id
    : (lesson.displayNumber ?? ((lesson.dayIndex ?? lesson.weekIndex ?? 0) + 1))
          .toString();

class LessonPart {
  const LessonPart(
    this.title,
    this.text, {
    this.image,
    this.matching,
    this.questions = const [],
  });
  final String title;
  final String text;
  final String? image;
  final Map<String, String>? matching;
  final List<({String prompt, String text})> questions;
}

/// One ordered outline drives reading, narration, section jumps and Scripture.
List<LessonPart> lessonParts(Lesson lesson) {
  final data = lesson.payload;
  final results = <LessonPart>[];
  String flatten(dynamic value) {
    if (value is List) return value.map(flatten).join('\n\n');
    if (value is Map) return value.values.map(flatten).join('\n');
    return value is String ? value.trim() : '';
  }

  void add(
    String title,
    dynamic raw, {
    String? image,
    Map<String, String>? matching,
  }) {
    final text = flatten(raw);
    if (text.isEmpty && (image ?? '').isEmpty && matching == null) return;
    final heading = title.toLowerCase() == 'text' || title.isEmpty
        ? 'Lesson'
        : title;
    if (results.isNotEmpty &&
        results.last.title == heading &&
        image == null &&
        results.last.image == null &&
        matching == null &&
        results.last.matching == null) {
      final previous = results.removeLast();
      results.add(LessonPart(heading, '${previous.text}\n\n$text'));
    } else {
      results.add(LessonPart(heading, text, image: image, matching: matching));
    }
  }

  final key = data['keyVerse'];
  add('Key verse', key is Map ? key['text'] : key);
  add('Memory verse', data['memoryVerse']);
  for (final item
      in (data['sections'] as List? ?? []).whereType<Map<dynamic, dynamic>>()) {
    add(
      (item['title'] ?? item['sectionTitle'] ?? 'Lesson') as String,
      item['text'] ?? item['sectionContent'],
      image: item['imagePath'] as String?,
    );
  }
  add('Lesson', data['exposition'] ?? data['story']);
  add('Devotion', data['devotion']);
  add('Background', data['background']);
  add('Outline', data['amplifiedOutline']);
  add('Supplemental Scripture', data['supplementalScripture']);
  add('Further reading', data['resourceMaterial']);
  final quarter = (data['quarterReadings'] as List? ?? [])
      .whereType<Map<dynamic, dynamic>>();
  add('Readings from this quarter', [
    for (final r in quarter) 'Lesson ${r['lesson']} · ${r['reading']}',
  ]);
  for (final item
      in (data['activities'] as List? ?? [])
          .whereType<Map<dynamic, dynamic>>()) {
    final extra = Map.of(item['data'] as Map? ?? {})
      ..removeWhere(
        (k, _) => const [
          'title',
          'type',
          'image_description',
          'solution',
          'instructions',
        ].contains(k),
      );
    final matching =
        (item['type'] ?? '').toString().toLowerCase().contains('match') &&
        extra.isNotEmpty &&
        extra.values.every((v) => v is String) &&
        !(item['data'] as Map).containsKey('instructions');
    add((item['title'] ?? 'Activity') as String, [
      item['instructions'],
      if (!matching) extra,
    ], matching: matching ? Map<String, String>.from(extra) : null);
  }
  final parents = data['parentGuide'] as Map?;
  add('Parents’ corner', parents?['parentsCorner']);
  add('Family devotions', [
    for (final r
        in (parents?['familyDevotions'] as List? ?? [])
            .whereType<Map<dynamic, dynamic>>())
      '${r['day']} · ${r['prompt']}',
  ]);
  final questions =
      (data['questions'] ?? data['aCloserLook'] ?? <dynamic>[]) as List;
  if (questions.isNotEmpty) {
    results.add(
      LessonPart(
        lesson.track == Track.daybreak ? 'A closer look' : 'Study questions',
        '',
        questions: [
          for (final q in questions)
            if (q is Map)
              (
                prompt: (q['id'] ?? q['prompt']).toString(),
                text: flatten(q['prompt']),
              )
            else
              (prompt: flatten(q), text: flatten(q)),
        ],
      ),
    );
  }
  add('Conclusion', data['conclusion']);
  return results;
}

String lessonNarration(Lesson lesson) => [
  lesson.title,
  ...lesson.bibleReferences.map((r) => r.displayText),
  for (final part in lessonParts(lesson)) ...[
    part.title,
    part.text,
    ...part.questions.map((q) => q.text),
  ],
].join('\n\n');

List<BibleRef> lessonPassages(Lesson l) {
  final refs = l.bibleReferences.toSet();
  for (final paragraph in lessonNarration(l).split(RegExp(r'\n\n+'))) {
    for (final match in ScriptureReferenceParser.findInText(
      paragraph,
      context: l.bibleReferences.firstOrNull,
    )) {
      refs.add(match.reference);
    }
  }
  return refs.toList();
}
