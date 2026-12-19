import 'dart:convert';
import 'dart:io';

import 'package:afc_studymate/data/drift/app_database.dart';
import 'package:afc_studymate/data/services/system_cloud_service.dart';
import 'package:crypto/crypto.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path_provider/path_provider.dart';

final studyDownloadServiceProvider = Provider<StudyDownloadService>(
  (ref) => StudyDownloadService(ref.read(appDatabaseProvider)),
);

/// Immutable public files are shared physically; personal records remain separate.
class StudyDownloadService {
  StudyDownloadService(this.database);
  final AppDatabase database;
  Future<Directory> _root() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/study_units')
        ..createSync(recursive: true);
  Future<List<int>> _fetch(String path, {String? checksum}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(
        Uri.parse(studyMateWebUrl).resolve(path),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.statusCode != 200) {
        throw HttpException('Download failed (${response.statusCode})');
      }
      final bytes = await response.fold<List<int>>(
        [],
        (out, chunk) => out..addAll(chunk),
      );
      if (checksum != null && sha256.convert(bytes).toString() != checksum) {
        throw StateError('Download integrity check failed');
      }
      return bytes;
    } finally {
      client.close(force: true);
    }
  }

  Future<List<Map<String, dynamic>>> units() async {
    final file = File('${(await _root()).path}/index.json');
    try {
      final bytes = await _fetch('/catalog/index.json');
      final parsed = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (parsed['units'] is! List) {
        throw StateError('Curriculum catalog unavailable');
      }
      await file.writeAsBytes(bytes, flush: true);
    } catch (_) {
      if (!await file.exists()) rethrow;
    }
    return ((jsonDecode(await file.readAsString()) as Map)['units'] as List)
        .cast<Map<String, dynamic>>();
  }

  Future<bool> downloaded(String unitId) async =>
      File('${(await _root()).path}/${_key(unitId)}.json').exists();
  String _key(String value) => sha256.convert(utf8.encode(value)).toString();
  Future<void> download(
    Map<String, dynamic> unit, {
    required bool guides,
    SystemCloudService? cloud,
  }) async {
    final root = await _root();
    final lessonBytes = await _fetch(
      unit['path'] as String,
      checksum: unit['sha256'] as String,
    );
    final lessons = (jsonDecode(utf8.decode(lessonBytes)) as List)
        .cast<Map<String, dynamic>>();
    final paths = <String>[];
    for (final raw in unit['files'] as List? ?? []) {
      final f = raw as Map;
      if (f['type'] == 'guide' && !guides) continue;
      final bytes = await _fetch(
        f['path'] as String,
        checksum: f['sha256'] as String,
      );
      final file = File(
        '${root.path}/${_key(f['path'] as String)}.${f['path'].toString().split('.').last}',
      );
      await file.writeAsBytes(bytes, flush: true);
      paths.add(file.path);
      await database.upsertSetting('offline-file:${f['path']}', file.path);
    }
    final audio = <String, String>{};
    if (cloud != null) {
      final rows = await cloud.client
          .from('narrations')
          .select('lesson_id,storage_path')
          .inFilter('lesson_id', lessons.map((l) => l['id']).toList());
      for (final row in rows) {
        final url = cloud.client.storage
            .from('study-audio')
            .getPublicUrl(row['storage_path'] as String);
        final file = File(
          '${root.path}/${_key(url)}.${Uri.parse(url).path.split('.').last}',
        );
        await file.writeAsBytes(await _fetch(url), flush: true);
        audio[row['lesson_id'] as String] = file.path;
        paths.add(file.path);
      }
    }
    // Publish the completed manifest only after every requested file succeeds.
    await File('${root.path}/${_key(unit['id'] as String)}.json').writeAsString(
      jsonEncode({'lessons': lessons, 'files': paths, 'audio': audio}),
      flush: true,
    );
    for (final entry in audio.entries) {
      await database.upsertSetting('offline-audio:${entry.key}', entry.value);
    }
  }
}
