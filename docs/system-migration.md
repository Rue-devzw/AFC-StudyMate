# AFM SEAR StudyMate system migration

The Flutter mobile app and the new React browser app share a Supabase regional backend. Local study works without an account or church membership. The browser app is in `browser/`; Flutter retains its existing application identifiers and Google Drive backup capability.

## Run the browser

Use Node 22 or newer and Python 3:

```sh
npm ci --prefix browser
python3 scripts/export_browser_catalog.py
npm run dev --prefix browser
```

Open http://127.0.0.1:5173. Build with `npm run build --prefix browser`; serve `browser/dist` with an SPA fallback to index.html. Curriculum exports are generated, ignored files and must be produced before every deployment. The postbuild script creates an offline shell manifest and preserves existing privacy and app-update URLs. `firebase.studymate.json` is a separate hosting configuration for `browser/dist`; the original mobile Firebase configuration is retained. The app requires HTTPS outside localhost for encryption, offline storage, and notifications.

The exporter applies the [shared reading corrections](study-reader-review.md) while preserving legacy lesson identifiers and source files. It currently produces 1,802 lessons in 97 unit packs. `browser/public/catalog/review-issues.json` identifies extraction issues and exclusions. Regional staff must review these against official curriculum before publication. Some book and unit boundaries need editorial confirmation. The regional calendar is published separately. Existing Shona Bible assets are retained; app interface and recorded narration are English.

## Connect the regional backend

1. Create a Supabase project and apply `supabase/migrations/202610100001_studymate.sql` using its SQL editor or migrations workflow.
2. Copy `browser/.env.example` to `browser/.env.local` and fill in the project's URL and public anon/publishable key. Never put a service-role key in an app.
3. In Supabase Authentication, allow the actual browser origin and redirect URL. Configure email OTP delivery and use `{{ .Token }}` in the email template. Enable Google OAuth if desired and configure its provider credentials in Supabase.
4. Sign in once with the regional administrator's account. An operator with database access must insert its authenticated account UUID into `regional_staff` with role `administrator`. Roles are never granted from local profile preferences.
5. In the browser Staff workspace, import reviewed unit JSON files from the generated catalog. Create official church listings, appoint church administrators, and let them create classes and assign teacher account UUIDs.
6. Publish the approved regional calendar. Sunday School and Discovery use Monday as the weekly database key. Daybreak uses the actual date. For Search and Answer the clients fill gaps with the numbered sequence from 1 to 208, anchored at lesson 120 on Sunday 20 December 2026. Discovery follows the 13 lessons in each printed unit, with Unit 10 lesson 3, Judgment of Judah, scheduled for Wednesday 23 December 2026. Sunday prepares the upcoming Wednesday while Sunday School keeps the same day's reading. A regional entry overrides only its own series and week. The clients do not publish these dates to the regional database. Publish English recordings separately through the regional workspace. Phones cache the published curriculum as well as the calendar, and render regional corrections directly.
7. Launch mobile with the same public configuration:

```sh
flutter run --dart-define=USE_FIREBASE=false \
  --dart-define=SUPABASE_URL=https://PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=PUBLIC_KEY \
  --dart-define=STUDYMATE_WEB_URL=https://YOUR_STUDYMATE_ORIGIN
```

Check the deployment's public lesson links before distributing them. The source defaults to a placeholder StudyMate origin when the web URL is not provided.

## Behaviour and privacy

- All published lessons, including future lessons and teacher guides, are public. Guides are an appearance preference, never a security boundary. Authenticated teaching roles enable staff actions; selecting “teacher” locally does not.
- Reading records completion after reaching the end and spending 60 active seconds reading (15 for fewer than 120 words). Finished whole-lesson narration also counts. Opening a lesson alone does not count.
- Profiles have separate study history, notes, journals, and preferences. Browser PINs encrypt local private snapshots; mobile PINs gate UI access and keep credentials in platform secure storage. Native study SQLite is not encrypted. Legacy Drive backup exports and restores only the active profile, preserving other profiles on the device.
- Learners self-enrol and leave. Teachers cannot read individual study records or membership lists. A server function returns only Low, Some, About half, or Most for assigned classes with at least five member profiles. These are reading indicators, not attendance or assessments.
- Class descriptions and meeting times are locally editable; Sunday School remains on Sunday, Discovery on Wednesday, and lesson selection remains regional. There are no attendance or assignment screens in the main navigation. Legacy attendance data is retained solely for backup compatibility.
- Browser downloads verify checksums, share immutable files across profiles, and cache available recorded audio. Offline Bible and lesson search is limited to downloaded content. Mobile bundled lesson/Bible data remains available offline.
- Reminders are opt-in. Browser reminders run while the app is open. Mobile schedules lessons from the combined calendar for the next 30 days in the device timezone and refreshes when the calendar is fetched. Notification titles intentionally include profile name and lesson title, including locked profiles.
- Cloud writes use revision checks. Browser private-text conflicts keep both versions for review. Mobile sync reports conflicting text without discarding either copy.

## Current delivery boundaries

The browser is the complete staff surface; mobile provides guest study, automatic reading/TTS completion, local profiles/PIN, series preferences, the published calendar, catch-up, public church directory, self-enrolment, email-code sign-in, recorded narration, whole-unit media downloads, cloud-profile restoration, and manual private sync with preference revisions and deletion tombstones. Browser Google sign-in is available after provider configuration; native Google Drive sign-in remains the existing backup integration.

No live Supabase project was configured or deployed during implementation. Account delivery, live storage uploads, real-device background reminders, signed Android/iOS release builds, and the church pilot therefore still require validation. Use two or three pilot churches only after curriculum review and the official schedule are complete.

## Checks

```sh
python3 scripts/export_browser_catalog.py
flutter analyze
flutter test
npm test --prefix browser
npm run build --prefix browser
npm audit --prefix browser
```

Browser tests execute the SQL migration in PostgreSQL-compatible PGlite and exercise ownership, unauthorised staff access, the five-member threshold, broad summary bands, teacher edit boundaries, and revision conflicts. Flutter tests cover legacy SQLite migration, profile isolation, automatic-reading rules, and centrally published dates.

The 18 December 2026 check passed 43 Flutter tests and 22 browser tests. Flutter analysis, the browser production build, the Android debug APK and the iOS simulator build passed. See the [reader and settings assessment](study-reader-review.md) for the cross-platform Scripture audit, offline checks and remaining editorial questions.

For iOS, install CocoaPods and use the full Xcode developer tools. This existing project uses CocoaPods; disable Flutter's Swift Package Manager integration for the build if your Flutter installation enables it by default (`flutter config --no-enable-swift-package-manager`). CI does this on its isolated macOS runner. Build a simulator app with `flutter build ios --simulator --debug --dart-define=USE_FIREBASE=false`. Physical-device releases still require signing and device testing. The local verification used an isolated Flutter configuration and an `xcrun` wrapper pointing to `/Applications/Xcode.app/Contents/Developer`, without changing the Mac's global developer-tool selection.
