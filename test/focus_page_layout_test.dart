import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/screens/home/focus_page.dart';
import 'package:soru_takip_uygulamasi/services/focus_service.dart';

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

  Future<void> pumpFocus(WidgetTester tester, {bool reduceMotion = false}) async {
    // Bildirim izni sorulmuş sayılır: izin penceresi testin konusu değil
    SharedPreferences.setMockInitialValues({'notification_permission_asked': true});
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      // Sistemde "Animasyonları kaldır" açık gibi
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: const FocusPage(),
    ));
    await tester.pump(const Duration(seconds: 1));
  }

  group('seans tamamlanınca', () {
    // Halkanın arkasındaki ışık (konfeti yerine)
    final glow = find.byWidgetPredicate(
      (w) => w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).gradient is RadialGradient,
    );

    testWidgets('halkanın arkasında bir kez ışık yayılır, sonra söner', (tester) async {
      await pumpFocus(tester);
      expect(glow, findsNothing);
      FocusService.instance.completedFocusCount.value++;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(glow, findsOneWidget);
      await tester.pumpAndSettle(); // tek seferlik: biter
      expect(glow, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('animasyonlar kapalıyken ışık oynamaz', (tester) async {
      await pumpFocus(tester, reduceMotion: true);
      FocusService.instance.completedFocusCount.value++;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(glow, findsNothing);
    });
  });

  group('nefes', () {
    Future<void> startBreathing(WidgetTester tester, {bool reduceMotion = false}) async {
      await pumpFocus(tester, reduceMotion: reduceMotion);
      await tester.tap(find.text('Odaklanmaya başla'));
      await tester.pump(); // izin kontrolü
      await tester.pump(); // nefesin ilk karesi
    }

    testWidgets('yazı dairenin ritmine eşlik eder: büyürken "Nefes al", küçülürken "Nefes ver"', (tester) async {
      await startBreathing(tester);
      expect(find.text('Nefes al'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2700));
      await tester.pump(const Duration(milliseconds: 450)); // yazının geçişi
      expect(find.text('Nefes ver'), findsOneWidget);
      expect(find.text('Nefes al'), findsNothing);
      await tester.pumpWidget(const SizedBox()); // seans başlamadan kapat (5 sn'lik zamanlayıcı iptal olur)
    });

    testWidgets('animasyonlar kapalıyken daire durur, yazı sabit kalır', (tester) async {
      await startBreathing(tester, reduceMotion: true);
      await tester.pumpAndSettle(); // sonsuz animasyon olsaydı burada zaman aşımı olurdu
      expect(find.text('Derin bir nefes al.'), findsOneWidget);
      expect(find.text('Seans birazdan başlıyor.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
