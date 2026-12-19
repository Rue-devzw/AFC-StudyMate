/// Records active reading time without counting backgrounded screens.
class StudyReadingSession {
  StudyReadingSession({required this.wordCount});
  final int wordCount;
  int activeSeconds = 0;
  bool reachedEnd = false;
  bool narrationFinished = false;
  void tick({required bool active}) {
    if (active) activeSeconds++;
  }

  bool get studied =>
      narrationFinished ||
      (reachedEnd && activeSeconds >= (wordCount < 120 ? 15 : 60));
}
