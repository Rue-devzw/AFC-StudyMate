import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/lesson.dart';
import 'package:afc_studymate/data/models/progress.dart';
import 'package:afc_studymate/data/models/user_profile.dart';
import 'package:afc_studymate/data/providers/progress_providers.dart';
import 'package:afc_studymate/data/providers/user_providers.dart';
import 'package:afc_studymate/data/services/notification_service.dart';
import 'package:afc_studymate/data/services/progress_service.dart';
import 'package:afc_studymate/features/sunday_school/study_library_screen.dart';
import 'package:afc_studymate/widgets/design_system_widgets.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

Future<void> _saveProfile(WidgetRef ref, UserProfile profile) async {
  await ref.read(appDatabaseProvider).upsertProfile(profile);
  if (ref.context.mounted) triggerUserProfileRefresh(ref);
}

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});
  static const String routeName = 'profile';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(userProgressProvider(userProfileUserId));
    return PremiumScaffold(
      backgroundAsset: 'assets/images/bg_journal.png',
      backgroundSlot: PremiumBackgroundSlots.profile,
      appBar: AppBar(
        title: const Text('Profile & progress'),
        foregroundColor: Colors.white,
        backgroundColor: Colors.transparent,
      ),
      body: ref
          .watch(userProfileProvider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text(e.toString())),
            data: (profile) => ListView(
              padding: EdgeInsets.symmetric(
                horizontal: responsiveHorizontalPadding(context),
                vertical: 24,
              ),
              children: [
                _ProfileHeader(profile: profile),
                const SizedBox(height: 16),
                Center(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit name and role'),
                    onPressed: () async {
                      final edited = await showDialog<UserProfile>(
                        context: context,
                        builder: (_) => _EditProfile(profile),
                      );
                      if (edited == null || !context.mounted) return;
                      final db = ref.read(appDatabaseProvider);
                      final useDefault =
                          edited.role == Role.teacher &&
                          profile.role != Role.teacher &&
                          await db.getSetting(
                                'guide-preference:${profile.userId}',
                              ) !=
                              'chosen';
                      if (!context.mounted) return;
                      await _saveProfile(
                        ref,
                        useDefault
                            ? edited.copyWith(showTeacherGuides: true)
                            : edited,
                      );
                    },
                  ),
                ),
                const SizedBox(height: 28),
                progress.when(
                  data: (rows) => _ProgressSection(progress: rows),
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Text('Could not load progress. $e'),
                ),
              ],
            ),
          ),
    );
  }
}

class _EditProfile extends StatefulWidget {
  const _EditProfile(this.profile);
  final UserProfile profile;
  @override
  State<_EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends State<_EditProfile> {
  late String name = widget.profile.name;
  late Role role = widget.profile.role;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit profile'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextFormField(
          initialValue: name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Profile name'),
          onChanged: (value) => setState(() => name = value.trim()),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<Role>(
          initialValue: role,
          decoration: const InputDecoration(labelText: 'Study role'),
          items: [
            for (final value in Role.selectableValues)
              DropdownMenuItem(
                value: value,
                child: Text(value == Role.teacher ? 'Teacher' : 'Learner'),
              ),
          ],
          onChanged: (value) => role = value ?? role,
        ),
        const SizedBox(height: 12),
        const Text(
          'Church administrators assign access to class summaries separately.',
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: name.isEmpty
            ? null
            : () => Navigator.pop(
                context,
                widget.profile.copyWith(name: name, role: role),
              ),
        child: const Text('Save'),
      ),
    ],
  );
}

class SeriesSettings extends ConsumerWidget {
  const SeriesSettings({this.reader = false, super.key});
  final bool reader;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: Text(reader ? 'Lesson reader' : 'Study series')),
    body: ref
        .watch(userProfileProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text(e.toString())),
          data: (profile) => ListView(
            padding: EdgeInsets.symmetric(
              horizontal: responsiveHorizontalPadding(context),
              vertical: 20,
            ),
            children: [
              if (!reader) ...[
                DropdownButtonFormField<Track>(
                  initialValue: profile.targetTrack,
                  decoration: const InputDecoration(
                    labelText: 'Main Sunday School series',
                  ),
                  isExpanded: true,
                  items: [
                    for (final track in Track.values)
                      if (track != Track.daybreak && track != Track.discovery)
                        DropdownMenuItem(
                          value: track,
                          child: Text(track.label),
                        ),
                  ],
                  onChanged: (track) {
                    if (track != null && track != profile.targetTrack) {
                      _updateSeries(
                        ref,
                        profile
                            .setFollowing(track, true)
                            .copyWith(targetTrack: track),
                      );
                    }
                  },
                ),
                const SizedBox(height: 24),
                Text(
                  'Followed series',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                const Text(
                  'Your main series appears first on Today. Catch-up only includes readings from the time you follow each series.',
                ),
                const SizedBox(height: 12),
                Card(
                  child: Column(
                    children: [
                      for (final track in Track.values)
                        CheckboxListTile(
                          title: Text(track.label),
                          subtitle: track == profile.targetTrack
                              ? const Text('Main series')
                              : null,
                          value: profile.effectiveFollowedTracks.contains(
                            track,
                          ),
                          onChanged: track == profile.targetTrack
                              ? null
                              : (value) => _updateSeries(
                                  ref,
                                  profile.setFollowing(track, value ?? false),
                                ),
                        ),
                    ],
                  ),
                ),
              ] else
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Show teacher guides'),
                        subtitle: const Text(
                          'Anyone can open guides when available.',
                        ),
                        value: profile.showTeacherGuides,
                        onChanged: (value) async {
                          await ref
                              .read(appDatabaseProvider)
                              .upsertSetting(
                                'guide-preference:${profile.userId}',
                                'chosen',
                              );
                          if (context.mounted) {
                            await _saveProfile(
                              ref,
                              profile.copyWith(showTeacherGuides: value),
                            );
                          }
                        },
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('Use device narration'),
                        subtitle: const Text(
                          'When off, play a regional recording if available. Otherwise use text-to-speech.',
                        ),
                        value:
                            ref
                                .watch(
                                  preferDeviceAudioProvider(profile.userId),
                                )
                                .valueOrNull ??
                            false,
                        onChanged: (value) =>
                            setDeviceAudio(ref, profile.userId, value),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: DropdownButtonFormField<Translation>(
                          initialValue: profile.translation,
                          decoration: const InputDecoration(
                            labelText: 'Bible for lesson links',
                          ),
                          isExpanded: true,
                          items: const [
                            DropdownMenuItem(
                              value: Translation.kjv,
                              child: Text('King James Version'),
                            ),
                            DropdownMenuItem(
                              value: Translation.shona,
                              child: Text('Shona'),
                            ),
                          ],
                          onChanged: (value) => _saveProfile(
                            ref,
                            profile.copyWith(translation: value),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
  );

  Future<void> _updateSeries(WidgetRef ref, UserProfile profile) async {
    final notifications = ref.read(notificationServiceProvider);
    await _saveProfile(ref, profile);
    if (!ref.context.mounted) return;
    try {
      await notifications.rearmReminders();
    } catch (_) {
      if (!ref.context.mounted) return;
      ScaffoldMessenger.of(ref.context).showSnackBar(
        const SnackBar(
          content: Text('Saved your series. Check your reminder permissions.'),
        ),
      );
    }
  }
}

class _ProgressSection extends ConsumerWidget {
  const _ProgressSection({required this.progress});
  final List<Progress> progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lessons = {
      if (progress.isNotEmpty)
        for (final lesson
            in ref.watch(studyLibraryProvider).valueOrNull ?? const <Lesson>[])
          lesson.id: lesson,
    };
    final svc = ref.read(progressServiceProvider);
    final streak = svc.getStreak(progress);
    final bestStreak = svc.getBestStreak(progress);
    final recent = svc.getRecentActivity(progress);

    final counts = <String, int>{};
    for (final p in progress) {
      final key =
          (lessons[p.lessonId]?.track ??
                  ProgressService.trackFromId(p.lessonId))
              ?.label ??
          'Other';
      counts[key] = (counts[key] ?? 0) + 1;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Stat row ──────────────────────────────────────────────────────
        Row(
          children: [
            Expanded(
              child: _StatCard(
                icon: Icons.local_fire_department_rounded,
                label: 'Current Streak',
                value: '$streak Days',
                color: Colors.orange,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _StatCard(
                icon: Icons.emoji_events_rounded,
                label: 'Best Streak',
                value: '$bestStreak Days',
                color: const Color(0xFFD4A017),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _StatCard(
                icon: Icons.check_circle_rounded,
                label: 'Completed',
                value: '${progress.length}',
                color: Colors.greenAccent,
              ),
            ),
          ],
        ),

        // ── Per-track breakdown ───────────────────────────────────────────
        if (counts.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(
            'BY CATEGORY',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Colors.white60,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          PremiumGlassCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: counts.entries
                  .map(
                    (e) => _TrackProgressRow(
                      label: e.key,
                      count: e.value,
                      total: progress.length,
                    ),
                  )
                  .toList(),
            ),
          ),
        ],

        // ── Recent activity ───────────────────────────────────────────────
        if (recent.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(
            'RECENT ACTIVITY',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Colors.white60,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          PremiumGlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: recent
                  .map(
                    (p) =>
                        _ActivityRow(progress: p, lesson: lessons[p.lessonId]),
                  )
                  .toList(),
            ),
          ),
        ],

        if (progress.isEmpty) ...[
          const SizedBox(height: 16),
          PremiumGlassCard(
            child: Column(
              children: [
                const Icon(
                  Icons.menu_book_rounded,
                  color: Colors.white38,
                  size: 40,
                ),
                const SizedBox(height: 12),
                Text(
                  'No lessons completed yet.\nStart studying to track your progress!',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.white60,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _TrackProgressRow extends StatelessWidget {
  const _TrackProgressRow({
    required this.label,
    required this.count,
    required this.total,
  });
  final String label;
  final int count;
  final int total;

  @override
  Widget build(BuildContext context) {
    final fraction = total > 0 ? count / total : 0.0;
    final pct = '${(fraction * 100).round()}%';
    final color = _colorForLabel(label);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '$count ($pct)',
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 6,
              backgroundColor: Colors.white10,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }

  Color _colorForLabel(String label) {
    switch (label) {
      case 'Daybreak':
        return const Color(0xFFFF6B35);
      case 'Discovery':
        return const Color(0xFF9B5DE5);
      case 'Beginners':
        return const Color(0xFFFF8BA7);
      case 'Primary Pals':
        return const Color(0xFFFFD166);
      case 'The Answer':
        return const Color(0xFF06D6A0);
      case 'Search':
        return const Color(0xFF118AB2);
      default:
        return Colors.blueGrey;
    }
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.progress, required this.lesson});
  final Progress progress;
  final Lesson? lesson;

  @override
  Widget build(BuildContext context) {
    final date = DateFormat('MMM d, yyyy').format(progress.completedAt);
    return ListTile(
      dense: true,
      leading: const Icon(
        Icons.check_circle_rounded,
        color: Colors.greenAccent,
        size: 20,
      ),
      title: Text(
        lesson?.title ?? progress.lessonId,
        style: const TextStyle(color: Colors.white, fontSize: 13),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: lesson == null ? null : () => openStudyLesson(context, lesson!),
      subtitle: Text(
        date,
        style: const TextStyle(color: Colors.white70, fontSize: 12),
      ),
    );
  }
}

// ─── Smaller widgets ──────────────────────────────────────────────────────────

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.profile});
  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        CircleAvatar(
          radius: 50,
          backgroundColor: Colors.white.withValues(alpha: 0.1),
          child: const Icon(
            Icons.person_rounded,
            size: 60,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          profile.name,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            '${profile.role.name.toUpperCase()} · ${profile.targetTrack.label}',
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
            ),
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return PremiumGlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white60, fontSize: 10),
          ),
        ],
      ),
    );
  }
}
