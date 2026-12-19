import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/core/constants.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/streak_provider.dart';
import 'package:soru_takip_uygulamasi/screens/review/review_page.dart';
import 'package:soru_takip_uygulamasi/screens/splash/zen_intro_page.dart';

void main() {
  group('yardımcı hesaplar', () {
    final now = DateTime(2026, 10, 14, 9, 30);

    test('günlük karşılama günde bir kez', () {
      expect(shouldShowDailyWelcome(null, now), isTrue);
      expect(shouldShowDailyWelcome('2026-10-13', now), isTrue);
      expect(shouldShowDailyWelcome('2026-10-14', now), isFalse);
    });

    test('sınava kalan gün', () {
      expect(daysUntil(DateTime(2026, 10, 24), now), 10);
      expect(daysUntil(DateTime(2026, 10, 14), now), 0);
      expect(daysUntil(DateTime(2026, 10, 1), now), isNull); // geçmiş sınav
      expect(daysUntil(null, now), isNull);
    });

    test('saate göre selam', () {
      expect(greetingFor(DateTime(2026, 1, 1, 8)), contains('Günaydın'));
      expect(greetingFor(DateTime(2026, 1, 1, 14)), contains('İyi günler'));
      expect(greetingFor(DateTime(2026, 1, 1, 20)), contains('İyi akşamlar'));
      expect(greetingFor(DateTime(2026, 1, 1, 2)), contains('İyi geceler'));
    });

    test('seri: bekleyen tekrar yoksa arada geçen günler bozmaz, varsa sıfırlar', () {
      expect(readableStreak(5, '2026-10-14T00:00:00.000', now), 5);
      expect(readableStreak(5, '2026-10-11T00:00:00.000', now), 5);
      expect(readableStreak(5, '2026-10-11T00:00:00.000', now, earliestDue: DateTime(2026, 10, 10)), 0);
      expect(readableStreak(5, '2026-10-11T00:00:00.000', now, earliestDue: DateTime(2026, 10, 14)), 5);
      expect(readableStreak(5, null, now), 0);
      expect(readableStreak(5, 'bozuk', now), 0);
    });
  });

  group('ZenIntroPage', () {
    Widget wrap({required bool showDailyWelcome}) {
      return ChangeNotifierProvider(
        create: (_) => QuestionProvider(),
        child: MaterialApp(
          home: ZenIntroPage(
            showDailyWelcome: showDailyWelcome,
            next: const Scaffold(body: Text('ANA EKRAN')),
          ),
        ),
      );
    }

    setUp(() => SharedPreferences.setMockInitialValues({}));

    testWidgets('karşılama yoksa nefesten sonra doğrudan ana ekrana geçer', (tester) async {
      await tester.pumpWidget(wrap(showDailyWelcome: false));
      await tester.pumpAndSettle();

      expect(find.text('ANA EKRAN'), findsOneWidget);
    });

    testWidgets('dokunmak nefesi atlar', (tester) async {
      await tester.pumpWidget(wrap(showDailyWelcome: false));
      await tester.pump(const Duration(milliseconds: 100)); // nefes sürerken
      await tester.tapAt(const Offset(200, 300));
      await tester.pumpAndSettle();

      expect(find.text('ANA EKRAN'), findsOneWidget);
    });

    testWidgets('karşılama, sınav halkası ve seriyle küçük ekranda taşmaz', (tester) async {
      final today = DateTime.now();
      SharedPreferences.setMockInitialValues({
        'selectedExam': 'YKS',
        'currentStreak': 12,
        'lastLoginDate': DateTime(today.year, today.month, today.day).toIso8601String(),
      });
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(ChangeNotifierProvider(
        create: (_) => QuestionProvider()..loadUserExam(),
        child: const MaterialApp(
          home: ZenIntroPage(showDailyWelcome: true, next: Scaffold(body: Text('ANA EKRAN'))),
        ),
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('YKS sınavına'), findsOneWidget);
      expect(find.text('Serin 12 gün'), findsOneWidget);
    });

    testWidgets('bekleyen tekrar varsa ana düğme doğrudan tekrarı açar, geri dönünce ana ekran', (tester) async {
      final due = [
        Question(
          id: 1,
          imagePath: '/yok/soru.jpg',
          subject: 'Fizik',
          topic: 'Optik',
          exam: 'YKS',
          nextReviewDate: DateTime.now().toIso8601String(),
          createdAt: DateTime(2026, 10, 1),
        ),
      ];
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => QuestionProvider()..setQuestionsForTest(all: due, due: due, loaded: true)),
          ChangeNotifierProvider(create: (_) => StreakProvider()),
        ],
        child: const MaterialApp(home: ZenIntroPage(showDailyWelcome: true, next: Scaffold(body: Text('ANA EKRAN')))),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Bugün 1 tekrar var'), findsOneWidget);
      expect(find.text('Ana sayfaya geç'), findsOneWidget);

      await tester.tap(find.text('Tekrara başla'));
      await tester.pumpAndSettle();
      expect(find.byType(ReviewPage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('ANA EKRAN'), findsOneWidget);
    });

    testWidgets('günün ilk açılışında karşılama gösterir, "Başla" ile geçer ve günü kaydeder', (tester) async {
      await tester.pumpWidget(wrap(showDailyWelcome: true));
      await tester.pumpAndSettle();

      expect(find.text('Başla'), findsOneWidget);
      expect(find.text('ANA EKRAN'), findsNothing);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kLastWelcomeDatePref), DateTime.now().toIso8601String().substring(0, 10));

      await tester.tap(find.text('Başla'));
      await tester.pumpAndSettle();
      expect(find.text('ANA EKRAN'), findsOneWidget);
    });
  });
}
