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

  // Cihazda bulundu: sayfa dikey telefonda sığmıyor, kenarda yarım kalan "Ders seç" çipi hata gibi görünüyordu
  group('kaydırılan alanın alt kenarı', () {
    final edgeFade = find.byWidgetPredicate(
      (w) => w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).gradient is LinearGradient,
    );
    double fadeOpacity(WidgetTester tester) =>
        tester.widget<AnimatedOpacity>(find.ancestor(of: edgeFade, matching: find.byType(AnimatedOpacity)).first).opacity;

    Future<void> pumpAt(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: FocusPage()));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('aşağıda içerik varken zemine solar; sona kaydırınca solma kalkar', (tester) async {
      await pumpAt(tester, const Size(360, 640));
      expect(fadeOpacity(tester), 1);

      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -800));
      await tester.pumpAndSettle();
      expect(fadeOpacity(tester), 0);
      expect(find.text('Ders seç').hitTestable(), findsOneWidget);
    });

    testWidgets('sayfa sığıyorsa solma yok', (tester) async {
      await pumpAt(tester, const Size(412, 915));
      expect(tester.state<ScrollableState>(find.byType(Scrollable).first).position.maxScrollExtent, 0);
      expect(fadeOpacity(tester), 0);
    });
  });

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

    testWidgets('"Nefes al" söndükten sonra "Nefes ver" gelir: iki yazı üst üste binmez', (tester) async {
      await startBreathing(tester);
      double opacity(String text) => tester
          .widget<FadeTransition>(find.ancestor(of: find.text(text), matching: find.byType(FadeTransition)).first)
          .opacity
          .value;
      await tester.pump(const Duration(milliseconds: 2700)); // daire küçülmeye başladı: yazı değişir
      await tester.pump(const Duration(milliseconds: 100)); // geçişin ilk yarısı: eski yazı sönüyor
      expect(opacity('Nefes al'), greaterThan(0));
      expect(opacity('Nefes ver'), 0);
      await tester.pump(const Duration(milliseconds: 200)); // ikinci yarısı: eski yazı gitti, yenisi geliyor
      expect(opacity('Nefes al'), 0);
      expect(opacity('Nefes ver'), greaterThan(0));
      await tester.pumpWidget(const SizedBox());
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
