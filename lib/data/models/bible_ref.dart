import 'package:meta/meta.dart';

@immutable
class BibleRef {
  const BibleRef({
    required this.book,
    required this.chapter,
    this.verseStart,
    this.verseEnd,
    this.chapterEnd,
  });

  factory BibleRef.fromJson(Map<String, dynamic> json) {
    return BibleRef(
      book: json['book'] as String,
      chapter: json['chapter'] as int,
      verseStart: json['verseStart'] as int?,
      chapterEnd: json['chapterEnd'] as int?,
      verseEnd: json['verseEnd'] as int?,
    );
  }

  final String book;
  final int chapter;
  final int? verseStart;
  final int? verseEnd;
  final int? chapterEnd;

  BibleRef copyWith({
    String? book,
    int? chapter,
    int? verseStart,
    int? chapterEnd,
    int? verseEnd,
  }) {
    return BibleRef(
      book: book ?? this.book,
      chapter: chapter ?? this.chapter,
      verseStart: verseStart ?? this.verseStart,
      chapterEnd: chapterEnd ?? this.chapterEnd,
      verseEnd: verseEnd ?? this.verseEnd,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'book': book,
    'chapter': chapter,
    'verseStart': verseStart,
    if (chapterEnd != null) 'chapterEnd': chapterEnd,
    'verseEnd': verseEnd,
  };

  bool contains(String name, int chapterNumber, int verseNumber) {
    final lastChapter = chapterEnd ?? chapter;
    if (book != name ||
        chapterNumber < chapter ||
        chapterNumber > lastChapter) {
      return false;
    }
    if (chapterNumber == chapter && verseNumber < (verseStart ?? 1)) {
      return false;
    }
    final lastVerse = verseEnd ?? (chapterEnd == null ? verseStart : null);
    return chapterNumber != lastChapter ||
        lastVerse == null ||
        verseNumber <= lastVerse;
  }

  String get displayText {
    final buffer = StringBuffer('$book $chapter');

    if (verseStart != null) buffer.write(':$verseStart');
    if (chapterEnd != null) buffer.write('-$chapterEnd');
    if (verseEnd != null && (chapterEnd != null || verseEnd != verseStart)) {
      buffer.write(chapterEnd == null ? '-$verseEnd' : ':$verseEnd');
    }
    return buffer.toString();
  }

  @override
  int get hashCode =>
      Object.hash(book, chapter, chapterEnd, verseStart, verseEnd);

  @override
  bool operator ==(Object other) {
    return other is BibleRef &&
        other.book == book &&
        other.chapter == chapter &&
        other.chapterEnd == chapterEnd &&
        other.verseStart == verseStart &&
        other.verseEnd == verseEnd;
  }

  @override
  String toString() => 'BibleRef($book $chapter:$verseStart-$verseEnd)';
}
