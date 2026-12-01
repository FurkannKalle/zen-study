import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/core/constants.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/providers/theme_provider.dart';
import 'package:soru_takip_uygulamasi/screens/onboarding/exam_selection_page.dart';
import 'package:soru_takip_uygulamasi/screens/settings/settings_page.dart';
import 'package:soru_takip_uygulamasi/screens/splash/zen_intro_page.dart';

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

void main() {
  group('"Diğer" sınavı için kendi tarihi', () {
    test('resmi takvimi olan sınavda tarih sabit, "Diğer"de kullanıcının seçtiği', () async {
      SharedPreferences.setMockInitialValues({'selectedExam': 'YKS', 'customExamDate': '2027-05-10'});
      final provider = QuestionProvider();
      await provider.loadUserExam();
      expect(provider.examDate, AppConstants.examDates['YKS']);

      SharedPreferences.setMockInitialValues({'selectedExam': 'Diğer'});
      final other = QuestionProvider();
      await other.loadUserExam();
      expect(other.examDate, isNull);
    });

    test('seçilen tarih gün olarak kaydedilir, yeniden açılışta okunur ve kaldırılabilir', () async {
      SharedPreferences.setMockInitialValues({'selectedExam': 'Diğer'});
      final provider = QuestionProvider();
      await provider.loadUserExam();

      await provider.saveCustomExamDate(DateTime(2027, 5, 10, 15, 30));
      expect(provider.examDate, DateTime(2027, 5, 10));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(QuestionProvider.customExamDatePref), '2027-05-10');

      final reopened = QuestionProvider();
      await reopened.loadUserExam();
      expect(reopened.examDate, DateTime(2027, 5, 10));

      await reopened.saveCustomExamDate(null);
      expect(reopened.examDate, isNull);
      expect(prefs.containsKey(QuestionProvider.customExamDatePref), isFalse);
    });

    test('geri sayım metni "Diğer" için sınav adı taşımaz', () {
      expect(examCountdownLabel('YKS'), 'YKS sınavına');
      expect(examCountdownLabel('Diğer'), 'Sınavına');
    });
  });

  testWidgets('karşılama ekranı "Diğer" sınavının tarihine geri sayar', (tester) async {
    final examDay = _today().add(const Duration(days: 40));
    SharedPreferences.setMockInitialValues({
      'selectedExam': 'Diğer',
      'customExamDate': examDay.toIso8601String().substring(0, 10),
    });
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => QuestionProvider()..loadUserExam(),
      child: const MaterialApp(
        home: ZenIntroPage(showDailyWelcome: true, next: Scaffold(body: Text('ANA EKRAN'))),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('40'), findsOneWidget);
    expect(find.text('Sınavına'), findsOneWidget);
  });

  group('Ayarlar', () {
    Future<QuestionProvider> pumpSettings(WidgetTester tester, String exam) async {
      SharedPreferences.setMockInitialValues({'selectedExam': exam});
      // Dar telefon genişliği; testin kare harfli yazı tipiyle de satırlar taşmamalı
      tester.view.physicalSize = const Size(320, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final provider = QuestionProvider();
      await provider.loadUserExam();
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: provider),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ],
        child: const MaterialApp(home: SettingsPage()),
      ));
      await tester.pumpAndSettle();
      return provider;
    }

    testWidgets('"Sınav Tarihi" satırı yalnızca "Diğer" seçiliyken görünür', (tester) async {
      await pumpSettings(tester, 'YKS');
      expect(find.text('Sınav Tarihi'), findsNothing);
    });

    testWidgets('tarih seçilir, satırda görünür ve kaldırılabilir', (tester) async {
      final provider = await pumpSettings(tester, 'Diğer');
      expect(find.text('Geri sayım için sınav tarihini seç.'), findsOneWidget);

      await tester.tap(find.text('Sınav Tarihi'));
      await tester.pumpAndSettle();
      expect(find.text('Sınav tarihini seç'), findsOneWidget);

      await tester.tap(find.text('Kaydet')); // önerilen gün: bugünden 30 gün sonra
      await tester.pumpAndSettle();
      final expected = _today().add(const Duration(days: 30));
      expect(provider.customExamDate, expected);
      expect(find.text(DateFormat('dd.MM.yyyy').format(expected)), findsOneWidget);

      await tester.tap(find.byTooltip('Tarihi kaldır'));
      await tester.pumpAndSettle();
      expect(provider.customExamDate, isNull);
      expect(find.text('Geri sayım için sınav tarihini seç.'), findsOneWidget);
    });
  });

  testWidgets('sınav seçiminde "Diğer" tarih sorar ve "Şimdi değil" ile atlanır', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final provider = QuestionProvider();

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: provider,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ExamSelectionPage())),
              child: const Text('AYARLAR'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('AYARLAR'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Diğer'));
    await tester.pumpAndSettle();
    expect(find.text('Sınav tarihini seç'), findsOneWidget);

    await tester.tap(find.text('Şimdi değil'));
    await tester.pumpAndSettle();
    expect(provider.selectedExam, 'Diğer');
    expect(provider.customExamDate, isNull);
    expect(find.text('AYARLAR'), findsOneWidget); // sınav seçimi kapandı
  });
}
