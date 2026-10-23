import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soru_takip_uygulamasi/widgets/drawing_canvas.dart';

void main() {
  group('DrawingController', () {
    test('çizgi başlatır, uzatır, geri alır ve temizler', () {
      final controller = DrawingController();
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.startStroke(const Offset(1, 1), color: Colors.red, width: 3);
      controller.extendStroke(const Offset(5, 5));
      controller.startStroke(const Offset(10, 10), color: Colors.blue, width: 3);

      expect(controller.strokes, hasLength(2));
      expect(controller.strokes.first.points, [const Offset(1, 1), const Offset(5, 5)]);
      expect(controller.strokes.last.color, Colors.blue);

      controller.undo();
      expect(controller.strokes, hasLength(1));

      controller.clear();
      expect(controller.isEmpty, isTrue);
      expect(notifications, 5);
    });

    test('boşken geri alma ve temizleme dinleyicileri tetiklemez', () {
      final controller = DrawingController();
      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.undo();
      controller.clear();
      controller.extendStroke(const Offset(1, 1)); // başlamamış çizgi uzatılamaz

      expect(controller.isEmpty, isTrue);
      expect(notifications, 0);
    });
  });

  group('DrawingCanvas', () {
    Widget buildCanvas(DrawingController controller, {required bool enabled}) {
      return MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 300,
            child: DrawingCanvas(controller: controller, enabled: enabled, color: Colors.red),
          ),
        ),
      );
    }

    testWidgets('açıkken sürükleme bir çizgi oluşturur', (tester) async {
      final controller = DrawingController();
      await tester.pumpWidget(buildCanvas(controller, enabled: true));

      await tester.dragFrom(const Offset(100, 100), const Offset(50, 30));
      await tester.pump();

      expect(controller.strokes, hasLength(1));
      expect(controller.strokes.single.color, Colors.red);
      expect(controller.strokes.single.points.length, greaterThan(1));
    });

    testWidgets('kapalıyken dokunma almaz, çizgi oluşmaz', (tester) async {
      final controller = DrawingController();
      await tester.pumpWidget(buildCanvas(controller, enabled: false));

      await tester.dragFrom(const Offset(100, 100), const Offset(50, 30));
      await tester.pump();

      expect(controller.isEmpty, isTrue);
    });

    testWidgets('InteractiveViewer içinde, kaydırma/yakınlaştırma kapalıyken sürükleme çizgiye dönüşür', (tester) async {
      final controller = DrawingController();
      final transform = TransformationController(Matrix4.identity()..scaleByDouble(2.0, 2.0, 1.0, 1.0));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: InteractiveViewer(
            transformationController: transform,
            maxScale: 4,
            panEnabled: false,
            scaleEnabled: false,
            child: SizedBox(
              width: 300,
              height: 300,
              child: DrawingCanvas(controller: controller, enabled: true, color: Colors.blue),
            ),
          ),
        ),
      ));

      final before = transform.value.clone();
      await tester.dragFrom(const Offset(100, 100), const Offset(60, 0));
      await tester.pump();

      expect(controller.strokes, hasLength(1));
      // 2x yakınlaştırmada ekran (100,100) noktası görsel koordinatında (50,50)'ye denk gelir
      expect(controller.strokes.single.points.first, const Offset(50, 50));
      expect(transform.value, before, reason: 'çizim sırasında görsel kaymamalı');
    });

    testWidgets('ikinci parmak yeni çizgi başlatmaz', (tester) async {
      final controller = DrawingController();
      await tester.pumpWidget(buildCanvas(controller, enabled: true));

      final first = await tester.startGesture(const Offset(100, 100));
      final second = await tester.startGesture(const Offset(200, 200), pointer: 2);
      await second.moveBy(const Offset(10, 10));
      await first.moveBy(const Offset(20, 0));
      await second.up();
      await first.up();
      await tester.pump();

      expect(controller.strokes, hasLength(1));
      expect(controller.strokes.single.points.first, const Offset(100, 100));
    });
  });
}
