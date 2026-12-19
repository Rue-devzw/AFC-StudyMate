import 'dart:async';
import 'dart:convert';

import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/bible_book.dart';
import 'package:afc_studymate/data/models/bible_ref.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/note.dart';
import 'package:afc_studymate/data/models/verse.dart';
import 'package:afc_studymate/data/providers/user_providers.dart';
import 'package:afc_studymate/data/services/bible_service.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:afc_studymate/utils/scripture_books.dart';
import 'package:afc_studymate/utils/scripture_reference_parser.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class BibleScreen extends ConsumerWidget {
  const BibleScreen({
    super.key,
    this.initialBook,
    this.initialChapter,
    this.highlightVerse,
    this.highlightEnd,
    this.highlightChapterEnd,
    this.initialTranslation,
  });

  static const String routeName = 'bible';

  final String? initialBook;
  final int? initialChapter;
  final int? highlightVerse;
  final int? highlightEnd;
  final int? highlightChapterEnd;
  final Translation? initialTranslation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider);
    return profile.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, _) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => ref.invalidate(userProfileProvider),
            child: const Text('Reload profile'),
          ),
        ),
      ),
      data: (p) => _Reader(
        key: ValueKey(p.userId),
        user: p.userId,
        link: this,
        preferred: p.translation,
      ),
    );
  }
}

final AutoDisposeStateProviderFamily<bool, String> readerFocusProvider =
    StateProvider.autoDispose.family<bool, String>(
      (ref, id) => false,
    );

class _Reader extends ConsumerStatefulWidget {
  const _Reader({
    required super.key,
    required this.user,
    required this.link,
    required this.preferred,
  });
  final String user;
  final BibleScreen link;
  final Translation preferred;
  @override
  ConsumerState<_Reader> createState() => _ReaderState();
}

int _count(String name) => scriptureBooks[name]?['limits']?.length ?? 1;
typedef _Place = ({BibleRef page, BibleRef? selection, int verse});

class _ReaderState extends ConsumerState<_Reader> {
  final _scroll = ScrollController();
  final GlobalKey _viewport = GlobalKey();
  final _past = <_Place>[];
  final _future = <_Place>[];
  final _verseKeys = <int, GlobalKey>{};
  List<BibleBook> _books = [];
  List<Verse> _verses = [];
  List<Note> _notes = [];
  BibleRef? _page;
  BibleRef? _selection;
  late Translation _version;
  SharedPreferences? _prefs;
  bool _loading = true;
  bool _failed = false;
  bool _serif = true;
  double _size = 19;
  double _height = 1.55;
  int _ticket = 0;
  int _position = 1;
  String get _key => 'bible:${widget.user}';
  BibleService get _service => ref.read(bibleServiceProvider);
  ColorScheme get _colors => Theme.of(context).colorScheme;

  @override
  void initState() {
    super.initState();
    _version = widget.link.initialTranslation ?? widget.preferred;
    _init();
  }

  @override
  void didUpdateWidget(_Reader old) {
    super.didUpdateWidget(old);
    if (old.preferred != widget.preferred &&
        widget.link.initialTranslation == null) {
      _version = widget.preferred;
      _init();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final ticket = ++_ticket;
    setState(() {
      _failed = false;
      _loading = true;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || ticket != _ticket) return;
      _prefs = prefs;
      _size = (prefs.getDouble('$_key:size') ?? 19.0).clamp(15.0, 32.0);
      _height = (prefs.getDouble('$_key:height') ?? 1.55).clamp(1.3, 2.0);
      _serif = prefs.getBool('$_key:serif') ?? true;
      final books = await _service.getBooks(_version);
      if (!mounted || ticket != _ticket) return;
      _books = books;
      final link = widget.link;
      BibleRef? target;
      if (link.initialBook != null) {
        target = BibleRef(
          book: link.initialBook!,
          chapter: link.initialChapter ?? 1,
          verseStart: link.highlightVerse,
          verseEnd: link.highlightEnd,
          chapterEnd: link.highlightChapterEnd,
        );
      } else {
        final raw = prefs.getString('$_key:place');
        if (raw != null) {
          try {
            final saved = BibleRef.fromJson(
              jsonDecode(raw) as Map<String, dynamic>,
            );
            if (books.any((b) => b.name == saved.book) &&
                saved.chapter >= 1 &&
                saved.chapter <= _count(saved.book)) {
              target = saved;
            }
          } catch (_) {
            await prefs.remove('$_key:place');
          }
        }
      }
      if (!mounted || ticket != _ticket) return;
      unawaited(_loadNotes());
      await _open(
        target ?? BibleRef(book: books.first.name, chapter: 1),
        remember: false,
        mark: link.initialBook != null,
      );
    } catch (_) {
      if (mounted && ticket == _ticket) {
        setState(() {
          _failed = true;
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadNotes() async {
    try {
      final notes = await ref
          .read(appDatabaseProvider)
          .getAllNotes(widget.user);
      if (mounted) setState(() => _notes = notes);
    } catch (_) {
      _message('Could not load saved verses.');
    }
  }

  void _message(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  _Place get _here => (page: _page!, selection: _selection, verse: _position);

  Future<void> _open(
    BibleRef target, {
    bool remember = true,
    bool mark = true,
    BibleRef? range,
    Translation? version,
  }) async {
    final ticket = ++_ticket;
    final previous = _page == null ? null : _here;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final service = _service;
      final books = version == null ? _books : await service.getBooks(version);
      final book = books.firstWhere(
        (b) => b.name.toLowerCase() == target.book.toLowerCase(),
      );
      final rows = await service.getChapter(
        book.name,
        target.chapter,
        version ?? _version,
      );
      if (rows.isEmpty) throw StateError('Empty chapter');
      if (!mounted || ticket != _ticket) return;
      final focus = target.verseStart ?? 1;
      setState(() {
        if (remember && previous != null) {
          _past.add(previous);
          if (_past.length > 60) _past.removeAt(0);
          _future.clear();
        }
        _version = version ?? _version;
        _books = books;
        _page = BibleRef(book: book.name, chapter: target.chapter);
        _selection =
            range ??
            (mark && (target.verseStart != null || target.chapterEnd != null)
                ? target.copyWith(book: book.name)
                : null);
        _verses = rows;
        _verseKeys.clear();
        _loading = false;
      });
      _jump(focus);
    } catch (_) {
      if (!mounted || ticket != _ticket) return;
      setState(() {
        _loading = false;
        _failed = _page == null;
      });
      if (!_failed) {
        _message('This chapter is unavailable in the selected Bible.');
      }
    }
  }

  bool _visible(int number) {
    final box = _viewport.currentContext?.findRenderObject() as RenderBox?;
    final verse =
        _verseKeys[number]?.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || verse == null) return false;
    final y = verse.localToGlobal(Offset.zero, ancestor: box).dy;
    return y < box.size.height && y + verse.size.height > 0;
  }

  void _jump(int number) {
    final ticket = _ticket;
    _position = number;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ticket != _ticket || !_scroll.hasClients) return;
      final anchor = _verseKeys[number]?.currentContext;
      if (anchor != null && number > 1) {
        Scrollable.ensureVisible(
          anchor,
          alignment: _selection?.verseStart == number ? 0.12 : 0,
        );
      } else {
        _scroll.jumpTo(0);
      }
      _savePosition();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _savePosition() {
    if (_page == null || widget.link.initialBook != null) return;
    _prefs?.setString(
      '$_key:place',
      jsonEncode(_page!.copyWith(verseStart: _position).toJson()),
    );
  }

  bool _track(ScrollEndNotification event) {
    final box = _viewport.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && !_loading && event.depth == 0) {
      for (final entry in _verseKeys.entries) {
        final verse =
            entry.value.currentContext?.findRenderObject() as RenderBox?;
        if (verse != null &&
            verse
                    .localToGlobal(Offset(0, verse.size.height), ancestor: box)
                    .dy >
                12) {
          _position = entry.key;
          _savePosition();
          break;
        }
      }
    }
    return false;
  }

  BibleRef? _neighbor(int step) {
    final page = _page!;
    final ch = page.chapter + step;
    if (ch >= 1 && ch <= _count(page.book)) {
      return BibleRef(book: page.book, chapter: ch);
    }
    final i = _books.indexWhere((b) => b.name == page.book) + step;
    if (i < 0 || i >= _books.length) return null;
    final name = _books[i].name;
    return BibleRef(book: name, chapter: step > 0 ? 1 : _count(name));
  }

  void _turn(int step) {
    if (_loading) return;
    final next = _neighbor(step);
    if (next == null) return;
    final r = _selection;
    _open(
      next,
      range:
          r != null &&
              r.book == next.book &&
              next.chapter >= r.chapter &&
              next.chapter <= (r.chapterEnd ?? r.chapter)
          ? r
          : null,
    );
  }

  void _history(bool back) {
    final from = back ? _past : _future;
    if (from.isEmpty) return;
    (back ? _future : _past).add(_here);
    final target = from.removeLast();
    _open(
      target.page.copyWith(verseStart: target.verse),
      mark: false,
      remember: false,
      range: target.selection,
    );
  }

  Future<T?> _sheet<T>(WidgetBuilder builder) => showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 620),
    builder: (context) => SafeArea(top: false, child: builder(context)),
  );

  Future<void> _choose({bool verse = false}) async {
    final result = await _sheet<BibleRef>(
      (c) =>
          _Picker(books: _books, page: _page!, verses: verse ? _verses : null),
    );
    if (mounted && result != null) await _open(result);
  }

  Future<void> _translate() async {
    final t = await _sheet<Translation>(
      (c) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final v in Translation.values)
              ListTile(
                title: Text(_translationLabel(v)),
                selected: v == _version,
                trailing: v == _version ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(c, v),
              ),
          ],
        ),
      ),
    );
    if (mounted && t != null && t != _version) {
      await _open(
        _page!.copyWith(verseStart: _position),
        version: t,
        remember: false,
        mark: false,
        range: _selection,
      );
    }
  }

  Future<void> _search() async {
    final result = await showSearch<BibleRef?>(
      context: context,
      delegate: _BibleSearchDelegate(
        bibleService: _service,
        translation: _version,
      ),
    );
    if (mounted && result != null) await _open(result);
  }

  Future<void> _display() async {
    final selected = _selection?.verseStart;
    final anchor =
        selected != null &&
            _selection?.chapter == _page?.chapter &&
            _visible(selected)
        ? selected
        : _position;
    await _sheet<void>(
      (context) => StatefulBuilder(
        builder: (context, update) {
          void apply(VoidCallback change) {
            setState(change);
            update(() {});
            _jump(anchor);
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Reading appearance',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    TextButton(
                      onPressed: () => apply(() {
                        _size = 19;
                        _height = 1.55;
                        _serif = true;
                      }),
                      child: const Text('Reset'),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    _verses.firstWhereOrNull((v) => v.verse == anchor)?.text ??
                        _verses.first.text,
                    style: _style,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Serif')),
                    ButtonSegment(value: false, label: Text('Sans serif')),
                  ],
                  showSelectedIcon: false,
                  selected: {_serif},
                  onSelectionChanged: (v) => apply(() => _serif = v.first),
                ),
                const SizedBox(height: 18),
                Text('Text size · ${_size.round()}'),
                Slider(
                  value: _size,
                  min: 15,
                  max: 32,
                  divisions: 17,
                  onChanged: (v) => apply(() => _size = v),
                ),
                Text('Line spacing · ${_height.toStringAsFixed(2)}'),
                Slider(
                  value: _height,
                  min: 1.3,
                  max: 2,
                  divisions: 14,
                  onChanged: (v) => apply(() => _height = v),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ],
            ),
          );
        },
      ),
    );
    _prefs?.setDouble('$_key:size', _size);
    _prefs?.setDouble('$_key:height', _height);
    _prefs?.setBool('$_key:serif', _serif);
  }

  TextStyle get _style => TextStyle(
    color: _colors.onSurface,
    fontFamily: _serif ? 'serif' : null,
    fontFamilyFallback: _serif ? const ['Georgia', 'Times New Roman'] : null,
    fontSize: _size,
    height: _height,
    letterSpacing: 0.05,
  );

  Future<void> _saved() async {
    await _loadNotes();
    if (!mounted) return;
    final result = await _sheet<BibleRef>((context) => _Saved(notes: _notes));
    if (result != null && mounted) await _open(result);
  }

  Future<void> _verseMenu(Verse verse, List<Note> notes) async {
    try {
      if (await _showVerseActionSheet(
            context,
            ref,
            verse: verse,
            existingNotes: notes,
            translation: _version,
          ) &&
          mounted) {
        await _loadNotes();
      }
    } catch (_) {
      _message('Could not complete the verse action. Please try again.');
    }
  }

  Future<void> _wheel() async {
    final result = await _sheet<_WheelNavigationResult>(
      (context) => _ScrollWheelNavigationSheet(
        books: _books,
        initialBookNumber: _books
            .firstWhere((b) => b.name == _page!.book)
            .number,
        initialChapter: _page!.chapter,
        initialVerse: _position,
      ),
    );
    if (result != null && mounted) {
      await _open(
        BibleRef(
          book: result.book.name,
          chapter: result.chapter,
          verseStart: result.verse,
        ),
      );
    }
  }

  Widget _verse(Verse verse, List<Note> notes) {
    final selected =
        _selection?.contains(verse.book, verse.chapter, verse.verse) ?? false;
    final marked = notes.any(_isHighlight);
    final bookmark = notes.any(_isBookmark);
    final personal = notes.any(_isPersonalNote);
    final number = verse.verse;
    final scaler = MediaQuery.textScalerOf(context);
    final color = selected
        ? _colors.primaryContainer
        : marked
        ? Colors.amber.withValues(alpha: 0.22)
        : Colors.transparent;
    return Semantics(
      key: _verseKeys.putIfAbsent(number, GlobalKey.new),
      button: true,
      selected: selected,
      label:
          'Verse $number${bookmark ? ', bookmarked' : ''}${marked ? ', highlighted' : ''}${personal ? ', with note' : ''}',
      hint: 'Open verse actions',
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _verseMenu(verse, notes),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: scaler.scale(_verses.length >= 100 ? 34 : 26),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Text(
                          '$number',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.65,
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? _colors.onPrimaryContainer
                                : _colors.primary,
                          ),
                        ),
                      ),
                      if (bookmark)
                        Icon(Icons.bookmark, size: 15, color: _colors.primary),
                      if (personal)
                        Icon(
                          Icons.sticky_note_2_outlined,
                          size: 15,
                          color: _colors.primary,
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Text(
                    verse.text,
                    style: _style.copyWith(
                      color: selected
                          ? _colors.onPrimaryContainer
                          : _colors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _destination(int step, bool compact) {
    final next = _neighbor(step);
    final icon = Icon(step < 0 ? Icons.chevron_left : Icons.chevron_right);
    final action = next == null || _loading ? null : () => _turn(step);
    final description = step < 0 ? 'Previous chapter' : 'Next chapter';
    final label = next?.displayText ?? description;
    if (compact) {
      return IconButton(
        tooltip: '$description · $label',
        onPressed: action,
        icon: icon,
      );
    }
    return Expanded(
      child: Tooltip(
        message: description,
        child: TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minimumSize: const Size(48, 48),
          ),
          onPressed: action,
          child: Row(
            mainAxisAlignment: step < 0
                ? MainAxisAlignment.start
                : MainAxisAlignment.end,
            children: [
              if (step < 0) icon,
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (step > 0) icon,
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final focusState = readerFocusProvider(widget.user);
    final focus = widget.link.initialBook == null && ref.watch(focusState);
    final media = MediaQuery.of(context);
    final compact = media.size.width < 375 || media.textScaler.scale(16) > 21;
    final page = _page;
    if (page == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Bible')),
        body: Center(
          child: _failed
              ? TextButton(
                  onPressed: _init,
                  child: const Text('Could not open Bible. Retry'),
                )
              : const CircularProgressIndicator(),
        ),
      );
    }
    final byVerse = <int, List<Note>>{};
    for (final n in _notes) {
      if (n.ref.book == page.book &&
          n.ref.chapter == page.chapter &&
          n.ref.verseStart != null) {
        (byVerse[n.ref.verseStart!] ??= []).add(n);
      }
    }
    final gutter = media.size.width < 360
        ? 10.0
        : media.size.width < 600
        ? 16.0
        : 32.0;
    final back = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: _colors.surface,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              children: [
                if (!focus) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        if (back) const BackButton(),
                        Expanded(
                          child: TextButton(
                            style: TextButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.only(left: 8),
                              minimumSize: const Size(48, 52),
                            ),
                            onPressed: _choose,
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    page.displayText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 17,
                                    ),
                                  ),
                                ),
                                const Icon(Icons.expand_more, size: 20),
                              ],
                            ),
                          ),
                        ),
                        if (!compact || !back)
                          TextButton(
                            onPressed: _translate,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                            ),
                            child: Text(
                              _version == Translation.kjv ? 'KJV' : 'Shona',
                            ),
                          ),
                        IconButton(
                          onPressed: _search,
                          tooltip: 'Search Bible',
                          icon: const Icon(Icons.search),
                        ),
                        if (!compact)
                          IconButton(
                            onPressed: _display,
                            tooltip: 'Reading appearance',
                            icon: const Icon(Icons.text_fields),
                          ),
                        PopupMenuButton<String>(
                          tooltip: 'Bible tools',
                          onSelected: (value) {
                            switch (value) {
                              case 'saved':
                                _saved();
                              case 'display':
                                _display();
                              case 'translation':
                                _translate();
                              case 'back':
                                _history(true);
                              case 'forward':
                                _history(false);
                              case 'wheel':
                                _wheel();
                              case 'focus':
                                ref.read(focusState.notifier).state = true;
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'saved',
                              child: Text('Saved verses & notes'),
                            ),
                            if (compact)
                              const PopupMenuItem(
                                value: 'display',
                                child: Text('Reading appearance'),
                              ),
                            if (compact && back)
                              const PopupMenuItem(
                                value: 'translation',
                                child: Text('Translation'),
                              ),
                            if (widget.link.initialBook == null)
                              const PopupMenuItem(
                                value: 'focus',
                                child: Text('Focus mode'),
                              ),
                            const PopupMenuItem(
                              value: 'wheel',
                              child: Text('Scroll wheels'),
                            ),
                            const PopupMenuDivider(),
                            PopupMenuItem(
                              value: 'back',
                              enabled: _past.isNotEmpty,
                              child: Text(
                                _past.isEmpty
                                    ? 'Go back'
                                    : 'Back to ${_past.last.page.displayText}',
                              ),
                            ),
                            PopupMenuItem(
                              value: 'forward',
                              enabled: _future.isNotEmpty,
                              child: Text(
                                _future.isEmpty
                                    ? 'Go forward'
                                    : 'Forward to ${_future.last.page.displayText}',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (_loading)
                    const LinearProgressIndicator(minHeight: 1)
                  else
                    const Divider(height: 1),
                ],
                Expanded(
                  child: GestureDetector(
                    key: _viewport,
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragEnd: (d) {
                      final speed = d.primaryVelocity ?? 0;
                      if (speed.abs() > 320) _turn(speed < 0 ? 1 : -1);
                    },
                    child: NotificationListener<ScrollEndNotification>(
                      onNotification: _track,
                      child: Scrollbar(
                        controller: _scroll,
                        child: SingleChildScrollView(
                          controller: _scroll,
                          padding: EdgeInsets.fromLTRB(gutter, 20, gutter, 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  page.displayText,
                                  textAlign: TextAlign.center,
                                  style: _style.copyWith(
                                    fontSize: 28,
                                    height: 1.3,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${_translationLabel(_version)} · ${_verses.length} verses',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: _colors.onSurfaceVariant),
                              ),
                              const SizedBox(height: 16),
                              for (final v in _verses)
                                _verse(v, byVerse[v.verse] ?? const []),
                              const SizedBox(height: 8),
                              Center(
                                child: TextButton.icon(
                                  onPressed: () => _jump(1),
                                  icon: const Icon(Icons.vertical_align_top),
                                  label: const Text('Chapter start'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _destination(-1, compact),
                    if (focus)
                      IconButton(
                        tooltip: 'Exit focus mode',
                        onPressed: () =>
                            ref.read(focusState.notifier).state = false,
                        icon: const Icon(Icons.fullscreen_exit),
                      ),
                    Flexible(
                      child: TextButton(
                        onPressed: () => _choose(verse: true),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        child: Text(
                          focus ? page.displayText : 'Go to verse',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    _destination(1, compact),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Picker extends StatefulWidget {
  const _Picker({required this.page, required this.books, this.verses});
  final BibleRef page;
  final List<BibleBook> books;
  final List<Verse>? verses;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late String? _book = widget.verses == null ? null : widget.page.book;
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final verse = widget.verses != null;
    final name = _book;
    final media = MediaQuery.of(context);
    final items = widget.books
        .where((b) => b.name.toLowerCase().contains(_query.toLowerCase()))
        .toList();
    final size = media.textScaler.scale(52).clamp(54.0, 116.0);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SizedBox(
        height: media.size.height * 0.75,
        child: Column(
          children: [
            Row(
              children: [
                if (!verse && name != null)
                  IconButton(
                    tooltip: 'All books',
                    onPressed: () => setState(() {
                      _book = null;
                      _query = '';
                    }),
                    icon: const Icon(Icons.arrow_back),
                  )
                else
                  const SizedBox(width: 18),
                Expanded(
                  child: Text(
                    name == null
                        ? 'Choose a book'
                        : verse
                        ? '${widget.page.displayText} · Verse'
                        : '$name · Chapter',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (name == null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Find a book',
                  ),
                ),
              ),
              Expanded(
                child: items.isEmpty
                    ? const Center(child: Text('No books found'))
                    : ListView.builder(
                        key: const ValueKey('books'),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: items.length + (_query.isEmpty ? 1 : 0),
                        itemBuilder: (c, i) {
                          if (i == 0 && _query.isEmpty) {
                            return ListTile(
                              leading: const Icon(Icons.grid_view),
                              title: Text('Chapters in ${widget.page.book}'),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () {
                                FocusScope.of(context).unfocus();
                                setState(() => _book = widget.page.book);
                              },
                            );
                          }
                          final index = _query.isEmpty ? i - 1 : i;
                          final b = items[index];
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (index == 0 ||
                                  b.testament != items[index - 1].testament)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    14,
                                    16,
                                    6,
                                  ),
                                  child: Text(
                                    b.number <= 39
                                        ? 'Old Testament'
                                        : 'New Testament',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                ),
                              ListTile(
                                title: Text(b.name),
                                selected: b.name == widget.page.book,
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () {
                                  FocusScope.of(context).unfocus();
                                  setState(() => _book = b.name);
                                },
                              ),
                            ],
                          );
                        },
                      ),
              ),
            ] else
              Expanded(
                child: LayoutBuilder(
                  builder: (_, box) => GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: ((box.maxWidth - 24) / size)
                          .floor()
                          .clamp(1, 10),
                      mainAxisExtent: size,
                    ),
                    itemCount: widget.verses?.length ?? _count(name),
                    itemBuilder: (context, i) {
                      final n = widget.verses?[i].verse ?? i + 1;
                      final selected =
                          !verse &&
                          name == widget.page.book &&
                          n == widget.page.chapter;
                      return Padding(
                        padding: const EdgeInsets.all(2),
                        child: TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            backgroundColor: selected
                                ? Theme.of(context).colorScheme.primaryContainer
                                : null,
                          ),
                          onPressed: () => Navigator.pop(
                            context,
                            BibleRef(
                              book: name,
                              chapter: verse ? widget.page.chapter : n,
                              verseStart: verse ? n : null,
                            ),
                          ),
                          child: Text(
                            '$n',
                            semanticsLabel: verse ? 'Verse $n' : 'Chapter $n',
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Saved extends StatelessWidget {
  const _Saved({required this.notes});
  final List<Note> notes;
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: [
            const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.center,
              tabs: [
                Tab(text: 'Bookmarks'),
                Tab(text: 'Highlights'),
                Tab(text: 'Notes'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  for (final check in [
                    _isBookmark,
                    _isHighlight,
                    _isPersonalNote,
                  ])
                    Builder(
                      builder: (context) {
                        final items = notes.where(check).toList();
                        if (items.isEmpty) {
                          return const Center(
                            child: Padding(
                              padding: EdgeInsets.all(20),
                              child: Text('Tap a verse to save it here.'),
                            ),
                          );
                        }
                        return ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (context, i) {
                            final n = items[i];
                            return ListTile(
                              title: Text(n.ref.displayText),
                              subtitle: Text(
                                _noteBody(n.text),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.pop(context, n.ref),
                              trailing: const Icon(Icons.chevron_right),
                            );
                          },
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> _showVerseActionSheet(
  BuildContext context,
  WidgetRef ref, {
  required Verse verse,
  required List<Note> existingNotes,
  required Translation translation,
}) async {
  final existingBookmark = existingNotes.firstWhereOrNull(_isBookmark);
  final existingHighlight = existingNotes.firstWhereOrNull(_isHighlight);
  final existingPersonal = existingNotes.firstWhereOrNull(_isPersonalNote);

  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (c) {
      Widget option(String value, IconData icon, String title) => ListTile(
        leading: Icon(icon),
        title: Text(title),
        onTap: () => Navigator.pop(c, value),
      );
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  '${verse.book} ${verse.chapter}:${verse.verse}',
                  style: Theme.of(c).textTheme.titleLarge,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText(
                  verse.text,
                  style: const TextStyle(
                    fontFamily: 'serif',
                    height: 1.5,
                    fontSize: 18,
                  ),
                ),
              ),
              if (existingPersonal != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_noteBody(existingPersonal.text)),
                ),
              const Divider(),
              option(
                existingBookmark == null ? 'bookmark' : 'remove_bookmark',
                Icons.bookmark_outline,
                existingBookmark == null ? 'Bookmark' : 'Remove bookmark',
              ),
              option(
                existingHighlight == null ? 'highlight' : 'remove_highlight',
                Icons.border_color_outlined,
                existingHighlight == null ? 'Highlight' : 'Remove highlight',
              ),
              option(
                'note',
                Icons.edit_note,
                existingPersonal == null ? 'Add note' : 'Edit note',
              ),
              if (existingPersonal != null)
                option('remove_note', Icons.delete_outline, 'Remove note'),
              option('copy', Icons.copy_outlined, 'Copy verse'),
              option('share', Icons.ios_share, 'Share verse'),
            ],
          ),
        ),
      );
    },
  );
  if (!context.mounted) return false;
  if (action == null) {
    return false;
  }

  if (action == 'copy') {
    await Clipboard.setData(
      ClipboardData(
        text: '${verse.book} ${verse.chapter}:${verse.verse} ${verse.text}',
      ),
    );
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Verse copied.')));
    }
    return false;
  }

  if (action == 'share') {
    await Share.share(
      '${verse.book} ${verse.chapter}:${verse.verse}\n${verse.text}\n'
      '$studyMateWebUrl/?passage=${Uri.encodeComponent(verse.book)}%20${verse.chapter}:${verse.verse}&translation=${translation.name}',
    );
    return false;
  }

  final db = ref.read(appDatabaseProvider);
  if (action == 'remove_bookmark' && existingBookmark != null) {
    final bookmarks = existingNotes.where(_isBookmark).toList();
    for (final marker in bookmarks) {
      await db.deleteNote(marker.id);
    }
    return true;
  }

  if (action == 'remove_highlight' && existingHighlight != null) {
    final highlights = existingNotes.where(_isHighlight).toList();
    for (final marker in highlights) {
      await db.deleteNote(marker.id);
    }
    return true;
  }

  if (action == 'remove_note' && existingPersonal != null) {
    final personal = existingNotes.where(_isPersonalNote).toList();
    for (final marker in personal) {
      await db.deleteNote(marker.id);
    }
    return true;
  }

  if (action == 'note') {
    final initial = existingPersonal != null
        ? _noteBody(existingPersonal.text)
        : '';
    final text = await _showPersonalNoteEditor(
      context,
      initialValue: initial,
    );
    if (text == null) {
      return false;
    }
    if (text.trim().isEmpty) {
      if (existingPersonal != null) {
        await db.deleteNote(existingPersonal.id);
        return true;
      }
      return false;
    }

    final note = Note(
      id: existingPersonal?.id ?? const Uuid().v4(),
      userId: 'local_user',
      ref: BibleRef(
        book: verse.book,
        chapter: verse.chapter,
        verseStart: verse.verse,
        verseEnd: verse.verse,
      ),
      text: '[note] ${text.trim()}',
      createdAt: existingPersonal?.createdAt ?? DateTime.now(),
    );
    await db.upsertNote(note);
    return true;
  }

  final isHighlight = action == 'highlight';
  final prefix = isHighlight ? '[highlight]' : '[bookmark]';
  final existing = isHighlight ? existingHighlight : existingBookmark;

  // Clean up any stray duplicates (if any crept in), but strictly preserve the one we're keeping.
  final sameTypeNotes = existingNotes
      .where(isHighlight ? _isHighlight : _isBookmark)
      .toList();
  final keepId = existing?.id;
  for (final duplicate in sameTypeNotes) {
    if (keepId != null && duplicate.id == keepId) {
      continue;
    }
    await db.deleteNote(duplicate.id);
  }

  final note = Note(
    id: keepId ?? const Uuid().v4(),
    userId: 'local_user',
    ref: BibleRef(
      book: verse.book,
      chapter: verse.chapter,
      verseStart: verse.verse,
      verseEnd: verse.verse,
    ),
    text: '$prefix ${verse.text}',
    createdAt: existing?.createdAt ?? DateTime.now(),
  );
  await db.upsertNote(note);
  return true;
}

bool _isBookmark(Note note) => note.text.startsWith('[bookmark]');
bool _isHighlight(Note note) => note.text.startsWith('[highlight]');
bool _isPersonalNote(Note note) => !_isBookmark(note) && !_isHighlight(note);

String _noteBody(String value) {
  return value
      .replaceFirst('[bookmark]', '')
      .replaceFirst('[highlight]', '')
      .replaceFirst('[note]', '')
      .trim();
}

Future<String?> _showPersonalNoteEditor(
  BuildContext context, {
  required String initialValue,
}) async {
  return showDialog<String>(
    context: context,
    builder: (context) {
      return _PersonalNoteEditorDialog(initialValue: initialValue);
    },
  );
}

class _PersonalNoteEditorDialog extends StatefulWidget {
  const _PersonalNoteEditorDialog({required this.initialValue});

  final String initialValue;

  @override
  State<_PersonalNoteEditorDialog> createState() =>
      _PersonalNoteEditorDialogState();
}

class _PersonalNoteEditorDialogState extends State<_PersonalNoteEditorDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Personal verse note'),
      content: TextField(
        controller: _controller,
        maxLines: 6,
        minLines: 3,
        autofocus: true,
        decoration: const InputDecoration(
          hintText: 'Write your observation, prayer, or insight...',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

String _translationLabel(Translation translation) {
  switch (translation) {
    case Translation.kjv:
      return 'King James Version (KJV)';
    case Translation.shona:
      return 'Shona Bible';
  }
}

class _WheelNavigationResult {
  const _WheelNavigationResult({
    required this.book,
    required this.chapter,
    this.verse,
  });

  final BibleBook book;
  final int chapter;
  final int? verse;
}

class _ScrollWheelNavigationSheet extends StatefulWidget {
  const _ScrollWheelNavigationSheet({
    required this.books,
    required this.initialBookNumber,
    required this.initialChapter,
    required this.initialVerse,
  });

  final List<BibleBook> books;
  final int? initialBookNumber;
  final int initialChapter;
  final int? initialVerse;

  @override
  State<_ScrollWheelNavigationSheet> createState() =>
      _ScrollWheelNavigationSheetState();
}

class _ScrollWheelNavigationSheetState
    extends State<_ScrollWheelNavigationSheet> {
  late BibleBook _selectedBook;
  late int _selectedChapter;
  late int _selectedVerse;
  int _chapterCount = 1;
  int _verseCount = 1;

  late FixedExtentScrollController _bookController;
  late FixedExtentScrollController _chapterController;
  late FixedExtentScrollController _verseController;

  @override
  void initState() {
    super.initState();
    _selectedBook =
        widget.books.firstWhereOrNull(
          (book) => book.number == widget.initialBookNumber,
        ) ??
        widget.books.first;
    _selectedChapter = widget.initialChapter;
    _selectedVerse = widget.initialVerse ?? 1;

    final initialBookIndex = widget.books.indexWhere(
      (book) => book.number == _selectedBook.number,
    );
    _bookController = FixedExtentScrollController(
      initialItem: initialBookIndex < 0 ? 0 : initialBookIndex,
    );
    _chapterController = FixedExtentScrollController();
    _verseController = FixedExtentScrollController();
    _updateWheels();
  }

  @override
  void dispose() {
    _bookController.dispose();
    _chapterController.dispose();
    _verseController.dispose();
    super.dispose();
  }

  void _updateWheels() {
    // Counts are already in the offline Scripture index. Keep the selected
    // columns in sync even during fast scrolling through several books.
    _chapterCount = _count(_selectedBook.name);
    _selectedChapter = _selectedChapter.clamp(1, _chapterCount);
    _verseCount =
        scriptureBooks[_selectedBook.name]?['limits']?[_selectedChapter - 1]
            as int? ??
        1;
    _selectedVerse = _selectedVerse.clamp(1, _verseCount);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_chapterController.hasClients &&
          _chapterController.selectedItem != _selectedChapter - 1) {
        _chapterController.jumpToItem(_selectedChapter - 1);
      }
      if (_verseController.hasClients &&
          _verseController.selectedItem != _selectedVerse - 1) {
        _verseController.jumpToItem(_selectedVerse - 1);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mediaQuery = MediaQuery.of(context);

    final textStyle = theme.textTheme.titleMedium;
    final selectedTextStyle = textStyle?.copyWith(
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.primary,
    );

    return SizedBox(
      height: mediaQuery.size.height * 0.72,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + mediaQuery.viewPadding.bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (mediaQuery.size.height > 480) ...[
              Text(
                'Scroll to a passage',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
            ],
            Expanded(
              child: Row(
                children: <Widget>[
                  Expanded(
                    flex: 5,
                    child: _buildWheel(
                      controller: _bookController,
                      itemCount: widget.books.length,
                      itemBuilder: (index, isSelected) => Text(
                        widget.books[index].name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: isSelected ? selectedTextStyle : textStyle,
                      ),
                      selectedIndex: widget.books.indexWhere(
                        (book) => book.number == _selectedBook.number,
                      ),
                      onSelected: (index) {
                        setState(() {
                          _selectedBook = widget.books[index];
                          _selectedChapter = 1;
                          _selectedVerse = 1;
                        });
                        _updateWheels();
                      },
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: _buildWheel(
                      controller: _chapterController,
                      itemCount: _chapterCount,
                      itemBuilder: (index, isSelected) => Text(
                        '${index + 1}',
                        textAlign: TextAlign.center,
                        style: isSelected ? selectedTextStyle : textStyle,
                      ),
                      selectedIndex: _selectedChapter - 1,
                      onSelected: (index) {
                        setState(() {
                          _selectedChapter = index + 1;
                          _selectedVerse = 1;
                        });
                        _updateWheels();
                      },
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: _buildWheel(
                      controller: _verseController,
                      itemCount: _verseCount,
                      itemBuilder: (index, isSelected) => Text(
                        '${index + 1}',
                        textAlign: TextAlign.center,
                        style: isSelected ? selectedTextStyle : textStyle,
                      ),
                      selectedIndex: _selectedVerse - 1,
                      onSelected: (index) {
                        setState(() {
                          _selectedVerse = index + 1;
                        });
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      Navigator.of(context).pop(
                        _WheelNavigationResult(
                          book: _selectedBook,
                          chapter: _selectedChapter,
                          verse: _selectedVerse,
                        ),
                      );
                    },
                    child: const Text('Go'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWheel({
    required FixedExtentScrollController controller,
    required int itemCount,
    required Widget Function(int index, bool isSelected) itemBuilder,
    required int selectedIndex,
    required ValueChanged<int> onSelected,
  }) {
    final clampedSelected = selectedIndex.clamp(0, itemCount - 1);
    return ListWheelScrollView.useDelegate(
      controller: controller,
      itemExtent: MediaQuery.textScalerOf(context).scale(48),
      diameterRatio: 1.6,
      onSelectedItemChanged: onSelected,
      physics: const FixedExtentScrollPhysics(),
      childDelegate: ListWheelChildBuilderDelegate(
        childCount: itemCount,
        builder: (context, index) {
          if (index < 0 || index >= itemCount) {
            return null;
          }
          return Center(child: itemBuilder(index, index == clampedSelected));
        },
      ),
    );
  }
}

class _BibleSearchDelegate extends SearchDelegate<BibleRef?> {
  _BibleSearchDelegate({required this.bibleService, required this.translation})
    : super(searchFieldLabel: 'Search Bible');

  final BibleService bibleService;
  final Translation translation;

  @override
  List<Widget>? buildActions(BuildContext context) {
    return <Widget>[
      if (query.isNotEmpty)
        IconButton(
          icon: const Icon(Icons.clear),
          onPressed: () => query = '',
        ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) => _buildResultList();

  @override
  Widget buildSuggestions(BuildContext context) => _buildResultList();

  Widget _buildResultList() {
    final trimmedQuery = query.trim();
    if (trimmedQuery.length < 3) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Enter at least three characters to search.'),
        ),
      );
    }

    final passages = ScriptureReferenceParser.findInText(trimmedQuery);
    if (passages.isNotEmpty &&
        passages.first.start == 0 &&
        passages.last.end == trimmedQuery.length) {
      return ListView(
        children: [
          for (final match in passages)
            Builder(
              builder: (context) => ListTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: Text(match.reference.displayText),
                onTap: () => close(context, match.reference),
              ),
            ),
        ],
      );
    }
    return FutureBuilder<List<VerseSearchHit>>(
      future: bibleService.search(trimmedQuery, translation),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text('Search failed: ${snapshot.error}'));
        }
        final results = snapshot.data ?? <VerseSearchHit>[];
        if (results.isEmpty) {
          return const Center(child: Text('No verses found.'));
        }
        return ListView.separated(
          itemCount: results.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final hit = results[index];
            return ListTile(
              title: Text(hit.reference),
              subtitle: Text(
                hit.preview,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () {
                final reference = ScriptureReferenceParser.parseReferenceList(
                  hit.reference,
                ).firstOrNull;
                if (reference == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Unable to open ${hit.reference}'),
                    ),
                  );
                  return;
                }
                close(context, reference);
              },
            );
          },
        );
      },
    );
  }
}
