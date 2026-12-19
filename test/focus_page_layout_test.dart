import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soru_takip_uygulamasi/screens/home/focus_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Ses ve ekran kilidi eklentileri testte yok; çağrılarını sessizce yanıtla
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in const [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
      'dev.fluttercommunity.plus/wakelock_plus',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), (call) async => null);
    }
  });

  // Kullanıcı bildirimi: küçük ekranlarda "BOTTOM OVERFLOWED BY 14 PIXELS"
  for (final size in const [Size(360, 640), Size(320, 568), Size(412, 915)]) {
    testWidgets('odak sayfası ${size.width.toInt()}x${size.height.toInt()} ekranda taşmaz', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MaterialApp(home: FocusPage()));
      await tester.pump(const Duration(seconds: 1));

      // Taşma olsaydı Flutter burada bir hata (exception) raporlardı
      expect(tester.takeException(), isNull);
      // Başlat düğmesi kaydırmadan görünür
      expect(tester.getRect(find.text('Odaklanmaya başla')).bottom, lessThanOrEqualTo(size.height));
    });
  }
}
