import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/utils/scripture_reference_parser.dart';
import 'package:afc_studymate/widgets/lesson_display_options.dart';
import 'package:flutter/material.dart';

class BeginnersLessonView extends StatelessWidget {
  const BeginnersLessonView({required this.lesson, super.key});

  final Lesson lesson;

  @override
  Widget build(BuildContext context) {
    final sections = (lesson.payload['sections'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final section in sections) ...[
            if (section['sectionTitle'] case final String heading
                when heading.isNotEmpty && heading.toLowerCase() != 'text')
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ScriptureText(
                  heading,
                  style: theme.textTheme.titleLarge,
                ),
              ),
            if (section['imagePath'] case final String path
                when path.isNotEmpty)
              Image.asset(path, fit: BoxFit.cover),
            for (final paragraph in (section['sectionContent'] as String).split(
              '\n\n',
            ))
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: ScriptureText(
                  paragraph,
                  style: lessonReadingTextStyle(
                    context,
                    baseStyle: theme.textTheme.bodyLarge?.copyWith(height: 1.7),
                    sizeFactor: 1.12,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
