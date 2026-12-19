import 'package:afc_studymate/data/providers/user_providers.dart';
import 'package:afc_studymate/data/services/study_download_service.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class StudyDownloadsScreen extends ConsumerStatefulWidget {
  const StudyDownloadsScreen({super.key});
  @override
  ConsumerState<StudyDownloadsScreen> createState() => _DownloadsState();
}

class _DownloadsState extends ConsumerState<StudyDownloadsScreen> {
  late Future<List<Map<String, dynamic>>> _units;
  String? _busy;
  String? _message;
  @override
  void initState() {
    super.initState();
    _units = ref.read(studyDownloadServiceProvider).units();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Whole-unit downloads')),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: _units,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Connect to the regional library to download additional unit media. Your bundled lessons and Bible remain available offline.',
                  ),
                  TextButton(
                    onPressed: () => setState(
                      () => _units = ref
                          .read(studyDownloadServiceProvider)
                          .units(),
                    ),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          children: [
            if (_message != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_message!),
              ),
            ...snapshot.data!.map(
              (u) => FutureBuilder<bool>(
                future: ref
                    .read(studyDownloadServiceProvider)
                    .downloaded(u['id'] as String),
                builder: (context, state) => ListTile(
                  title: Text(u['title'] as String),
                  subtitle: Text(
                    '${u['series']} · ${(u['lessons'] as List).length} lessons${state.data ?? false ? ' · Downloaded' : ''}',
                  ),
                  trailing: _busy == u['id']
                      ? const CircularProgressIndicator()
                      : IconButton(
                          tooltip: 'Download complete unit',
                          icon: const Icon(Icons.download),
                          onPressed: _busy != null
                              ? null
                              : () async {
                                  setState(() {
                                    _busy = u['id'] as String;
                                    _message = null;
                                  });
                                  try {
                                    final profile = await ref.read(
                                      userProfileProvider.future,
                                    );
                                    final cloud = await ref.read(
                                      systemCloudProvider.future,
                                    );
                                    await ref
                                        .read(studyDownloadServiceProvider)
                                        .download(
                                          u,
                                          guides: profile.showTeacherGuides,
                                          cloud: cloud,
                                        );
                                    if (mounted) {
                                      setState(
                                        () => _message =
                                            'Unit downloaded, including available recordings and selected guides.',
                                      );
                                    }
                                  } catch (e) {
                                    if (mounted) {
                                      setState(
                                        () => _message =
                                            'Download could not finish. Retry when connected.',
                                      );
                                    }
                                  } finally {
                                    if (mounted) setState(() => _busy = null);
                                  }
                                },
                        ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
