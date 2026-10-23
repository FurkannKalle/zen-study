import 'package:flutter_test/flutter_test.dart';
import 'package:soru_takip_uygulamasi/screens/review/review_page.dart';

void main() {
  group('swipeHintFor', () {
    test('küçük hareketlerde ipucu göstermez', () {
      expect(swipeHintFor(0, 0), isNull);
      expect(swipeHintFor(9, -9), isNull);
    });

    test('sağa sürükleme Kolay, sola sürükleme Zor', () {
      expect(swipeHintFor(50, 5)?.difficulty, 2);
      expect(swipeHintFor(-50, 5)?.difficulty, 0);
    });

    test('yukarı sürükleme Orta, aşağı sürükleme ipucu yok', () {
      expect(swipeHintFor(5, -60)?.difficulty, 1);
      expect(swipeHintFor(5, 60), isNull);
    });

    test('belirginlik eşikte 1 olur ve aşılınca 1de kalır', () {
      expect(swipeHintFor(50, 0)!.strength, closeTo(0.5, 1e-9));
      expect(swipeHintFor(100, 0)!.strength, 1.0);
      expect(swipeHintFor(250, 0)!.strength, 1.0);
    });

    test('baskın eksen kazanır', () {
      expect(swipeHintFor(40, -60)?.difficulty, 1); // dikey baskın
      expect(swipeHintFor(-70, -30)?.difficulty, 0); // yatay baskın
    });
  });
}
