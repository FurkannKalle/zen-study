import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/screens/all_questions/all_questions_page.dart';
import 'package:soru_takip_uygulamasi/services/question_share_service.dart';

Question q({String? answer, String? solution}) => Question(
      id: 1,
      imagePath: '/yok/soru.jpg',
      subject: 'Matematik',
      topic: 'Türev',
      exam: 'YKS',
      note: 'İşlem hatası yaptım',
      nextReviewDate: '2026-10-20T10:00:00.000',
      createdAt: DateTime(2026, 10, 1),
      correctAnswer: answer,
      solutionImagePath: solution,
    );

void main() {
  test('yalnızca soru: cevap ve not gitmez', () {
    final question = q(answer: 'C', solution: '/yok/cozum.jpg');
    expect(QuestionShareService.shareText(question, withAnswer: false), 'Matematik · Türev');
    expect(QuestionShareService.sharePaths(question, withAnswer: false), ['/yok/soru.jpg']);
  });

  test('soru ve çözüm: cevap satırı ve çözüm fotoğrafı eklenir; not yine gitmez', () {
    final question = q(answer: 'C', solution: '/yok/cozum.jpg');
    expect(QuestionShareService.shareText(question, withAnswer: true), 'Matematik · Türev\nCevap: C');
    expect(QuestionShareService.sharePaths(question, withAnswer: true), ['/yok/soru.jpg', '/yok/cozum.jpg']);
    expect(QuestionShareService.shareText(q(solution: '/yok/cozum.jpg'), withAnswer: true), 'Matematik · Türev',
        reason: 'şıkkı girilmemişse cevap satırı yok');
  });

  Future<void> openShare(WidgetTester tester, Question question) async {
    final provider = QuestionProvider()..setQuestionsForTest(all: [question]);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: provider,
      child: const MaterialApp(home: AllQuestionsPage()),
    ));
    await tester.pump();
    await tester.tap(find.byTooltip('Soru seçenekleri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paylaş'));
    await tester.pumpAndSettle();
  }

  testWidgets('cevaplı soruda önce ne paylaşılacağı sorulur', (tester) async {
    await openShare(tester, q(answer: 'C'));
    expect(find.text('Yalnızca soru'), findsOneWidget);
    expect(find.text('Soru ve çözüm'), findsOneWidget);
  });

  testWidgets('fotoğrafı bulunamayan soru paylaşılmaz, uyarı gösterilir', (tester) async {
    await openShare(tester, q());
    expect(find.text('Yalnızca soru'), findsNothing, reason: 'cevapsız soruda seçim sorulmaz');
    expect(find.text('Soru fotoğrafı bulunamadı.'), findsOneWidget);
  });
}
