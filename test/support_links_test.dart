import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/core/constants.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/providers/streak_provider.dart';
import 'package:soru_takip_uygulamasi/providers/theme_provider.dart';
import 'package:soru_takip_uygulamasi/screens/settings/settings_page.dart';
import 'package:soru_takip_uygulamasi/services/support_links.dart';

void main() {
  group('mağaza bağlantısı', () {
    test('Android Play bağlantısını verir', () {
      expect(storeUrl(TargetPlatform.android), AppConstants.playStoreUrl);
    });
    test('iOS App Store numarası varsa App Store, yoksa Play bağlantısını verir', () {
      expect(storeUrl(TargetPlatform.iOS, appStoreId: '123'), 'https://apps.apple.com/app/id123');
      expect(storeUrl(TargetPlatform.iOS, appStoreId: null), AppConstants.playStoreUrl);
    });
    test('"Uygulamayı Değerlendir" iOS\'ta App Store numarası olmadan gösterilmez', () {
      expect(canOpenStoreListing(TargetPlatform.android, appStoreId: null), isTrue);
      expect(canOpenStoreListing(TargetPlatform.iOS, appStoreId: null), isFalse);
      expect(canOpenStoreListing(TargetPlatform.iOS, appStoreId: '123'), isTrue);
    });
  });

  test('paylaşım metni bağlantıyı içerir, ünlem yok', () {
    final text = appShareText('https://ornek');
    expect(text, endsWith('https://ornek'));
    expect(text, isNot(contains('!')));
  });

  test('geri bildirim e-postası konu ve sürümle açılır, boşluklar %20', () {
    final uri = feedbackMailUri('destek@ornek.com', version: '1.0.0', platformName: 'Android');
    expect(uri.scheme, 'mailto');
    expect(uri.path, 'destek@ornek.com');
    expect(uri.toString(), isNot(contains('+')));
    expect(uri.toString(), contains('subject=Zen%20Studyo%20geri%20bildirim'));
    // Gövdenin sonunda uygulama bilgisi (çözümlenmiş hâli)
    expect(Uri.decodeComponent(uri.query), contains('Zen Studyo · 1.0.0 · Android'));
  });

  testWidgets('Ayarlar\'daki Destek kartı', (tester) async {
    SharedPreferences.setMockInitialValues({'selectedExam': 'YKS'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/package_info'),
      (call) async => {'appName': 'Zen', 'packageName': 'x', 'version': '1.0.0', 'buildNumber': '1'},
    );
    tester.view.physicalSize = const Size(412, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => QuestionProvider()),
        ChangeNotifierProvider(create: (_) => StreakProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: const MaterialApp(home: SettingsPage()),
    ));
    await tester.pump();

    expect(find.text('Uygulamayı Değerlendir'), findsOneWidget); // test platformu Android
    expect(find.text('Arkadaşınla Paylaş'), findsOneWidget);
    expect(find.text('Gizlilik Politikası'), findsOneWidget);
    // Destek adresi tanımlanana kadar gizli
    expect(find.text('Geri Bildirim Gönder'), AppConstants.supportEmail == null ? findsNothing : findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
