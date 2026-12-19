import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/core/turkish_text.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/screens/all_questions/all_questions_page.dart';

Question question(int id, String subject, String topic, {String? note, String? category, int isLearned = 0}) => Question(
      id: id,
      imagePath: '/yok/soru_$id.jpg',
      subject: subject,
      topic: topic,
      exam: 'YKS',
      nextReviewDate: '2026-10-20T10:00:00.000',
      createdAt: DateTime(2026, 10, 1),
      note: note,
      category: category,
      isLearned: isLearned,
    );

final library = [
  question(1, 'Matematik', 'Türev', note: 'İşaret tablosu', category: 'Deneme 3'),
  question(2, 'Fizik', 'Işık ve gölge'),
  question(3, 'Matematik', 'İntegral'),
  question(4, 'Kimya', 'Mol kavramı', isLearned: 1),
];

void main() {
  test('arama anahtarı Türkçe harf ve büyük/küçük harf ayırmaz', () {
    expect(normalizeTurkish('  IŞIK   ve Gölge '), 'ışık ve gölge');
    expect(searchKey('İntegral'), 'integral');
    expect(searchKey('IŞIK'), 'isik');
  });

  test('searchQuestions ders, konu, not ve etikette arar; her kelime geçmeli', () {
    List<int?> ids(String query) => searchQuestions(library, query).map((q) => q.id).toList();
    expect(ids(''), [1, 2, 3, 4]);
    expect(ids('turev'), [1]);
    expect(ids('ISIK'), [2]);
    expect(ids('işaret'), [1]);
    expect(ids('deneme 3'), [1]);
    expect(ids('matematik integral'), [3]);
    expect(ids('matematik optik'), isEmpty);
  });

  Future<QuestionProvider> pumpLibrary(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'selectedExam': 'YKS'});
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final provider = QuestionProvider()..setQuestionsForTest(all: List.of(library), loaded: true);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: provider, child: const MaterialApp(home: AllQuestionsPage())));
    await tester.pump();
    return provider;
  }

  testWidgets('arama listeyi ve "Tekrar et" sayısını daraltır, kapatınca eski haline döner', (tester) async {
    await pumpLibrary(tester);
    expect(find.text('Tekrar et (3)'), findsOneWidget);

    await tester.tap(find.byTooltip('Ara'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'turev');
    await tester.pumpAndSettle();
    expect(find.text('Türev'), findsOneWidget);
    expect(find.text('İntegral'), findsNothing);
    expect(find.text('Tekrar et (1)'), findsOneWidget);

    await tester.tap(find.byTooltip('Aramayı kapat'));
    await tester.pumpAndSettle();
    expect(find.text('Kütüphane'), findsOneWidget);
    expect(find.text('Tekrar et (3)'), findsOneWidget);
  });

  testWidgets('sonuç yoksa filtreler tek dokunuşla temizlenir', (tester) async {
    final provider = await pumpLibrary(tester);
    provider.setFilter('Fizik');
    await tester.tap(find.byTooltip('Ara'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'türev');
    await tester.pumpAndSettle();
    expect(find.text('Aramana uyan soru yok'), findsOneWidget);

    await tester.tap(find.text('Filtreleri temizle'));
    await tester.pumpAndSettle();
    expect(provider.selectedSubject, 'Tümü');
    expect(find.text('Tekrar et (3)'), findsOneWidget);
  });

  testWidgets('"Tümünü seç" yalnızca görünenleri ekler, önceki seçim kalır', (tester) async {
    final provider = await pumpLibrary(tester);
    await tester.tap(find.text('Seç'));
    await tester.pump();
    await tester.tap(find.text('Işık ve gölge'));
    await tester.pump();
    provider.setFilter('Matematik');
    await tester.pump();
    await tester.tap(find.text('Tümünü seç'));
    await tester.pumpAndSettle();
    expect(find.text('Deneme oluştur (3)'), findsOneWidget);
    await tester.tap(find.text('Tümünü seç'));
    await tester.pumpAndSettle();
    expect(find.text('Deneme oluştur (1)'), findsOneWidget);
  });
}
