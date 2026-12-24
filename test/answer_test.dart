import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/providers/streak_provider.dart';
import 'package:soru_takip_uygulamasi/screens/add_question/add_question_page.dart';
import 'package:soru_takip_uygulamasi/screens/all_questions/all_questions_page.dart';
import 'package:soru_takip_uygulamasi/screens/review/review_page.dart';
import 'package:soru_takip_uygulamasi/services/backup_service.dart';
import 'package:soru_takip_uygulamasi/services/garbage_collector_service.dart';

Question q(int id, {String? answer, String? solution, String? note}) {
  return Question(
    id: id,
    imagePath: '/docs/soru_$id.jpg',
    subject: 'Matematik',
    topic: 'Konu $id',
    exam: 'YKS',
    note: note,
    nextReviewDate: '2026-10-20T10:00:00.000',
    createdAt: DateTime(2026, 10, 1),
    correctAnswer: answer,
    solutionImagePath: solution,
  );
}

Future<void> loadQuicksand() async {
  // Gerçek cihaz genişlikleri için uygulamanın yazı tipi (testin varsayılan yazı tipi her harfi kare çizer)
  final quicksand = FontLoader('Quicksand');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
  }
  await quicksand.load();
}

void main() {
  group('Question cevap alanları (şema v8)', () {
    test('toMap/fromMap doğru şıkkı ve çözüm fotoğrafını taşır', () {
      final back = Question.fromMap(q(1, answer: 'C', solution: '/docs/solution_1.jpg').toMap());
      expect(back.correctAnswer, 'C');
      expect(back.solutionImagePath, '/docs/solution_1.jpg');
      expect(back.hasAnswer, isTrue);
    });

    test('eski (v7) satır ya da yedekte alanlar yoksa boş kalır', () {
      final row = q(1).toMap()
        ..remove('correctAnswer')
        ..remove('solutionImagePath');
      final old = Question.fromMap(row);
      expect(old.correctAnswer, isNull);
      expect(old.solutionImagePath, isNull);
      expect(old.hasAnswer, isFalse);
    });

    test('copyWith cevabı korur, withAnswer değiştirir ve null ile temizler', () {
      final withAnswer = q(1, answer: 'B', solution: '/docs/s.jpg');
      final reviewed = withAnswer.copyWith(interval: 7, reviewCount: 1);
      expect(reviewed.correctAnswer, 'B');
      expect(reviewed.solutionImagePath, '/docs/s.jpg');

      final cleared = reviewed.withAnswer(correctAnswer: null, solutionImagePath: null);
      expect(cleared.hasAnswer, isFalse);
      expect(cleared.interval, 7); // diğer alanlar aynen kalır
      expect(cleared.reviewCount, 1);
    });
  });

  test('çöp toplayıcı çözüm fotoğraflarını silinmeyecekler listesine alır', () {
    final paths = GarbageCollectorService.validImagePaths([
      q(1, solution: '/docs/solution_1.jpg'),
      q(2),
    ]);
    expect(paths, {'/docs/soru_1.jpg', '/docs/solution_1.jpg', '/docs/soru_2.jpg'});
  });

  test('yedeğe soru ve çözüm görselleri dosya ismiyle girer', () {
    final names = BackupService.imageFileNamesOf([
      {'imagePath': 'soru_1.jpg', 'solutionImagePath': '/eski/yol/solution_1.jpg'},
      {'imagePath': 'soru_2.jpg', 'solutionImagePath': null},
    ]);
    expect(names, {'soru_1.jpg', 'solution_1.jpg', 'soru_2.jpg'});
  });

  group('Tekrar ekranında cevap', () {
    Future<void> pumpReview(WidgetTester tester, List<Question> deck) async {
      SharedPreferences.setMockInitialValues({});
      await loadQuicksand();
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => QuestionProvider()),
          ChangeNotifierProvider(create: (_) => StreakProvider()),
        ],
        child: MaterialApp(theme: ThemeData(fontFamily: 'Quicksand'), home: ReviewPage(questions: deck)),
      ));
      await tester.pump();
    }

    testWidgets('cevap önce gizli; "Cevabı göster" ile açılır ve küçük ekranda taşmaz', (tester) async {
      await pumpReview(tester, [q(1, answer: 'C', solution: '/docs/yok.jpg', note: 'İşlem hatası yaptım')]);

      expect(find.text('Cevabı göster'), findsOneWidget);
      expect(find.text('Doğru cevap: C'), findsNothing);

      await tester.tap(find.text('Cevabı göster'));
      await tester.pump();
      expect(find.text('Doğru cevap: C'), findsOneWidget);
      expect(find.text('Çözümü gör'), findsOneWidget);
      // Fotoğraf dar olunca düğme kartın beyaz zeminine taşar; kenarlığı onu orada da belli eder
      final solutionButton = tester.widget<ElevatedButton>(
        find.ancestor(of: find.text('Çözümü gör'), matching: find.byWidgetPredicate((w) => w is ElevatedButton)),
      );
      expect(
        solutionButton.style!.side!.resolve(const {})!.color,
        Theme.of(tester.element(find.text('Çözümü gör'))).colorScheme.outlineVariant,
      );
      expect(find.byTooltip('Cevabı düzenle'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cevabı olmayan soruda "Cevap ekle" görünür', (tester) async {
      await pumpReview(tester, [q(1)]);
      expect(find.text('Cevap ekle'), findsOneWidget);
      expect(find.text('Cevabı göster'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('kütüphane kart menüsü cevaba göre "ekle" ya da "düzenle" sunar', (tester) async {
    final provider = QuestionProvider()..setQuestionsForTest(all: [q(1), q(2, answer: 'A')]);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: provider,
      child: const MaterialApp(home: AllQuestionsPage()),
    ));
    await tester.pump();

    // Izgara en yeni soru üstte değil, provider sırasıyla: önce soru 1 (cevapsız)
    await tester.tap(find.byTooltip('Soru seçenekleri').first);
    await tester.pumpAndSettle();
    expect(find.text('Cevap ve çözüm ekle'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5)); // menüyü kapat
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Soru seçenekleri').last);
    await tester.pumpAndSettle();
    expect(find.text('Cevabı düzenle'), findsOneWidget);
  });

  testWidgets('soru ekleme sayfası A–E seçiciyle küçük ekranda taşmaz; seçili şık yeniden dokununca kalkar', (tester) async {
    await loadQuicksand();
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => QuestionProvider(),
      child: MaterialApp(theme: ThemeData(fontFamily: 'Quicksand'), home: const AddQuestionPage()),
    ));
    await tester.pump();

    final chipC = find.widgetWithText(ChoiceChip, 'C');
    // Metin kutularının da kendi kaydırıcısı var; sayfanın ana kaydırıcısı ağaçta ilk sırada
    await tester.scrollUntilVisible(chipC, 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Çözüm fotoğrafı ekle'), findsOneWidget);

    await tester.tap(chipC);
    await tester.pump();
    expect(tester.widget<ChoiceChip>(chipC).selected, isTrue);

    await tester.tap(chipC);
    await tester.pump();
    expect(tester.widget<ChoiceChip>(chipC).selected, isFalse);
    expect(tester.takeException(), isNull);
  });
}
