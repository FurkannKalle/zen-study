import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/providers/streak_provider.dart';
import 'package:soru_takip_uygulamasi/screens/review/review_page.dart';
import 'package:soru_takip_uygulamasi/services/stats_service.dart';
import 'package:sqflite/sqflite.dart';

final String dueDate = DateTime.now().subtract(const Duration(hours: 1)).toIso8601String();

Question question(int id, {int interval = 3, int reviewCount = 1}) => Question(
      id: id,
      imagePath: '/yok/soru_$id.jpg',
      subject: 'Matematik',
      topic: 'Konu $id',
      exam: 'YKS',
      nextReviewDate: dueDate,
      createdAt: DateTime(2026, 10, 1),
      interval: interval,
      reviewCount: reviewCount,
    );

void main() {
  late QuestionProvider questions;
  late StreakProvider streak;

  // Masaüstünde çalışan testte eklentiler kendini kaydetmez
  setUpAll(() {
    databaseFactory = databaseFactorySqflitePlugin;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
  });

  setUp(() async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // Veritabanı eklentisi testte yok: kayıtlar başarılı sayılır, durum provider'dan okunur
    messenger.setMockMethodCallHandler(const MethodChannel('com.tekartik.sqflite'), (call) async {
      return switch (call.method) {
        'getDatabasesPath' => '.',
        'openDatabase' => 1,
        'query' => [
            {'user_version': 8},
          ],
        'update' || 'insert' => 1,
        _ => null,
      };
    });
    for (final channel in const ['home_widget', 'dexterous.com/flutter/local_notifications']) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), (call) async => null);
    }
    final now = DateTime.now();
    SharedPreferences.setMockInitialValues({
      'selectedExam': 'YKS',
      'currentStreak': 4,
      'lastLoginDate': DateTime(now.year, now.month, now.day - 1).toIso8601String(),
      'notifications_enabled': false, // bildirim kurmak saat dilimi ister; bu testin konusu değil
    });
    await StatsService.instance.reload();
  });

  Future<void> pumpReview(WidgetTester tester, List<Question> deck, {bool reduceMotion = false}) async {
    questions = QuestionProvider()..setQuestionsForTest(all: List.of(deck), due: List.of(deck), loaded: true);
    streak = StreakProvider();
    await tester.runAsync(() => streak.refresh(null));
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: questions),
        ChangeNotifierProvider.value(value: streak),
      ],
      child: MaterialApp(
        // Sistemde "Animasyonları kaldır" açık gibi
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: ReviewPage(questions: deck),
      ),
    ));
    await tester.pump();
  }

  // Kayıt gerçek zaman uyumsuz işlerle biter; kart animasyonu ise test saatiyle
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await settle(tester);
  }

  final undo = find.byTooltip('Son işaretlemeyi geri al');
  final hard = find.text('Zor\n(Sola)');
  final easy = find.text('Kolay\n(Sağa)');
  bool canUndo(WidgetTester tester) =>
      tester.widget<IconButton>(find.ancestor(of: find.byIcon(Icons.undo), matching: find.byType(IconButton))).onPressed != null;

  testWidgets('geri al: soru, bugünkü liste ve seri önceki haline döner, kart desteye gelir', (tester) async {
    await pumpReview(tester, [question(1), question(2), question(3)]);
    expect(canUndo(tester), isFalse);

    await tapAndSettle(tester, hard);
    expect(find.text('2 / 3'), findsOneWidget);
    expect((questions.questionById(1)!.interval, questions.questionById(1)!.reviewCount), (1, 2));
    expect(questions.dueQuestions.map((q) => q.id), isNot(contains(1)));
    expect(streak.currentStreak, 5);

    await tapAndSettle(tester, undo);
    expect(find.text('1 / 3'), findsOneWidget);
    final restored = questions.questionById(1)!;
    expect((restored.interval, restored.reviewCount, restored.nextReviewDate), (3, 1, dueDate));
    expect(questions.dueQuestions.map((q) => q.id), contains(1));
    expect(streak.currentStreak, 4);
    expect(canUndo(tester), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deste bitince de geri alınır; sonraki geri alma bir önceki karta gider', (tester) async {
    await pumpReview(tester, [question(1), question(2)]);
    await tapAndSettle(tester, hard);
    await tapAndSettle(tester, easy);
    expect(find.text('Oturum tamamlandı'), findsOneWidget);
    expect(find.text('2 soru tekrar edildi'), findsOneWidget);

    await tapAndSettle(tester, undo);
    expect(find.text('Oturum tamamlandı'), findsNothing);
    expect(find.text('2 / 2'), findsOneWidget);
    expect(questions.questionById(2)!.interval, 3);

    await tapAndSettle(tester, undo);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(questions.questionById(1)!.interval, 3);

    // Yeniden işaretlenince özet doğru sayar
    await tapAndSettle(tester, easy);
    await tapAndSettle(tester, easy);
    expect(find.text('Oturum tamamlandı'), findsOneWidget);
    expect(find.text('2 soru tekrar edildi'), findsOneWidget);
    expect(find.textContaining('Zor işaretlediğin'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"artık biliyorum" bildirimindeki Geri al kartı desteye döndürür', (tester) async {
    await pumpReview(tester, [question(1), question(2)]);
    await tapAndSettle(tester, find.text('Bu soruyu artık biliyorum'));
    expect(questions.questionById(1)!.isLearned, 1);
    expect(find.text('2 / 2'), findsOneWidget);

    await tapAndSettle(tester, find.text('Geri al'));
    expect(questions.questionById(1)!.isLearned, 0);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(streak.currentStreak, 4);
  });

  testWidgets('öneriyle arşivlenen soru tek geri almayla işaretlemeden önceki haline döner', (tester) async {
    await pumpReview(tester, [question(1, interval: 7, reviewCount: 2), question(2)]);
    await tapAndSettle(tester, easy);
    await tapAndSettle(tester, find.text('Arşivle'));
    expect(questions.questionById(1)!.isLearned, 1);

    await tapAndSettle(tester, undo);
    final restored = questions.questionById(1)!;
    expect((restored.isLearned, restored.interval, restored.reviewCount), (0, 7, 2));

    await tapAndSettle(tester, hard);
    await tapAndSettle(tester, hard);
    expect(find.text('Oturum tamamlandı'), findsOneWidget);
    expect(find.textContaining('arşive kaldırıldı'), findsNothing);
  });

  testWidgets('kartta sorunun tamamı görünür (kırpılmaz)', (tester) async {
    await pumpReview(tester, [question(1)]);
    expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
  });

  testWidgets('geri tuşu önce karalama kâğıdını kapatır; çizim aynı soruda durur, sonrakinde temizlenir', (tester) async {
    await pumpReview(tester, [question(1), question(2)]);
    final scratchpad = find.byTooltip('Karalama kağıdı');
    bool hasDrawing() => tester.widget<TextButton>(find.ancestor(of: find.text('Temizle'), matching: find.bySubtype<TextButton>())).onPressed != null;

    await tester.tap(scratchpad);
    await tester.pump();
    expect(hasDrawing(), isFalse);
    await tester.dragFrom(const Offset(150, 500), const Offset(80, 60));
    await tester.pump();
    expect(hasDrawing(), isTrue);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Temizle'), findsNothing);
    expect(find.byType(ReviewPage), findsOneWidget);

    await tester.tap(scratchpad);
    await tester.pump();
    expect(hasDrawing(), isTrue);
    await tester.tap(find.text('Geri al'));
    await tester.pump();
    expect(hasDrawing(), isFalse);

    await tester.dragFrom(const Offset(150, 500), const Offset(80, 60));
    await tester.tap(find.byTooltip('Kapat'));
    await tester.pump();
    await tapAndSettle(tester, hard);
    await tester.tap(scratchpad);
    await tester.pump();
    expect(hasDrawing(), isFalse);
  });

  group('özetin girişi', () {
    final summaryTitle = find.text('Oturum tamamlandı');
    Finder count(String value) => find.descendant(of: find.byType(CircleAvatar), matching: find.text(value));

    /// Son kart gidince özetin göründüğü ilk kare; görünürlüğü (en saydam ata) ve Zor sayısı
    Future<(double, bool)> firstSummaryFrame(WidgetTester tester) async {
      await tester.tap(easy);
      for (var i = 0; i < 60 && summaryTitle.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final opacities = [
        for (final o in tester.widgetList<Opacity>(find.ancestor(of: summaryTitle, matching: find.byType(Opacity)))) o.opacity,
        for (final f in tester.widgetList<FadeTransition>(find.ancestor(of: summaryTitle, matching: find.byType(FadeTransition))))
          f.opacity.value,
      ];
      final visible = opacities.fold(1.0, (a, b) => a < b ? a : b);
      final hardCounted = count('1').evaluate().length == 2; // Zor 1, Kolay 1
      await settle(tester);
      return (visible, hardCounted);
    }

    testWidgets('sırayla belirir, sayılar sıfırdan son değerine sayar', (tester) async {
      await pumpReview(tester, [question(1), question(2)]);
      await tapAndSettle(tester, hard);
      final (visible, counted) = await firstSummaryFrame(tester);
      expect(visible, lessThan(1.0)); // ilk karede henüz belirmemiş
      expect(counted, isFalse);
      expect(count('1'), findsNWidgets(2)); // animasyon bitince Zor 1, Kolay 1
      expect(count('0'), findsOneWidget); // Orta 0
    });

    testWidgets('animasyonlar kapalıyken ilk karede tam görünür', (tester) async {
      await pumpReview(tester, [question(1), question(2)], reduceMotion: true);
      await tapAndSettle(tester, hard);
      final (visible, counted) = await firstSummaryFrame(tester);
      expect(visible, 1.0);
      expect(counted, isTrue);
    });
  });
}
