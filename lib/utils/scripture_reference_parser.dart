import 'package:afc_studymate/data/models/bible_ref.dart';
import 'package:afc_studymate/utils/scripture_books.dart';
import 'package:afc_studymate/widgets/linked_verse.dart';
import 'package:flutter/material.dart';

class ScriptureReferenceMatch {
  const ScriptureReferenceMatch({
    required this.reference,
    required this.start,
    required this.end,
    required this.rawText,
    required this.displayText,
  });

  final BibleRef reference;
  final int start;
  final int end;
  final String rawText;
  final String displayText;
}

class ScriptureReferenceParser {
  static String _key(String name) =>
      name.replaceAll(RegExp(r'[\s.-]'), '').toLowerCase();
  static final _names = <String, String>{
    for (final entry in scriptureBooks.entries)
      for (final name in entry.value['names']!.cast<String>())
        _key(name): entry.key,
  };
  static const _point =
      r'(\d{1,3})(?:\s*:\s*(\d{1,3}))?(?:\s*(?:[-‐‑‒–—−]|through|to)\s*(\d{1,3})(?:\s*:\s*(\d{1,3}))?)?(?:[ab]\b)?(?!\d|\s*:\s*\d)';
  static final _variants = <String>[
    for (final book in scriptureBooks.values)
      for (final alias in book['names']!.cast<String>())
        alias.replaceAll(' ', r'\s*') +
            (alias.length <= 2 ? r'(?=\.?\s*\d+\s*:)' : ''),
    r'Dan-\s+iel',
    r'[12]\s*Sam-\s+uel',
    r'Deuteron-\s+omy',
    r'Mat-\s+thew',
    r'Prove-\s+rbs',
  ]..sort((a, b) => b.length.compareTo(a.length));
  static const _numberedPattern =
      r'[1-3][ \t]*(?:Samuel|Kings|Chronicles|Corinthians|Thessalonians|Timothy|Peter|John|Sam|Chr|Chron|Cor|Thess?|Tim|Pet|Jn|Jhn|Joh|Kgs|Kngs|Th|Pt|Co|Ki|Sm|Sa|Pe|Ti|Ch)\.?\s*\d';
  static final _qualifier = RegExp(
    r'^\s+(?:in|of)\s+(?:chapter|(' + _variants.join('|') + r'))\s+(\d+)',
    caseSensitive: false,
  );
  static final _head = RegExp(
    r'\b(?:(' +
        _variants.join('|') +
        r')(?!\.\s+chapters?\b)\.?\s*(?:(?:chapters?|ch\.)\s*)?|(chapters?|ch\.|verses?|vv?\.)\s*|(?=\d{1,3}\s*:\s*\d))' +
        '(?!$_numberedPattern)$_point',
    caseSensitive: false,
  );
  static final _next = RegExp(
    r'(\s*(?:[,;]\s*(?:and\s+)?|&\s*|\band\s+))' + _point,
    caseSensitive: false,
  );
  static final _numbered = RegExp(
    '^$_numberedPattern',
    caseSensitive: false,
  );
  static final _words = RegExp(
    r'^(is|am|he|re|act|tit|song)$',
  );
  static final _aside = RegExp(r'(?:like|with)\s*$', caseSensitive: false);
  static final _paired = RegExp(r'^\s+and\s+\d+', caseSensitive: false);
  static final _boundary = RegExp(r'[.!?\n]');
  static final _time = RegExp(
    r'(?:\b(?:(?<!beginning )at|by|until|about|around|before|after|nearly|almost|time)\s+|\d{1,3}:)$',
    caseSensitive: false,
  );
  static final _clock = RegExp(
    r'^(?::\s+[A-Za-z]|\s*(?:a\.?m\.?|p\.?m\.?|o.clock)\b)',
    caseSensitive: false,
  );
  static final _suffix = RegExp(
    r'^(?:[a-zA-Z]|\s*(?:B\.?C\.?|A\.?D\.?)\b)',
    caseSensitive: false,
  );

  static BibleRef? _parse(
    String book,
    int chapter,
    bool asVerse,
    Match match,
    int offset,
  ) {
    final limits = scriptureBooks[book]?['limits'];
    if (limits == null) return null;
    int? number(int i) => int.tryParse(match.group(i + offset) ?? '');
    final a = number(0)!;
    final b = number(1);
    final c = number(2);
    final d = number(3);
    if ([a, b, c, d].contains(0)) return null;
    final single = limits.length == 1 && (a > 1 || c != null);
    final relative = b == null && (asVerse || single);
    final start = relative ? (single ? 1 : chapter) : a;
    final verse = relative ? a : b;
    final last = d != null || verse == null ? c ?? start : start;
    final end = d ?? (verse != null ? c : null);
    if (start < 1 || last < start || last > limits.length) return null;
    if (verse != null &&
        (verse > (limits[start - 1] as int) ||
            (end != null &&
                (end > (limits[last - 1] as int) ||
                    (start == last && end < verse))))) {
      return null;
    }
    return BibleRef(
      book: book,
      chapter: start,
      chapterEnd: last == start ? null : last,
      verseStart: verse,
      verseEnd: end,
    );
  }

  // Earlier OCR editions confuse Roman II with Il or 11. Keep the same
  // offsets for selection and avoid consuming a preceding verse range.
  static final _scannedSecond = RegExp(
    r'(?<![\w:\-–—,])(?:Il|11)(?=\s+(?:Timothy|Chronicles|Kings|Peter|Samuel|Corinthians|Thessalonians)\s+\d+\s*:)',
  );

  static List<ScriptureReferenceMatch> findInText(
    String original, {
    BibleRef? context,
  }) {
    final text = original.replaceAll(_scannedSecond, 'II');
    final result = <ScriptureReferenceMatch>[];
    void add(BibleRef ref, int start, int end) {
      final raw = original.substring(start, end);
      result.add(
        ScriptureReferenceMatch(
          reference: ref,
          start: start,
          end: end,
          rawText: raw,
          displayText: raw,
        ),
      );
    }

    var anchor = context;
    var cursor = 0;
    while (cursor < text.length) {
      final m = _head.allMatches(text, cursor).firstOrNull;
      if (m == null) break;
      cursor = m.end;
      final explicit = m.group(1);
      final keyword = m.group(2);
      final isVerse = keyword?.toLowerCase().startsWith('v') ?? false;
      final qualifier = isVerse
          ? _qualifier.firstMatch(text.substring(m.end))
          : null;
      final nearby =
          result.isNotEmpty &&
              !_boundary.hasMatch(text.substring(result.last.end, m.start))
          ? result.last.reference
          : null;
      final local = isVerse
          ? (nearby != null &&
                    nearby.verseStart == null &&
                    nearby.chapterEnd == null
                ? nearby
                : anchor ?? nearby)
          : context ?? nearby;
      final name = explicit ?? qualifier?.group(1);
      final book = name == null ? local?.book : _names[_key(name)];
      if (book == null) continue;
      if (explicit == null &&
          keyword == null &&
          (_time.hasMatch(
                text.substring((m.start - 24).clamp(0, m.start), m.start),
              ) ||
              _clock.hasMatch(text.substring(m.end)))) {
        continue;
      }
      if (explicit != null && _words.hasMatch(explicit) && m.group(4) == null) {
        continue;
      }
      final first = _parse(
        book,
        qualifier != null
            ? int.parse(qualifier.group(2)!)
            : local?.chapter ?? 1,
        isVerse,
        m,
        3,
      );
      if (first == null) continue;
      final aside =
          _aside.hasMatch(
            text.substring((m.start - 9).clamp(0, m.start), m.start),
          ) ||
          _paired.hasMatch(text.substring(m.end));
      if (first.chapterEnd == null &&
          !aside &&
          (context == null ||
              (book == context.book &&
                  first.chapter >= context.chapter &&
                  first.chapter <= (context.chapterEnd ?? context.chapter)))) {
        anchor = first;
      }
      add(first, m.start, m.end);
      var ref = first;
      while (true) {
        final next = _next.matchAsPrefix(text, result.last.end);
        if (next == null) break;
        final tail = text.substring(next.end);
        if (_suffix.hasMatch(tail)) break;
        if (const ['1', '2', '3'].contains(next.group(2)) &&
            next.group(3) == null &&
            next.group(4) == null &&
            _numbered.hasMatch(
              text.substring(next.start + next.group(1)!.length),
            )) {
          break;
        }
        final separator = next.group(1)!;
        final parsed = _parse(
          book,
          ref.chapterEnd ?? ref.chapter,
          ref.verseStart != null && !separator.contains(';'),
          next,
          2,
        );
        if (parsed == null) break;
        add(parsed, next.start + separator.length, next.end);
        cursor = next.end;
        ref = parsed;
      }
    }
    return result;
  }

  static List<BibleRef> parseReferenceList(String? raw) =>
      findInText(raw ?? '').map((m) => m.reference).toList();

  static List<InlineSpan> buildLinkedTextSpans(
    BuildContext context,
    String text,
    TextStyle? style,
  ) {
    final matches = findInText(
      text,
      context: context
          .dependOnInheritedWidgetOfExactType<ScriptureContext>()
          ?.reading,
    );
    final spans = <InlineSpan>[];
    void prose(String value) {
      final italic = RegExp(r'\*([^*\n]{1,100})\*');
      var offset = 0;
      for (final match in italic.allMatches(value)) {
        if (match.start > offset) {
          spans.add(
            TextSpan(text: value.substring(offset, match.start), style: style),
          );
        }
        spans.add(
          TextSpan(
            text: match[1],
            style: (style ?? const TextStyle()).copyWith(
              fontStyle: FontStyle.italic,
            ),
          ),
        );
        offset = match.end;
      }
      if (offset < value.length) {
        spans.add(TextSpan(text: value.substring(offset), style: style));
      }
    }

    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        prose(text.substring(cursor, match.start));
      }
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: LinkedVerse(
            reference: match.reference,
            label: match.displayText,
            style: style,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      prose(text.substring(cursor));
    }
    return spans;
  }
}

class ScriptureContext extends InheritedWidget {
  const ScriptureContext({
    required this.reading,
    required super.child,
    super.key,
  });
  final BibleRef? reading;
  @override
  bool updateShouldNotify(ScriptureContext oldWidget) =>
      reading != oldWidget.reading;
}

class ScriptureText extends StatelessWidget {
  const ScriptureText(this.text, {this.style, this.textAlign, super.key});
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: ScriptureReferenceParser.buildLinkedTextSpans(
        context,
        text,
        style,
      ),
    ),
    style: style,
    textAlign: textAlign,
  );
}
