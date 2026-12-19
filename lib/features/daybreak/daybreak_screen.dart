import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/widgets/study_reader.dart';
import 'package:flutter/material.dart';

class DaybreakScreen extends StatelessWidget {
  const DaybreakScreen({
    required this.date,
    super.key,
    this.lessonId,
  });

  static const String routeName = 'daybreak';
  final DateTime date;
  final String? lessonId;

  @override
  Widget build(BuildContext context) => LessonRoute(
    track: Track.daybreak,
    id: lessonId,
    date: date,
  );
}
