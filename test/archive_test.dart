import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/providers/streak_provider.dart';
import 'package:soru_takip_uygulamasi/screens/all_questions/all_questions_page.dart';
import 'package:soru_takip_uygulamasi/screens/review/review_page.dart';

Question q(
  int id, {
  String subject = 'Matematik',
  int isLearned = 0,
  int interval = 1,
  int reviewCount = 0,
  String nextReviewDate = '2026-10-20T10:00:00.000',
}) {
  return Question(
    id: id,
    imagePath: '/yok/soru_$id.jpg',
    subject: subject,
    topic: 'Konu $id',
    exam: 'YKS',
    nextReviewDate: nextReviewDate,
    isLearned: isLearned,
    createdAt: DateTime(2026, 10, 1),
    interval: interval,
    reviewCount: reviewCount,
  );
}

void main() {
  final now = DateTime(2026, 10, 25, 12);

  group('isDueForReview', () {
    test('tarihi gelmiş aktif soru tekrar listesinde', () {
      expect(isDueForReview(q(1, nextReviewDate: '2026-10-25T11:59:00.000'), now), isTrue);
    });
    test('tarihi gelmemiş soru listede değil', () {
      expect(isDueForReview(q(1, nextReviewDate: '2026-10-26T09:00:00.000'), now), isFalse);
    });
    test('arşivdeki soru tarihi gelse de listede değil', () {
      expect(isDueForReview(q(1, isLearned: 1, nextReviewDate: '2026-10-01T09:00:00.000'), now), isFalse);
    });
  });

  group('shouldSuggestArchive (art arda ikinci Kolay)', () {
    test('önceki tekrar Kolay (7 gün) ve yine Kolay: önerilir', () {
      expect(shouldSuggestArchive(q(1, interval: 7, reviewCount: 2), 2), isTrue);
    });
    test('ilk kez Kolay: önerilmez', () {
      expect(shouldSuggestArchive(q(1, interval: 1, reviewCount: 0), 2), isFalse);
      expect(shouldSuggestArchive(q(1, interval: 3, reviewCount: 1), 2), isFalse); // önceki Orta
    });
    test('Zor ya da Orta işaretlenince önerilmez', () {
      expect(shouldSuggestArchive(q(1, interval: 7, reviewCount: 2), 0), isFalse);
      expect(shouldSuggestArchive(q(1, interval: 7, reviewCount: 2), 1), isFalse);
    });
  });

  test('libraryView aktif ve arşivi ayırır', () {
    final all = [q(1), q(2, isLearned: 1), q(3)];
    expect(libraryView(all, archived: false).map((e) => e.id), [1, 3]);
    expect(libraryView(all, archived: true).map((e) => e.id), [2]);
  });

  testWidgets('tekrar ekranı "Biliyorum" düğmesiyle küçük ekranda taşmaz', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // Gerçek cihaz genişlikleri için uygulamanın yazı tipi (testin varsayılan yazı tipi her harfi kare çizer)
    final quicksand = FontLoader('Quicksand');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
    }
    await quicksand.load();
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => QuestionProvider()),
        ChangeNotifierProvider(create: (_) => StreakProvider()),
      ],
      // Tema yazı tipini vermezsek yüklenen Quicksand kullanılmaz, metinler testin geniş yazı tipiyle ölçülür
      child: MaterialApp(theme: ThemeData(fontFamily: 'Quicksand'), home: ReviewPage(questions: [q(1), q(2)])),
    ));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Bu soruyu artık biliyorum'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
  });

  group('Kütüphane Aktif / Arşiv görünümü', () {
    Future<void> pumpLibrary(WidgetTester tester, List<Question> all) async {
      final provider = QuestionProvider()..setQuestionsForTest(all: all);
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(home: AllQuestionsPage()),
      ));
      await tester.pump();
    }

    testWidgets('varsayılan Aktif; Arşiv\'e geçince öğrenilen sorular "Öğrenildi" ile görünür', (tester) async {
      await pumpLibrary(tester, [q(1, subject: 'Fizik'), q(2, subject: 'Kimya', isLearned: 1)]);

      expect(find.text('Aktif (1)'), findsOneWidget);
      expect(find.text('Arşiv (1)'), findsOneWidget);
      expect(find.text('Konu 1'), findsOneWidget);
      expect(find.text('Konu 2'), findsNothing);

      await tester.tap(find.text('Arşiv (1)'));
      await tester.pump();
      expect(find.text('Konu 2'), findsOneWidget);
      expect(find.text('Konu 1'), findsNothing);
      expect(find.text('Öğrenildi'), findsOneWidget);
    });

    testWidgets('kart menüsü görünüme göre Arşivle / Arşivden çıkar sunar', (tester) async {
      await pumpLibrary(tester, [q(1), q(2, isLearned: 1)]);

      await tester.tap(find.byTooltip('Soru seçenekleri'));
      await tester.pumpAndSettle();
      expect(find.text('Öğrendim, arşive kaldır'), findsOneWidget);
      expect(find.text('Arşivden çıkar'), findsNothing);
      await tester.tapAt(const Offset(5, 5)); // menüyü kapat
      await tester.pumpAndSettle();

      await tester.tap(find.text('Arşiv (1)'));
      await tester.pump();
      await tester.tap(find.byTooltip('Soru seçenekleri'));
      await tester.pumpAndSettle();
      expect(find.text('Arşivden çıkar'), findsOneWidget);
      expect(find.text('Öğrendim, arşive kaldır'), findsNothing);
    });

    testWidgets('arşiv boşken nasıl doldurulacağını anlatır', (tester) async {
      await pumpLibrary(tester, [q(1)]);
      await tester.tap(find.text('Arşiv (0)'));
      await tester.pump();
      expect(find.text('Arşivin boş'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Tekrar et" görünen aktif soruları sayar, ders filtresine uyar, Arşiv\'de çıkmaz', (tester) async {
      await pumpLibrary(tester, [
        q(1, subject: 'Fizik'),
        q(2, subject: 'Kimya'),
        q(3, subject: 'Fizik', isLearned: 1),
      ]);
      expect(find.text('Tekrar et (2)'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Fizik'));
      await tester.pump();
      expect(find.text('Tekrar et (1)'), findsOneWidget);

      await tester.tap(find.text('Arşiv (1)'));
      await tester.pumpAndSettle(); // düğme kısa bir çıkış animasyonuyla kaybolur
      expect(find.textContaining('Tekrar et'), findsNothing);
    });

    testWidgets('"Tekrar et" sırası gelmemiş soruları da tekrar ekranında açar', (tester) async {
      SharedPreferences.setMockInitialValues({});
      // Tarihi ileride: ana sayfanın "bugün" listesinde yok, kütüphaneden yine de tekrar edilebilir
      final future = DateTime.now().add(const Duration(days: 20)).toIso8601String();
      final provider = QuestionProvider()
        ..setQuestionsForTest(all: [q(1, nextReviewDate: future), q(2, nextReviewDate: future)]);
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: provider),
          ChangeNotifierProvider(create: (_) => StreakProvider()),
        ],
        child: const MaterialApp(home: AllQuestionsPage()),
      ));
      await tester.pump();

      await tester.tap(find.text('Tekrar et (2)'));
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('her soru öğrenilmişse Aktif görünüm kutlar', (tester) async {
      await pumpLibrary(tester, [q(1, isLearned: 1), q(2, isLearned: 1)]);
      expect(find.text('Tüm sorularını öğrendin'), findsOneWidget);
      expect(find.text('Arşiv (2)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
