import 'dart:async';
import 'dart:io';

import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/journal_entry.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/data/providers/progress_providers.dart';
import 'package:afc_studymate/data/providers/user_providers.dart';
import 'package:afc_studymate/data/repositories/lesson_repository.dart';
import 'package:afc_studymate/data/services/analytics_service.dart';
import 'package:afc_studymate/data/services/progress_service.dart';
import 'package:afc_studymate/data/services/study_reading_session.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:afc_studymate/utils/scripture_reference_parser.dart';
import 'package:afc_studymate/widgets/activity_matching.dart';
import 'package:afc_studymate/widgets/design_system_widgets.dart';
import 'package:afc_studymate/widgets/lesson_content.dart';
import 'package:afc_studymate/widgets/lesson_document_actions.dart';
import 'package:afc_studymate/widgets/linked_verse.dart';
import 'package:afc_studymate/widgets/tts_play_button.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class LessonRoute extends ConsumerWidget {
  const LessonRoute({required this.track, super.key, this.id, this.date});
  final String? id;
  final Track track;
  final DateTime? date;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = (id: id, track: track, date: date);
    return ref
        .watch(_lessonProvider(request))
        .when(
          data: (l) => l == null
              ? Scaffold(
                  appBar: AppBar(title: Text(track.label)),
                  body: Center(
                    child: TextButton(
                      onPressed: () => context.push('/study-library'),
                      child: const Text(
                        'No scheduled lesson. Browse all lessons',
                      ),
                    ),
                  ),
                )
              : StudyReader(key: ValueKey(l.id), lesson: l),
          loading: () => Scaffold(
            appBar: AppBar(),
            body: const Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => Scaffold(
            appBar: AppBar(),
            body: Center(
              child: TextButton(
                onPressed: () => ref.invalidate(_lessonProvider(request)),
                child: const Text('Retry lesson'),
              ),
            ),
          ),
        );
  }
}

typedef _Request = ({String? id, Track track, DateTime? date});
final AutoDisposeFutureProviderFamily<Lesson?, _Request> _lessonProvider =
    FutureProvider.autoDispose.family<Lesson?, _Request>((
      ref,
      r,
    ) {
      final repo = ref.watch(lessonRepositoryProvider);
      if (r.id != null && r.id!.isNotEmpty) return repo.getLessonById(r.id!);
      if (r.track == Track.discovery) return repo.getDiscoveryLesson();
      if (r.track == Track.daybreak) {
        return repo.getDaybreakLessonForDate(r.date ?? DateTime.now());
      }
      return repo.getCurrentSundayLesson(r.track);
    });
final AutoDisposeFutureProviderFamily<List<Lesson>, Track> _seriesProvider =
    FutureProvider.autoDispose.family<List<Lesson>, Track>((
      ref,
      track,
    ) async {
      final rows = await ref
          .watch(lessonRepositoryProvider)
          .getLessonsForTrack(track);
      return rows
          .where(
            (l) =>
                l.id != 'theme_thoughts' &&
                l.payload.values.any(
                  (v) => v is String
                      ? v.trim().isNotEmpty
                      : v is List && v.isNotEmpty,
                ),
          )
          .toList();
    });

class StudyReader extends ConsumerStatefulWidget {
  const StudyReader({required this.lesson, super.key});
  final Lesson lesson;
  @override
  ConsumerState<StudyReader> createState() => _StudyReaderState();
}

class _StudyReaderState extends ConsumerState<StudyReader> {
  late Lesson _lesson = widget.lesson;
  @override
  Widget build(BuildContext context) {
    final user =
        ref.watch(userProfileProvider).valueOrNull?.userId ??
        ref.read(appDatabaseProvider).activeProfileId;
    final series =
        ref.watch(_seriesProvider(_lesson.track)).valueOrNull ?? [_lesson];
    return _ReadingPage(
      key: ValueKey((user, _lesson.id)),
      lesson: _lesson,
      series: series,
      open: (l) => setState(() => _lesson = l),
    );
  }
}

class _ReadingPage extends ConsumerStatefulWidget {
  const _ReadingPage({
    required super.key,
    required this.lesson,
    required this.series,
    required this.open,
  });
  final Lesson lesson;
  final List<Lesson> series;
  final ValueChanged<Lesson> open;
  @override
  ConsumerState<_ReadingPage> createState() => _ReadingState();
}

class _ReadingState extends ConsumerState<_ReadingPage>
    with WidgetsBindingObserver {
  late StudyReadingSession _session;
  Timer? _timer;
  bool _foreground = true;
  bool _saving = false;
  bool _saved = false;
  late String _profileId;
  final _player = AudioPlayer();
  bool _recordingReady = false;
  Future<void> _loadRecording() async {
    try {
      if (await ref.read(preferDeviceAudioProvider(_profileId).future) ||
          !mounted) {
        return;
      }
      final cached = await ref
          .read(appDatabaseProvider)
          .getSetting('offline-audio:${widget.lesson.id}');
      if (cached != null && await File(cached).exists()) {
        await _player.setFilePath(cached);
      } else {
        final service = await ref.read(systemCloudProvider.future);
        if (service == null || !mounted) return;
        final row = await service.client
            .from('narrations')
            .select('storage_path')
            .eq('lesson_id', widget.lesson.id)
            .maybeSingle();
        if (row == null || !mounted) return;
        await _player.setUrl(
          service.client.storage
              .from('study-audio')
              .getPublicUrl(row['storage_path'] as String),
        );
      }
      if (mounted) setState(() => _recordingReady = true);
    } catch (_) {
      /* Device narration remains available. */
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_updateProgress);
    _profileId =
        ref.read(userProfileProvider).valueOrNull?.userId ??
        ref.read(appDatabaseProvider).activeProfileId;
    unawaited(_loadProgress());
    unawaited(_prepare());
    final analytics = ref.read(analyticsServiceProvider);
    unawaited(
      analytics.logLessonOpened(
        lessonId: widget.lesson.id,
        track: widget.lesson.track,
        source: 'lesson_reader',
      ),
    );
    if (widget.lesson.track == Track.daybreak) {
      unawaited(analytics.logDaybreakRead(lessonId: widget.lesson.id));
    }
    _session = StudyReadingSession(
      wordCount: lessonNarration(widget.lesson).split(RegExp(r'\s+')).length,
    );
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed && mounted) {
        _session.narrationFinished = true;
        unawaited(_save());
      }
    });
    unawaited(_loadRecording());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      _session.tick(
        active: _foreground && (ModalRoute.of(context)?.isCurrent ?? false),
      );
      unawaited(_save());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) unawaited(_player.pause());
  }

  Future<void> _loadProgress() async {
    final progress = await ref
        .read(appDatabaseProvider)
        .getProgressForUser(_profileId, resolveAlias: false);
    if (mounted && progress.any((p) => p.lessonId == widget.lesson.id)) {
      setState(() => _saved = true);
    }
  }

  Future<void> _save() async {
    if (!_session.studied || _saving || _saved) return;
    if (ref.read(appDatabaseProvider).activeProfileId != _profileId) return;
    _saving = true;
    try {
      await ref
          .read(progressServiceProvider)
          .recordComplete(
            userId: _profileId,
            lessonId: widget.lesson.id,
            track: widget.lesson.track,
          );
      if (mounted) {
        triggerProgressRefresh(ref);
        setState(() => _saved = true);
      }
    } finally {
      _saving = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.removeListener(_updateProgress);
    _position.dispose();
    _scroll.dispose();
    unawaited(_player.dispose());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  late final List<LessonPart> _parts = lessonParts(widget.lesson);
  late final _anchors = List<GlobalKey>.generate(
    _parts.length + 2,
    (_) => GlobalKey(),
  );
  final _scroll = ScrollController();
  final GlobalKey _viewport = GlobalKey();
  final _position = ValueNotifier<double>(0);
  final _entries = <String, JournalEntry>{};
  SharedPreferences? _prefs;
  bool _focus = false;
  bool _serif = true;
  bool _ready = false;
  double _size = 19;
  double _height = 1.6;
  String get _place => 'lesson:$_profileId:${widget.lesson.id}:place';
  String get _settings => 'lesson:$_profileId:display';
  String get _reflection => widget.lesson.track == Track.daybreak
      ? 'What is God speaking to you today?'
      : widget.lesson.title;

  Future<void> _prepare() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final notes = await db.getJournalEntries(
        _profileId,
        track: widget.lesson.track,
      );
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      _prefs = prefs;
      for (final n in notes.where(
        (n) => n.relatedLessonId == widget.lesson.id,
      )) {
        _entries.putIfAbsent(
          n.id == widget.lesson.id ? _reflection : n.prompt,
          () => n,
        );
      }
      final options = prefs.getStringList(_settings);
      if (options != null && options.length == 3) {
        _size = (double.tryParse(options.first) ?? 19.0).clamp(15.0, 30.0);
        _height = (double.tryParse(options[1]) ?? 1.6).clamp(1.3, 2.0);
        _serif = options.last == 'true';
      }
      setState(() => _ready = true);
      final place = prefs.getStringList(_place);
      _restore(
        place == null || place.length != 2
            ? (0, 0.0)
            : (
                int.tryParse(place.first) ?? 0,
                double.tryParse(place.last) ?? 0,
              ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _ready = true);
        _restore((0, 0.0));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not load your reading position or notes.'),
          ),
        );
      }
    }
  }

  (int, double) _anchor() {
    final viewport = _viewport.currentContext?.findRenderObject() as RenderBox?;
    if (viewport != null && viewport.attached) {
      for (var i = _anchors.length - 1; i >= 0; i--) {
        final box =
            _anchors[i].currentContext?.findRenderObject() as RenderBox?;
        if (box == null ||
            !box.attached ||
            !box.hasSize ||
            box.size.height <= 0) {
          continue;
        }
        final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
        if (top <= 1) return (i, (-top / box.size.height).clamp(0.0, 1.0));
      }
    }
    return (0, 0.0);
  }

  void _remember() {
    if (!_ready || !_scroll.hasClients || !mounted) return;
    final place = _anchor();
    _prefs?.setStringList(_place, ['${place.$1}', '${place.$2}']);
  }

  void _restore((int, double) point) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final viewport =
          _viewport.currentContext?.findRenderObject() as RenderBox?;
      final box =
          _anchors[point.$1.clamp(0, _anchors.length - 1)].currentContext
                  ?.findRenderObject()
              as RenderBox?;
      if (box == null || viewport == null) return;
      final offset =
          _scroll.offset +
          box.localToGlobal(Offset.zero, ancestor: viewport).dy +
          point.$2 * box.size.height;
      _scroll.jumpTo(offset.clamp(0.0, _scroll.position.maxScrollExtent));
      _updateProgress();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _updateProgress() {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    final max = _scroll.position.maxScrollExtent;
    _position.value = max <= 0 ? 1 : (_scroll.offset / max).clamp(0.0, 1.0);
    if (_scroll.position.extentAfter < 28) _session.reachedEnd = true;
  }

  Future<T?> _panel<T>(WidgetBuilder builder) => showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 620),
    builder: (c) => SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: builder(c),
      ),
    ),
  );

  Future<void> _jump() async {
    final titles = [
      'Lesson start',
      ..._parts.map((s) => s.title),
      'Private reflection',
    ];
    final current = _anchor().$1;
    final n = await _panel<int>(
      (c) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < titles.length; i++)
              ListTile(
                selected: i == current,
                title: Text(titles[i]),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(c, i),
              ),
          ],
        ),
      ),
    );
    if (n != null && mounted) _restore((n, 0.0));
  }

  void _open(Lesson l) {
    _remember();
    if (l.id != widget.lesson.id) widget.open(l);
  }

  Future<void> _browse() async {
    final selected = await _panel<Lesson>(
      (c) => _LessonList(series: widget.series, current: widget.lesson),
    );
    if (mounted && selected != null) _open(selected);
  }

  TextStyle get _style => TextStyle(
    fontFamily: _serif ? 'serif' : 'sans-serif',
    fontFamilyFallback: _serif
        ? const ['Georgia', 'Times New Roman']
        : const ['Helvetica', 'Arial'],
    fontSize: _size,
    height: _height,
    letterSpacing: 0.04,
    color: Theme.of(context).colorScheme.onSurface,
  );

  Future<void> _display() async {
    final anchor = _anchor();
    await _panel<void>(
      (c) => StatefulBuilder(
        builder: (c, refresh) {
          void change(VoidCallback action) {
            setState(action);
            refresh(() {});
            _restore(anchor);
            _prefs?.setStringList(_settings, ['$_size', '$_height', '$_serif']);
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Reading appearance',
                        style: Theme.of(c).textTheme.titleLarge,
                      ),
                    ),
                    TextButton(
                      onPressed: () => change(() {
                        _size = 19;
                        _height = 1.6;
                        _serif = true;
                      }),
                      child: const Text('Reset'),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    _parts.firstWhereOrNull((s) => s.text.isNotEmpty)?.text ??
                        widget.lesson.title,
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
                  selected: {_serif},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => change(() => _serif = s.first),
                ),
                const SizedBox(height: 16),
                Text('Text size · ${_size.round()}'),
                Slider(
                  value: _size,
                  min: 15,
                  max: 30,
                  divisions: 15,
                  onChanged: (v) => change(() => _size = v),
                ),
                Text('Line spacing · ${_height.toStringAsFixed(2)}'),
                Slider(
                  value: _height,
                  min: 1.3,
                  max: 2,
                  divisions: 14,
                  onChanged: (v) => change(() => _height = v),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Done'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _scripture() async {
    final refs = lessonPassages(widget.lesson);
    await _panel<void>(
      (c) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Scripture', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 12),
            if (refs.isEmpty) const Text('No references found.'),
            Wrap(
              spacing: 16,
              children: [
                for (final r in refs)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: LinkedVerse(
                      reference: r,
                      style: Theme.of(c).textTheme.titleMedium,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _share() => Share.share(
    '${widget.lesson.title}\n$studyMateWebUrl/?lesson=${Uri.encodeComponent(widget.lesson.id)}',
  );

  Future<void> _options() async {
    final l = widget.lesson;
    final action = await _panel<String>((c) {
      Widget option(String value, IconData icon, String label) => ListTile(
        leading: Icon(icon),
        title: Text(label),
        onTap: () => Navigator.pop(c, value),
      );
      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LessonDocumentActions(lesson: l, showAll: true, fromMenu: true),
            option('notes', Icons.edit_note, 'Private reflection'),
            option('appearance', Icons.text_fields, 'Reading appearance'),
            option('focus', Icons.fullscreen, 'Focus mode'),
            option('share', Icons.ios_share, 'Share lesson'),
            if (_entries.values.any((n) => n.response.trim().isNotEmpty))
              option(
                'responses',
                Icons.forward_to_inbox_outlined,
                'Share my reflections',
              ),
            if (l.track == Track.discovery)
              option('archive', Icons.history, 'Discovery archive'),
          ],
        ),
      );
    });
    if (!mounted) return;
    switch (action) {
      case 'notes':
        _restore((_anchors.length - 1, 0.0));
      case 'appearance':
        await _display();
      case 'focus':
        setState(() => _focus = true);
      case 'share':
        _share();
      case 'archive':
        await context.pushNamed<void>('discoveryArchive');
      case 'responses':
        await Share.share(
          [
            l.title,
            ..._entries.values
                .where((n) => n.response.trim().isNotEmpty)
                .map((n) => '${n.prompt}\n${n.response}'),
          ].join('\n\n'),
        );
    }
  }

  Future<void> _note(String prompt, String title) async {
    final existing = _entries[prompt];
    final text = await showDialog<String>(
      context: context,
      builder: (c) =>
          _Reflection(title: title, initial: existing?.response ?? ''),
    );
    if (!mounted || text == null || text == (existing?.response ?? '')) return;
    final db = ref.read(appDatabaseProvider);
    if (db.activeProfileId != _profileId) return;
    final now = DateTime.now();
    final entry = JournalEntry(
      id:
          existing?.id ??
          (prompt == _reflection ? widget.lesson.id : const Uuid().v4()),
      userId: _profileId,
      relatedLessonId: widget.lesson.id,
      sourceTrack: widget.lesson.track,
      prompt: prompt,
      response: text,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    if (text.isEmpty) {
      await db.deleteJournalEntry(entry.id);
    } else {
      await db.upsertJournalEntry(entry);
    }
    if (mounted) {
      setState(() {
        if (text.isEmpty) {
          _entries.remove(prompt);
        } else {
          _entries[prompt] = entry;
        }
      });
    }
  }

  Widget _response(String prompt, String title) {
    final entry = _entries[prompt];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (entry != null)
          ScriptureText(
            entry.response,
            style: _style.copyWith(fontStyle: FontStyle.italic),
          ),
        TextButton.icon(
          onPressed: () => _note(prompt, title),
          icon: const Icon(Icons.edit_note),
          label: Text(entry != null ? 'Edit note' : 'Add private note'),
        ),
      ],
    );
  }

  Widget _part(LessonPart s) {
    final key = ['key verse', 'memory verse'].contains(s.title.toLowerCase());
    final colors = Theme.of(context).colorScheme;
    return Container(
      decoration: key
          ? BoxDecoration(
              color: colors.primaryContainer.withValues(alpha: .4),
              border: Border(left: BorderSide(width: 3, color: colors.primary)),
            )
          : null,
      padding: key ? const EdgeInsets.all(16) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: ScriptureText(
              key ? s.title.toUpperCase() : s.title,
              style: key
                  ? TextStyle(
                      fontSize: 13,
                      letterSpacing: 1.1,
                      color: colors.primary,
                      fontWeight: FontWeight.bold,
                    )
                  : _style.copyWith(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                      height: 1.28,
                    ),
            ),
          ),
          if ((s.image ?? '').isNotEmpty)
            Image.asset(
              s.image!,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          for (final p in s.text.split(RegExp(r'\n\n+')))
            if (p.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: ScriptureText(
                  p,
                  style: _style.copyWith(
                    fontStyle: key ? FontStyle.italic : FontStyle.normal,
                  ),
                ),
              ),
          if (s.matching != null) ActivityMatching(data: s.matching!),
          for (final (i, q) in s.questions.indexed) ...[
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 32,
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        color: colors.primary,
                        fontWeight: FontWeight.bold,
                        height: 1.9,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ScriptureText(q.text, style: _style),
                        _response(q.prompt, 'Question ${i + 1}'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (i < s.questions.length - 1) const Divider(),
          ],
        ],
      ),
    );
  }

  Widget _audio() => _recordingReady
      ? StreamBuilder<bool>(
          stream: _player.playingStream,
          initialData: false,
          builder: (c, s) => IconButton(
            tooltip: s.data ?? false
                ? 'Pause recording'
                : 'Listen to recorded narration',
            icon: Icon(s.data ?? false ? Icons.pause : Icons.headphones),
            onPressed: () async {
              if (_player.playing) {
                await _player.pause();
                return;
              }
              if (_player.processingState == ProcessingState.completed) {
                await _player.seek(Duration.zero);
              }
              try {
                await _player.play();
              } catch (_) {
                if (mounted) setState(() => _recordingReady = false);
              }
            },
          ),
        )
      : TtsPlayButton(
          text: lessonNarration(widget.lesson),
          compact: true,
          onCompleted: () {
            _session.narrationFinished = true;
            unawaited(_save());
          },
        );

  @override
  Widget build(BuildContext context) {
    final l = widget.lesson;
    final colors = Theme.of(context).colorScheme;
    final screen = MediaQuery.of(context);
    final narrow = screen.size.width < 390 || screen.textScaler.scale(16) > 21;
    final pos = widget.series.indexWhere((item) => item.id == l.id);
    final number = lessonNumber(l);
    final showGuide =
        ref.watch(userProfileProvider).valueOrNull?.showTeacherGuides ?? false;
    Widget turn(int step) {
      final i = pos + step;
      final target = pos >= 0 && i >= 0 && i < widget.series.length
          ? widget.series[i]
          : null;
      final icon = Icon(step < 0 ? Icons.chevron_left : Icons.chevron_right);
      final name = l.track == Track.daybreak
          ? (step < 0 ? 'Previous reading' : 'Next reading')
          : step < 0
          ? 'Previous lesson'
          : 'Next lesson';
      final action = target == null ? null : () => _open(target);
      if (narrow || _focus) {
        return IconButton(tooltip: name, onPressed: action, icon: icon);
      }
      return Expanded(
        child: Tooltip(
          message: target?.title ?? name,
          child: TextButton.icon(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: const Size(48, 48),
            ),
            onPressed: action,
            icon: icon,
            iconAlignment: step < 0 ? IconAlignment.start : IconAlignment.end,
            label: Text(
              target == null ? name : 'Lesson ${lessonNumber(target)}',
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: ScriptureContext(
          reading: l.bibleReferences.firstOrNull,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Column(
                children: [
                  if (!_focus)
                    Row(
                      children: [
                        BackButton(
                          onPressed: () {
                            _remember();
                            if (Navigator.canPop(context)) {
                              Navigator.pop(context);
                            } else {
                              context.go('/home/today');
                            }
                          },
                        ),
                        Expanded(
                          child: TextButton(
                            onPressed: _browse,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              alignment: Alignment.centerLeft,
                              minimumSize: const Size(48, 50),
                            ),
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    '${l.track.label} · $number',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const Icon(Icons.expand_more, size: 18),
                              ],
                            ),
                          ),
                        ),
                        _audio(),
                        IconButton(
                          tooltip: 'Scripture',
                          onPressed: _scripture,
                          icon: const Icon(Icons.menu_book_outlined),
                        ),
                        if (!narrow)
                          IconButton(
                            tooltip: 'Reading appearance',
                            onPressed: _display,
                            icon: const Icon(Icons.text_fields),
                          ),
                        IconButton(
                          tooltip: 'Lesson tools',
                          onPressed: _options,
                          icon: const Icon(Icons.more_horiz),
                        ),
                      ],
                    ),
                  ValueListenableBuilder<double>(
                    valueListenable: _position,
                    builder: (c, value, _) => LinearProgressIndicator(
                      value: value,
                      minHeight: 2,
                      backgroundColor: colors.outlineVariant,
                    ),
                  ),
                  Expanded(
                    child: !_ready
                        ? const Center(child: CircularProgressIndicator())
                        : NotificationListener<ScrollEndNotification>(
                            key: _viewport,
                            onNotification: (e) {
                              if (e.depth == 0) _remember();
                              return false;
                            },
                            child: Scrollbar(
                              controller: _scroll,
                              child: SingleChildScrollView(
                                controller: _scroll,
                                padding: EdgeInsets.symmetric(
                                  horizontal: screen.size.width >= 600
                                      ? 40
                                      : screen.size.width < 360
                                      ? 16
                                      : 21,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Padding(
                                      key: _anchors.first,
                                      padding: const EdgeInsets.only(top: 28),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Text(
                                            '${l.track.label.toUpperCase()}   /   LESSON $number',
                                            style: TextStyle(
                                              color: colors.primary,
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              letterSpacing: 1.35,
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                          Semantics(
                                            header: true,
                                            child: ScriptureText(
                                              l.title,
                                              style: _style.copyWith(
                                                fontSize: 33,
                                                fontWeight: FontWeight.w600,
                                                height: 1.18,
                                              ),
                                            ),
                                          ),
                                          if (l.bibleReferences.isEmpty &&
                                              l.payload['references'] is List)
                                            ScriptureText(
                                              (l.payload['references'] as List)
                                                  .join(' · '),
                                              style: _style,
                                            ),
                                          if (l.bibleReferences.isNotEmpty &&
                                              l.title !=
                                                  l.bibleReferences
                                                      .map((r) => r.displayText)
                                                      .join('; ')) ...[
                                            const SizedBox(height: 16),
                                            Wrap(
                                              spacing: 12,
                                              runSpacing: 8,
                                              children: [
                                                for (final r
                                                    in l.bibleReferences)
                                                  LinkedVerse(
                                                    reference: r,
                                                    style: Theme.of(
                                                      context,
                                                    ).textTheme.titleMedium,
                                                  ),
                                              ],
                                            ),
                                          ],
                                          const SizedBox(height: 12),
                                          Text(
                                            _saved
                                                ? '✓ Studied'
                                                : '${(lessonNarration(l).split(RegExp(r'\s+')).length / 200).ceil()} min read',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.bodySmall,
                                          ),
                                          if (showGuide)
                                            LessonDocumentActions(
                                              lesson: l,
                                              padding: const EdgeInsets.only(
                                                top: 14,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    for (final (i, s) in _parts.indexed)
                                      Padding(
                                        key: _anchors[i + 1],
                                        padding: const EdgeInsets.only(top: 24),
                                        child: _part(s),
                                      ),
                                    Padding(
                                      key: _anchors.last,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 30,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Private reflection',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.titleLarge,
                                          ),
                                          _response(_reflection, _reflection),
                                          if (!showGuide)
                                            LessonDocumentActions(
                                              lesson: l,
                                              showAll: true,
                                              padding: const EdgeInsets.only(
                                                top: 12,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                  ),
                  const Divider(height: 1),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      turn(-1),
                      if (_focus)
                        IconButton(
                          tooltip: 'Exit focus mode',
                          onPressed: () => setState(() => _focus = false),
                          icon: const Icon(Icons.fullscreen_exit),
                        ),
                      Flexible(
                        child: TextButton.icon(
                          onPressed: _jump,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                          ),
                          icon: const Icon(Icons.list),
                          label: Text(
                            _focus ? number : 'Sections',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      turn(1),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LessonList extends StatefulWidget {
  const _LessonList({required this.series, required this.current});
  final List<Lesson> series;
  final Lesson current;
  @override
  State<_LessonList> createState() => _LessonListState();
}

class _LessonListState extends State<_LessonList> {
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final rows = widget.series
        .where(
          (l) => [
            lessonNumber(l),
            l.title,
            ...l.bibleReferences.map((r) => r.displayText),
          ].join(' ').toLowerCase().contains(_query),
        )
        .toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .77,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                labelText: 'Search ${widget.current.track.label}',
                hintText: 'Lesson number, title or Scripture',
              ),
              onChanged: (s) => setState(() => _query = s.trim().toLowerCase()),
            ),
          ),
          if (rows.isEmpty)
            const Expanded(
              child: Center(child: Text('No lessons match your search.')),
            )
          else
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (c, i) {
                  final l = rows[i];
                  return ListTile(
                    selected: l.id == widget.current.id,
                    leading: Text(lessonNumber(l)),
                    title: Text(l.title),
                    subtitle: l.bibleReferences.isEmpty
                        ? null
                        : Text(
                            l.bibleReferences
                                .map((r) => r.displayText)
                                .join('; '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                    trailing: l.id == widget.current.id
                        ? const Icon(Icons.menu_book)
                        : null,
                    onTap: () => Navigator.pop(c, l),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _Reflection extends StatefulWidget {
  const _Reflection({required this.title, required this.initial});
  final String title;
  final String initial;
  @override
  State<_Reflection> createState() => _ReflectionState();
}

class _ReflectionState extends State<_Reflection> {
  late final _text = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.title),
    content: SizedBox(
      width: 480,
      child: TextField(
        controller: _text,
        autofocus: true,
        minLines: 4,
        maxLines: 12,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Private note',
          alignLabelWithHint: true,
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
