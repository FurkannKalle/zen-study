import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/screens/add_question/add_question_page.dart';

void main() {
  Future<void> pump(WidgetTester tester, {({File cropped, File original})? photo}) async {
    final quicksand = FontLoader('Quicksand');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
    }
    await quicksand.load();
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => QuestionProvider(),
      child: MaterialApp(theme: ThemeData(fontFamily: 'Quicksand'), home: AddQuestionPage(debugInitialPhoto: photo)),
    ));
    await tester.pump();
  }

  testWidgets('fotoğraf seçilmeden "çözüm de var" seçeneği görünmez', (tester) async {
    await pump(tester);
    await tester.scrollUntilVisible(find.text('Çözüm fotoğrafı ekle'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Soru fotoğrafında çözüm de var'), findsNothing);
  });

  testWidgets('açınca tam hal çözüm olur, kapatınca kalkar; dar ekranda taşmaz', (tester) async {
    await pump(tester, photo: (cropped: File('/yok/kirpik.jpg'), original: File('/yok/tam.jpg')));
    final toggle = find.text('Soru fotoğrafında çözüm de var');
    await tester.scrollUntilVisible(toggle, 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Çözüm fotoğrafı ekle'), findsOneWidget);

    await tester.tap(toggle);
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Çözüm fotoğrafı eklendi'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Çözüm fotoğrafı eklendi'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Soru fotoğrafında çözüm de var')).value, isTrue);

    await tester.tap(toggle);
    await tester.pump();
    expect(find.text('Çözüm fotoğrafı ekle'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ayrı bir çözüm fotoğrafı kaldırılınca anahtar da kapalı görünür', (tester) async {
    await pump(tester, photo: (cropped: File('/yok/kirpik.jpg'), original: File('/yok/tam.jpg')));
    final toggle = find.text('Soru fotoğrafında çözüm de var');
    await tester.scrollUntilVisible(toggle, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(toggle);
    await tester.pump();
    await tester.scrollUntilVisible(find.byTooltip('Çözüm fotoğrafını kaldır'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byTooltip('Çözüm fotoğrafını kaldır'));
    await tester.pump();
    expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Soru fotoğrafında çözüm de var')).value, isFalse);
  });

  testWidgets('"Kaydet" kaydırmadan görünür; eksik alanlar kendi yerinde söylenir', (tester) async {
    await pump(tester);
    expect(tester.getRect(find.text('Kaydet')).bottom, lessThanOrEqualTo(568));
    expect(find.text('Kaydet ve yeni ekle'), findsOneWidget);

    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(find.text('Soru fotoğrafı ekle.'), findsOneWidget);
    expect(find.text('Ders seç.'), findsOneWidget);
    expect(find.text('Konu yaz.'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'Türev');
    await tester.pump();
    expect(find.text('Konu yaz.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  Future<void> pumpWithLibrary(WidgetTester tester, Widget page) async {
    SharedPreferences.setMockInitialValues({'selectedExam': 'YKS'});
    Question q(int id, String subject, int day) => Question(
          id: id,
          imagePath: '/yok/$id.jpg',
          subject: subject,
          topic: 'Konu',
          exam: 'YKS',
          nextReviewDate: '2026-10-20T10:00:00.000',
          createdAt: DateTime(2026, 10, day),
        );
    final provider = QuestionProvider();
    await provider.loadUserExam();
    provider.setQuestionsForTest(all: [q(1, 'Fizik', 1), q(2, 'Kimya', 5), q(3, 'Biyoloji', 3)], loaded: true);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: provider, child: MaterialApp(home: page)));
    await tester.pump();
  }

  String? subjectOf(WidgetTester tester) => tester.widget<DropdownButton<String>>(find.byType(DropdownButton<String>)).value;

  testWidgets('son eklenen sorunun dersi seçili gelir', (tester) async {
    await pumpWithLibrary(tester, const AddQuestionPage());
    expect(subjectOf(tester), 'Kimya');
  });

  testWidgets('art arda eklemede ders ve etiket korunur, değiştirilmediyse çıkışta sorulmaz', (tester) async {
    await pumpWithLibrary(tester, const AddQuestionPage(initialSubject: 'Fizik', initialCategory: 'Deneme 4'));
    expect(subjectOf(tester), 'Fizik');
    expect(find.text('Deneme 4', skipOffstage: false), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Kaydetmeden çıkılsın mı?'), findsNothing);
  });
}
