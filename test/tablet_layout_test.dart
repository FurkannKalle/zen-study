import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_card_swiper/flutter_card_swiper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/core/responsive.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/providers/streak_provider.dart';
import 'package:soru_takip_uygulamasi/providers/theme_provider.dart';
import 'package:soru_takip_uygulamasi/screens/add_question/add_question_page.dart';
import 'package:soru_takip_uygulamasi/screens/all_questions/all_questions_page.dart';
import 'package:soru_takip_uygulamasi/screens/all_questions/pdf_reorder_page.dart';
import 'package:soru_takip_uygulamasi/screens/exam/exam_builder_page.dart';
import 'package:soru_takip_uygulamasi/screens/home/focus_page.dart';
import 'package:soru_takip_uygulamasi/screens/home/home_page.dart';
import 'package:soru_takip_uygulamasi/screens/main_layout.dart';
import 'package:soru_takip_uygulamasi/screens/onboarding/exam_selection_page.dart';
import 'package:soru_takip_uygulamasi/screens/onboarding/onboarding_page.dart';
import 'package:soru_takip_uygulamasi/screens/review/review_page.dart';
import 'package:soru_takip_uygulamasi/screens/settings/settings_page.dart';
import 'package:soru_takip_uygulamasi/screens/splash/zen_intro_page.dart';

// Tablet (dikey/yatay), 7" tablet ve yatay telefon boyutları
const phoneLandscape = Size(844, 390);
const tablet7 = Size(600, 960);
const tablet7Landscape = Size(960, 600);
const tablet10 = Size(800, 1280);
const tablet10Landscape = Size(1280, 800);
const largeSizes = [phoneLandscape, tablet7, tablet7Landscape, tablet10, tablet10Landscape];

const subjects = ['Matematik', 'Fizik', 'Kimya', 'Biyoloji'];
const topics = ['Türev', 'Newton yasaları', 'Mol kavramı', 'Hücre bölünmesi'];

List<Question> sampleQuestions() => [
      for (var i = 0; i < 8; i++)
        Question(
          id: i + 1,
          imagePath: '/yok/soru_$i.jpg',
          subject: subjects[i % 4],
          topic: topics[i % 4],
          exam: 'YKS',
          nextReviewDate: DateTime.now().subtract(const Duration(hours: 1)).toIso8601String(),
          createdAt: DateTime(2026, 10, 1 + i),
          note: i == 0 ? 'İşaret tablosunu kurmadan önce tanım kümesini yaz, sonra kritik noktaları bul.' : null,
          category: i.isEven ? 'Deneme 3' : null,
          correctAnswer: i.isEven ? 'C' : null,
        ),
    ];

/// Kalıcı silme veritabanına ve dosyalara gider; testte ikisi de yok
class _NoHardDeleteProvider extends QuestionProvider {
  @override
  Future<void> hardDeleteQuestion(int id, String imagePath, {String? solutionImagePath}) async {}
}

String sizeName(Size size) => '${size.width.toInt()}x${size.height.toInt()}';

void main() {
  setUpAll(() async {
    // Gerçek cihaz genişlikleri için uygulamanın yazı tipi (testin varsayılan yazı tipi her harfi kare çizer)
    final quicksand = FontLoader('Quicksand');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
    }
    await quicksand.load();
  });

  setUp(() {
    // Ses, ekran kilidi, ana ekran widget'ı ve sürüm eklentileri testte yok; çağrılarını sessizce yanıtla
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in const [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
      'dev.fluttercommunity.plus/wakelock_plus',
      'home_widget',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), (call) async => null);
    }
    messenger.setMockStreamHandler(
      const EventChannel('home_widget/updates'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/package_info'),
      (call) async => {'appName': 'Zen', 'packageName': 'x', 'version': '1.0.0', 'buildNumber': '1'},
    );
  });

  Future<QuestionProvider> pumpApp(
    WidgetTester tester,
    Size size,
    Widget home, {
    bool dark = false,
    Map<String, Object> prefs = const {},
    QuestionProvider? questionProvider,
  }) async {
    SharedPreferences.setMockInitialValues({'selectedExam': 'YKS', ...prefs});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final questions = sampleQuestions();
    final provider = (questionProvider ?? QuestionProvider())
      ..setQuestionsForTest(all: questions, due: questions, loaded: true);
    final theme = ThemeProvider();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: provider),
        ChangeNotifierProvider(create: (_) => StreakProvider()),
        ChangeNotifierProvider.value(value: theme),
      ],
      child: MaterialApp(theme: dark ? theme.darkTheme : theme.lightTheme, home: home),
    ));
    await tester.pump();
    return provider;
  }

  /// Kütüphanedeki ilk soruyu kart menüsünden siler
  Future<void> deleteFirstQuestion(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Soru seçenekleri').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sil'));
    await tester.pumpAndSettle();
  }

  group('geniş ve yatay ekranlarda taşma yok', () {
    final screens = <String, Widget Function()>{
      'Bugün': () => const MainLayout(),
      'Kütüphane': () => const MainLayout(initialIndex: MainLayout.libraryTab),
      'Odak': () => const MainLayout(initialIndex: MainLayout.focusTab),
      'Ormanım': () => const MainLayout(initialIndex: MainLayout.forestTab),
      'Ayarlar': () => const SettingsPage(),
      'Soru Seç': () => const AllQuestionsPage(pickMode: true),
      'Soru Sırası': () => PdfReorderPage(selectedQuestions: sampleQuestions()),
      'Tekrar': () => ReviewPage(questions: sampleQuestions()),
      'Yeni Soru': () => const AddQuestionPage(),
      'Deneme Oluştur': () => const ExamBuilderPage(),
      'Sınav seçimi': () => const ExamSelectionPage(),
      'Tanıtım': () => const OnboardingPage(),
    };
    for (final size in largeSizes) {
      for (final entry in screens.entries) {
        testWidgets('${entry.key} ${sizeName(size)}', (tester) async {
          await pumpApp(tester, size, entry.value());
          await tester.pump(const Duration(milliseconds: 500));
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('gezinme çubuğu', () {
    testWidgets('dikey telefonda ve dikey tablette altta', (tester) async {
      for (final size in const [Size(390, 844), tablet10]) {
        await pumpApp(tester, size, const MainLayout());
        expect(find.byType(NavigationBar), findsOneWidget, reason: sizeName(size));
        expect(find.byType(NavigationRail), findsNothing, reason: sizeName(size));
      }
    });

    testWidgets('beş öğe dar telefonda ve büyük yazıda tek satırda, taşmadan sığar', (tester) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const cases = [
        (Size(320, 568), 1.0),
        (Size(360, 640), 1.15),
        (Size(360, 640), 1.3),
        (Size(390, 844), 1.3),
        (phoneLandscape, 2.0), // yan çubuk: beş öğe kısa yüksekliğe sığmalı
      ];
      for (final (size, scale) in cases) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await pumpApp(tester, size, MainLayout(key: ValueKey((size, scale))));
        await tester.pump(const Duration(milliseconds: 500));
        final reason = '${sizeName(size)}, yazı ölçeği $scale';
        expect(tester.takeException(), isNull, reason: reason);
        final nav = find.byWidgetPredicate((w) => w is NavigationBar || w is NavigationRail);
        double height(String text) => tester.getSize(find.descendant(of: nav, matching: find.text(text))).height;
        // Uzun etiketler de en kısa etiketle aynı yükseklikte: alt satıra kaymamış
        for (final text in ['Bugün', 'Kütüphane', 'Soru ekle', 'Ormanım']) {
          expect(height(text), height('Odak'), reason: '$text, $reason');
        }
      }
    });

    testWidgets('yatay telefonda ve yatay tablette solda', (tester) async {
      for (final size in const [phoneLandscape, tablet10Landscape]) {
        await pumpApp(tester, size, const MainLayout());
        expect(find.byType(NavigationRail), findsOneWidget, reason: sizeName(size));
        expect(find.byType(NavigationBar), findsNothing, reason: sizeName(size));
      }
    });

    testWidgets('ekran dönünce seçili sekme ve sayfaların durumu korunur', (tester) async {
      await pumpApp(tester, const Size(390, 844), const MainLayout());
      await tester.tap(find.text('Odak'));
      await tester.pump();
      // Açılmış ama görünmeyen sekmeler de kurulu (IndexedStack); bulucu onları da görsün
      final focusPage = find.byType(FocusPage, skipOffstage: false);
      final homePage = find.byType(HomePage, skipOffstage: false);
      final focusState = tester.state(focusPage);
      final homeState = tester.state(homePage);

      tester.view.physicalSize = phoneLandscape;
      await tester.pump();
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(FocusPage), findsOneWidget); // görünen sekme hâlâ Odak
      expect(identical(tester.state(focusPage), focusState), isTrue);
      expect(identical(tester.state(homePage), homeState), isTrue);
    });
  });

  testWidgets('klavye açıkken arama sonuçları ve "Tekrar et" görünür kalır', (tester) async {
    const keyboard = 370.0;
    for (final size in const [Size(390, 844), tablet10Landscape]) {
      await pumpApp(tester, size, MainLayout(key: ValueKey(size), initialIndex: MainLayout.libraryTab));
      await tester.tap(find.byTooltip('Ara'));
      await tester.pump();
      tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
      await tester.enterText(find.byType(TextField), 'turev');
      await tester.pumpAndSettle();

      expect(find.byTooltip('Soru seçenekleri').hitTestable(), findsWidgets, reason: sizeName(size));
      final review = tester.getRect(find.textContaining('Tekrar et ('));
      expect(review.top, greaterThan(kToolbarHeight), reason: sizeName(size));
      expect(review.bottom, lessThanOrEqualTo(size.height - keyboard), reason: sizeName(size));
      tester.view.resetViewInsets();
    }
  });

  testWidgets('Kütüphane\'de "Tekrar et" yüzmez, hiçbir kartın üstüne binmez', (tester) async {
    for (final size in const [Size(360, 640), Size(390, 844), tablet10, phoneLandscape]) {
      await pumpApp(tester, size, MainLayout(key: ValueKey(size), initialIndex: MainLayout.libraryTab));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsNothing, reason: sizeName(size));

      final review = tester.getRect(find.ancestor(
        of: find.textContaining('Tekrar et ('),
        matching: find.bySubtype<ButtonStyleButton>(),
      ));
      final cards = find.ancestor(of: find.byTooltip('Soru seçenekleri'), matching: find.byType(AnimatedContainer));
      expect(cards, findsWidgets, reason: sizeName(size));
      for (var i = 0; i < cards.evaluate().length; i++) {
        expect(review.overlaps(tester.getRect(cards.at(i))), isFalse, reason: '${sizeName(size)} kart $i');
      }
    }
  });

  group('geri tuşu ve sekmeler', () {
    testWidgets('yeni sekme kısa bir solmayla gelir; animasyonlar kapalıysa hemen', (tester) async {
      double opacity() => tester
          .widget<FadeTransition>(find.ancestor(of: find.byType(IndexedStack), matching: find.byType(FadeTransition)).first)
          .opacity
          .value;
      for (final reduce in [false, true]) {
        await pumpApp(
          tester,
          const Size(390, 844),
          Builder(
            key: ValueKey(reduce),
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
              child: const MainLayout(),
            ),
          ),
        );
        expect(opacity(), 1.0);
        await tester.tap(find.text('Kütüphane'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byType(AllQuestionsPage), findsOneWidget);
        if (reduce) {
          expect(opacity(), 1.0);
        } else {
          expect(opacity(), allOf(greaterThan(0.0), lessThan(1.0)));
        }
        await tester.pumpAndSettle();
        expect(opacity(), 1.0);
      }
    });

    testWidgets('sekme ilk açıldığında kurulur', (tester) async {
      await pumpApp(tester, const Size(390, 844), const MainLayout());
      expect(find.byType(AllQuestionsPage, skipOffstage: false), findsNothing);
      await tester.tap(find.text('Kütüphane'));
      await tester.pump();
      expect(find.byType(AllQuestionsPage), findsOneWidget);
    });

    testWidgets('kütüphanede önce seçimi kapatır, sonra Bugün\'e döner, oradan çıkışı sorar', (tester) async {
      await pumpApp(tester, const Size(390, 844), const MainLayout());
      await tester.tap(find.text('Kütüphane'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seç'));
      await tester.pump();
      expect(find.text('0 Soru Seçildi'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('0 Soru Seçildi'), findsNothing);
      expect(find.byType(AllQuestionsPage), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AllQuestionsPage), findsNothing); // artık görünmüyor
      expect(find.byType(HomePage), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Uygulamadan çıkılsın mı?'), findsOneWidget);
    });

    testWidgets('odakta açık karalama kâğıdını kapatır, sekmede kalır', (tester) async {
      await pumpApp(tester, const Size(390, 844), const MainLayout(initialIndex: MainLayout.focusTab));
      await tester.tap(find.byTooltip('Karalama kağıdı'));
      await tester.pump();
      expect(find.text('Temizle'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Temizle'), findsNothing);
      expect(find.byType(FocusPage), findsOneWidget);
    });

    testWidgets('Ayarlar Bugün ve Ormanım üst çubuğundan açılır', (tester) async {
      for (final tab in [MainLayout.todayTab, MainLayout.forestTab]) {
        await pumpApp(tester, const Size(390, 844), MainLayout(key: ValueKey(tab), initialIndex: tab));
        await tester.tap(find.byTooltip('Ayarlar'));
        await tester.pumpAndSettle();
        expect(find.byType(SettingsPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    });
  });

  group('"Soru ekle" gezinme çubuğunun ortasında', () {
    testWidgets('Bugün sayfasında içeriği örten yüzen düğme yok', (tester) async {
      for (final size in const [Size(390, 844), tablet10]) {
        await pumpApp(tester, size, const HomePage());
        expect(find.byType(FloatingActionButton), findsNothing, reason: sizeName(size));
      }
    });

    testWidgets('Kütüphane ile Odak arasında; sekme değiştirmeden soru ekleme sayfasını açar', (tester) async {
      // Alt çubuk (dikey telefon, dikey tablet) ve yan çubuk (yatay telefon)
      for (final size in const [Size(390, 844), tablet10, phoneLandscape]) {
        await pumpApp(tester, size, MainLayout(key: ValueKey(size), initialIndex: MainLayout.libraryTab));
        // Sayfa başlığı da "Kütüphane"; etiketler yalnızca çubukta aranır
        final nav = find.byWidgetPredicate((w) => w is NavigationBar || w is NavigationRail);
        Finder label(String text) => find.descendant(of: nav, matching: find.text(text));
        final add = label('Soru ekle');
        expect(add, findsOneWidget, reason: sizeName(size));
        final vertical = size.height > size.width;
        double along(Finder f) => vertical ? tester.getCenter(f).dx : tester.getCenter(f).dy;
        expect(along(add), greaterThan(along(label('Kütüphane'))), reason: sizeName(size));
        expect(along(add), lessThan(along(label('Odak'))), reason: sizeName(size));

        await tester.tap(add);
        await tester.pumpAndSettle();
        expect(find.byType(AddQuestionPage), findsOneWidget, reason: sizeName(size));

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(AddQuestionPage), findsNothing, reason: sizeName(size));
        expect(find.byType(AllQuestionsPage), findsOneWidget, reason: sizeName(size)); // hâlâ Kütüphane
        expect(find.byType(HomePage), findsNothing, reason: sizeName(size));
      }
    });
  });

  group('Kütüphane ızgarası', () {
    // Sırayla eklenen sorular: aynı satırdaysa üst kenarları aynı hizada
    bool sameRow(WidgetTester tester, String a, String b) =>
        tester.getTopLeft(find.text(a).first).dy == tester.getTopLeft(find.text(b).first).dy;

    testWidgets('telefonda 2 sütun', (tester) async {
      await pumpApp(tester, const Size(390, 844), const AllQuestionsPage());
      expect(sameRow(tester, 'Türev', 'Newton yasaları'), isTrue);
      expect(sameRow(tester, 'Newton yasaları', 'Mol kavramı'), isFalse);
    });

    testWidgets('10" tablette en az 3 sütun', (tester) async {
      await pumpApp(tester, tablet10, const AllQuestionsPage());
      expect(sameRow(tester, 'Türev', 'Mol kavramı'), isTrue);
    });

    testWidgets('yatay telefonda filtreler ızgarayla birlikte kayar', (tester) async {
      await pumpApp(tester, phoneLandscape, const AllQuestionsPage());
      // Aktif / Arşiv geçişi sabit kalsaydı kaydırınca yerinde dururdu
      final toggle = find.textContaining('Aktif', skipOffstage: false);
      final top = tester.getTopLeft(toggle).dy;
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -150));
      await tester.pump();
      expect(tester.getTopLeft(toggle).dy, lessThan(top - 100));
      expect(tester.takeException(), isNull);
    });
  });

  group('tekrar ekranı', () {
    testWidgets('dikey tablette kart en fazla 600 genişlikte, düğmeler altta', (tester) async {
      await pumpApp(tester, tablet10, ReviewPage(questions: sampleQuestions()));
      expect(tester.getSize(find.byType(CardSwiper)).width, lessThanOrEqualTo(600));
      final card = tester.getRect(find.byType(CardSwiper));
      expect(tester.getTopLeft(find.text('Zor\n(Sola)')).dy, greaterThan(card.bottom - 1));
    });

    for (final size in const [phoneLandscape, tablet10Landscape]) {
      testWidgets('yatayda (${sizeName(size)}) düğmeler kartın sağında, bilgiler fotoğrafın yanında', (tester) async {
        await pumpApp(tester, size, ReviewPage(questions: sampleQuestions()));
        final card = tester.getRect(find.byType(CardSwiper));
        expect(tester.getTopLeft(find.text('Zor\n(Sola)')).dx, greaterThan(card.right - 1));
        // Konu başlığı kartın sağ yarısında: bilgiler fotoğrafın altında değil yanında
        expect(tester.getTopLeft(find.text('Türev').first).dx, greaterThan(card.center.dx));
        expect(tester.takeException(), isNull);
      });
    }
  });

  // Yatay ekranda halka solda, kontroller sağda: başlat düğmesi kaydırmadan görünür
  for (final size in const [phoneLandscape, tablet10Landscape]) {
    testWidgets('odak ekranında başlat düğmesi ${sizeName(size)} ekranda görünür', (tester) async {
      await pumpApp(tester, size, const FocusPage());
      final button = tester.getRect(find.text('Odaklanmaya başla'));
      expect(button.bottom, lessThanOrEqualTo(size.height));
      expect(button.left, greaterThan(tester.getRect(find.text('25:00')).right));
    });
  }

  testWidgets('günlük karşılama yatay telefonda taşmaz, "Başla" görünür', (tester) async {
    final today = DateTime.now();
    SharedPreferences.setMockInitialValues({
      'selectedExam': 'YKS',
      'currentStreak': 4,
      'lastLoginDate': DateTime(today.year, today.month, today.day).toIso8601String(),
    });
    tester.view.physicalSize = phoneLandscape;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => QuestionProvider()..loadUserExam(),
      child: const MaterialApp(home: ZenIntroPage(next: SizedBox(), showDailyWelcome: true)),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Başla'), findsOneWidget);
    expect(tester.getRect(find.text('Başla')).bottom, lessThanOrEqualTo(phoneLandscape.height));
  });

  test('isWideLandscape: yatay ve en az 600 genişlik', () {
    expect(isWideLandscape(const Size(390, 844)), isFalse);
    expect(isWideLandscape(tablet10), isFalse);
    expect(isWideLandscape(phoneLandscape), isTrue);
    expect(isWideLandscape(tablet10Landscape), isTrue);
    expect(isWideLandscape(const Size(560, 320)), isFalse); // dar pencere (bölünmüş ekran)
  });

  group('yuvarlak köşeler temada', () {
    setUp(() => SharedPreferences.setMockInitialValues({})); // ThemeProvider tercihi okur

    for (final dark in [false, true]) {
      test(dark ? 'koyu tema' : 'açık tema', () {
        final provider = ThemeProvider();
        final theme = dark ? provider.darkTheme : provider.lightTheme;
        final md = BorderRadius.circular(16);
        expect((theme.inputDecorationTheme.border as OutlineInputBorder).borderRadius, md);
        expect((theme.inputDecorationTheme.enabledBorder as OutlineInputBorder).borderRadius, md);
        expect(theme.inputDecorationTheme.filled, isTrue);
        expect((theme.popupMenuTheme.shape as RoundedRectangleBorder).borderRadius, md);
        expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
        expect((theme.snackBarTheme.shape as RoundedRectangleBorder).borderRadius, md);
        expect((theme.dialogTheme.shape as RoundedRectangleBorder).borderRadius, BorderRadius.circular(24));
        expect(theme.chipTheme.shape, isA<StadiumBorder>());
      });
    }
  });

  group('renk okunabilirliği', () {
    setUp(() => SharedPreferences.setMockInitialValues({})); // ThemeProvider tercihi okur

    double contrast(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
    }

    test('koyu temada yeşil yazı ve ikincil yazı her kartta en az 4,5:1', () {
      final theme = ThemeProvider().darkTheme;
      final scheme = theme.colorScheme;
      final surfaces = [
        theme.scaffoldBackgroundColor,
        theme.cardColor,
        scheme.surfaceContainer,
        scheme.surfaceContainerHigh,
        scheme.surfaceContainerHighest,
      ];
      for (final surface in surfaces) {
        expect(contrast(scheme.primary, surface), greaterThanOrEqualTo(4.5), reason: 'primary / $surface');
        expect(contrast(scheme.onSurfaceVariant, surface), greaterThanOrEqualTo(4.5), reason: 'onSurfaceVariant / $surface');
        // Koyu zeminde ince yazı dağılır: gövde metni bir kademe kalın
        expect(theme.textTheme.bodyMedium!.fontWeight, FontWeight.w500);
      }
      expect(contrast(scheme.primary, scheme.onPrimary), greaterThanOrEqualTo(4.5)); // dolgulu düğme yazısı
    });

    test('kenarlıklar siyah değil, yine de zeminden ayrışır', () {
      for (final theme in [ThemeProvider().lightTheme, ThemeProvider().darkTheme]) {
        final outline = theme.colorScheme.outline;
        expect(outline, isNot(Colors.black));
        expect(theme.colorScheme.outlineVariant, isNot(Colors.black));
        expect(contrast(outline, theme.cardColor), greaterThanOrEqualTo(3.0), reason: '${theme.brightness}');
      }
    });

    // Ekranda çizilen renkler (varsayılanlar dahil), temadaki tanımlar değil
    double snackBarContrast(WidgetTester tester, Finder message) {
      final background = tester
          .widget<Material>(find.descendant(of: find.byType(SnackBar), matching: find.byType(Material)).first)
          .color!;
      final text =
          tester.widget<RichText>(find.descendant(of: message, matching: find.byType(RichText))).text.style!.color!;
      return contrast(Color.alphaBlend(text, background), background);
    }

    for (final dark in [false, true]) {
      testWidgets('silme bildirimi ve "Geri al" ${dark ? 'koyu' : 'açık'} temada okunur', (tester) async {
        await pumpApp(tester, const Size(390, 844), const AllQuestionsPage(),
            dark: dark, questionProvider: _NoHardDeleteProvider());
        await deleteFirstQuestion(tester);
        for (final label in ['Soru silindi.', 'Geri al']) {
          expect(snackBarContrast(tester, find.text(label)), greaterThanOrEqualTo(4.5), reason: label);
        }
        // Bildirimi kapatan 4 saniyelik zamanlayıcı test bitmeden çalışsın
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
      });
    }
  });

  group('yüzen SnackBar', () {
    Future<double> snackBarWidth(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeProvider().lightTheme,
        builder: withAdaptiveSnackBars,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Soru kaydedildi.'))),
              child: const Text('göster'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('göster'));
      await tester.pumpAndSettle();
      return tester.getSize(find.descendant(of: find.byType(SnackBar), matching: find.byType(Material)).first).width;
    }

    testWidgets('dikey telefonda ekran genişliğinde', (tester) async {
      expect(await snackBarWidth(tester, const Size(390, 844)), 390 - 30);
    });

    testWidgets('tablette ve yatay telefonda ortada, sınırlı genişlikte', (tester) async {
      for (final size in [tablet10Landscape, phoneLandscape]) {
        expect(await snackBarWidth(tester, size), kSnackBarWidth);
        final rect = tester.getRect(find.descendant(of: find.byType(SnackBar), matching: find.byType(Material)).first);
        expect(rect.center.dx, closeTo(size.width / 2, 1));
      }
    });
  });

  group('silme bildiriminin süresi', () {
    testWidgets('art arda silmede ikinci bildirim kendi süresi dolana kadar kalır', (tester) async {
      await pumpApp(tester, const Size(390, 844), const AllQuestionsPage(),
          questionProvider: _NoHardDeleteProvider());
      await deleteFirstQuestion(tester);
      await tester.pump(const Duration(milliseconds: 1500));
      await deleteFirstQuestion(tester);
      // İlk silmenin 4 saniyesi bu arada doluyor, ikincininki dolmuyor
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Geri al'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Geri al'), findsNothing);
    });

    testWidgets('geri alınca soru döner, sonraki bildirim erken kapanmaz', (tester) async {
      final provider = await pumpApp(tester, const Size(390, 844), const AllQuestionsPage(),
          questionProvider: _NoHardDeleteProvider());
      await deleteFirstQuestion(tester);
      expect(provider.allQuestions, hasLength(7));
      await tester.tap(find.text('Geri al'));
      await tester.pumpAndSettle();
      expect(provider.allQuestions, hasLength(8));
      ScaffoldMessenger.of(tester.element(find.byType(AllQuestionsPage)))
          .showSnackBar(const SnackBar(content: Text('Soru güncellendi.'), duration: Duration(seconds: 10)));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Soru güncellendi.'), findsOneWidget);
    });
  });

  testWidgets('soru eklemede Ders listesi yuvarlak açılır, alanlar çerçeveli', (tester) async {
    await pumpApp(tester, const Size(390, 844), const AddQuestionPage());
    final dropdown = tester.widget<DropdownButton<String>>(find.byType(DropdownButton<String>));
    expect(dropdown.borderRadius, BorderRadius.circular(16));
    // Ders ve Konu da Not ve Etiket gibi temadaki çerçeveyi kullanır (alt çizgi değil)
    final decorators = tester.widgetList<InputDecorator>(find.byType(InputDecorator));
    final theme = Theme.of(tester.element(find.byType(AddQuestionPage)));
    for (final decorator in decorators) {
      final decoration = decorator.decoration.applyDefaults(theme.inputDecorationTheme);
      expect(decoration.enabledBorder, isA<OutlineInputBorder>());
    }
  });
}
