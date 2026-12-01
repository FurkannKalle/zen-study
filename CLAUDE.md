# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

"Zen Studyo" (package `soru_takip_uygulamasi`, Android id / iOS bundle id `com.zenstudyo.app`): an offline-first Flutter app where students photograph questions they got wrong and re-review them with spaced repetition. It also has a Pomodoro-style focus timer, stats, a streak counter, PDF export and a home-screen widget. The UI is Turkish only (locale `tr_TR`), and code comments are in Turkish. There is no backend; all data lives on the device.

## Commands

```bash
flutter pub get
flutter run                      # debug on connected device/emulator
flutter analyze                  # lints: package:flutter_lints
flutter test                     # all tests in test/ (widget_test.dart is only a placeholder); layout tests render screens at small sizes and fail on overflow
flutter test test/widget_test.dart --plain-name "<test name>"   # single test
flutter build appbundle --release   # needs android/key.properties (upload keystore lives outside the repo); R8 minify + resource shrinking on
flutter build apk --release --split-per-abi   # release APKs for device testing (arm64 = most phones)
dart run flutter_launcher_icons     # regenerate icons from assets/app_icon.png
dart run flutter_native_splash:create  # regenerate splash from pubspec config
```

**Release builds:** keep the project in a path with only ASCII characters (it lives in `C:\Projeler\zen_studyo`). On Windows the Dart AOT snapshotter (release builds only) cannot read paths with characters like "ı", and `flutter analyze` crashed there too. `android/app/proguard-rules.pro` needs `-dontwarn com.google.android.play.core.**`: Flutter's deferred-components code references Play Core, which the app doesn't ship, and R8 otherwise fails with "Missing class". Installing a release APK over a debug install fails (different signing key); uninstalling wipes app data, so export a backup first.

## Architecture

**Startup (`lib/main.dart`)**: `SentryFlutter.init` runs first (environment `production`/`debug` via `kReleaseMode`; no manual `FlutterError.onError`/`PlatformDispatcher.onError` handlers — Sentry's integrations cover them). Its `appRunner` (`_startApp`) reads `SharedPreferences` (`isFirstTime`, `selectedExam`) and initializes notifications and `HomeWidget` (app group `group.zen`), each in its own try/catch that reports to Sentry and falls back to defaults, then calls `runApp`. The route is chosen from those flags: `OnboardingPage`, then `ExamSelectionPage`, then `MainLayout`; it is always wrapped in `ZenIntroPage` (`lib/screens/splash/`), which plays a short "breath" logo animation matching the native splash (skipped on tap or when the OS disables animations) and then `pushReplacement`s to that route. On the first open of the day (not on first install, not on widget launch) it shows a daily welcome first (greeting, exam countdown ring, read-only streak, due count, quote); the `lastWelcomeDate` pref tracks this. Its date/streak helpers are top-level functions tested in `test/zen_intro_test.dart`. A launch from the widget with URI `zen://focus` opens the Focus tab (index 1). `MainLayout` holds the 4 bottom tabs: Home, Focus, Stats, Settings.

**State**: two kinds of state live side by side.
- `Provider` `ChangeNotifier`s registered in `main.dart`: `QuestionProvider` (questions, exam/subject/category filters), `ThemeProvider`, `StreakProvider` (which also pushes weekly stats to the native widget through `HomeWidget`).
- Singleton `ChangeNotifier` services that are *not* in the provider tree: `FocusService.instance` (timer, wakelock, ambient sounds from `assets/sounds/`, app-lifecycle penalty when the user leaves the app) and `StatsService.instance` (focus session history). Widgets listen to these directly. `FocusService` only calls `notifyListeners()` on state changes; the per-second tick goes through `remainingSecondsNotifier` (keep it that way). A completed focus session sets `isCompleted` *and* `isBreakTime` and bumps `completedFocusCount` (the focus page listens to it for the celebration). Ending or skipping a break goes through `skipBreak()` and must not count as a failed session; only `failTimer()` records failures. "Pes Et" uses `HoldToConfirmButton` (`lib/widgets/`).

**Persistence**:
- SQLite through the `DatabaseHelper.instance` singleton (`lib/data/local/database_helper.dart`) holds one `questions` table. The schema version is currently **7**. To change the schema, bump `version`, update `_createDB`, and add an `if (oldVersion < N)` block in `_onUpgrade`. Existing migrations wrap each step in try/catch so a failed migration never drops user data.
- Everything else (focus sessions as JSON, streak, daily review counts, theme, notification time, selected exam, onboarding flag) lives in `SharedPreferences`.

**Image paths (important invariant)**: the DB stores only the image *file name* (migration v7 converted absolute paths). `QuestionProvider.loadDueQuestions/loadAllQuestions` always take the file name and join it to the current documents directory (so legacy absolute rows survive iOS container moves), producing absolute paths under `getApplicationDocumentsDirectory()` before handing `Question` objects to the UI, so in-memory `Question.imagePath` is absolute. `DatabaseHelper._toDbMap` strips the path down to the file name on every insert/update, so always write through it rather than `question.toMap()` directly. `GarbageCollectorService.cleanOrphanedImages` runs fire-and-forget after every `loadAllQuestions`. It deletes any `.jpg/.jpeg/.png` file in the documents directory that is not in the provider's (absolute) path set, so any other image saved there will be deleted.

**Adding a question**: pick the image (`image_picker`), then crop (`image_cropper`) and optionally annotate (`image_painter`, `image_edit_page.dart`), compress (`CompressService.compressImage`), copy to the documents directory and clean up temp files in an `Isolate` (`CompressService.saveAndCleanImage`), and finally call `QuestionProvider.addQuestion`. `_isSaving` blocks a second tap on "Kaydet" (duplicate questions), and a `PopScope` asks before back discards a picked image or typed text.

**Android 15+ edge-to-edge and back button**: the app draws behind the system navigation bar. Pages without the bottom `NavigationBar` must keep bottom content above it (`SafeArea(top: false)` or add `MediaQuery.paddingOf(context).bottom`); check with 3-button navigation on an API 35+ emulator. In `MainLayout` back returns to the Kütüphane tab first and only asks to exit from there. In release builds `debugPrint` is a no-op (set at the top of `main`).

**Spaced repetition**: `QuestionProvider.reviewQuestion(q, difficulty)` takes the new interval from the top-level `nextReviewInterval`: 0 = hard (1 day, ease −0.2), 1 = medium (3 days), 2 = easy, which grows on consecutive easy answers 7 → 14 → 30 → 60 days (`easyIntervalSteps`, tested in `test/review_interval_test.dart`). The interval also encodes the last difficulty (1 = Zor, 3 = Orta, 7+ = Kolay) for the home card label and `shouldSuggestArchive`, so hard/medium must stay fixed. The swipe hint on the card shows the resulting days. The library's "Tekrar et (N)" button (Aktif view only) opens the review with the visible filtered questions even if they aren't due; those answers are saved like normal reviews. The review UI uses `flutter_card_swiper`: left = hard, up = medium, right = easy (colors are in `AppConstants`); down is disabled via `allowedSwipeDirection`. The drag-direction → difficulty mapping for the on-card hint is the top-level `swipeHintFor` in `review_page.dart` (tested in `test/review_swipe_hint_test.dart`); the legend circles call `controller.swipe(...)`, and finishing the deck shows an in-page summary instead of popping. Due questions are rows with `nextReviewDate <= now AND isLearned = 0`.

**Archive ("Artık biliyorum")**: `isLearned = 1` means the user archived a known question: it never appears in due/review lists (DB query + `isDueForReview`), is shown under the library's "Arşiv" segment (`libraryView`) with an "Öğrenildi" badge, and can still go into PDFs. Archive/unarchive/undo go through `QuestionProvider.archiveQuestion` (returns the previous state for undo) / `unarchiveQuestion` (due again today) / `restoreQuestionState`, which all use one save path that recomputes due membership and calls `notifyListeners()`. In the review screen the "Bu soruyu artık biliyorum" button calls `controller.swipe(bottom)` — bottom is disabled for dragging, so `_onSwipe` treats it as archive. After a second consecutive "Kolay" (`shouldSuggestArchive`) the review screen suggests archiving via a SnackBar. Callbacks that may outlive the page take the provider/`ScaffoldMessenger` captured up front, not `context`. No schema change was needed; `isLearned` is in backups.

**Exam scoping**: `AppConstants.examSubjects` defines exams (YKS, LGS, KPSS, …) and their subjects, and `AppConstants.examDates` holds the countdown dates (official ÖSYM/MEB dates for the coming year, first session for multi-session exams; update them each autumn when the new calendars come out, a past date hides the countdown). `QuestionProvider.allQuestions/dueQuestions` getters filter to the selected exam plus `'Genel'`. The filter sentinel value is `'Tümü'`.

**Provider getter cache (important)**: `dueQuestions`, `allQuestions`, `filteredQuestions`, `filterSubjects` and `uniqueCategories` return cached, unmodifiable lists. The cache is cleared only in the overridden `QuestionProvider.notifyListeners()`, so any code that mutates `_dueQuestions`/`_allQuestions`/`_selectedExam`/filters must call `notifyListeners()` afterwards or the UI shows stale data. `isLoading` is a counter of in-flight loads (`_activeLoads`), not a bool. `loadDueQuestions/loadAllQuestions` don't throw: they report to Sentry and set `loadFailed` (the home page then shows "Tekrar dene" → `retryLoad`, the backup restore uses `retryLoad` and checks the flag); a failed `loadAllQuestions` returns before the garbage collector, so a partial list never deletes images.

**Deletion**: `softDeleteQuestion` removes the question from memory only, so the user can undo from a SnackBar. `hardDeleteQuestion` deletes the DB row and the image file. (The unused batch delete/update methods were removed; if bulk operations are reintroduced, check the DB result before deleting image files and call `notifyListeners()` once at the end.)

**Backup / restore (`lib/services/backup_service.dart`)**: Settings page exports a `.zip` (shared via `share_plus`) and restores one picked with `file_picker`. Zip = `manifest.json` (`app`, `formatVersion`, `schemaVersion`) + `questions.json` (raw DB rows) + `prefs.json` (only `BackupService.prefKeys`) + `images/`. Restore validates first (throws `BackupException` with a user-facing Turkish message, touching nothing), then copies images, replaces all rows in one transaction (`DatabaseHelper.replaceAllQuestions`), writes prefs, and the settings page reloads every provider/service; old images are left for `GarbageCollectorService` to remove. When adding a new persisted pref or DB column, add it to `BackupService.prefKeys` / `DatabaseHelper.questionColumns`; bump `formatVersion` only for incompatible format changes. `writeArchive`/`readArchive` are platform-independent and covered by `test/backup_service_test.dart`.

**Drawing on questions**: `FullScreenImageViewer` (opened from the library grid and the review cards) has a pencil toggle. `DrawingCanvas` (`lib/widgets/drawing_canvas.dart`) sits inside the `InteractiveViewer` child on top of the image, so strokes zoom with it; while drawing, `panEnabled`/`scaleEnabled` are off. The canvas uses a raw `Listener` (not `GestureDetector`) so it doesn't fight InteractiveViewer's gesture arena. Strokes are ephemeral (never saved). The separate black `ScratchpadOverlay` (focus/review "scratch paper", `signature` package) is unrelated.

**Heavy work runs off the UI thread**: PDF generation (`PdfService`) runs in `Isolate.run`. Only plain maps are passed into the isolate, not `Question` objects or Flutter types.

**Notifications**: `NotificationService` schedules one daily reminder (`flutter_local_notifications` + `timezone`). The local time zone comes from the device via `flutter_timezone` (falls back to `Europe/Istanbul` and reports to Sentry if lookup fails). It is rescheduled after loading questions, after each review and after each delete; `scheduleDailyNotification` is a no-op (after `cancelAll`) when the `notifications_enabled` pref is false. The reminder nudges today's review, so its first fire skips to tomorrow when `dailyReviews` has an entry for today (`firstReminderTime`, tested in `test/reminder_time_test.dart`); `StreakProvider.incrementDailyReview` calls `NotificationService.reschedule()` after the first review of the day. The permission is never requested at startup: `requestPermissionsOnce` asks after the first saved question (guarded by the device-only `notification_permission_asked` pref, deliberately not in `BackupService.prefKeys`), and the Settings reminder toggle asks when switched on.

**Native**: the Android home widget is in `android/app/src/main/kotlin/com/zenstudyo/app/ZenWidgetProvider.kt` with layout `res/layout/zen_widget.xml`. Flutter updates it with `HomeWidget.updateWidget(name: 'ZenWidgetProvider', iOSName: 'ZenWidget')`. Widget colors live in `res/values/colors.xml` with dark variants in `res/values-night/colors.xml` (don't hard-code colors in the Kotlin provider; it uses resource colors so it follows the system theme). Tapping the widget opens the Focus tab both on cold start (`initiallyLaunchedFromHomeWidget` in `main.dart`) and when the app is already running (`HomeWidget.widgetClicked` listener in `MainLayout`). Error reporting goes to Sentry (DSN set in `main.dart`).

**Theming**: Light and dark `ThemeData` come from `ThemeProvider` (`lib/core/theme.dart` is unused); the font is Quicksand, static Light–Bold weights from Google Fonts under the SIL OFL (`assets/fonts/OFL.txt`; the files were once mislabeled copies of Windows Arial, which must not be bundled). The text theme is built with `ThemeData.light().textTheme.apply(fontFamily: 'Quicksand')` because those default styles carry `'Roboto'` and would otherwise override `fontFamily` (buttons and labels fell back to Roboto). `AppBarTheme` sets `systemOverlayStyle` explicitly: transparent app bars otherwise read as black and get white status-bar icons on the light background. `ThemeProvider.themeMode` is system/light/dark, stored as the `themeMode` pref (`isDarkMode` is a legacy key read only for migration and old backups). The dark palette defines every `surfaceContainer*` tone explicitly (otherwise Material's purple-grey defaults leak in). In widgets use `Theme.of(context).colorScheme` rather than `AppConstants` colors — `AppConstants.primaryAccent/backgroundZen/textPrimary` are light-only and unreadable in dark mode; destructive/warning UI uses `colorScheme.error` (terracotta, tuned per theme). Keep text ≥ 12pt and secondary text alpha ≥ 0.65; numeric counters use `FontFeature.tabularFigures()`. The native splash has a dark variant (`color_dark` in `pubspec.yaml`); regenerate with `dart run flutter_native_splash:create` after changing it.

## UI Copy (Turkish)

The app aims for a calm, premium tone; avoid anything that reads as AI-generated:
- No emoji in UI text, SnackBars, notifications or the widget; use Material icons where a visual cue is needed.
- No invented or unverifiable quotes/attributions. Daily lines are the app's own unattributed sentences (`AppConstants.dailyNotes`).
- Short, factual sentences: no "Harika!/Tebrikler!/Hadi!", no exclamation marks, no "akıllı/analiz/yapay zeka" labels or sparkle (`auto_awesome`) icons, no claims the app doesn't fulfil.
- Always address the user as "sen". Screen/section/card titles and settings rows in Title Case; buttons, hints and messages in sentence case.
- Never show raw exceptions to the user; show a short Turkish message and report to Sentry.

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