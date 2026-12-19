import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/widgets/study_reader.dart';
import 'package:flutter/material.dart';

class SundaySchoolLessonDetailScreen extends StatelessWidget {
  const SundaySchoolLessonDetailScreen({required this.lessonId, super.key});

  static const String routeName = 'sundaySchoolLessonDetail';

  final String lessonId;

  @override
  Widget build(BuildContext context) => LessonRoute(
    track: Track.search,
    id: lessonId,
  );
}
