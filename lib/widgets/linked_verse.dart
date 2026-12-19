import 'package:afc_studymate/data/models/bible_ref.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/verse.dart';
import 'package:afc_studymate/data/providers/user_providers.dart';
import 'package:afc_studymate/data/services/bible_service.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:afc_studymate/features/bible/bible_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:share_plus/share_plus.dart';

class LinkedVerse extends HookConsumerWidget {
  const LinkedVerse({
    required this.reference,
    this.label,
    this.style,
    super.key,
  });

  final BibleRef reference;
  final String? label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final baseStyle = style ?? theme.textTheme.bodyMedium;
    final ink = baseStyle?.color;
    final lightInk = ink != null && ink.computeLuminance() > 0.5;
    final linkColor = lightInk
        ? const Color(0xff95e8d2)
        : const Color(0xff006754);
    return Semantics(
      link: true,
      label: 'Read ${reference.displayText}',
      excludeSemantics: true,
      onTap: () => showVersePreview(context, reference),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => showVersePreview(context, reference),
          child: Text(
            (label ?? reference.displayText).trim(),
            style: baseStyle?.copyWith(
              color: linkColor,
              decorationColor: linkColor,
              decoration: TextDecoration.underline,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

void showVersePreview(BuildContext context, BibleRef reference) {
  final rootContext = context;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      return _VersePreviewSheet(
        reference: reference,
        rootContext: rootContext,
        onClose: () => Navigator.of(sheetContext).pop(),
      );
    },
  );
}

class _VersePreviewSheet extends HookConsumerWidget {
  const _VersePreviewSheet({
    required this.reference,
    required this.rootContext,
    required this.onClose,
  });

  final BibleRef reference;
  final BuildContext rootContext;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final bibleService = ref.read(bibleServiceProvider);
    final profileAsync = ref.watch(userProfileProvider);
    final translation =
        profileAsync.valueOrNull?.translation ?? Translation.kjv;

    final passageFuture = useMemoized(
      () => bibleService.getPassage(reference, translation),
      <Object?>[reference, translation],
    );
    final passageSnapshot = useFuture(passageFuture);

    final rows = passageSnapshot.data ?? <Verse>[];
    Widget content;
    if (passageSnapshot.hasError) {
      content = Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text('Unable to preview passage: ${passageSnapshot.error}'),
        ),
      );
    } else if (!passageSnapshot.hasData) {
      content = const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      );
    } else {
      final verses = passageSnapshot.data ?? <Verse>[];
      if (verses.isEmpty) {
        content = const Center(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text('Passage not available in this translation.'),
          ),
        );
      } else {
        content = ListView.builder(
          shrinkWrap: true,
          itemCount: verses.length,
          itemBuilder: (context, i) => _VerseLine(
            verse: verses[i],
            withChapter: reference.chapterEnd != null,
          ),
        );
      }
    }

    final mediaQuery = MediaQuery.of(context);
    final maxHeight = mediaQuery.size.height * 0.58;

    return Padding(
      padding: EdgeInsets.only(
        left: 18,
        right: 18,
        top: 16,
        bottom: 14 + mediaQuery.viewPadding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Center(
            child: Container(
              width: 48,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  reference.displayText,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              if (rows.isNotEmpty)
                IconButton(
                  tooltip: 'Share passage',
                  icon: const Icon(Icons.ios_share),
                  onPressed: () => Share.share(
                    '${reference.displayText} · ${_translationLabel(translation)}\n'
                    '$studyMateWebUrl/?passage=${Uri.encodeComponent(reference.displayText)}&translation=${translation.name}\n\n${rows.map((v) => "${v.chapter}:${v.verse}  ${v.text}").join("\n")}',
                  ),
                ),
              IconButton(
                tooltip: 'Close passage',
                onPressed: onClose,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(
            _translationLabel(translation),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: content,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: rows.isEmpty
                ? null
                : () {
                    onClose();
                    Navigator.of(rootContext).push<void>(
                      MaterialPageRoute(
                        builder: (_) => BibleScreen(
                          initialBook: reference.book,
                          initialChapter: reference.chapter,
                          initialTranslation: translation,
                          highlightVerse: reference.verseStart,
                          highlightEnd: reference.verseEnd,
                          highlightChapterEnd: reference.chapterEnd,
                        ),
                      ),
                    );
                  },
            icon: const Icon(Icons.menu_book_outlined),
            label: const Text('Read in Bible'),
          ),
        ],
      ),
    );
  }
}

String _translationLabel(Translation translation) {
  switch (translation) {
    case Translation.kjv:
      return 'King James Version';
    case Translation.shona:
      return 'Shona';
  }
}

class _VerseLine extends StatelessWidget {
  const _VerseLine({required this.verse, required this.withChapter});
  final bool withChapter;

  final Verse verse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const textStyle = TextStyle(
      fontFamily: 'serif',
      fontSize: 19,
      height: 1.55,
    );
    final verseNumberStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.primary,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SelectableText.rich(
        TextSpan(
          children: <InlineSpan>[
            WidgetSpan(
              alignment: PlaceholderAlignment.aboveBaseline,
              baseline: TextBaseline.alphabetic,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  withChapter
                      ? '${verse.chapter}:${verse.verse}'
                      : '${verse.verse}',
                  style: verseNumberStyle,
                ),
              ),
            ),
            TextSpan(text: verse.text, style: textStyle),
          ],
        ),
      ),
    );
  }
}

class LessonPassages extends StatelessWidget {
  const LessonPassages(this.references, {super.key});
  final List<BibleRef> references;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (references.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.menu_book_outlined, color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Text('Bible reading', style: theme.textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              for (final ref in references)
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Center(
                    widthFactor: 1,
                    child: LinkedVerse(
                      reference: ref,
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
