# Preparing scanned guides

Both readers apply a small PDF incremental update when opening a matching file. The updates in [assets/pdf_ocr](../assets/pdf_ocr) add invisible, positioned text to pages without a usable text layer. The [mobile loader](../lib/data/services/pdf_text_layer.dart) and [browser loader](../browser/src/pdfTextLayer.ts) check the source and final file digests. They can use previously downloaded originals. An unknown edition opens as supplied and needs a new OCR pass if it contains scans. Sharing the original file leaves out the text update and personal annotations.

The normal app builds use the checked-in updates. They need no OCR engine or scan upload. The browser release includes PDF.js image decoders, fonts and OCR files in the offline cache. Users still download the guide and Bible for offline study.

## Rebuilding after a source change

Use Python 3.12 with the versions below for the recognition and verification tools. Supply the English LSTM model as `eng.traineddata` in the directory named by `TESSDATA_PREFIX`. The current assets use the uncompressed `4.0.0_best_int` model from `@tesseract.js-data/eng` 1.0.0, SHA-256 `5dc5d8d640a212c9d6184921ba103b186f50e0fed9ee716c53e6b312b400d747`.

```sh
python3 -m pip install tesserocr==2.13.0 pypdfium2==5.13.0 pypdf==6.21.4 reportlab==4.4.10 pillow==13.0.0
python3 scripts/recognize_study_scans.py /tmp/studymate-words --workers 4
python3 scripts/build_study_ocr.py /tmp/studymate-words --verify
python3 scripts/export_browser_catalog.py
npm test --prefix browser
npm run build --prefix browser
flutter test
```

Recognition caches word boxes per source digest and physical PDF page. Use a fresh cache after changing model, resolution or recognition settings. To review one unit, use `--match` on both scripts and a separate `--out` directory for the second script. The builder checks that the original bytes are unchanged. With `--verify` it compares rendered pixels before and after each update and checks text extraction.

[Proofread artwork](../scripts/study_scan_corrections.py) uses edition-specific coordinates for illustrated verses and puzzle instructions. Review these against new editions and remove obsolete updates from the distribution when a guide is replaced. Tesseract can misread verse numbers, unusual fonts, handwriting and column boundaries. The text view omits musical staves when they interfere with reading order.

## Verification

The distributed updates cover 1,214 pages in 107 PDFs. PDFium rendered the same pixels at half scale on each enhanced page. PDF.js returned nonempty text from all 1,214 pages. All linked teacher and student start pages returned text. These checks establish coverage and visual preservation. They do not establish transcription accuracy for every word.

The [browser tests](../browser/tests/pdfTextLayer.test.ts) check every update against the catalog, including fallback for a changed original, a missing update and damaged bytes. The [Flutter tests](../test/unit/scanned_pdf_test.dart) check real guide and workbook text, search bounds and passage hit testing. For a device check, repeat the [Primary Pals 4a walkthrough](study-reader-review.md#lesson-reading-and-teacher-preparation) in airplane mode, listen to the full page and verify long-press selection at two zoom levels.
