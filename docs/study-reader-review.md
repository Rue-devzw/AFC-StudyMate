# AFM SEAR StudyMate · Reader and settings assessment

19 December 2026

## Purpose

Help someone open the current SEAR lesson, explore its Scripture in context and continue personal study across Sunday School, Wednesday Discovery and daily Daybreak. The main series comes first. Learners can browse all lessons, including future readings, without joining a class. Completion comes from reading through the lesson or finishing narration. The app requires no submissions or attendance records.

A regional calendar entry takes priority for its series and week. Search and Answer use the paired 208-lesson sequence wherever a regional entry is missing. Search 120, God’s Love, falls on Sunday 20 December 2026. The next lesson appears on Monday 21 December. Discovery follows printed unit order. From Sunday 20 December the app shows Judgment of Judah for Wednesday 23 December 2026, with the next Discovery reading available on Sunday 27 December. Today, the study library, catch-up and reminders use the same calendar. For other series without published dates, Today labels the alternative as a suggestion. A church can set its meeting time without changing the regional lesson. Catch-up uses the dates a learner followed each series and excludes breaks.

## What changed

| What got in the way | What the learner sees now |
| --- | --- |
| Bible controls and padded verse panels left little space to read. | A single column has a separate number gutter and a compact chapter bar. The reader remembers the profile’s place, typeface, size and line spacing locally. |
| Moving between chapters, lesson references and saved passages took several steps. | Choose the book and chapter from the top bar, or jump to a verse from the bottom bar. Tap a verse for notes, bookmarks, highlights, copying or sharing. Swipe or use the arrows to cross chapters and books. |
| Profile mixed progress, reading choices and appearance. Settings held another long list of controls. | Settings opens grouped categories. Desktop shows the list beside one open page. A phone shows one level at a time. |
| Some older Search and Primary Pals entries appeared under Other. | Mobile progress identifies the workbook series. Recent activities open the corresponding lesson by title. |
| Changing the main series could lose the history of an earlier break. | Selecting a new main series follows it and preserves previous follow periods. |
| Reminders could show values from another profile or keep the former main series scheduled. | Each profile loads its own switches and times. Changing the main series refreshes mobile reminders. |
| Some reading headers appeared inside paragraphs. Some verse lists opened only their first target. | Each recognised reference opens the relevant passage. Closing it returns to the lesson. Full chapters, cross-chapter ranges and separate verses can be studied in place. |
| Large text crowded the narrow browser header. | The browser slider scales reading text and the preview up to 200%. Navigation keeps the browser’s base text size. Mobile uses its existing app-wide scale. |

[Bible on desktop](previews/studymate-bible.png) · [Bible on a phone](previews/studymate-bible-phone.png) · [Large text in dark mode](previews/studymate-psalm-large.png) · [Reading appearance](previews/studymate-appearance.png)

[Today on desktop](previews/studymate-today.png) · [Today on a phone](previews/studymate-phone.png) · [Passage preview](previews/studymate-passage.png)

## Lesson reading and teacher preparation

Open a lesson and tap the series and number in the top bar to find another reading by title, number or Scripture. Use **Sections** to go straight to a question or reflection. The arrows move through the series. StudyMate remembers a position in each lesson for each profile on this device. Follow a Scripture link for the passage, then close the preview to continue. The book icon collects the lesson references.

[Desktop lesson](previews/studymate-lesson-desktop.png) · [Phone lesson](previews/studymate-lesson-phone.png) · [Scripture in a study question](previews/studymate-lesson-pass.png)

Open **Teacher guides** from the Study library or use **Lesson tools** inside the reader. Search and Answer share a guide. Guide links use physical PDF pages because different editions include different amounts of front matter. Search 120, God’s Love, starts at PDF page 9 of 52, printed page 15. The page picker includes a shortcut to that lesson’s start.

Tap a recognised Scripture reference on the printed page to preview the passage. Close the preview to continue in the same place. **Scripture** lists page and lesson references separately. Use **Aa** in the browser or **Text** on mobile to enlarge the type, follow links and listen with the device voice. For offline narration, the device needs an installed English voice.

**Search** finds text across the PDF, including scanned pages. Try “announcement” in Primary Pals 4a, *Message from an Angel*. Open page 3, select the words “recount the announcement” and highlight them. Tap the second part of Luke 2:21,26–32 to read verses 26–32. When you return, the highlight stays on the original page.

[Search on a scanned page](previews/studymate-scan-search.png) · [Reading a scan on a phone](previews/studymate-scan-phone.png)

StudyMate adds searchable text to 1,214 pages across 107 bundled PDFs, including 555 pages in 50 teacher guides. A small notice identifies text from a scan. Check the printed page for exact wording and numbers, particularly on maps, musical scores, puzzles and illustrated verses. A printed guide can also cite a different verse from the lesson. For example, Primary Pals 33a prints Hebrews 13:16 while the lesson lists Hebrews 13:6. Both sources remain available. See [preparing scanned guides](study-pdf-ocr.md).

Select text to highlight it. **Notes** attaches preparation to the current page. **Saved** lists marked pages. Page positions and preparation are kept locally per profile and lesson. Sharing the original PDF leaves those annotations out. In the browser, download from **Teacher guides** to include the PDF. A previously downloaded unit can add guides without removing the unit first. On mobile, enable teacher guides before downloading a regional unit.

[Guide library](previews/studymate-guide-library.png) · [Original PDF and Scriptures](previews/studymate-guide.png) · [Phone reading mode](previews/studymate-guide-text-phone.png) · [PDF search](previews/studymate-guide-search.png) · [Downloaded guide](previews/studymate-guide-offline.png)

## Where to find a setting

| Category | Pages and controls |
| --- | --- |
| Study | **Study series** sets the main Sunday School curriculum and followed series. **Lesson reader** controls translation, guides and narration. **Reminders** controls optional notifications. **Offline downloads** manages local content. |
| Display | **Appearance** previews colour, light or dark mode and text size. Mobile also offers fonts and presets. **Backgrounds** on mobile holds artwork overrides and the device-wide low resource switch. |
| Personal | Profile name, device profiles, optional PIN and account tools. The mobile profile retains progress and the local study role. Staff permissions come from the regional service. |
| App & data on mobile | Google Drive backup and restore, privacy, licences, version, updates and credits. Browser account sync is under Personal. |

[Desktop settings](previews/studymate-settings.png) · [Phone browser settings](previews/studymate-settings-mobile.png) · [200% reading preview](previews/studymate-settings-large.png)

## Scripture verification

The shared export contains **1,802 lessons in 97 units**. The audit includes 86 Beginners, 156 Primary Pals, 208 Answer, 208 Search, 143 Discovery and 1,001 Daybreak readings.

The [browser test](../browser/tests/scripture.test.ts) checks every exported lesson title, reading, displayed section and question. It verifies passage endpoints in both bundled Bibles and checks the text separately for missed numeric references. It excludes clock times, a time puzzle and a story chapter heading. The [Flutter test](../test/unit/scripture_reader_test.dart) uses the same text and compares a fingerprint of the ordered lesson IDs, link positions and destinations. Both parsers agree on **27,242 links and 18,153 distinct passage targets**. The test exercises the shared corpus, with separate widget and browser tests for actual taps. It cannot establish the intended meaning of every ambiguous reference.

Chrome checks covered the return position, a single verse, a 209-verse cross-chapter passage, a teacher guide page, a Shona shared link, profile persistence, narrow and dark layouts, offline reading and removal of stored downloads. Flutter tests cover both SQLite Bibles, six-series seeding, settings navigation, profile isolation and large text. Run the catalog export before Flutter tests to include the full comparison. See [setup and verification](system-migration.md).

## Curriculum review before publication

The [recovery script](../scripts/recover_readings.py) reads the bundled PDFs and generates [reading repairs](../assets/data/reading_repairs.json) and [Discovery page locations](../lib/data/repositories/discovery_pdf_mappings.dart). Original lesson assets are retained. Both apps use the corrections. The browser export includes 507 student PDF links and 715 guide links. All 143 Discovery lessons have distinct locations in both editions. Interactive links appear in lesson text, on printed pages, in the guide’s Scripture panel and in extracted reading text. The original PDF pages remain unchanged.

- The export excludes 71 Daybreak and 11 Discovery entries without a study body, plus six Search unit introductions. The generated review-issues.json lists all 88 rows.
- Corrections include 942 misplaced Daybreak headers, six missing devotions, ten missing Answer lessons, a duplicated Answer entry and split digits in nine outline references. Six quarter reviews in each of Answer and Search link the preceding twelve readings.
- Confirm inferred references and text recovered from PDF layouts, particularly puzzles, abbreviated references and paired Search and Answer readings. Answer 97 now directs the learner to the printed puzzle and uses 1 Thessalonians 5:23 for the check. Some older workbook extracts retain page layout artefacts.
- Daybreak 663 prints a truncated Joshua 7:22–2 range. Only verse 22 is linked pending confirmation. Daybreak 1065 ends its Psalm 127 range at verse 5, the end of the chapter.
- Existing browser users may need to download changed units again. Progress uses the original lesson identifiers.

## Release status

Chrome tests verified the lesson position, teacher guide search, highlights and a signed-out offline reload using the Guest profile. A Chrome check on Primary Pals 4a verified the rendered scan, an offline saved highlight, printed and reflowed passage links and the narration sequence with simulated speech callbacks. Mobile tests parsed the bundled Search 120 PDF, the Primary Pals 4a guide and workbook and the 10c guide. They exercised the guide controls on a 320-pixel screen with a simulated native renderer. Native PDF drawing and selection still need a physical-device check.

Local builds passed for the browser, Android debug APK and iOS simulator. No live backend or official regional calendar was published. Live account delivery, class management, regional audio, notifications on locked devices and signed builds still need a configured pilot. The Android build reports future support warnings for Gradle, the Android Gradle plugin and Kotlin. The iOS build currently uses CocoaPods for plugins that lack Swift Package Manager support.
