import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:afc_studymate/data/services/pdf_text_layer.dart';
import 'package:afc_studymate/utils/scripture_reference_parser.dart';
import 'package:afc_studymate/widgets/pdf_viewer_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

Future<Uint8List> sourceFile(String name) async {
  final packs =
      jsonDecode(
            await File('assets/data_packs/manifest.json').readAsString(),
          )
          as Map<String, dynamic>;
  final source = (packs['bundles'] as List)
      .cast<Map<String, dynamic>>()
      .singleWhere(
        (asset) => (asset['logicalAssetPath'] as String).endsWith('/$name.pdf'),
      );
  return Uint8List.fromList(
    gzip.decode(
      await File(source['compressedAssetPath'] as String).readAsBytes(),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'pre-existing scans preserve offsets and distinguish II from verse 11',
    () {
      final links = ScriptureReferenceParser.findInText(
        '11 Timothy 2:1-4; Il Peter 3:10,13. Matthew 7:7-11 John 16:23-28',
      );
      expect(links.first.rawText, '11 Timothy 2:1-4');
      expect(links.map((m) => m.reference.displayText), [
        '2 Timothy 2:1-4',
        '2 Peter 3:10',
        '2 Peter 3:13',
        'Matthew 7:7-11',
        'John 16:23-28',
      ]);
    },
  );
  test(
    'scanned Primary Pals guide has positioned text, narration and Bible links',
    () async {
      final source = await sourceFile("Primary Pals Teacher's Guide Unit 4");
      final result = await PdfTextLayer.open(source);
      expect(result.scannedPages, contains(3));
      final pdf = PdfDocument(inputBytes: result.bytes);
      addTearDown(pdf.dispose);
      final text = guideReadingText(pdf, 3);
      expect(text, contains('recount the announcement'));
      final refs = ScriptureReferenceParser.parseReferenceList(text);
      final hits = PdfTextExtractor(
        pdf,
      ).findText(['announcement'], startPageIndex: 2, endPageIndex: 2);
      expect(hits, isNotEmpty);
      expect(hits.first.bounds.left, closeTo(500, 4));
      expect(hits.first.bounds.top, closeTo(161, 4));
      final extractor = PdfTextExtractor(pdf);
      for (final target in {
        'Luke 1:26-38': 'Luke 1:26-38',
        '26-32': 'Luke 2:26-32',
        'Matthew 1:21': 'Matthew 1:21',
      }.entries) {
        final box = extractor
            .findText([target.key], startPageIndex: 2, endPageIndex: 2)
            .first
            .bounds;
        expect(guidePassageAt(pdf, 3, box.center)?.displayText, target.value);
      }
      expect(guidePassageAt(pdf, 3, hits.first.bounds.center), isNull);
      expect(
        refs.map((r) => r.displayText),
        containsAll([
          'Luke 1:26-38',
          'Matthew 1:18-25',
          'Isaiah 7:14',
          'Luke 2:21',
          'Luke 2:26-32',
          'Matthew 1:21',
        ]),
      );
      expect(guideReadingText(pdf, 6), contains('Matthew 1:21'));
      expect((await PdfTextLayer.open(result.bytes)).bytes, same(result.bytes));
      final changed = Uint8List.fromList(source)..[0] = 0;
      expect((await PdfTextLayer.open(changed)).bytes, same(changed));
    },
  );

  test(
    'scanned workbook and numbered books work with the same reader',
    () async {
      final workbook = await PdfTextLayer.open(await sourceFile('PP Unit 4'));
      final pdf = PdfDocument(inputBytes: workbook.bytes);
      addTearDown(pdf.dispose);
      expect(
        guideReadingText(pdf, 1),
        contains('Mary could hardly believe her eyes'),
      );
      final guide = await PdfTextLayer.open(
        await sourceFile("Primary Pals Teacher's Guide Unit 10"),
      );
      final teacher = PdfDocument(inputBytes: guide.bytes);
      addTearDown(teacher.dispose);
      final text = guideReadingText(teacher, 11);
      expect(
        ScriptureReferenceParser.parseReferenceList(
          text,
        ).map((r) => r.displayText),
        containsAll(['1 Kings 19:19-21', '2 Kings 2:1-15', '2 Kings 2:9']),
      );
    },
  );
}
