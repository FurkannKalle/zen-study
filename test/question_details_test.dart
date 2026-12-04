import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/screens/all_questions/all_questions_page.dart';

Question q({String subject = 'Matematik', String topic = 'Türev', String? note = 'İşlem hatası', String? category = 'Deneme 1'}) => Question(
      id: 1,
      imagePath: '/docs/soru.jpg',
      subject: subject,
      topic: topic,
      exam: 'YKS',
      note: note,
      category: category,
      nextReviewDate: '2026-10-20T10:00:00.000',
      createdAt: DateTime(2026, 10, 1),
      interval: 14,
      reviewCount: 3,
      correctAnswer: 'C',
    );

void main() {
  test('bilgiler değişir; not ve etiket temizlenebilir; tekrar durumu ve cevap korunur', () {
    final updated = q().withDetails(subject: 'Fizik', topic: 'Optik', note: null, category: null);
    expect(updated.subject, 'Fizik');
    expect(updated.topic, 'Optik');
    expect(updated.note, isNull);
    expect(updated.category, isNull);
    expect(updated.interval, 14);
    expect(updated.reviewCount, 3);
    expect(updated.correctAnswer, 'C');
    expect(updated.id, 1);
  });

  group('Bilgileri düzenle penceresi', () {
    Future<void> openSheet(WidgetTester tester, Question question) async {
      final quicksand = FontLoader('Quicksand');
      for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
        quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
      }
      await quicksand.load();
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final provider = QuestionProvider()..setQuestionsForTest(all: [question]);
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(theme: ThemeData(fontFamily: 'Quicksand'), home: const AllQuestionsPage()),
      ));
      await tester.pump();
      await tester.tap(find.byTooltip('Soru seçenekleri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bilgileri düzenle'));
      await tester.pumpAndSettle();
    }

    testWidgets('mevcut bilgilerle açılır ve dar ekranda taşmaz', (tester) async {
      await openSheet(tester, q());
      expect(find.text('Soru Bilgileri'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Türev'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'İşlem hatası'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Deneme 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('konu boşken kaydedilmez', (tester) async {
      await openSheet(tester, q());
      await tester.enterText(find.widgetWithText(TextField, 'Türev'), '   ');
      await tester.tap(find.text('Kaydet'));
      await tester.pump();
      expect(find.text('Konu boş olamaz.'), findsOneWidget);
      expect(find.text('Soru Bilgileri'), findsOneWidget, reason: 'pencere açık kalır');
    });

    testWidgets('seçili sınavın listesinde olmayan ders (ör. Genel) hata vermez', (tester) async {
      await openSheet(tester, q(subject: 'Genel'));
      expect(find.text('Genel'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
