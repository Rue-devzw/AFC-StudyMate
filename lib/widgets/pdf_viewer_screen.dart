import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/bible_ref.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/data/services/asset_pack_service.dart';
import 'package:afc_studymate/data/services/pdf_text_layer.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:afc_studymate/utils/scripture_reference_parser.dart';
import 'package:afc_studymate/widgets/lesson_content.dart';
import 'package:afc_studymate/widgets/linked_verse.dart';
import 'package:afc_studymate/widgets/tts_play_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, rootBundle;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart'
    show PdfDocument, PdfTextExtractor;
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';

/// Resolve a tap in PDF points to the same passage as the reading view.
/// Character bounds distinguish adjacent verses such as Luke 2:21,26-32.
BibleRef? guidePassageAt(
  PdfDocument document,
  int page,
  Offset point, {
  BibleRef? reading,
}) {
  final lines = PdfTextExtractor(document).extractTextLines(
    startPageIndex: page - 1,
    endPageIndex: page - 1,
  );
  final text = StringBuffer();
  int? offset;
  var best = double.infinity;
  for (final line in lines) {
    if (line.bounds.inflate(3).contains(point)) {
      var start = 0;
      for (final word in line.wordCollection) {
        for (final glyph in word.glyphs) {
          final index = line.text.indexOf(glyph.text, start);
          if (index < 0) continue;
          start = index + glyph.text.length;
          if (glyph.text.trim().isEmpty ||
              !glyph.bounds.inflate(2).contains(point)) {
            continue;
          }
          final distance = (glyph.bounds.center - point).distanceSquared;
          if (distance < best) {
            best = distance;
            offset = text.length + index;
          }
        }
      }
    }
    text.writeln(line.text);
  }
  if (offset == null) return null;
  for (final match in ScriptureReferenceParser.findInText(
    text.toString(),
    context: reading,
  )) {
    if (offset >= match.start && offset < match.end) return match.reference;
  }
  return null;
}

/// Turn the guide's printed columns into readable paragraphs. Preserve
/// Scripture references split across lines and remove running page numbers.
String guideReadingText(PdfDocument document, int page) {
  final extracted = PdfTextExtractor(document)
      .extractTextLines(startPageIndex: page - 1, endPageIndex: page - 1)
      .map((line) => line.text.trim())
      .join('\n')
      .replaceAll('\u0097', '—')
      .replaceAll('\u0091', '‘')
      .replaceAll('\u0092', '’')
      .replaceAllMapped(
        RegExp(r'([a-zA-Z])’\s+(s|t|d|ll|re|ve)\b'),
        (m) => '${m[1]}’${m[2]}',
      )
      .replaceAllMapped(
        RegExp(r'(ANSWER|SEARCH)\s+TITLE\s*:\s*'),
        (m) => '${m[1]} TITLE\n',
      )
      .replaceAll(RegExp(r'\r\n?'), '\n')
      .replaceAll(RegExp(r'-\s*\n\s*(?=[a-z])'), '')
      .replaceAll(RegExp(r'^\s*(\d{1,3})\s+\1\s*\n'), '')
      .replaceAll(' ó ', ' — ')
      .replaceAllMapped(RegExp(r'([a-z])í([st])\b'), (m) => '${m[1]}’${m[2]}')
      .replaceAllMapped(
        RegExp(
          r'\b(KEY VERSE FOR (?:SEARCH|ANSWER)|TEXT|SUPPLEMENTAL SCRIPTURES|OBJECTIVE|REFERENCE INFORMATION|YOUR OPENER|QUESTIONS|CONCLUSION|BACKGROUND)\b',
        ),
        (m) => '\n${m[0]}\n',
      );
  final parts = <String>[];
  var afterTitle = false;
  for (final line
      in extracted
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)) {
    final title = RegExp(
      r'^(?:[A-Z][A-Z &/’():-]{2,}|Lesson \d+[a-z]?)$',
    ).hasMatch(line);
    if (parts.isEmpty ||
        title ||
        afterTitle ||
        RegExp(r'^\d+[.)] ').hasMatch(line) ||
        RegExp(r'[.?!]$').hasMatch(parts.last)) {
      parts.add(line);
    } else {
      parts.last = '${parts.last} $line';
    }
    afterTitle = title;
  }
  return parts.join('\n\n');
}

/// Kept separate from the original guide and scoped to the profile and lesson.
class DocumentStudy {
  DocumentStudy(this.page);

  factory DocumentStudy.read(String? raw, int first) {
    if (raw != null) {
      try {
        final row = jsonDecode(raw) as Map<String, dynamic>;
        final data = DocumentStudy(row['page'] as int);
        data.bookmarks.addAll((row['bookmarks'] as List).cast<int>());
        for (final e in (row['notes'] as Map<String, dynamic>).entries) {
          data.notes[int.parse(e.key)] = e.value as String;
        }
        for (final e in (row['excerpts'] as Map<String, dynamic>).entries) {
          data.excerpts[int.parse(e.key)] = (e.value as List)
              .cast<String>()
              .toList();
        }
        for (final e
            in (row['regions'] as List? ?? <dynamic>[])
                .cast<Map<String, dynamic>>()) {
          final page = e['page'] as int;
          final text = e['text'] as String;
          final boxes = (e['boxes'] as List).cast<List<dynamic>>();
          data.regions[(page, text)] = [
            for (final r in boxes)
              Rect.fromLTRB(
                (r[0] as num).toDouble(),
                (r[1] as num).toDouble(),
                (r[2] as num).toDouble(),
                (r[3] as num).toDouble(),
              ),
          ];
        }
        return data;
      } catch (_) {
        /* Open at the lesson start if saved state is unreadable. */
      }
    }
    return DocumentStudy(first);
  }
  int page;
  final bookmarks = <int>{};
  final notes = <int, String>{};
  final regions = <(int, String), List<Rect>>{};
  final excerpts = <int, List<String>>{};
  List<int> get savedPages =>
      {...bookmarks, ...notes.keys, ...excerpts.keys}.toList()..sort();
  String encode() => jsonEncode({
    'page': page,
    'regions': [
      for (final entry in regions.entries)
        {
          'page': entry.key.$1,
          'text': entry.key.$2,
          'boxes': [
            for (final r in entry.value) [r.left, r.top, r.right, r.bottom],
          ],
        },
    ],
    'bookmarks': bookmarks.toList(),
    'notes': notes.map((k, v) => MapEntry('$k', v)),
    'excerpts': excerpts.map((k, v) => MapEntry('$k', v)),
  });
}

class PdfViewerScreen extends ConsumerStatefulWidget {
  const PdfViewerScreen({
    required this.pdfPath,
    super.key,
    this.title,
    this.initialPage,
    this.lesson,
  });
  final String pdfPath;
  final String? title;
  final int? initialPage;
  final Lesson? lesson;
  static const String routeName = 'pdfViewer';
  @override
  ConsumerState<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends ConsumerState<PdfViewerScreen> {
  final _viewerKey = GlobalKey<SfPdfViewerState>();
  final _highlights = <(int, String), HighlightAnnotation>{};
  final _pdf = PdfViewerController();
  final _query = TextEditingController();
  PdfTextSearchResult? _hits;
  PdfDocument? _document;
  SharedPreferences? _prefs;
  Uint8List? _bytes;
  int _sourceLength = 0;
  Set<int> _scannedPages = const {};
  late final String _key;
  late DocumentStudy _study;
  int _total = 0;
  double _zoom = 1;
  bool _focus = false;
  bool _single = false;
  bool _failed = false;
  bool _finding = false;
  String _selection = '';
  int get _start => widget.initialPage ?? 1;
  int get _page => _study.page;
  bool get _ready => _total > 0 && !_failed;
  int _selectionPage = 1;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(appDatabaseProvider).activeProfileId;
    _key = 'document:$profile:${widget.lesson?.id}:${widget.pdfPath}:$_start';
    _study = DocumentStudy(_start);
    unawaited(_load());
  }

  @override
  void dispose() {
    _query.dispose();
    _hits?.removeListener(_refresh);
    _pdf.dispose();
    super.dispose();
  }

  Future<Uint8List> _readFile() async {
    final path = widget.pdfPath;
    if (path.startsWith('/catalog/')) {
      final cached = await ref
          .read(appDatabaseProvider)
          .getSetting('offline-file:$path');
      if (cached != null && await File(cached).exists()) {
        return File(cached).readAsBytes();
      }
      final url = Uri.parse(studyMateWebUrl);
      final target = url.resolve(path);
      if (target.origin != url.origin || !target.path.startsWith('/catalog/')) {
        throw const FormatException();
      }
      final res = await http.get(target).timeout(const Duration(seconds: 40));
      if (res.statusCode != 200) throw const FormatException();
      return res.bodyBytes;
    }
    final pack = ref.read(assetPackServiceProvider);
    if (await File(path).exists()) return File(path).readAsBytes();
    var file = await pack.resolveFilePath(path);
    if (file == null) {
      await pack.prepare(includeLogicalAssetPaths: {path});
      file = await pack.resolveFilePath(path);
    }
    if (file != null) return File(file).readAsBytes();
    for (final candidate in {
      path,
      path.replaceAll(' ', '%20'),
      Uri.encodeFull(path).replaceAll('%27', "'"),
    }) {
      try {
        return (await rootBundle.load(candidate)).buffer.asUint8List();
      } catch (_) {
        /* Try each supported bundle path. */
      }
    }
    throw const FormatException();
  }

  Future<void> _load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      _study = DocumentStudy.read(_prefs?.getString(_key), _start);
      final bytes = await _readFile();
      if (!mounted) return;
      final layer = await PdfTextLayer.open(bytes);
      if (!mounted) return;
      setState(() {
        _sourceLength = bytes.length;
        _scannedPages = layer.scannedPages;
        _bytes = layer.bytes;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _persist() async {
    try {
      if (!await _prefs!.setString(_key, _study.encode())) {
        _notify('Changes could not be saved.');
      }
    } catch (_) {
      _notify('Changes could not be saved.');
    }
  }

  void _change(VoidCallback update) {
    setState(update);
    unawaited(_persist());
  }

  void _go(int n) {
    if (!_ready || n < 1 || n > _total) return;
    _pdf.clearSelection();
    _pdf.jumpToPage(n);
  }

  void _adjust(double level) {
    _pdf.zoomLevel = level.clamp(1.0, 5.0);
  }

  String _pageText() {
    final document = _document;
    if (document == null) return '';
    try {
      return guideReadingText(document, _page);
    } catch (_) {
      return '';
    }
  }

  Future<T?> _sheet<T>(String title, Widget child) => showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 720),
    builder: (c) => SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 20, right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(title, style: Theme.of(c).textTheme.titleLarge),
                  ),
                  const CloseButton(),
                ],
              ),
            ),
            Flexible(child: child),
          ],
        ),
      ),
    ),
  );

  Future<void> _scripture() async {
    final l = widget.lesson;
    final refs = ScriptureReferenceParser.findInText(
      _pageText().replaceAll(RegExp(r'\s+'), ' '),
      context: l?.bibleReferences.firstOrNull,
    ).map((m) => m.reference).toSet();
    final more = l == null
        ? null
        : lessonPassages(l).where((r) => !refs.contains(r)).toList();
    Widget links(Iterable<LinkedVerse> verses) => Wrap(
      spacing: 18,
      children: [
        for (final link in verses)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: link,
          ),
      ],
    );
    final style = Theme.of(context).textTheme.titleMedium;
    await _sheet<void>(
      'Scripture · Page $_page',
      SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (refs.isEmpty)
              const Text('No references detected on this PDF page.'),
            links(refs.map((r) => LinkedVerse(reference: r, style: style))),
            if (more != null && more.isNotEmpty) ...[
              const Divider(),
              Text('From the lesson', style: style),
              links(more.map((r) => LinkedVerse(reference: r, style: style))),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _textView() async {
    final text = _pageText();
    if (text.isEmpty) {
      _notify('This page is an image. Pinch to enlarge the original.');
      return;
    }
    var size = 20.0;
    await _sheet<void>(
      'Reading text · Page $_page',
      StatefulBuilder(
        builder: (c, refresh) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Smaller text',
                  onPressed: size <= 16 ? null : () => refresh(() => size -= 2),
                  icon: const Icon(Icons.text_decrease),
                ),
                TtsPlayButton(text: text, compact: true),
                IconButton(
                  tooltip: 'Larger text',
                  onPressed: size >= 32 ? null : () => refresh(() => size += 2),
                  icon: const Icon(Icons.text_increase),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 6, 22, 32),
                child: SelectionArea(
                  child: ScriptureContext(
                    reading: widget.lesson?.bibleReferences.firstOrNull,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_scannedPages.contains(_page))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Text(
                              'Text from a scan. Check the original for exact wording.',
                              style: Theme.of(c).textTheme.bodySmall,
                            ),
                          ),
                        for (final paragraph in text.split('\n\n'))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child:
                                RegExp(
                                  r'^[A-Z][A-Z &/’():-]{2,}$',
                                ).hasMatch(paragraph)
                                ? Semantics(
                                    header: true,
                                    child: Text(
                                      paragraph,
                                      style: TextStyle(
                                        fontSize: size * .82,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: .5,
                                        color: Theme.of(c).colorScheme.primary,
                                      ),
                                    ),
                                  )
                                : ScriptureText(
                                    paragraph,
                                    style: TextStyle(
                                      fontSize: size,
                                      fontFamily: 'serif',
                                      height: 1.65,
                                    ),
                                  ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pages() async {
    final n = await _sheet<int>(
      'Go to page',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.flag_outlined),
            title: Text('Lesson start · Page $_start'),
            onTap: () => Navigator.pop(context, _start),
          ),
          Flexible(
            child: GridView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 80,
                mainAxisExtent: 56,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: _total,
              itemBuilder: (c, i) {
                final n = i + 1;
                return Material(
                  color: n == _page
                      ? Theme.of(c).colorScheme.primaryContainer
                      : Theme.of(c).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    onTap: () => Navigator.pop(c, n),
                    child: Stack(
                      children: [
                        Center(child: Text('$n')),
                        if (_study.bookmarks.contains(n))
                          const Positioned(
                            top: 0,
                            right: 3,
                            child: Icon(Icons.bookmark, size: 14),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
    if (n != null && mounted) _go(n);
  }

  Future<void> _notes() async {
    final page = _page;
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _PageNote(page: page, initial: _study.notes[page] ?? ''),
    );
    if (mounted && text != null) {
      _change(() {
        if (text.isEmpty) {
          _study.notes.remove(page);
        } else {
          _study.notes[page] = text;
        }
      });
    }
  }

  Future<void> _saved() async {
    final n = await _sheet<int>(
      'Saved in this lesson',
      StatefulBuilder(
        builder: (c, refresh) {
          final pages = _study.savedPages;
          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
            children: [
              if (pages.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'Bookmark a page, write a note or select text in the PDF to save an excerpt.',
                  ),
                ),
              for (final n in pages) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Page $n'),
                  leading: Icon(
                    _study.bookmarks.contains(n) ? Icons.bookmark : Icons.notes,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(c, n),
                ),
                if (_study.notes.containsKey(n))
                  ScriptureText(
                    _study.notes[n]!,
                    style: Theme.of(c).textTheme.bodyLarge,
                  ),
                for (final s in _study.excerpts[n] ?? const <String>[])
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          color: Theme.of(c).colorScheme.tertiaryContainer,
                          child: ScriptureText(
                            s,
                            style: TextStyle(
                              color: Theme.of(
                                c,
                              ).colorScheme.onTertiaryContainer,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove excerpt',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _change(() {
                            final annotation = _highlights.remove((n, s));
                            if (annotation != null) {
                              annotation.isLocked = false;
                              _pdf.removeAnnotation(annotation);
                            }
                            _study.regions.remove((n, s));
                            _study.excerpts[n]!.remove(s);
                            if (_study.excerpts[n]!.isEmpty) {
                              _study.excerpts.remove(n);
                            }
                          });
                          refresh(() {});
                        },
                      ),
                    ],
                  ),
                const Divider(),
              ],
            ],
          );
        },
      ),
    );
    if (mounted && n != null) _go(n);
  }

  void _mark((int, String) key) {
    final boxes = _study.regions[key];
    if (boxes == null ||
        boxes.isEmpty ||
        _highlights.containsKey(key) ||
        key.$1 > _total ||
        key.$1 < 1) {
      return;
    }
    final annotation = HighlightAnnotation(
      textBoundsCollection: [
        for (final r in boxes) PdfTextLine(r, key.$2, key.$1),
      ],
    )..isLocked = true;
    _highlights[key] = annotation;
    _pdf.addAnnotation(annotation);
  }

  void _capture() {
    final lines =
        _viewerKey.currentState?.getSelectedTextLines() ?? <PdfTextLine>[];
    final page = lines.firstOrNull?.pageNumber ?? _selectionPage;
    final text = _selection;
    if (text.isEmpty) return;
    _change(() {
      final list = _study.excerpts[page] ??= [];
      if (!list.contains(text)) list.add(text);
      if (lines.isNotEmpty) {
        _study.regions.putIfAbsent(
          (page, text),
          () => [
            for (final line in lines)
              if (line.pageNumber == page) line.bounds,
          ],
        );
        _mark((page, text));
      }
      _selection = '';
    });
    _pdf.clearSelection();
    _notify('Excerpt saved on page $page.');
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _search(String q) {
    _hits?.removeListener(_refresh);
    _hits?.clear();
    final trimmed = q.trim();
    _hits = trimmed.isEmpty ? null : _pdf.searchText(trimmed);
    _hits?.addListener(_refresh);
    _refresh();
  }

  void _toggleFind() {
    if (_finding) {
      _query.clear();
      _search('');
    }
    setState(() => _finding = !_finding);
  }

  Widget _findBar() {
    final hits = _hits;
    final count = hits?.totalInstanceCount ?? 0;
    return Row(
      children: [
        const SizedBox(width: 12),
        Expanded(
          child: TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Find in PDF',
              isDense: true,
            ),
            onSubmitted: _search,
          ),
        ),
        if (hits != null)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Text(
              count == 0
                  ? (hits.isSearchCompleted ? '0 results' : '…')
                  : '${hits.currentInstanceIndex}/$count',
            ),
          ),
        if (count == 0)
          IconButton(
            tooltip: 'Find text',
            onPressed: () => _search(_query.text),
            icon: const Icon(Icons.search),
          ),
        if (count > 0) ...[
          IconButton(
            tooltip: 'Previous result',
            onPressed: hits?.previousInstance,
            icon: const Icon(Icons.expand_less),
          ),
          IconButton(
            tooltip: 'Next result',
            onPressed: hits?.nextInstance,
            icon: const Icon(Icons.expand_more),
          ),
        ],
        IconButton(
          tooltip: 'Close search',
          onPressed: _toggleFind,
          icon: const Icon(Icons.close),
        ),
      ],
    );
  }

  Future<void> _option(String action) async {
    switch (action) {
      case 'start':
        _go(_start);
      case 'mode':
        final page = _page;
        setState(() => _single = !_single);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _go(page);
        });
      case 'share':
        final box = context.findRenderObject()! as RenderBox;
        try {
          await Share.shareXFiles(
            [
              XFile.fromData(
                Uint8List.sublistView(_bytes!, 0, _sourceLength),
                mimeType: 'application/pdf',
                name: 'StudyMate.pdf',
              ),
            ],
            fileNameOverrides: const ['StudyMate.pdf'],
            subject: widget.title,
            sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
          );
        } catch (_) {
          _notify('Could not share the original PDF.');
        }
      case 'focus':
        setState(() => _focus = true);
    }
  }

  Widget _viewer() {
    if (_failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Could not open the PDF. Check your connection or download this unit with its guide.',
                textAlign: TextAlign.center,
              ),
              TextButton(
                onPressed: () {
                  setState(() {
                    _failed = false;
                    _bytes = null;
                    _total = 0;
                  });
                  unawaited(_load());
                },
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    if (_bytes == null) return const Center(child: CircularProgressIndicator());
    return SfPdfViewer.memory(
      _bytes!,
      key: _viewerKey,
      canShowTextSelectionMenu: false,
      controller: _pdf,
      initialPageNumber: _page,
      initialZoomLevel: _zoom,
      maxZoomLevel: 5,
      pageSpacing: 12,
      canShowScrollHead: false,
      canShowScrollStatus: false,
      pageLayoutMode: _single
          ? PdfPageLayoutMode.single
          : PdfPageLayoutMode.continuous,
      scrollDirection: _single
          ? PdfScrollDirection.horizontal
          : PdfScrollDirection.vertical,
      onDocumentLoaded: (d) {
        if (!mounted) return;
        setState(() {
          _document = d.document;
          _total = d.document.pages.count;
          if (_page < 1 || _page > _total) {
            _study.page = _start.clamp(1, _total);
          }
        });
        if (_page != _pdf.pageNumber) _go(_page);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _study.regions.keys.forEach(_mark);
        });
      },
      onDocumentLoadFailed: (_) {
        if (mounted) setState(() => _failed = true);
      },
      onZoomLevelChanged: (d) {
        if (mounted) setState(() => _zoom = d.newZoomLevel);
      },
      onPageChanged: (d) {
        if (!mounted || !_ready || d.newPageNumber == _page) return;
        _change(() {
          _study.page = d.newPageNumber;
          _selection = '';
        });
      },
      onTap: (details) {
        final document = _document;
        if (document == null ||
            details.pageNumber < 1 ||
            _selection.isNotEmpty) {
          return;
        }
        try {
          final passage = guidePassageAt(
            document,
            details.pageNumber,
            details.pagePosition,
            reading: widget.lesson?.bibleReferences.firstOrNull,
          );
          if (passage != null) showVersePreview(context, passage);
        } on Exception catch (error) {
          debugPrint('Could not resolve PDF reference: $error');
        }
      },
      onTextSelectionChanged: (d) {
        final value = d.selectedText?.trim() ?? '';
        if (mounted && value != _selection) {
          setState(() {
            _selection = value;
            _selectionPage = _page;
          });
        }
      },
    );
  }

  Widget _tools() {
    Widget tool(IconData icon, String name, VoidCallback action) => Expanded(
      child: Tooltip(
        message: name,
        child: TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 1),
            minimumSize: const Size(48, 50),
          ),
          onPressed: action,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 21),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
    return Row(
      children: [
        tool(Icons.search, 'Search', _toggleFind),
        tool(Icons.menu_book_outlined, 'Scripture', _scripture),
        tool(Icons.text_fields, 'Text', _textView),
        tool(
          _study.notes.containsKey(_page)
              ? Icons.sticky_note_2
              : Icons.edit_note,
          'Notes',
          _notes,
        ),
        tool(Icons.bookmarks_outlined, 'Saved', _saved),
      ],
    );
  }

  Widget _navigation() {
    final narrow =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(16) > 22;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: 'Previous page',
          onPressed: _page > 1 ? () => _go(_page - 1) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        Flexible(
          child: TextButton(
            onPressed: _pages,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 4),
            ),
            child: Text(
              '$_page / $_total',
              semanticsLabel: 'Page $_page of $_total. Go to page',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Next page',
          onPressed: _page < _total ? () => _go(_page + 1) : null,
          icon: const Icon(Icons.chevron_right),
        ),
        if (!narrow) const SizedBox(width: 16),
        IconButton(
          tooltip: 'Zoom out',
          onPressed: _zoom <= 1 ? null : () => _adjust(_zoom - .25),
          icon: const Icon(Icons.remove),
        ),
        IconButton(
          tooltip: 'Fit page width',
          onPressed: () => _adjust(1),
          icon: const Icon(Icons.fit_screen_outlined),
        ),
        IconButton(
          tooltip: 'Zoom in',
          onPressed: _zoom >= 5 ? null : () => _adjust(_zoom + .25),
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final marked = _study.bookmarks.contains(_page);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: _focus
          ? null
          : AppBar(
              titleSpacing: 0,
              title: Text(
                widget.lesson?.title ?? widget.title ?? 'Study PDF',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              actions: !_ready
                  ? null
                  : [
                      IconButton(
                        tooltip: marked ? 'Remove bookmark' : 'Bookmark page',
                        icon: Icon(
                          marked ? Icons.bookmark : Icons.bookmark_border,
                        ),
                        onPressed: () => _change(() {
                          if (marked) {
                            _study.bookmarks.remove(_page);
                          } else {
                            _study.bookmarks.add(_page);
                          }
                        }),
                      ),
                      PopupMenuButton<String>(
                        onSelected: _option,
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'start',
                            child: Text('Lesson start · Page $_start'),
                          ),
                          const PopupMenuItem(
                            value: 'focus',
                            child: Text('Focus mode'),
                          ),
                          PopupMenuItem(
                            value: 'mode',
                            child: Text(
                              _single
                                  ? 'Scroll continuously'
                                  : 'Single page view',
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'share',
                            child: Text('Share original PDF'),
                          ),
                        ],
                      ),
                    ],
            ),
      body: SafeArea(
        child: Column(
          children: [
            if (!_focus && _ready)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 660),
                  child: _finding ? _findBar() : _tools(),
                ),
              ),
            Expanded(
              key: const ValueKey('document'),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _viewer(),
                  if (_focus)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: IconButton.filledTonal(
                        tooltip: 'Exit focus mode',
                        onPressed: () => setState(() => _focus = false),
                        icon: const Icon(Icons.fullscreen_exit),
                      ),
                    ),
                  if (_selection.isNotEmpty)
                    Positioned(
                      bottom: 12,
                      left: 8,
                      right: 8,
                      child: Center(
                        child: Material(
                          elevation: 4,
                          borderRadius: BorderRadius.circular(20),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: TextButton.icon(
                                  onPressed: _capture,
                                  icon: const Icon(Icons.border_color_outlined),
                                  label: const Text('Highlight'),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Copy selection',
                                icon: const Icon(Icons.copy),
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(text: _selection),
                                  );
                                  if (mounted) {
                                    _pdf.clearSelection();
                                    _notify('Copied.');
                                  }
                                },
                              ),
                              IconButton(
                                tooltip: 'Dismiss selection',
                                onPressed: () {
                                  _pdf.clearSelection();
                                  setState(() => _selection = '');
                                },
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (!_focus &&
                _ready &&
                MediaQuery.viewInsetsOf(context).bottom == 0)
              _navigation(),
          ],
        ),
      ),
    );
  }
}

class _PageNote extends StatefulWidget {
  const _PageNote({required this.page, required this.initial});
  final int page;
  final String initial;
  @override
  State<_PageNote> createState() => _PageNoteState();
}

class _PageNoteState extends State<_PageNote> {
  late final _text = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text('Private note · Page ${widget.page}'),
    content: SizedBox(
      width: 480,
      child: TextField(
        controller: _text,
        autofocus: true,
        minLines: 4,
        maxLines: 12,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          hintText: 'Key points, questions or Scripture',
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text.trim()),
        child: const Text('Save'),
      ),
    ],
  );
}
