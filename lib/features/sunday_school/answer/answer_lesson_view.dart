import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/utils/scripture_reference_parser.dart';
import 'package:afc_studymate/widgets/lesson_display_options.dart';
import 'package:flutter/material.dart';

class AnswerLessonView extends StatelessWidget {
  const AnswerLessonView({required this.lesson, super.key});
  final Lesson lesson;

  @override
  Widget build(BuildContext context) {
    final payload = lesson.payload;
    final story = (payload['story'] as List? ?? const []).cast<String>();
    final key = payload['keyVerse'] as Map?;
    final activities = (payload['activities'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final theme = Theme.of(context);
    final prose = lessonReadingTextStyle(
      context,
      baseStyle: theme.textTheme.bodyLarge?.copyWith(height: 1.7),
    );
    final heading = lessonReadingTextStyle(
      context,
      baseStyle: theme.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.bold,
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (key != null && (key['text'] as String? ?? '').trim().isNotEmpty)
            Container(
              padding: const EdgeInsets.all(18),
              margin: const EdgeInsets.only(bottom: 24),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ScriptureText(
                    key['title'] as String? ?? 'Key verse',
                    style: heading,
                  ),
                  const SizedBox(height: 8),
                  ScriptureText(
                    key['text'] as String,
                    style: prose.copyWith(fontStyle: FontStyle.italic),
                  ),
                ],
              ),
            ),
          for (final paragraph in story)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: ScriptureText(paragraph, style: prose),
            ),
          for (final item in activities)
            if (item['instructions'] case final String text
                when text.trim().isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: ScriptureText(
                  item['title'] as String? ?? 'Activity',
                  style: heading,
                ),
                children: [ScriptureText(text, style: prose)],
              ),
        ],
      ),
    );
  }
}
