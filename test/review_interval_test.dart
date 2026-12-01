import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/screens/onboarding/onboarding_page.dart';

void main() {
  group('nextReviewInterval (artan tekrar aralıkları)', () {
    test('Zor her zaman 1, Orta her zaman 3 gün', () {
      for (final current in [1, 3, 7, 14, 30, 60]) {
        expect(nextReviewInterval(current, 0), 1);
        expect(nextReviewInterval(current, 1), 3);
      }
    });

    test('art arda Kolay aralığı 7 → 14 → 30 → 60 diye uzatır ve 60 günde durur', () {
      var interval = 1; // yeni eklenen soru
      final seen = <int>[];
      for (var i = 0; i < 6; i++) {
        interval = nextReviewInterval(interval, 2);
        seen.add(interval);
      }
      expect(seen, [7, 14, 30, 60, 60, 60]);
    });

    test('Zor ya da Orta sonrası Kolay yeniden 7 günden başlar', () {
      expect(nextReviewInterval(1, 2), 7);
      expect(nextReviewInterval(3, 2), 7);
    });

    test('aralık son zorluğu anlatmaya devam eder: 1 Zor, 3 Orta, 7+ Kolay', () {
      // Ana sayfadaki etiket ve arşiv önerisi bu eşleşmeye dayanıyor
      expect(nextReviewInterval(30, 0), 1);
      expect(nextReviewInterval(30, 1), 3);
      for (final current in [1, 3, 7, 14, 30, 60]) {
        expect(nextReviewInterval(current, 2), greaterThanOrEqualTo(7));
      }
    });
  });

  testWidgets('tanıtım sayfaları (uzayan tekrar metni dahil) küçük ekranda taşmaz', (tester) async {
    // Testin varsayılan yazı tipi metinleri çok geniş ölçer; uygulamanın kendi yazı tipiyle ölç
    final quicksand = FontLoader('Quicksand');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
    }
    await quicksand.load();

    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Quicksand'),
      home: const OnboardingPage(),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // İkinci sayfa: tekrar aralıklarını anlatan metin
    await tester.tap(find.text('İleri'));
    await tester.pumpAndSettle();
    expect(find.textContaining('7 günden 60 güne'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
