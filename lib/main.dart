import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'; // kReleaseMode için gerekli
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'providers/question_provider.dart';
import 'screens/onboarding/exam_selection_page.dart';
import 'screens/onboarding/onboarding_page.dart';
import 'screens/main_layout.dart';
import 'screens/splash/zen_intro_page.dart';
import 'package:home_widget/home_widget.dart';
import 'services/notification_service.dart';
import 'services/focus_service.dart';
import 'services/review_service.dart';
import 'services/crash_reporting.dart';
import 'core/licenses.dart';
import 'core/responsive.dart';
import 'providers/theme_provider.dart';
import 'providers/streak_provider.dart';

void main() async {
  // Canlı sürümde debugPrint çıktıları logcat'e düşmesin (uygulama ve paket logları dahil);
  // hatalar zaten Sentry'ye gidiyor
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }

  // Kullanıcı Ayarlar'dan hata raporlarını kapattıysa Sentry hiç başlatılmaz, hiçbir şey gönderilmez
  // (uygulamadaki Sentry.captureException çağrıları o zaman sessizce boşa düşer).
  // Tercihi okumak için binding'in hazır olması gerekiyor.
  WidgetsFlutterBinding.ensureInitialized();
  if (!await CrashReporting.isEnabled()) {
    await _startApp();
    return;
  }

  // Sentry en başta başlatılır ki açılış adımlarındaki hatalar da raporlansın.
  // FlutterError ve PlatformDispatcher hatalarını Sentry'nin kendi entegrasyonları yakalar
  // (elle handler atamak hataları çift gönderiyor ve debug konsolunu susturuyordu).
  await SentryFlutter.init(
    (options) {
      options.dsn = 'https://0b06009f6e32ec97955f01320fd67744@o4512180252508160.ingest.de.sentry.io/4512180254933072';
      options.environment = kReleaseMode ? 'production' : 'debug';
      options.tracesSampleRate = kReleaseMode ? 0.2 : 0.0;
      options.reportSilentFlutterErrors = true; // Offline anında çökmez
    },
    appRunner: _startApp,
  );
}

Future<void> _startApp() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Açılış ekranı tam ekran (flutter_native_splash `fullscreen: true`, Info.plist'te UIStatusBarHidden).
  // iOS'ta durum çubuğu (saat, pil) uygulama boyunca gizli kalıyordu; burada geri getirilir.
  // Android'de açılış teması bitince kendiliğinden döner.
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values);
  }

  // Mağaza puanı "birkaç günlük kullanımdan sonra" istensin diye kullanım günleri sayılır
  ReviewService.instance.start();

  // Paketlerin lisansları lisans sayfasında kendiliğinden görünür; uygulamaya gömülü yazı tipininki burada eklenir
  registerBundledLicenses();

  // Açılış adımlarından biri başarısız olsa bile uygulama varsayılanlarla açılır
  String? initialExam;
  bool isFirstTime = true;
  String? lastWelcomeDay;
  try {
    final prefs = await SharedPreferences.getInstance();
    initialExam = prefs.getString('selectedExam');
    isFirstTime = prefs.getBool('isFirstTime') ?? true;
    lastWelcomeDay = prefs.getString(kLastWelcomeDatePref);
  } catch (e, stack) {
    Sentry.captureException(e, stackTrace: stack);
  }

  try {
    // Bildirim izni açılışta değil, ilk soru kaydedilince (AddQuestionPage) ya da
    // Ayarlar'da hatırlatıcı açılınca istenir
    await NotificationService.instance.init();
  } catch (e, stack) {
    Sentry.captureException(e, stackTrace: stack);
  }

  // Odak sayacı bildiriminden (ya da eski sürümün ana ekran widget'ından) açıldıysa doğrudan Odak
  // sekmesi. Yeni widget zen://today gönderir; normal açılış gibi Bugün sekmesine gider.
  bool launchedToFocus = false;
  try {
    await HomeWidget.setAppGroupId('group.zen');
    final initialUri = await HomeWidget.initiallyLaunchedFromHomeWidget();
    launchedToFocus = initialUri?.toString() == 'zen://focus';
  } catch (e, stack) {
    Sentry.captureException(e, stackTrace: stack);
  }
  if (!launchedToFocus) {
    launchedToFocus = await NotificationService.instance.launchedFromFocusNotification();
  }

  // Ekran kilitliyken uygulama kapandıysa yarım kalan odak seansı hemen geri yüklensin
  // (servis ilk erişimde kayıtlı seansı okur; Odak sekmesi açılmasını beklemesin)
  FocusService.instance;

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => QuestionProvider()
          ..loadUserExam()
          ..loadDueQuestions()
          ..loadAllQuestions()
        ),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => StreakProvider()),
      ],
      child: SoruTakipApp(
        initialExam: initialExam,
        isFirstTime: isFirstTime,
        launchedToFocus: launchedToFocus,
        // Günün ilk açılışı; widget'tan hızlı açılışta ve ilk kurulum akışında gösterilmez
        showDailyWelcome: !isFirstTime &&
            initialExam != null &&
            !launchedToFocus &&
            shouldShowDailyWelcome(lastWelcomeDay, DateTime.now()),
      ),
    ),
  );
}

class SoruTakipApp extends StatelessWidget {
  final String? initialExam;
  final bool isFirstTime;
  final bool launchedToFocus;
  final bool showDailyWelcome;
  const SoruTakipApp({
    super.key,
    this.initialExam,
    required this.isFirstTime,
    this.launchedToFocus = false,
    this.showDailyWelcome = false,
  });

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return MaterialApp(
          title: 'Zen Studyo',
          debugShowCheckedModeBanner: false,
          theme: themeProvider.lightTheme,
          darkTheme: themeProvider.darkTheme,
          themeMode: themeProvider.themeMode,
          builder: withAdaptiveSnackBars,
          locale: const Locale('tr', 'TR'),
          supportedLocales: const [
            Locale('tr', 'TR'),
          ],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          // Her açılışta kısa "Nefes" animasyonu, ardından asıl ekran
          home: ZenIntroPage(
            showDailyWelcome: showDailyWelcome,
            next: isFirstTime
                ? const OnboardingPage()
                : (initialExam == null ? const ExamSelectionPage() : MainLayout(initialIndex: launchedToFocus ? MainLayout.focusTab : MainLayout.todayTab)),
          ),
        );
      },
    );
  }
}
