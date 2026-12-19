import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/widgets/study_reader.dart';
import 'package:flutter/material.dart';

class PublishedLessonView extends StatelessWidget {
  const PublishedLessonView({required this.lesson, super.key});
  final Lesson lesson;
  @override
  Widget build(BuildContext context) =>
      StudyReader(key: ValueKey(lesson.id), lesson: lesson);
}
