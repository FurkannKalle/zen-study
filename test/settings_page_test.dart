import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/core/licenses.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/providers/streak_provider.dart';
import 'package:soru_takip_uygulamasi/providers/theme_provider.dart';
import 'package:soru_takip_uygulamasi/screens/settings/settings_page.dart';
import 'package:soru_takip_uygulamasi/services/crash_reporting.dart';
import 'package:soru_takip_uygulamasi/widgets/brand_mark.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/package_info'),
      (call) async => {'appName': 'Zen', 'packageName': 'x', 'version': '1.0.0', 'buildNumber': '1'},
    );
  });

  test('Quicksand lisansı lisans sayfasına eklenir', () async {
    registerBundledLicenses();
    final entries = await LicenseRegistry.licenses.toList();
    final quicksand = entries.where((e) => e.packages.contains('Quicksand')).toList();
    expect(quicksand, hasLength(1));
    final text = quicksand.single.paragraphs.map((p) => p.text).join('\n');
    expect(text, contains('SIL OPEN FONT LICENSE Version 1.1'));
    expect(text, contains('Quicksand Project Authors'));
  });

  group('hata raporları tercihi', () {
    test('varsayılan açık', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await CrashReporting.isEnabled(), isTrue);
    });

    test('kapatılınca kaydedilir (Sentry başlamamışken de sorun çıkmaz)', () async {
      SharedPreferences.setMockInitialValues({});
      await CrashReporting.setEnabled(false);
      expect(await CrashReporting.isEnabled(), isFalse);
      await CrashReporting.setEnabled(true);
      expect(await CrashReporting.isEnabled(), isTrue);
    });
  });

  Future<void> pumpSettings(WidgetTester tester, {Map<String, Object> prefs = const {}}) async {
    SharedPreferences.setMockInitialValues({'selectedExam': 'YKS', ...prefs});
    tester.view.physicalSize = const Size(320, 568);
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
  }

  testWidgets('başlık dahil bütün sayfa kayar, en alttaki satırlara küçük ekranda ulaşılır', (tester) async {
    await pumpSettings(tester);

    // Logo da listenin içinde: sayfayla birlikte kayıp gider
    expect(find.descendant(of: find.byType(Scrollable), matching: find.byType(BrandMark)), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Açık Kaynak Lisansları'), 300);
    expect(find.text('Açık Kaynak Lisansları'), findsOneWidget);
    expect(find.text('Hata Raporları'), findsOneWidget);
    expect(find.byType(BrandMark), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hata raporları anahtarı tercihi kaydeder, açınca yeniden açılışta başlayacağını söyler', (tester) async {
    await pumpSettings(tester, prefs: {CrashReporting.prefKey: false});
    await tester.scrollUntilVisible(find.text('Hata Raporları'), 300);
    await tester.ensureVisible(find.widgetWithText(ListTile, 'Hata Raporları'));
    await tester.pumpAndSettle();

    final toggle = find.descendant(of: find.widgetWithText(ListTile, 'Hata Raporları'), matching: find.byType(Switch));
    expect(tester.widget<Switch>(toggle).value, isFalse);

    await tester.tap(toggle);
    await tester.pump();
    await tester.pump();
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(await CrashReporting.isEnabled(), isTrue);
    expect(find.text('Hata raporları uygulamayı yeniden açtığında başlar.'), findsOneWidget);
  });

  testWidgets('"Açık Kaynak Lisansları" lisans sayfasını açar', (tester) async {
    await pumpSettings(tester);
    await tester.scrollUntilVisible(find.text('Açık Kaynak Lisansları'), 300);
    await tester.ensureVisible(find.text('Açık Kaynak Lisansları'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Açık Kaynak Lisansları'));
    // Lisanslar yüklenirken dönen gösterge durmaz; pumpAndSettle yerine sabit bekleme
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(LicensePage), findsOneWidget);
  });
}
