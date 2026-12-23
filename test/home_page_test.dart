import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/providers/streak_provider.dart';
import 'package:soru_takip_uygulamasi/providers/theme_provider.dart';
import 'package:soru_takip_uygulamasi/screens/home/home_page.dart';
import 'package:soru_takip_uygulamasi/services/focus_service.dart';
import 'package:soru_takip_uygulamasi/services/stats_service.dart';

void main() {
  setUpAll(() async {
    // Gerçek cihaz genişlikleri için uygulamanın yazı tipi (testin varsayılan yazı tipi her harfi kare çizer)
    final quicksand = FontLoader('Quicksand');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
    }
    await quicksand.load();
    // Tekil servisler: ilk kez bir testin sahte saatinde oluşurlarsa sonraki testlerde hiç bitmezler
    SharedPreferences.setMockInitialValues({});
    await StatsService.instance.reload();
    await FocusService.sessionRestored;
  });

  // Kartın zemin rengi ListTile'ın dokunma dalgasını örtüyordu (Flutter bunu hata olarak raporlar)
  testWidgets('bugünün soru kartları hatasız çizilir ve dokunma dalgası görünür', (tester) async {
    SharedPreferences.setMockInitialValues({'selectedExam': 'YKS'});
    tester.view.physicalSize = const Size(360, 2000); // kartlar ilk ekranın altında; hepsi çizilsin
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final due = [
      for (var i = 1; i <= 3; i++)
        Question(
          id: i,
          imagePath: '/yok/soru_$i.jpg',
          subject: 'Fizik',
          topic: 'Konu $i',
          exam: 'YKS',
          nextReviewDate: DateTime.now().subtract(const Duration(hours: 1)).toIso8601String(),
          createdAt: DateTime(2026, 10, 1),
        ),
    ];
    final provider = QuestionProvider()..setQuestionsForTest(all: due, due: due, loaded: true);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: provider),
        ChangeNotifierProvider(create: (_) => StreakProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: MaterialApp(theme: ThemeData(fontFamily: 'Quicksand'), home: const HomePage()),
    ));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(ListTile), findsWidgets);
    // Kartın rengi ListTile'ın kendi Material'ında
    final tile = find.byType(ListTile).first;
    final material = tester.widget<Material>(find.ancestor(of: tile, matching: find.byType(Material)).first);
    expect(material.color, isNot(Colors.transparent));
  });

  Question due(int i) => Question(
        id: i,
        imagePath: '/yok/soru_$i.jpg',
        subject: 'Fizik',
        topic: 'Konu $i',
        exam: 'YKS',
        nextReviewDate: DateTime.now().subtract(Duration(days: i)).toIso8601String(),
        createdAt: DateTime(2026, 10, 1),
      );

  Future<QuestionProvider> pumpHome(
    WidgetTester tester,
    List<Question> all,
    List<Question> dueQuestions, {
    Widget Function(Widget home)? wrap,
  }) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('home_widget'), (call) async => null);
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final provider = QuestionProvider()..setQuestionsForTest(all: all, due: dueQuestions, loaded: true);
    var streakReady = false;
    final streak = StreakProvider()..addListener(() => streakReady = true);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: provider),
        ChangeNotifierProvider(create: (_) => streak),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: MaterialApp(theme: ThemeData(fontFamily: 'Quicksand'), home: wrap?.call(const HomePage()) ?? const HomePage()),
    ));
    // Seri, test saatinin dışında yüklenen servisi bekler: hesaplandığını bildirene kadar gerçek zaman ilerlesin
    for (var i = 0; i < 200 && !streakReady; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump();
    }
    expect(streakReady, isTrue);
    await tester.pumpAndSettle();
    return provider;
  }

  testWidgets('bugünün tekrarı en üstte; ilk üç soru görünür, gerisi açılır', (tester) async {
    SharedPreferences.setMockInitialValues({'selectedExam': 'YKS'});
    final questions = [for (var i = 1; i <= 5; i++) due(i)];
    await pumpHome(tester, questions, questions);

    expect(find.text('5 soru'), findsOneWidget);
    expect(tester.getTopLeft(find.text('5 soru')).dy, lessThan(tester.getTopLeft(find.text('Bu Hafta')).dy));
    expect(find.text('Konu 3'), findsOneWidget);
    expect(find.text('Konu 4'), findsNothing);
    expect(find.text('Yeni · 2 gün gecikti'), findsOneWidget);

    await tester.tap(find.text('Tümünü göster (5)'));
    await tester.pumpAndSettle();
    expect(find.text('Konu 5'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bekleyen tekrar yokken seri korunur ve kuralı söylenir', (tester) async {
    final now = DateTime.now();
    SharedPreferences.setMockInitialValues({
      'selectedExam': 'YKS',
      'currentStreak': 6,
      'lastLoginDate': DateTime(now.year, now.month, now.day - 3).toIso8601String(),
    });
    final later = Question(
      id: 1,
      imagePath: '/yok/soru.jpg',
      subject: 'Fizik',
      topic: 'Optik',
      exam: 'YKS',
      nextReviewDate: now.add(const Duration(days: 2)).toIso8601String(),
      createdAt: DateTime(2026, 10, 1),
    );
    await pumpHome(tester, [later], []);
    expect(find.text('Bugünlük tekrarların bitti'), findsOneWidget);
    expect(find.text('6 gün'), findsOneWidget);
    expect(find.text('Bugün bekleyen tekrarın yok, serin korunuyor.'), findsOneWidget);
  });

  testWidgets('uygulamayı açmak seriyi uzatmaz; kaçırılan gün sıfırlar', (tester) async {
    final now = DateTime.now();
    SharedPreferences.setMockInitialValues({
      'selectedExam': 'YKS',
      'currentStreak': 6,
      'lastLoginDate': DateTime(now.year, now.month, now.day - 3).toIso8601String(),
    });
    await pumpHome(tester, [due(5)], [due(5)]);
    expect(find.text('Bir tekrar yap ya da bir odak seansı bitir, serin başlasın.'), findsOneWidget);
    expect(find.text('6 gün'), findsNothing);
  });

  testWidgets('animasyonlar kapalıyken kart türü değişince boy anında değişir, hata vermez', (tester) async {
    SharedPreferences.setMockInitialValues({'selectedExam': 'YKS', 'notifications_enabled': false});
    final provider = await pumpHome(
      tester,
      [due(1)],
      [due(1)],
      wrap: (home) => Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: home,
        ),
      ),
    );
    expect(find.text('1 soru'), findsOneWidget);

    // Son tekrar bitti: bekleyen kart yerini daha kısa "bitti" kartına bırakır
    provider.setQuestionsForTest(all: [due(1)]);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('1 soru'), findsNothing);
  });

  testWidgets('bugünün dairesi tekrar ekranı açıkken beklemede kalır, sayfa görününce dolar', (tester) async {
    SharedPreferences.setMockInitialValues({'selectedExam': 'YKS', 'notifications_enabled': false});
    // Üstte tekrar ekranı açıkken alttaki sayfanın animasyonları durur (TickerMode kapalı)
    final visible = ValueNotifier(true);
    await pumpHome(
      tester,
      [due(1)],
      [due(1)],
      wrap: (home) => ValueListenableBuilder<bool>(
        valueListenable: visible,
        builder: (context, enabled, child) => TickerMode(enabled: enabled, child: child!),
        child: home,
      ),
    );
    final check = find.byIcon(Icons.check);
    expect(check, findsNothing); // bu hafta henüz etkinlik yok

    visible.value = false;
    await tester.pump();
    final streak = Provider.of<StreakProvider>(tester.element(find.byType(HomePage)), listen: false);
    await tester.runAsync(streak.incrementDailyReview);
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump();
    }
    expect(check, findsNothing); // gizliyken dolmadı

    visible.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(check, findsNothing); // tekrar ekranı kapanırken bekler
    await tester.pump(const Duration(milliseconds: 600));
    expect(check, findsOneWidget);
    expect(find.text('Bugün seriye eklendi.'), findsOneWidget);
  });
}
