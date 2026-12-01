import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/screens/home/stats_page.dart';

void main() {
  group('groupForChart', () {
    test('6 veya daha az kalem: hepsi, büyükten küçüğe', () {
      final result = groupForChart({'Fizik': 10, 'Matematik': 50, 'Kimya': 30});
      expect(result.map((e) => e.key), ['Matematik', 'Kimya', 'Fizik']);
    });

    test('6dan fazla kalem: en büyük 5 + Diğer (toplam korunur)', () {
      final distribution = {
        'A': 70, 'B': 60, 'C': 50, 'D': 40, 'E': 30, 'F': 20, 'G': 10,
      };
      final result = groupForChart(distribution);

      expect(result, hasLength(6));
      expect(result.take(5).map((e) => e.key), ['A', 'B', 'C', 'D', 'E']);
      expect(result.last.key, 'Diğer');
      expect(result.last.value, 30); // F + G
      expect(result.fold(0, (sum, e) => sum + e.value), 280);
    });

    test('sıfır değerli kalemler dilim olmaz', () {
      expect(groupForChart({'A': 0, 'B': 5}).map((e) => e.key), ['B']);
    });
  });

  testWidgets('istatistik sayfası küçük ekranda iki sekmede de taşmaz', (tester) async {
    // 8 farklı derste odak geçmişi: grafik, "Diğer" grubu ve açıklamalar da çizilsin
    final sessions = [
      for (final (i, subject) in ['Matematik', 'Fizik', 'Kimya', 'Biyoloji', 'Türkçe', 'Tarih', 'Coğrafya', 'Felsefe'].indexed)
        {'date': '2026-10-1${i % 9}T10:00:00.000', 'durationMinutes': 80 - i * 5, 'subject': subject, 'isSuccess': true},
    ];
    SharedPreferences.setMockInitialValues({'focus_sessions_history': jsonEncode(sessions)});

    // Testin varsayılan yazı tipi her harfi kare çizer ve metinleri çok geniş ölçer;
    // gerçek cihazdaki genişlikler için uygulamanın kendi yazı tipini yükle
    final quicksand = FontLoader('Quicksand');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
    }
    await quicksand.load();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('home_widget'), (call) async => null);

    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => QuestionProvider(),
      // Tema yazı tipini vermezsek yüklenen Quicksand kullanılmaz
      child: MaterialApp(theme: ThemeData(fontFamily: 'Quicksand'), home: const StatsPage()),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // 8 ders: en büyük 5 + "Diğer"; toplam 500 dk ortada
    // Sayfada birden çok kaydırılabilir alan var (sekmeler); ilk sekmenin dikey listesini kaydır
    await tester.dragUntilVisible(find.text('Diğer'), find.byType(SingleChildScrollView).first, const Offset(0, -200));
    expect(find.text('Diğer'), findsOneWidget);
    expect(find.text('500'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Soru Dağılımı'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
