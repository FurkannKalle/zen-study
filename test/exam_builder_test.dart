import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/screens/all_questions/all_questions_page.dart';
import 'package:soru_takip_uygulamasi/screens/exam/exam_builder_page.dart';
import 'package:soru_takip_uygulamasi/screens/exam/exam_preview_page.dart';
import 'package:soru_takip_uygulamasi/services/pdf_service.dart';

int _id = 0;

Question q(
  String subject, {
  int day = 1,
  bool hard = false,
  bool archived = false,
  String exam = 'YKS',
  String? answer,
  String? solution,
  String? note,
  String imagePath = '/docs/yok.jpg',
}) {
  _id++;
  return Question(
    id: _id,
    imagePath: imagePath,
    subject: subject,
    topic: 'Konu $_id',
    exam: exam,
    note: note,
    nextReviewDate: '2026-10-20T10:00:00.000',
    createdAt: DateTime(2026, 10, day),
    interval: 1,
    reviewCount: hard ? 1 : 0,
    isLearned: archived ? 1 : 0,
    correctAnswer: answer,
    solutionImagePath: solution,
  );
}

/// PDF'teki sayfa sayısı (sıkıştırılmamış sayfa nesneleri sayılır)
int pageCount(List<int> bytes) =>
    RegExp(r'/Type\s*/Page(?![a-zA-Z])').allMatches(latin1.decode(bytes)).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('soru seçimi', () {
    test('kaynaklar: Tümü arşivi almaz, Zor yalnızca en son Zor denenler, en yeni önce', () {
      final a = q('Matematik', day: 1);
      final b = q('Fizik', day: 3, hard: true);
      final c = q('Matematik', day: 2, archived: true);
      final d = q('Matematik', day: 5, hard: true);
      final all = [a, b, c, d];

      expect(examPool(all, [], ExamSource.all), [d, b, a]);
      expect(examPool(all, [], ExamSource.hard), [d, b]);
      expect(examPool(all, [a, c], ExamSource.due), [a], reason: 'arşivdeki tekrar listesine girmez');
      expect(examPool(all, [], ExamSource.all, subject: 'Matematik'), [d, a]);
    });

    test('sayı ve karıştırma: kapalıyken en yeniler, aynı tohum aynı deneme', () {
      final pool = [for (var i = 0; i < 10; i++) q('Matematik', day: 10 - i)];
      expect(pickExamQuestions(pool, count: 3), pool.take(3).toList());
      expect(pickExamQuestions(pool, count: 99), hasLength(10));

      final first = pickExamQuestions(pool, count: 5, shuffleSeed: 42);
      final again = pickExamQuestions(pool, count: 5, shuffleSeed: 42);
      expect(first, again);
      expect(first.toSet().length, 5);
    });

    test('yardımcılar', () {
      expect(choiceCountFor('LGS'), 4);
      expect(choiceCountFor('YKS'), 5);
      expect(subjectsLine(['Fizik', 'Kimya', 'Fizik']), 'Fizik, Kimya');
      expect(subjectsLine(['A', 'B', 'C', 'D', 'E']), 'A, B, C ve 2 ders daha');
      expect(examFileName('TYT Matematik: zor/kolay'), 'TYT_Matematik_zor_kolay.pdf');
      expect(examFileName('   '), 'Deneme.pdf');
    });
  });

  group('PDF', () {
    late Directory dir;
    late String image;

    setUpAll(() {
      dir = Directory.systemTemp.createTempSync('zen_pdf_test');
      image = '${dir.path}/soru.png';
      // 1x1 PNG
      File(image).writeAsBytesSync(base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII='));
    });
    tearDownAll(() => dir.deleteSync(recursive: true));

    List<Question> sample() => [
          q('Matematik', imagePath: image, answer: 'C', solution: image, note: 'İşlem hatası'),
          q('Fizik', imagePath: image),
          q('Kimya', imagePath: '${dir.path}/silinmis.png'), // görseli kaybolmuş soru PDF'i bozmamalı
        ];

    test('soru sayfaları + cevap anahtarı + çözüm + not sayfaları', () async {
      final data = await PdfService.examPdfData(sample(), const ExamOptions(title: 'Deneme', questionsPerPage: 2), DateTime(2026, 12, 4));
      final bytes = await buildExamPdfBytes(data);
      expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
      // 3 soru / sayfa başına 2 = 2 sayfa; cevap anahtarı 1; tek çözüm 1; notlar 1
      expect(pageCount(bytes), 5);
    });

    test('kareli çözüm alanı ve işaretleme halkaları sayfa yapısını değiştirmez', () async {
      for (final perPage in [1, 4]) {
        final data = await PdfService.examPdfData(
          sample(),
          ExamOptions(questionsPerPage: perPage, solutionSpace: true, answerKey: false, solutions: false, notes: false),
          DateTime(2026, 12, 4),
        );
        expect(pageCount(await buildExamPdfBytes(data)), perPage == 1 ? 3 : 1);
      }
      expect(squareSize, closeTo(14.17, 0.01), reason: 'defter karesi 5 mm');
    });

    test('kapatılan ya da içeriği olmayan bölümler eklenmez', () async {
      final data = await PdfService.examPdfData(
        sample(),
        const ExamOptions(questionsPerPage: 4, answerKey: false, solutions: false, notes: false),
        DateTime(2026, 12, 4),
      );
      expect(pageCount(await buildExamPdfBytes(data)), 1);

      final noAnswers = await PdfService.examPdfData([q('Fizik', imagePath: image)], const ExamOptions(questionsPerPage: 1), DateTime(2026, 12, 4));
      expect(pageCount(await buildExamPdfBytes(noAnswers)), 1, reason: 'cevabı/çözümü/notu olmayan soruda ek sayfa yok');
    });
  });

  testWidgets('soru seçme modu: başlangıç seçimi korunur, "Seç" seçilenleri geri verir', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final first = q('Matematik', day: 2);
    final second = q('Fizik', day: 1);
    final provider = QuestionProvider()..setQuestionsForTest(all: [first, second]);
    Object? result;
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: provider,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => result = await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => AllQuestionsPage(pickMode: true, initialSelection: [first])),
              ),
              child: const Text('SEÇ'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('SEÇ'));
    await tester.pumpAndSettle();

    expect(find.text('1 Soru Seçildi'), findsOneWidget);
    // Kartın tamamı dokunmayı alır: kartın ortasına dokun
    final card = find.ancestor(of: find.text(second.topic), matching: find.byType(GestureDetector)).first;
    await tester.tapAt(tester.getCenter(card));
    await tester.pump();
    await tester.tap(find.text('Seç (2)'));
    await tester.pumpAndSettle();
    expect((result as List<Question>).map((q) => q.id), [first.id, second.id]);
  });

  testWidgets('Deneme Oluştur ekranı küçük ekranda taşmaz; kaynaklar ve cevap seçenekleri sayıları gösterir', (tester) async {
    final quicksand = FontLoader('Quicksand');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
    }
    await quicksand.load();
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final provider = QuestionProvider()
      ..setQuestionsForTest(all: [
        q('Matematik', day: 3, hard: true, answer: 'A'),
        q('Fizik', day: 2, solution: '/docs/cozum.jpg'),
        q('Fizik', day: 1),
      ]);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: provider,
      child: MaterialApp(theme: ThemeData(fontFamily: 'Quicksand'), home: const ExamBuilderPage()),
    ));
    await tester.pump();

    expect(find.text('Tümü (3)'), findsOneWidget);
    expect(find.text('Zor dediklerin (1)'), findsOneWidget);
    expect(find.text('Önizle (3 soru)'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Zor dediklerin (1)'));
    await tester.pump();
    expect(find.text('Önizle (1 soru)'), findsOneWidget);

    await tester.tap(find.text('Bugünün tekrarları (0)'));
    await tester.pump();
    expect(find.text('Bugün sırası gelen soru yok.'), findsOneWidget);
    expect(find.text('Soru seç'), findsOneWidget, reason: 'soru yokken önizleme kapalı');

    await tester.tap(find.text('Tümü (3)'));
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Seçtiğin sorularda notu yok.'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('1 sorunun cevabı var; sona eklenir.'), findsOneWidget);
    expect(find.text('1 sorunun çözüm fotoğrafı var; sona eklenir.'), findsOneWidget);
    expect(find.text('Seçtiğin sorularda notu yok.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
