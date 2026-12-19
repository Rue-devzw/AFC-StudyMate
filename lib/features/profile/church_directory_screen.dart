import 'package:afc_studymate/data/providers/app_refresh_providers.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class ChurchDirectoryScreen extends ConsumerStatefulWidget {
  const ChurchDirectoryScreen({super.key});
  @override
  ConsumerState<ChurchDirectoryScreen> createState() => _DirectoryState();
}

class _DirectoryState extends ConsumerState<ChurchDirectoryScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  String? _error;
  bool _busy = false;
  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() fn) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await fn();
      await ref.read(systemCloudProvider).valueOrNull?.persistSession();
      ref.read(appDataRefreshTickProvider.notifier).state++;
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Churches & account')),
    body: ref
        .watch(systemCloudProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
          data: (service) {
            if (service == null) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'The regional directory is not connected yet. You can continue studying offline.',
                  ),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Text(
                  'Join and leave freely. Joining contributes study of the current class lesson to a broad summary for teachers and administrators only.',
                ),
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (service.client.auth.currentUser == null) ...[
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email address',
                    ),
                  ),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _run(
                            () => service.client.auth.signInWithOtp(
                              email: _email.text.trim(),
                            ),
                          ),
                    child: const Text('Send sign-in code'),
                  ),
                  TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Email code'),
                  ),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                            await service.client.auth.verifyOTP(
                              email: _email.text.trim(),
                              token: _code.text.trim(),
                              type: OtpType.email,
                            );
                          }),
                    child: const Text('Sign in'),
                  ),
                ] else ...[
                  Text(service.client.auth.currentUser!.email ?? 'Signed in'),
                  FilledButton(
                    onPressed: _busy ? null : () => _run(service.sync),
                    child: const Text('Sync private study & SEAR calendar'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(service.restoreCloudProfiles),
                    child: const Text('Restore my cloud profiles'),
                  ),
                  TextButton(
                    onPressed: () => _run(
                      () => service.client.auth.signOut(),
                    ),
                    child: const Text('Sign out'),
                  ),
                ],
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: service.client.from('churches').select(),
                  builder: (context, snapshot) => Column(
                    children: (snapshot.data ?? [])
                        .map(
                          (church) => ExpansionTile(
                            title: Text(church['name'] as String),
                            subtitle: Text(
                              '${church['location']} · ${church['timezone']}',
                            ),
                            children: [
                              FutureBuilder<List<Map<String, dynamic>>>(
                                future: service.client
                                    .from('classes')
                                    .select()
                                    .eq('church_id', church['id'] as String),
                                builder: (context, groups) => Column(
                                  children: (groups.data ?? [])
                                      .map(
                                        (group) => ListTile(
                                          title: Text(group['name'] as String),
                                          subtitle: Text(
                                            '${group['description']}\n${group['meeting_time']}',
                                          ),
                                          trailing: Wrap(
                                            children: [
                                              TextButton(
                                                onPressed: _busy
                                                    ? null
                                                    : () => _run(
                                                        () => service.joinClass(
                                                          group['id'] as String,
                                                        ),
                                                      ),
                                                child: const Text('Join'),
                                              ),
                                              TextButton(
                                                onPressed: _busy
                                                    ? null
                                                    : () => _run(
                                                        () =>
                                                            service.leaveClass(
                                                              group['id']
                                                                  as String,
                                                            ),
                                                      ),
                                                child: const Text('Leave'),
                                              ),
                                            ],
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ),
                            ],
                          ),
                        )
                        .toList(),
                  ),
                ),
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse(studyMateWebUrl),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('Open browser study & staff workspace'),
                ),
              ],
            );
          },
        ),
  );
}
