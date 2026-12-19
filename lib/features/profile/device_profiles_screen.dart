import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/models/enums.dart';
import 'package:afc_studymate/data/models/user_profile.dart';
import 'package:afc_studymate/data/providers/app_refresh_providers.dart';
import 'package:afc_studymate/data/services/profile_lock_service.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:uuid/uuid.dart';

class DeviceProfilesScreen extends ConsumerStatefulWidget {
  const DeviceProfilesScreen({super.key});
  @override
  ConsumerState<DeviceProfilesScreen> createState() => _DeviceProfilesState();
}

class _DeviceProfilesState extends ConsumerState<DeviceProfilesScreen> {
  final _name = TextEditingController();
  final _pin = TextEditingController();
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _switch(UserProfile p) async {
    final locks = ref.read(profileLockServiceProvider);
    var pin = '';
    if (await locks.isLocked(p.userId)) {
      if (!mounted) return;
      final controller = TextEditingController();
      final result = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Unlock ${p.name}'),
          content: TextField(
            controller: controller,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Profile PIN'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, controller.text),
              child: const Text('Unlock'),
            ),
          ],
        ),
      );
      controller.dispose();
      if (result == null) return;
      pin = result;
    }
    if (!await locks.unlock(p.userId, pin)) {
      if (mounted) setState(() => _error = 'Incorrect PIN');
      return;
    }
    await ref.read(appDatabaseProvider).switchProfile(p.userId);
    ref.read(profileUnlockedProvider.notifier).state = true;
    ref.read(appDataRefreshTickProvider.notifier).state++;
    if (mounted) context.go('/home/today');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Device profiles')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'Each profile has separate preferences and private study history.',
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        FutureBuilder<List<UserProfile>>(
          future: ref.read(appDatabaseProvider).getProfiles(),
          builder: (context, snapshot) => Column(
            children: (snapshot.data ?? [])
                .map(
                  (p) => ListTile(
                    title: Text(p.name),
                    subtitle: Text(p.targetTrack.name),
                    leading: const Icon(Icons.person_outline),
                    onTap: () => _switch(p),
                  ),
                )
                .toList(),
          ),
        ),
        const Divider(),
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'New profile name'),
        ),
        FilledButton(
          onPressed: () async {
            final name = _name.text.trim();
            if (name.isEmpty) return;
            final date = DateTime.now().toIso8601String();
            final p = UserProfile(
              userId: const Uuid().v4(),
              name: name,
              role: Role.learner,
              targetTrack: Track.search,
              translation: Translation.kjv,
              followedTracks: const [
                Track.search,
                Track.daybreak,
                Track.discovery,
              ],
              followedSince: {
                for (final t in [Track.search, Track.daybreak, Track.discovery])
                  t.name: date,
              },
            );
            await ref.read(appDatabaseProvider).upsertProfile(p);
            await _switch(p);
          },
          child: const Text('Create profile'),
        ),
        const Divider(),
        TextField(
          controller: _pin,
          obscureText: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Optional PIN for current profile',
            helperText: '4–12 digits. Leave empty to remove the PIN.',
          ),
        ),
        FilledButton(
          onPressed: () async {
            try {
              await ref
                  .read(profileLockServiceProvider)
                  .setPin(
                    ref.read(appDatabaseProvider).activeProfileId,
                    _pin.text,
                  );
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Profile PIN updated')),
                );
              }
            } catch (e) {
              if (mounted) setState(() => _error = '$e');
            }
          },
          child: const Text('Save PIN'),
        ),
      ],
    ),
  );
}

class ProfileGate extends ConsumerStatefulWidget {
  const ProfileGate({required this.child, super.key});
  final Widget child;
  @override
  ConsumerState<ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends ConsumerState<ProfileGate>
    with WidgetsBindingObserver {
  final _pin = TextEditingController();
  String? _error;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pin.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      ref.read(profileUnlockedProvider.notifier).state = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appDataRefreshTickProvider);
    final unlocked = ref.watch(profileUnlockedProvider);
    final db = ref.read(appDatabaseProvider);
    return FutureBuilder<bool>(
      future: ref.read(profileLockServiceProvider).isLocked(db.activeProfileId),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (unlocked || snapshot.data == false) {
          return KeyedSubtree(
            key: ValueKey(db.activeProfileId),
            child: widget.child,
          );
        }
        return Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Unlock your study profile'),
                    TextField(
                      controller: _pin,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Profile PIN',
                      ),
                    ),
                    if (_error != null) Text(_error!),
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              try {
                                final ok = await ref
                                    .read(profileLockServiceProvider)
                                    .unlock(db.activeProfileId, _pin.text);
                                if (!mounted) return;
                                if (ok) {
                                  _pin.clear();
                                  ref
                                          .read(
                                            profileUnlockedProvider.notifier,
                                          )
                                          .state =
                                      true;
                                } else {
                                  setState(() => _error = 'Incorrect PIN');
                                }
                              } finally {
                                if (mounted) setState(() => _busy = false);
                              }
                            },
                      child: const Text('Unlock'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const DeviceProfilesScreen(),
                        ),
                      ),
                      child: const Text('Choose another profile'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
