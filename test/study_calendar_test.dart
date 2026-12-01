import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soru_takip_uygulamasi/services/stats_service.dart';
import 'package:soru_takip_uygulamasi/widgets/study_calendar.dart';

void main() {
  test('odak dakikaları gün gün toplanır; yarıda kalan seanslar sayılmaz', () {
    final byDay = dailyFocusMinutes([
      FocusSession(date: DateTime(2026, 11, 14, 9, 0), durationMinutes: 25, isSuccess: true),
      FocusSession(date: DateTime(2026, 11, 14, 23, 50), durationMinutes: 25, isSuccess: true),
      FocusSession(date: DateTime(2026, 11, 14, 12, 0), durationMinutes: 40, isSuccess: false),
      FocusSession(date: DateTime(2026, 11, 15, 0, 5), durationMinutes: 50, isSuccess: true),
    ]);
    expect(byDay, {DateTime(2026, 11, 14): 50, DateTime(2026, 11, 15): 50});
  });

  test('renk basamakları ve süre metni', () {
    expect([0, 1, 25, 29, 30, 59, 60, 119, 120, 300].map(focusLevel), [0, 1, 1, 1, 2, 2, 3, 3, 4, 4]);
    expect(formatFocusDuration(45), '45 dk');
    expect(formatFocusDuration(120), '2 sa');
    expect(formatFocusDuration(510), '8 sa 30 dk');
  });

  group('StudyCalendar', () {
    final now = DateTime(2026, 11, 20, 10);
    final data = {
      DateTime(2026, 11, 14): 50,
      DateTime(2026, 11, 3): 130,
      DateTime(2026, 10, 2): 25,
    };

    Future<void> pump(WidgetTester tester, {double textScale = 1.0}) async {
      final quicksand = FontLoader('Quicksand');
      for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
        quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
      }
      await quicksand.load();
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Quicksand'),
        home: MediaQuery(
          data: MediaQueryData(size: const Size(320, 900), textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: StudyCalendar(minutesByDay: data, now: now),
            ),
          ),
        ),
      ));
    }

    testWidgets('bu ayı özetler, güne dokununca o günü gösterir', (tester) async {
      await pump(tester);
      expect(find.text('Kasım 2026'), findsOneWidget);
      expect(find.text('Bu ayda 2 gün çalıştın, toplam 3 sa.'), findsOneWidget);

      await tester.tap(find.text('14'));
      await tester.pump();
      expect(find.text('14 Kasım · 50 dk odak'), findsOneWidget);

      await tester.tap(find.text('14')); // ikinci dokunuş seçimi kaldırır
      await tester.pump();
      expect(find.text('Bu ayda 2 gün çalıştın, toplam 3 sa.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('en eski seansın ayına kadar geri gidilir, gelecek aya geçilmez', (tester) async {
      await pump(tester);
      final next = find.widgetWithIcon(IconButton, Icons.chevron_right);
      final previous = find.widgetWithIcon(IconButton, Icons.chevron_left);
      expect(tester.widget<IconButton>(next).onPressed, isNull);

      await tester.tap(previous);
      await tester.pump();
      expect(find.text('Ekim 2026'), findsOneWidget);
      expect(find.text('Bu ayda 1 gün çalıştın, toplam 25 dk.'), findsOneWidget);
      expect(tester.widget<IconButton>(previous).onPressed, isNull); // daha eski veri yok

      await tester.tap(next);
      await tester.pump();
      expect(find.text('Kasım 2026'), findsOneWidget);
    });

    testWidgets('gelecekteki günlere dokunulmaz', (tester) async {
      await pump(tester);
      await tester.tap(find.text('25'));
      await tester.pump();
      expect(find.text('Bu ayda 2 gün çalıştın, toplam 3 sa.'), findsOneWidget);
    });

    testWidgets('büyük yazı boyutunda dar ekranda taşmaz', (tester) async {
      await pump(tester, textScale: 2.0);
      expect(tester.takeException(), isNull);
    });
  });
}
