import 'dart:async';

import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/providers/app_refresh_providers.dart';
import 'package:afc_studymate/data/providers/user_providers.dart';
import 'package:afc_studymate/data/services/app_update_service.dart';
import 'package:afc_studymate/data/services/auth_service.dart';
import 'package:afc_studymate/data/services/cloud_backup_service.dart';
import 'package:afc_studymate/data/services/feature_flags_service.dart';
import 'package:afc_studymate/data/services/notification_service.dart';
import 'package:afc_studymate/legal/app_legal.dart';
import 'package:afc_studymate/theme/app_theme.dart';
import 'package:afc_studymate/widgets/design_system_widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

final _packageInfoProvider = FutureProvider<PackageInfo>((ref) async {
  return PackageInfo.fromPlatform();
});

enum SettingsSection {
  reminders('Reminders'),
  appearance('Appearance'),
  backgrounds('Backgrounds'),
  backup('Backup & restore'),
  privacy('Privacy & licences'),
  about('About StudyMate');

  const SettingsSection(this.title);
  final String title;
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});
  static const routeName = 'settings';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final appearance = ref.watch(studyAppearanceProvider);
    final mode = ref.watch(appThemeModeProvider);
    final theme = Theme.of(context);
    Widget shelf(String heading, List<Widget> items) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
          child: Text(
            heading,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          elevation: 0,
          color: theme.colorScheme.surfaceContainerLow,
          child: Column(
            children: ListTile.divideTiles(
              context: context,
              tiles: items,
            ).toList(),
          ),
        ),
      ],
    );
    Widget row(IconData icon, String title, String summary, String path) =>
        ListTile(
          leading: Icon(icon, color: theme.colorScheme.primary),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(summary),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(path),
        );
    Widget detail(IconData icon, SettingsSection section, String summary) =>
        row(icon, section.title, summary, '/settings/${section.name}');

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              children: [
                shelf('Study', [
                  row(
                    Icons.auto_stories_outlined,
                    'Study series',
                    '${profile?.targetTrack.label ?? 'Sunday School'} · Main and followed series',
                    '/settings/series',
                  ),
                  row(
                    Icons.menu_book_outlined,
                    'Lesson reader',
                    'Bible translation, guides and audio',
                    '/settings/reader',
                  ),
                  detail(
                    Icons.notifications_outlined,
                    SettingsSection.reminders,
                    'Daybreak, Sunday School and Discovery',
                  ),
                  row(
                    Icons.download_outlined,
                    'Offline downloads',
                    'Manage whole units and media',
                    '/study-downloads',
                  ),
                ]),
                shelf('Display', [
                  detail(
                    Icons.text_fields,
                    SettingsSection.appearance,
                    '${switch (mode) {
                      AppThemeMode.system => 'Device theme',
                      AppThemeMode.light => 'Light',
                      AppThemeMode.dark => 'Dark',
                    }} · ${(appearance.textSize * 100).round()}% · Colour and font',
                  ),
                  detail(
                    Icons.wallpaper_outlined,
                    SettingsSection.backgrounds,
                    'Screen artwork and low resource mode',
                  ),
                ]),
                shelf('Personal', [
                  row(
                    Icons.person_outline,
                    'Profile & progress',
                    profile == null
                        ? 'Name, role and study history'
                        : '${profile.name} · ${profile.role == Role.teacher ? 'Teacher' : 'Learner'}',
                    '/home/profile',
                  ),
                  row(
                    Icons.switch_account_outlined,
                    'Device profiles & PIN',
                    'Add, switch or lock a profile',
                    '/profiles',
                  ),
                  row(
                    Icons.church_outlined,
                    'Churches & classes',
                    'Church account and class membership',
                    '/churches',
                  ),
                ]),
                shelf('App & data', [
                  detail(
                    Icons.cloud_outlined,
                    SettingsSection.backup,
                    'Google account and Drive backups',
                  ),
                  detail(
                    Icons.privacy_tip_outlined,
                    SettingsSection.privacy,
                    'Data use and third-party licences',
                  ),
                  detail(
                    Icons.info_outline,
                    SettingsSection.about,
                    'Version, updates and credits',
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SettingsDetail extends ConsumerStatefulWidget {
  const SettingsDetail({required this.section, super.key});
  final SettingsSection section;

  @override
  ConsumerState<SettingsDetail> createState() => _SettingsDetailState();
}

class _SettingsDetailState extends ConsumerState<SettingsDetail> {
  @override
  Widget build(BuildContext context) {
    final section = widget.section;
    final content = switch (section) {
      SettingsSection.reminders => const _Reminders(),
      SettingsSection.appearance => _appearance(),
      SettingsSection.backgrounds => _backgrounds(),
      SettingsSection.backup => _backup(),
      SettingsSection.privacy => _privacy(),
      SettingsSection.about => _about(),
    };
    return Scaffold(
      appBar: AppBar(title: Text(section.title)),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [content],
            ),
          ),
        ),
      ),
    );
  }

  Widget _appearance() {
    final style = ref.watch(studyAppearanceProvider);
    final theme = Theme.of(context);
    final scale = (style.textSize * 100).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card.filled(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              'Thy word is a lamp unto my feet, and a light unto my path.',
              style: theme.textTheme.titleLarge?.copyWith(
                height: 1.45,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text('Text size · $scale%', style: theme.textTheme.titleMedium),
        Slider(
          value: style.textSize,
          min: 1,
          max: 2,
          divisions: 10,
          label: '$scale%',
          semanticFormatterCallback: (v) => '${(v * 100).round()}%',
          onChanged: (v) =>
              ref.read(studyAppearanceProvider.notifier).update(textSize: v),
        ),
        _choice(
          'Theme',
          ref.watch(appThemeModeProvider),
          AppThemeMode.values,
          (mode) => switch (mode) {
            AppThemeMode.system => 'Follow device',
            AppThemeMode.light => 'Light',
            AppThemeMode.dark => 'Dark',
          },
          ref.read(themeModeProvider.notifier).setAppThemeMode,
        ),
        _choice(
          'Colour theme',
          style.colour,
          const ['forest', 'plum', 'ocean'],
          (value) => value[0].toUpperCase() + value.substring(1),
          (value) =>
              ref.read(studyAppearanceProvider.notifier).update(colour: value),
        ),
        _choice(
          'App font',
          ref.watch(appFontPackProvider),
          AppFontPack.values,
          appFontPackLabel,
          ref.read(appFontPackProvider.notifier).setFontPack,
        ),
        const SizedBox(height: 12),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Style presets'),
          subtitle: const Text(
            'Apply a theme, font, backgrounds and performance settings together.',
          ),
          children: [
            for (final preset in AppAppearancePreset.values)
              ListTile(
                title: Text(appAppearancePresetLabel(preset)),
                subtitle: Text(appAppearancePresetDescription(preset)),
                onTap: () => _applyAppearancePreset(preset),
              ),
          ],
        ),
      ],
    );
  }

  Widget _choice<T>(
    String title,
    T value,
    List<T> choices,
    String Function(T) label,
    ValueChanged<T> change,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: DropdownButtonFormField<T>(
      key: ValueKey((title, value)),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: title,
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final v in choices)
          DropdownMenuItem(
            value: v,
            child: Text(label(v), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v != null) change(v);
      },
    ),
  );

  Widget _backgrounds() {
    final global = ref.watch(appBackgroundModeProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildBackgroundSwatch(
          config: resolveAppBackgroundConfig(
            fallbackAsset: 'assets/images/bg_journal.png',
            globalMode: global,
            screenMode: AppBackgroundMode.followGlobal,
          ),
          height: 124,
          borderRadius: BorderRadius.circular(16),
        ),
        const SizedBox(height: 12),
        _choice(
          'Default background',
          global,
          AppBackgroundMode.values
              .where((v) => v != AppBackgroundMode.followGlobal)
              .toList(),
          appBackgroundModeLabel,
          ref.read(appBackgroundModeProvider.notifier).setBackgroundMode,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Low resource mode'),
          subtitle: const Text(
            'Reduce visual effects and heavy backgrounds across this device.',
          ),
          value: ref.watch(lowResourceModeProvider),
          onChanged: ref.read(lowResourceModeProvider.notifier).setValue,
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Individual screens'),
          subtitle: const Text('Choose which screens use their own artwork.'),
          children: [
            for (final screen in customizableBackgroundSlots)
              if (screen != AppBackgroundSlot.today &&
                  screen != AppBackgroundSlot.settings)
                _choice(
                  appBackgroundSlotLabel(screen),
                  ref.watch(screenBackgroundModeProvider(screen)),
                  AppBackgroundMode.values,
                  (mode) =>
                      appBackgroundModeLabel(mode, forScreenOverride: true),
                  ref
                      .read(screenBackgroundModeProvider(screen).notifier)
                      .setBackgroundMode,
                ),
          ],
        ),
      ],
    );
  }

  Widget _backup() {
    if (!ref.watch(cloudFeaturesAvailableProvider)) {
      return const ListTile(
        leading: Icon(Icons.cloud_off_outlined),
        title: Text('Google Drive backup unavailable'),
        subtitle: Text('This build stores your study data on the device.'),
      );
    }
    final user = ref.watch(authUserProvider);
    final account = user.valueOrNull;
    final enabled = ref.watch(cloudBackupEnabledProvider);
    return Column(
      children: [
        if (user.isLoading)
          const LinearProgressIndicator()
        else if (account == null)
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: const Text('Sign in with Google'),
            subtitle: const Text('Keep backups in your own Drive.'),
            onTap: _signInToGoogleDrive,
          )
        else ...[
          ListTile(
            title: Text(account.email),
            subtitle: const Text('Tap to sign out of Google Drive'),
            onTap: _signOut,
          ),
          SwitchListTile(
            title: const Text('Google Drive backup'),
            subtitle: const Text(
              'Include your profile, preferences, journal and progress.',
            ),
            value: enabled,
            onChanged: ref.read(cloudBackupEnabledProvider.notifier).setValue,
          ),
          if (enabled) ...[
            ListTile(
              leading: const Icon(Icons.cloud_upload_outlined),
              title: const Text('Back up now'),
              onTap: _backupNow,
            ),
            ListTile(
              leading: const Icon(Icons.cloud_download_outlined),
              title: const Text('Restore from Google Drive'),
              onTap: _restoreFromCloud,
            ),
          ],
        ],
      ],
    );
  }

  Widget _privacy() => Column(
    children: [
      ListTile(
        title: const Text('Privacy & data'),
        subtitle: const Text('How StudyMate handles your data'),
        onTap: () => _openMarkdownSheet(
          title: 'Privacy & data',
          markdown: appPrivacyMarkdown,
        ),
      ),
      ListTile(
        title: const Text('Privacy policy'),
        trailing: const Icon(Icons.open_in_new),
        onTap: () => _openExternalUri(
          appPrivacyPolicyUrl,
          failureMessage: 'Could not open the privacy policy.',
        ),
      ),
      ListTile(
        title: const Text('Third-party licences'),
        onTap: () => showLicensePage(
          context: context,
          applicationName: 'AFM SEAR StudyMate',
        ),
      ),
    ],
  );

  Widget _about() => Column(
    children: [
      ListTile(
        title: const Text('AFM SEAR StudyMate'),
        subtitle: Text(
          ref
              .watch(_packageInfoProvider)
              .when(
                data: (info) => 'Version ${info.version} (${info.buildNumber})',
                loading: () => 'Loading version…',
                error: (_, _) => 'Version unavailable',
              ),
        ),
        onTap: _openAboutSheet,
      ),
      ListTile(title: const Text('Check for updates'), onTap: _checkForUpdates),
      ListTile(
        title: const Text('Supported platforms'),
        onTap: () => _openMarkdownSheet(
          title: 'Supported platforms',
          markdown: appReleaseScopeMarkdown,
        ),
      ),
      ListTile(
        title: const Text('Acknowledgements'),
        onTap: () => _openMarkdownSheet(
          title: 'Acknowledgements',
          markdown: appAcknowledgementsMarkdown,
        ),
      ),
      ListTile(
        title: const Text('Share StudyMate'),
        leading: const Icon(Icons.share_outlined),
        onTap: () => Share.share(
          'AFM SEAR StudyMate\nStudy Sunday School, Daybreak and Discovery together.\nhttps://www.apostolicfaithsear.org',
        ),
      ),
    ],
  );

  Future<void> _backupNow() async {
    try {
      await ref.read(cloudBackupServiceProvider).backupNow();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Google Drive backup completed.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Google Drive backup failed: $error')),
        );
      }
    }
  }

  Future<void> _restoreFromCloud() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Restore backup?'),
        content: const Text(
          'Restoring replaces the local study data with the latest Google Drive backup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      await ref.read(cloudBackupServiceProvider).restoreLatest();
      if (!mounted) return;
      triggerAppDataRefresh(ref);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Google Drive restore completed. Updated screens are refreshing now.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Google Drive restore failed: $error')),
        );
      }
    }
  }

  Future<void> _openAboutSheet() async {
    final info = await PackageInfo.fromPlatform();
    final updateStatus = await ref.read(appUpdateServiceProvider).fetchStatus();
    final cloudFeaturesAvailable = ref.read(cloudFeaturesAvailableProvider);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        final mediaQuery = MediaQuery.of(context);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: mediaQuery.size.height * 0.92,
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                20 + mediaQuery.viewPadding.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Semantics(
                      label: 'AFM SEAR church logo',
                      image: true,
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(
                            color: const Color(
                              0xFFD4A017,
                            ).withValues(alpha: 0.55),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.24),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.asset(
                            'assets/images/church_logo.png',
                            width: 132,
                            height: 132,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'AFM SEAR StudyMate',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Version ${info.version} (${info.buildNumber})',
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    updateStatus.statusSummary,
                    style: TextStyle(
                      color:
                          updateStatus.updateAvailable ||
                              updateStatus.requiresUpdate
                          ? const Color(0xFFF6D566)
                          : Colors.white70,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Latest published build: ${updateStatus.latestVersionLabel}',
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Proprietary © Apostolic Faith Church. All rights reserved.',
                    style: TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    cloudFeaturesAvailable
                        ? 'Android and iPhone build with optional Google Drive backup'
                        : 'Android and iPhone local-first build',
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Created and developed by Strivemore R. Tapera of S-Tech Solutions for the AFM SEAR Media Team and Sunday School Team.',
                    style: TextStyle(color: Colors.white70, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    updateStatus.statusDetails,
                    style: const TextStyle(color: Colors.white70, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Official church contact:\nApostolic Faith Mission Southern and Eastern Africa\nStand 10466, Lusaka, Highfields\nHarare, Zimbabwe\n+263 242 885 654\nwww.apostolicfaithsear.org',
                    style: TextStyle(color: Colors.white70, height: 1.45),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _checkForUpdates,
                    icon: const Icon(Icons.system_update_alt_rounded),
                    label: const Text('Check for Updates'),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () async {
                      final uri = Uri.parse(
                        'https://www.apostolicfaithsear.org',
                      );
                      final launched = await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      );
                      if (!launched && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Could not open the AFM SEAR website.',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Visit AFM SEAR Website'),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => _openMarkdownSheet(
                      title: 'Acknowledgements',
                      markdown: appAcknowledgementsMarkdown,
                    ),
                    icon: const Icon(Icons.groups_rounded),
                    label: const Text('View Acknowledgements'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _checkForUpdates() async {
    final status = await ref.read(appUpdateServiceProvider).fetchStatus();
    if (!mounted) {
      return;
    }

    final uri = status.updateUriForPlatform(defaultTargetPlatform);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        title: const Text(
          'StudyMate Updates',
          style: TextStyle(color: Colors.white),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Installed: ${status.currentVersionLabel}',
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 8),
            Text(
              'Latest: ${status.latestVersionLabel}',
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 12),
            Text(
              status.statusSummary,
              style: TextStyle(
                color: status.updateAvailable || status.requiresUpdate
                    ? const Color(0xFFF6D566)
                    : Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              status.statusDetails,
              style: const TextStyle(color: Colors.white70, height: 1.4),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
          if (uri != null)
            FilledButton(
              onPressed: () async {
                Navigator.of(context).pop();
                final launched = await launchUrl(
                  uri,
                  mode: LaunchMode.externalApplication,
                );
                if (!launched && mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Could not open the update page.'),
                    ),
                  );
                }
              },
              child: Text(
                status.updateAvailable || status.requiresUpdate
                    ? 'Open Update Page'
                    : 'View Release Page',
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openMarkdownSheet({
    required String title,
    required String markdown,
  }) async {
    if (!mounted) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: Markdown(
                  data: markdown,
                  shrinkWrap: true,
                  onTapLink: (text, href, title) {
                    if (href == null || href.isEmpty) {
                      return;
                    }
                    unawaited(
                      _openExternalUri(
                        href.startsWith('http') ? href : 'https://$href',
                        failureMessage: 'Could not open the requested link.',
                      ),
                    );
                  },
                  styleSheet: MarkdownStyleSheet(
                    p: const TextStyle(color: Colors.white70, height: 1.5),
                    h1: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                    h2: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                    listBullet: const TextStyle(color: Colors.white70),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openExternalUri(
    String url, {
    required String failureMessage,
  }) async {
    final uri = Uri.parse(url);
    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (launched) {
      return;
    }
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(failureMessage)));
  }

  Future<void> _signOut() async {
    try {
      await ref.read(authServiceProvider).signOut();
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Signed out. Cloud features are paused.')),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not sign out: $error')));
    }
  }

  Future<void> _signInToGoogleDrive() async {
    try {
      final account = await ref.read(cloudBackupServiceProvider).signIn();
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            account == null
                ? 'Google sign-in was cancelled.'
                : 'Signed in as ${account.email}. Google Drive backup is ready.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not sign in to Google Drive: $error')),
      );
    }
  }

  Future<void> _applyAppearancePreset(AppAppearancePreset preset) async {
    final config = appAppearancePresetConfig(preset);
    await ref
        .read(themeModeProvider.notifier)
        .setAppThemeMode(config.themeMode);
    await ref.read(appFontPackProvider.notifier).setFontPack(config.fontPack);
    await ref
        .read(appBackgroundModeProvider.notifier)
        .setBackgroundMode(config.globalBackgroundMode);
    await ref
        .read(lowResourceModeProvider.notifier)
        .setValue(config.lowResourceMode);
    for (final slot in customizableBackgroundSlots) {
      await ref
          .read(screenBackgroundModeProvider(slot).notifier)
          .setBackgroundMode(
            config.screenOverrides[slot] ?? AppBackgroundMode.followGlobal,
          );
    }
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${appAppearancePresetLabel(preset)} style pack applied.',
        ),
      ),
    );
  }

  Widget _buildBackgroundSwatch({
    required AppBackgroundConfig config,
    required double height,
    required BorderRadius borderRadius,
  }) {
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: config.baseColors,
                stops: config.baseStops,
              ),
            ),
          ),
          if (config.assetPath != null)
            ClipRRect(
              borderRadius: borderRadius,
              child: Image.asset(
                config.assetPath!,
                fit: BoxFit.cover,
              ),
            ),
          ClipRRect(
            borderRadius: borderRadius,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: config.overlayColors,
                  stops: config.overlayStops ?? const [0.0, 0.4, 1.0],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _Reminder {
  daybreak('Daybreak', 'Daily', 'reminder', 6),
  sunday('Sunday School', 'Sunday', 'sunday_reminder', 8),
  discovery('Discovery', 'Wednesday', 'discovery_reminder', 18);

  const _Reminder(this.title, this.day, this.key, this.hour);
  final String title;
  final String day;
  final String key;
  final int hour;
}

class _Reminders extends ConsumerStatefulWidget {
  const _Reminders();
  @override
  ConsumerState<_Reminders> createState() => _RemindersState();
}

class _RemindersState extends ConsumerState<_Reminders> {
  late final Future<SharedPreferences> _prefs = SharedPreferences.getInstance();
  bool _saving = false;

  Future<void> _update(
    _Reminder item,
    String key,
    bool enabled,
    TimeOfDay time,
  ) async {
    if (_saving) return;
    setState(() => _saving = true);
    final svc = ref.read(notificationServiceProvider);
    try {
      final prefs = await _prefs;
      if (enabled &&
          prefs.getBool('${key}_enabled') != true &&
          !await svc.requestPermission()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Allow notifications in your device settings to use reminders.',
              ),
            ),
          );
        }
        return;
      }
      if (!mounted) return;
      if (enabled) {
        final schedule = switch (item) {
          _Reminder.daybreak => svc.scheduleDaily,
          _Reminder.sunday => svc.scheduleWeeklySundayReminder,
          _Reminder.discovery => svc.scheduleWeeklyDiscoveryReminder,
        };
        await schedule(hour: time.hour, minute: time.minute);
      } else {
        await switch (item) {
          _Reminder.daybreak => svc.cancelDaily(),
          _Reminder.sunday => svc.cancelWeeklySundayReminder(),
          _Reminder.discovery => svc.cancelWeeklyDiscoveryReminder(),
        };
      }
      await prefs.setInt('${key}_hour', time.hour);
      await prefs.setInt('${key}_minute', time.minute);
      await prefs.setBool('${key}_enabled', enabled);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save this reminder. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider).valueOrNull;
    if (profile == null) return const LinearProgressIndicator();
    return FutureBuilder<SharedPreferences>(
      future: _prefs,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text('Could not load reminder settings.');
        }
        final prefs = snapshot.data;
        if (prefs == null) return const LinearProgressIndicator();
        final prefix = profile.userId == userProfileUserId
            ? ''
            : 'profile:${profile.userId}:';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Reminders use your local time and the published SEAR calendar. Notifications show your profile name and lesson title.',
            ),
            const SizedBox(height: 16),
            for (final item in _Reminder.values)
              if (item == _Reminder.sunday ||
                  profile.effectiveFollowedTracks.contains(
                    item == _Reminder.daybreak
                        ? Track.daybreak
                        : Track.discovery,
                  ))
                _reminder(prefs, item, '$prefix${item.key}'),
            TextButton(
              onPressed: () => context.push('/settings/series'),
              child: const Text('Manage followed series'),
            ),
          ],
        );
      },
    );
  }

  Widget _reminder(SharedPreferences prefs, _Reminder item, String key) {
    final enabled = prefs.getBool('${key}_enabled') ?? false;
    final time = TimeOfDay(
      hour: prefs.getInt('${key}_hour') ?? item.hour,
      minute: prefs.getInt('${key}_minute') ?? 0,
    );
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            title: Text(item.title),
            subtitle: Text(item.day),
            value: enabled,
            onChanged: _saving ? null : (v) => _update(item, key, v, time),
          ),
          if (enabled)
            ListTile(
              leading: const Icon(Icons.access_time),
              title: Text(time.format(context)),
              trailing: const Icon(Icons.edit_outlined),
              onTap: _saving
                  ? null
                  : () async {
                      final value = await showTimePicker(
                        context: context,
                        initialTime: time,
                      );
                      if (value != null && mounted) {
                        await _update(item, key, true, value);
                      }
                    },
            ),
        ],
      ),
    );
  }
}
