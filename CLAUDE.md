# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

"Zen Studyo" (package `soru_takip_uygulamasi`, Android id / iOS bundle id `com.zenstudyo.app`): an offline-first Flutter app where students photograph questions they got wrong and re-review them with spaced repetition. It also has a Pomodoro-style focus timer, stats, a streak counter, PDF export and a home-screen widget. The UI is Turkish only (locale `tr_TR`), and code comments are in Turkish. There is no backend; all data lives on the device.

## Commands

```bash
flutter pub get
flutter run                      # debug on connected device/emulator
dart analyze lib                 # lints: package:flutter_lints. `flutter analyze` crashes here (JSON FormatException, likely the non-ASCII "ı" in the project path)
flutter test                     # real tests only in test/backup_service_test.dart; widget_test.dart is a placeholder
flutter test test/widget_test.dart --plain-name "<test name>"   # single test
flutter build appbundle --release   # needs android/key.properties for signing; R8 minify + resource shrinking on
dart run flutter_launcher_icons     # regenerate icons from assets/app_icon.png
dart run flutter_native_splash:create  # regenerate splash from pubspec config
```

## Architecture

**Startup (`lib/main.dart`)**: `SentryFlutter.init` runs first (environment `production`/`debug` via `kReleaseMode`; no manual `FlutterError.onError`/`PlatformDispatcher.onError` handlers — Sentry's integrations cover them). Its `appRunner` (`_startApp`) reads `SharedPreferences` (`isFirstTime`, `selectedExam`) and initializes notifications and `HomeWidget` (app group `group.zen`), each in its own try/catch that reports to Sentry and falls back to defaults, then calls `runApp`. The route is chosen from those flags: `OnboardingPage`, then `ExamSelectionPage`, then `MainLayout`. A launch from the widget with URI `zen://focus` opens the Focus tab (index 1). `MainLayout` holds the 4 bottom tabs: Home, Focus, Stats, Settings.

**State**: two kinds of state live side by side.
- `Provider` `ChangeNotifier`s registered in `main.dart`: `QuestionProvider` (questions, exam/subject/category filters), `ThemeProvider`, `StreakProvider` (which also pushes weekly stats to the native widget through `HomeWidget`).
- Singleton `ChangeNotifier` services that are *not* in the provider tree: `FocusService.instance` (timer, wakelock, ambient sounds from `assets/sounds/`, app-lifecycle penalty when the user leaves the app) and `StatsService.instance` (focus session history). Widgets listen to these directly.

**Persistence**:
- SQLite through the `DatabaseHelper.instance` singleton (`lib/data/local/database_helper.dart`) holds one `questions` table. The schema version is currently **7**. To change the schema, bump `version`, update `_createDB`, and add an `if (oldVersion < N)` block in `_onUpgrade`. Existing migrations wrap each step in try/catch so a failed migration never drops user data.
- Everything else (focus sessions as JSON, streak, daily review counts, theme, notification time, selected exam, onboarding flag) lives in `SharedPreferences`.

**Image paths (important invariant)**: the DB stores only the image *file name* (migration v7 converted absolute paths). `QuestionProvider.loadDueQuestions/loadAllQuestions` always take the file name and join it to the current documents directory (so legacy absolute rows survive iOS container moves), producing absolute paths under `getApplicationDocumentsDirectory()` before handing `Question` objects to the UI, so in-memory `Question.imagePath` is absolute. `DatabaseHelper._toDbMap` strips the path down to the file name on every insert/update, so always write through it rather than `question.toMap()` directly. `GarbageCollectorService.cleanOrphanedImages` runs fire-and-forget after every `loadAllQuestions`. It deletes any `.jpg/.jpeg/.png` file in the documents directory that is not in the provider's (absolute) path set, so any other image saved there will be deleted.

**Adding a question**: pick the image (`image_picker`), then crop (`image_cropper`) and optionally annotate (`image_painter`, `image_edit_page.dart`), compress (`CompressService.compressImage`), copy to the documents directory and clean up temp files in an `Isolate` (`CompressService.saveAndCleanImage`), and finally call `QuestionProvider.addQuestion`.

**Spaced repetition**: `QuestionProvider.reviewQuestion(q, difficulty)` with 0 = hard (1 day, ease −0.2), 1 = medium (3 days), 2 = easy (7 days). The review UI uses `flutter_card_swiper`: left = hard, up = medium, right = easy (colors are in `AppConstants`). Due questions are rows with `nextReviewDate <= now AND isLearned = 0`.

**Exam scoping**: `AppConstants.examSubjects` defines exams (YKS, LGS, KPSS, …) and their subjects, and `AppConstants.examDates` holds the countdown dates. `QuestionProvider.allQuestions/dueQuestions` getters filter to the selected exam plus `'Genel'`. The filter sentinel value is `'Tümü'`.

**Provider getter cache (important)**: `dueQuestions`, `allQuestions`, `filteredQuestions`, `filterSubjects` and `uniqueCategories` return cached, unmodifiable lists. The cache is cleared only in the overridden `QuestionProvider.notifyListeners()`, so any code that mutates `_dueQuestions`/`_allQuestions`/`_selectedExam`/filters must call `notifyListeners()` afterwards or the UI shows stale data. `isLoading` is a counter of in-flight loads (`_activeLoads`), not a bool.

**Deletion**: `softDeleteQuestion` removes the question from memory only, so the user can undo from a SnackBar. `hardDeleteQuestion` deletes the DB row and the image file. (The unused batch delete/update methods were removed; if bulk operations are reintroduced, check the DB result before deleting image files and call `notifyListeners()` once at the end.)

**Backup / restore (`lib/services/backup_service.dart`)**: Settings page exports a `.zip` (shared via `share_plus`) and restores one picked with `file_picker`. Zip = `manifest.json` (`app`, `formatVersion`, `schemaVersion`) + `questions.json` (raw DB rows) + `prefs.json` (only `BackupService.prefKeys`) + `images/`. Restore validates first (throws `BackupException` with a user-facing Turkish message, touching nothing), then copies images, replaces all rows in one transaction (`DatabaseHelper.replaceAllQuestions`), writes prefs, and the settings page reloads every provider/service; old images are left for `GarbageCollectorService` to remove. When adding a new persisted pref or DB column, add it to `BackupService.prefKeys` / `DatabaseHelper.questionColumns`; bump `formatVersion` only for incompatible format changes. `writeArchive`/`readArchive` are platform-independent and covered by `test/backup_service_test.dart`.

**Heavy work runs off the UI thread**: PDF generation (`PdfService`) runs in `Isolate.run`. Only plain maps are passed into the isolate, not `Question` objects or Flutter types.

**Notifications**: `NotificationService` schedules one daily reminder (`flutter_local_notifications` + `timezone`). The local time zone comes from the device via `flutter_timezone` (falls back to `Europe/Istanbul` and reports to Sentry if lookup fails). It is rescheduled after loading questions, after each review and after each delete; `scheduleDailyNotification` is a no-op (after `cancelAll`) when the `notifications_enabled` pref is false.

**Native**: the Android home widget is in `android/app/src/main/kotlin/com/zenstudyo/app/ZenWidgetProvider.kt` with layout `res/layout/zen_widget.xml`. Flutter updates it with `HomeWidget.updateWidget(name: 'ZenWidgetProvider', iOSName: 'ZenWidget')`. Error reporting goes to Sentry (DSN set in `main.dart`).

**Theming**: colors and radii are in `lib/core/constants.dart` (`AppConstants`). Light and dark `ThemeData` come from `ThemeProvider`, and the font is Quicksand (declared in `pubspec.yaml` from `assets/fonts/`).

## Development Rules

- Keep solutions simple and maintainable.
- Inspect relevant files before editing them.
- Avoid unnecessary dependencies and architectural changes.
- Do not rewrite working code without a clear reason.
- For small tasks, proceed directly without lengthy planning.
- For large tasks, explain the plan and wait for approval.
- Run relevant tests after making changes.
- Never claim that a test passed unless it was actually run successfully.
- Summarize changed files, tests, and unresolved issues concisely.
- Do not repeatedly scan the entire repository for a narrowly scoped task.
- Ask before destructive operations, database migrations, or production deployments.
- Never expose secrets or credentials.