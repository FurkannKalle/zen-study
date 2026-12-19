import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/providers/streak_provider.dart';
import 'package:soru_takip_uygulamasi/providers/theme_provider.dart';
import 'package:soru_takip_uygulamasi/screens/all_questions/all_questions_page.dart';
import 'package:soru_takip_uygulamasi/screens/home/home_page.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // Ana ekran widget eklentisi testte yok; çağrılarını sessizce yanıtla
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('home_widget'), (call) async => null);
  });

  Widget wrap(Widget child) {
    return MultiProvider(
      providers: [
        // Yükleme çağrılmadığı için listeler boş: soru eklenmemiş, yeni kurulmuş uygulama
        ChangeNotifierProvider(create: (_) => QuestionProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => StreakProvider()),
      ],
      child: MaterialApp(home: child),
    );
  }

  testWidgets('boş kütüphanede ana sayfa ilk soruya yönlendirir', (tester) async {
    await tester.pumpWidget(wrap(const HomePage()));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('İlk sorunu ekle'), findsOneWidget);
    // Haftalık kart (iskelet ya da gerçek veri) her zaman çizilir
    expect(find.text('Pzt'), findsOneWidget);
  });

  testWidgets('veritabanı okunamazsa ana sayfa boş kütüphane yerine tekrar dene gösterir', (tester) async {
    final provider = QuestionProvider();
    // Testte sqflite eklentisi yok: okuma gerçekten hata verir (hata yutulmaz, işaretlenir)
    await tester.runAsync(() => provider.loadAllQuestions());
    expect(provider.loadFailed, isTrue);

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: provider),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => StreakProvider()),
      ],
      child: const MaterialApp(home: HomePage()),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Tekrar dene'), findsOneWidget);
    expect(find.text('İlk sorunu ekle'), findsNothing);

    // Kütüphane sekmesi de "henüz soru yok" demez
    await tester.pumpWidget(MultiProvider(
      providers: [ChangeNotifierProvider.value(value: provider)],
      child: const MaterialApp(home: AllQuestionsPage()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Tekrar dene'), findsOneWidget);
    expect(find.text('Henüz soru yok'), findsNothing);
  });

  testWidgets('boş kütüphanede Kütüphane sekmesi ilk soruya yönlendirir', (tester) async {
    await tester.pumpWidget(wrap(const AllQuestionsPage()));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Henüz soru yok'), findsOneWidget);
    expect(find.text('İlk sorunu ekle'), findsOneWidget);
  });
}
