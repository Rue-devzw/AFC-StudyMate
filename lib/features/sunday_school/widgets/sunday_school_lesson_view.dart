import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/features/sunday_school/answer/answer_lesson_view.dart';
import 'package:afc_studymate/features/sunday_school/beginners/beginners_lesson_view.dart';
import 'package:afc_studymate/features/sunday_school/discovery/discovery_lesson_view.dart';
import 'package:afc_studymate/features/sunday_school/primary_pals/primary_pals_lesson_view.dart';
import 'package:afc_studymate/features/sunday_school/search/search_lesson_view.dart';
import 'package:afc_studymate/utils/scripture_reference_parser.dart';
import 'package:afc_studymate/widgets/lesson_document_actions.dart';
import 'package:afc_studymate/widgets/linked_verse.dart';
import 'package:flutter/material.dart';

class SundaySchoolLessonView extends StatelessWidget {
  const SundaySchoolLessonView({required this.lesson, super.key});

  final Lesson lesson;

  @override
  Widget build(BuildContext context) {
    final content = switch (lesson.track) {
      Track.beginners => BeginnersLessonView(lesson: lesson),
      Track.primaryPals => PrimaryPalsLessonView(lesson: lesson),
      Track.answer => AnswerLessonView(lesson: lesson),
      Track.search => SearchLessonView(lesson: lesson),
      Track.discovery => DiscoveryLessonView(lesson: lesson),
      _ => _ComingSoonPlaceholder(lesson: lesson),
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (lesson.track != Track.discovery &&
            lesson.bibleReferences.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: LessonPassages(lesson.bibleReferences),
          ),
        if (lesson.payload['memoryVerse'] case final String verse
            when verse.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 8),
            child: ScriptureText(
              verse,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                height: 1.6,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        LessonDocumentActions(
          lesson: lesson,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        ),
        if (lesson.payload['quarterReadings'] case final List<dynamic> rows)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: ExpansionTile(
              title: const Text('Readings from this quarter'),
              children: [
                for (final row in rows.cast<Map<String, dynamic>>())
                  ListTile(
                    title: Text('Lesson ${row['lesson']}'),
                    subtitle: ScriptureText(row['reading'] as String),
                  ),
              ],
            ),
          ),
        content,
      ],
    );
  }
}

class _ComingSoonPlaceholder extends StatelessWidget {
  const _ComingSoonPlaceholder({required this.lesson});

  final Lesson lesson;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(lesson.title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 16),
          const Text('Lesson format coming soon.'),
        ],
      ),
    );
  }
}
