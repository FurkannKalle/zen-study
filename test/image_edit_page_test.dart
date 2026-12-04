import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soru_takip_uygulamasi/screens/add_question/image_edit_page.dart';
import 'package:soru_takip_uygulamasi/widgets/drawing_canvas.dart';

Future<ui.Image> _whiteImage(int w, int h) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = Colors.white);
  return recorder.endRecording().toImage(w, h);
}

Future<Color> _pixel(ui.Image image, int x, int y) async {
  final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final i = (y * image.width + x) * 4;
  return Color.fromARGB(data.getUint8(i + 3), data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
}

void main() {
  testWidgets('çizim görselin gerçek çözünürlüğüne büyütülür; silgi fotoğrafı değil mürekkebi siler', (tester) async {
    await tester.runAsync(() async {
      final source = await _whiteImage(200, 100);
      // Ekranda görsel 100x50 görünüyordu: çizgi y=10'da, x 10..90
      final strokes = [
        DrawingStroke(color: const Color(0xFFFF0000), width: 4, points: const [Offset(10, 10), Offset(90, 10)]),
        DrawingStroke(color: Colors.black, width: 10, points: const [Offset(50, 0), Offset(50, 30)], tool: DrawingTool.eraser),
      ];
      final out = await renderDrawingOnImage(source, const Size(100, 50), strokes);

      expect(out.width, 200);
      expect(out.height, 100);
      expect(await _pixel(out, 40, 20), const Color(0xFFFF0000), reason: 'ekrandaki (20,10) görselde (40,20)');
      expect(await _pixel(out, 100, 20), const Color(0xFFFFFFFF), reason: 'silgi mürekkebi sildi, beyaz fotoğraf duruyor');
      expect(await _pixel(out, 40, 60), const Color(0xFFFFFFFF));
    });
  });

  group('ImageEditPage', () {
    Future<List<Object?>> open(WidgetTester tester) async {
      final quicksand = FontLoader('Quicksand');
      for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
        quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
      }
      await quicksand.load();
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final results = <Object?>[];
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Quicksand'),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => results.add(await Navigator.push<String?>(
                context,
                MaterialPageRoute(builder: (_) => ImageEditPage(imageFile: File('/yok/foto.jpg'))),
              )),
              child: const Text('DÜZENLE'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('DÜZENLE'));
      await tester.pumpAndSettle();
      // Görsel gerçek dosyadan okunur: okuma hatası gerçek zamanda beklenir, çizim alanı boyut kazanır
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      return results;
    }

    testWidgets('tekrardaki kalemle aynı araçlar; dar ekranda taşmaz', (tester) async {
      await open(tester);
      for (final label in ['Kalem', 'Fosforlu', 'Silgi', 'Kaydet']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.byTooltip('Geri al'), findsOneWidget);
      expect(find.byTooltip('İleri al'), findsOneWidget);
      expect(find.byTooltip('Tümünü sil'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('çizim yokken "Kaydet" görseli değiştirmeden kapanır', (tester) async {
      final results = await open(tester);
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(find.text('DÜZENLE'), findsOneWidget);
      expect(results, [null]);
    });

    testWidgets('kaydedilmemiş çizimle geri dönmek onay ister', (tester) async {
      final results = await open(tester);
      await tester.dragFrom(const Offset(160, 284), const Offset(60, 20));
      await tester.pump();

      await tester.tap(find.byTooltip('Vazgeç'));
      await tester.pumpAndSettle();
      expect(find.text('Çizim kaydedilmesin mi?'), findsOneWidget);
      await tester.tap(find.text('Vazgeç').last); // pencereyi kapat, çizim kalsın
      await tester.pumpAndSettle();
      expect(find.text('Kaydet'), findsOneWidget);

      await tester.tap(find.byTooltip('Vazgeç'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sil ve çık'));
      await tester.pumpAndSettle();
      expect(find.text('DÜZENLE'), findsOneWidget);
      expect(results, [null]);
    });

    testWidgets('her şey geri alınınca onay sormadan çıkılır', (tester) async {
      await open(tester);
      await tester.dragFrom(const Offset(160, 284), const Offset(60, 20));
      await tester.pump();
      await tester.tap(find.byTooltip('Geri al'));
      await tester.pump();
      await tester.tap(find.byTooltip('Vazgeç'));
      await tester.pumpAndSettle();
      expect(find.text('Çizim kaydedilmesin mi?'), findsNothing);
      expect(find.text('DÜZENLE'), findsOneWidget);
    });
  });
}
