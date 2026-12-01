import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/providers/streak_provider.dart';
import 'package:soru_takip_uygulamasi/screens/home/stats_page.dart';
import 'package:soru_takip_uygulamasi/screens/review/review_page.dart';

int _id = 0;

/// hard: en son "Zor" denmiş (tekrar edilmiş, aralık 1); reviewed: tekrar edilmiş ama Zor değil (aralık 3)
Question q(String subject, String topic, {bool hard = false, bool reviewed = false, bool archived = false, int day = 1}) {
  _id++;
  return Question(
    id: _id,
    imagePath: '/docs/soru_$_id.jpg',
    subject: subject,
    topic: topic,
    exam: 'YKS',
    nextReviewDate: '2026-10-20T10:00:00.000',
    createdAt: DateTime(2026, 10, day),
    interval: hard ? 1 : (reviewed ? 3 : 1),
    reviewCount: hard || reviewed ? 1 : 0,
    isLearned: archived ? 1 : 0,
  );
}

void main() {
  group('hardestTopics', () {
    test('aynı konu büyük/küçük harf ve boşluk farkıyla bölünmez; görünen ad en son yazılış', () {
      final topics = hardestTopics([
        q('Fizik', 'Işık', day: 1),
        q('Fizik', ' ışık  ', day: 2),
        q('Fizik', 'IŞIK', day: 3),
      ]);
      expect(topics, hasLength(1));
      expect(topics.single.count, 3);
      expect(topics.single.topic, 'IŞIK');
    });

    test('farklı dersteki aynı konu adı ayrı sayılır', () {
      final topics = hardestTopics([
        q('Matematik', 'Problemler'), q('Matematik', 'Problemler'),
        q('Fizik', 'Problemler'), q('Fizik', 'Problemler'),
      ]);
      expect(topics.map((t) => t.subject).toSet(), {'Matematik', 'Fizik'});
    });

    test('arşivdekiler sayılmaz; tek sorulu konu yalnızca en son Zor dendiyse listelenir', () {
      final topics = hardestTopics([
        q('Kimya', 'Mol', archived: true), q('Kimya', 'Mol', archived: true), // hepsi arşivde
        q('Kimya', 'Asitler'), // tek, hiç tekrar edilmemiş
        q('Kimya', 'Gazlar', reviewed: true), // tek, Orta
        q('Biyoloji', 'Hücre', hard: true), // tek ama Zor
      ]);
      expect(topics.map((t) => t.topic), ['Hücre']);
      expect(topics.single.hardCount, 1);
    });

    test('hiç tekrar edilmemiş yeni soru (aralık 1) Zor sayılmaz', () {
      final topics = hardestTopics([q('Fizik', 'Optik'), q('Fizik', 'Optik')]);
      expect(topics.single.hardCount, 0);
    });

    test('önce Zor sayısı, sonra soru sayısı; en fazla 5 konu', () {
      final topics = hardestTopics([
        for (var i = 0; i < 4; i++) q('Matematik', 'Türev'), // 4 soru, 0 Zor
        q('Fizik', 'Elektrik', hard: true), q('Fizik', 'Elektrik'), // 2 soru, 1 Zor
        q('Kimya', 'Mol', hard: true), q('Kimya', 'Mol', hard: true), // 2 soru, 2 Zor
        for (final t in ['A', 'B', 'C', 'D']) ...[q('Tarih', t), q('Tarih', t)],
      ]);
      expect(topics, hasLength(5));
      expect(topics.take(3).map((t) => t.topic), ['Mol', 'Elektrik', 'Türev']);
    });
  });

  testWidgets('Soru Dağılımı sekmesinde kart küçük ekranda taşmaz; konuya dokununca tekrar açılır', (tester) async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('home_widget'), (call) async => null);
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
        q('Matematik', 'Fonksiyonlarda bileşke ve ters fonksiyon soruları', hard: true),
        q('Matematik', 'Fonksiyonlarda bileşke ve ters fonksiyon soruları', hard: true),
        q('Fizik', 'Optik'),
        q('Fizik', 'Optik'),
      ]);

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: provider),
        ChangeNotifierProvider(create: (_) => StreakProvider()),
      ],
      child: MaterialApp(theme: ThemeData(fontFamily: 'Quicksand'), home: const StatsPage()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Soru Dağılımı'));
    await tester.pumpAndSettle();

    final optik = find.text('Optik');
    await tester.dragUntilVisible(optik, find.byType(SingleChildScrollView).last, const Offset(0, -200));
    expect(find.text('En Çok Zorlandığın Konular'), findsOneWidget);
    expect(find.text('2 Zor'), findsOneWidget);
    expect(find.text('Fizik · 2 soru'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(optik);
    await tester.pumpAndSettle();
    expect(find.byType(ReviewPage), findsOneWidget);
    expect(tester.widget<ReviewPage>(find.byType(ReviewPage)).questions, hasLength(2));
  });
}
