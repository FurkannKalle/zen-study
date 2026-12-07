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

void main() {
  setUpAll(() async {
    // Gerçek cihaz genişlikleri için uygulamanın yazı tipi (testin varsayılan yazı tipi her harfi kare çizer)
    final quicksand = FontLoader('Quicksand');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
    }
    await quicksand.load();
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
}
