# AFM SEAR StudyMate

AFM SEAR StudyMate is an offline-first Flutter application designed to support Apostolic Faith Mission of Portland Oregon (Southern & Eastern Africa) learners across Beginners, Primary Pals, Answer, Search, Discovery, and Daybreak tracks. The app bundles curriculum content and Scripture locally, providing a gentle British English interface with accessible, large-tap experiences.

The system includes the Flutter Android/iPhone app, a React browser study and staff workspace, and Supabase migrations. See [system setup and migration](docs/system-migration.md) for local preview, backend configuration, privacy behaviour, and current delivery boundaries.

[Reader and settings assessment](docs/study-reader-review.md) · [Today](docs/previews/studymate-today.png) · [Settings](docs/previews/studymate-settings.png) · [Passage preview](docs/previews/studymate-passage.png)

## Getting started

1. Install [Flutter](https://flutter.dev/docs/get-started/install) (latest stable) and Dart 3.x.
2. Run `flutter pub get`.
3. Copy curriculum assets into place (already provided in `assets/data/` and `assets/db/`).
4. Launch with `flutter run --dart-define=USE_FIREBASE=false` for local development if you do not want Firebase analytics or messaging active.

> **Platform shells**
>
> The `android/`, `ios/`, `windows/`, and other platform folders are checked in. If your local setup is missing any platform shell,
> you can regenerate it once per machine:
>
> ```sh
> flutter create . --platforms=windows,android,ios,macos,linux,web
> ```
>
> This command is idempotent—it will only create the missing platform directories and leave your Dart code untouched. After the
> scaffolding is in place, `flutter run` will detect the relevant devices (for example `-d windows`) and start the app normally.

## Google account and cloud setup

Legacy mobile backup stores user-owned backups in the signed-in user's Google Drive app data folder rather than in Firestore or Firebase Storage.

Current cloud-related expectations:

- `google_sign_in` is used for user authentication with Google
- Google Drive `appDataFolder` is used for backup and restore
- Firebase remains optional for analytics and push messaging only

For iPhone, make sure the Google sign-in URL scheme is present in `ios/Runner/Info.plist`.
For Android and iPhone, keep platform configuration files (`google-services.json`, `GoogleService-Info.plist`) in place if Firebase analytics or messaging will still be used.

## Testing

Prepare the shared corpus before running the mobile and browser audits.

```sh
npm ci --prefix browser
python3 scripts/export_browser_catalog.py
flutter analyze
flutter test
npm test --prefix browser
npm run build --prefix browser
```

Golden tests use `golden_toolkit` and render a single lesson screen snapshot; CI is configured to execute them headlessly.

For mobile release setup, see [docs/mobile-release.md](docs/mobile-release.md).

## Offline data

The app ships with JSON lesson bundles and SQLite Bibles (KJV, Shona). On first run, the import pipeline seeds lessons into the local store. Bible lookups use read-only database assets.

## Directory structure

```
lib/
  app_router.dart
  data/
    drift/
    models/
    repositories/
    services/
  features/
    onboarding/
    today/
    sunday_school/
    discovery/
    daybreak/
    bible/
    profile/
    settings/
  theme/
  widgets/
```

## Continuous integration

A GitHub Actions workflow (see `.github/workflows/ci.yml`) runs analysis, unit/widget/golden tests, Android builds on Ubuntu, and iPhone no-codesign builds on macOS. Adjust signing as required for release builds.

## Accessibility

- Material 3 with large tappable controls
- Dynamic type up to 200%
- VoiceOver/TalkBack friendly labels and copy
- Offline-first to reduce cognitive load from loading spinners

## Release scope

- Android and iPhone are the current production targets
- Web is not part of the current release scope
- Realtime cloud sync is not part of the current release scope
- Optional backup and restore use the signed-in user's Google Drive app data folder

## Licence

Proprietary © Apostolic Faith Church. All rights reserved.
