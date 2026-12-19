import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/widgets/study_reader.dart';
import 'package:flutter/material.dart';

class DiscoveryScreen extends StatelessWidget {
  const DiscoveryScreen({super.key, this.lessonId});

  static const String routeName = 'discovery';
  final String? lessonId;

  @override
  Widget build(BuildContext context) => LessonRoute(
    track: Track.discovery,
    id: lessonId,
  );
}
