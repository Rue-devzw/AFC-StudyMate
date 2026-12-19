import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

String _digest(Uint8List data) => sha256.convert(data).toString();

/// A PDF incremental update uses byte offsets into one exact source file.
/// Resolve by digest so offline copies, catalog URLs and bundled guides work alike.
class PdfTextLayer {
  const PdfTextLayer(this.bytes, this.scannedPages);

  final Uint8List bytes;
  final Set<int> scannedPages;
  static const _base = 'assets/pdf_ocr';
  static Future<Map<String, dynamic>>? _manifest;

  static Future<Map<String, dynamic>> _loadManifest() async =>
      jsonDecode(await rootBundle.loadString('$_base/manifest.json'))
          as Map<String, dynamic>;

  static Future<PdfTextLayer> open(Uint8List original) async {
    final plain = PdfTextLayer(original, const {});
    try {
      final manifest = await (_manifest ??= _loadManifest());
      final hash = await compute(_digest, original);
      for (final entry in manifest.entries) {
        final info = entry.value as Map<String, dynamic>;
        if (info['source'] != hash && info['sha256'] != hash) continue;
        final pages = (info['pages'] as List).cast<int>().toSet();
        if (hash == info['sha256']) return PdfTextLayer(original, pages);
        final patch = Uint8List.sublistView(
          await rootBundle.load('$_base/${entry.key}.bin'),
        );
        final bytes = Uint8List(original.length + patch.length)
          ..setAll(0, original)
          ..setAll(original.length, patch);
        if (await compute(_digest, bytes) != info['sha256']) return plain;
        return PdfTextLayer(bytes, pages);
      }
      // Flutter reports a missing bundled asset as a FlutterError.
      // ignore: avoid_catching_errors
    } on FlutterError catch (error) {
      debugPrint('PDF text layer unavailable: $error');
    } on Exception catch (error) {
      debugPrint('PDF text layer unavailable: $error');
    }
    return plain;
  }
}
