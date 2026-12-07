import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/providers/streak_provider.dart';
import 'package:soru_takip_uygulamasi/screens/review/review_page.dart';

// Sınırlar ekleme ekranındakiler: konu 50, not 300 karakter
final longTopic = 'Türev uygulamaları ve maksimum minimum problemleri'.substring(0, 50);
final longNote = ('İşaret tablosunu kurmadan önce tanım kümesini yaz, sonra kritik noktaları bul. ' * 4).substring(0, 300);

Question question(int id, {String? topic, String? note}) => Question(
      id: id,
      imagePath: '/yok/soru_$id.jpg',
      subject: 'Matematik',
      topic: topic ?? 'Konu $id',
      exam: 'YKS',
      nextReviewDate: '2026-10-20T10:00:00.000',
      createdAt: DateTime(2026, 10, 1),
      note: note,
      category: 'Etiket',
    );

void main() {
  setUpAll(() async {
    // Gerçek cihaz genişlikleri için uygulamanın yazı tipi (testin varsayılan yazı tipi her harfi kare çizer)
    final quicksand = FontLoader('Quicksand');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
    }
    await quicksand.load();
  });

  Future<void> pumpReview(WidgetTester tester, Size size, {double textScale = 1.0}) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => QuestionProvider()),
        ChangeNotifierProvider(create: (_) => StreakProvider()),
      ],
      child: MaterialApp(
        theme: ThemeData(fontFamily: 'Quicksand'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: ReviewPage(questions: [question(1, topic: longTopic, note: longNote), question(2)]),
      ),
    ));
    await tester.pump();
  }

  // 300 karakterlik not, normal yazı boyutunda bile 360x640'ta kartı taşırıyordu
  for (final (size, scale) in const [(Size(360, 640), 1.0), (Size(320, 568), 1.0), (Size(320, 568), 1.3)]) {
    testWidgets('uzun konu ve not ${size.width.toInt()}x${size.height.toInt()} x$scale kartı taşırmaz', (tester) async {
      await pumpReview(tester, size, textScale: scale);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('kartta notun başı görünür, dokununca tamamı açılır', (tester) async {
    await pumpReview(tester, const Size(412, 915));

    final cardNote = tester.widget<Text>(find.text(longNote));
    expect(cardNote.maxLines, 3);

    await tester.tap(find.text(longNote));
    await tester.pumpAndSettle();
    expect(find.text('Not'), findsOneWidget);
    // Kartın altında kısaltılmış hâli, açılan pencerede tamamı
    expect(find.text(longNote), findsNWidgets(2));
    expect(tester.widget<Text>(find.text(longNote).last).maxLines, isNull);
    expect(tester.takeException(), isNull);
  });
}
