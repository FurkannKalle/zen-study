import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soru_takip_uygulamasi/widgets/drawing_canvas.dart';

void main() {
  group('DrawingMemory', () {
    late DateTime clock;
    setUp(() {
      DrawingMemory.resetForTest();
      clock = DateTime(2026, 12, 3, 10);
      DrawingMemory.now = () => clock;
    });
    tearDown(DrawingMemory.resetForTest);

    test('kapatıp açınca aynı çizim gelir', () {
      final first = DrawingMemory.acquire('soru.jpg');
      first.startStroke(Offset.zero, color: Colors.red, width: 3);
      first.endStroke();
      DrawingMemory.release('soru.jpg');

      clock = clock.add(const Duration(minutes: 29));
      final again = DrawingMemory.acquire('soru.jpg');
      expect(identical(first, again), isTrue);
      expect(again.strokes, hasLength(1));
      expect(again.canUndo, isTrue, reason: 'geri alma geçmişi de korunur');
    });

    test('30 dakika dokunulmayan çizim silinir, soru temiz gelir', () {
      final first = DrawingMemory.acquire('soru.jpg');
      first.startStroke(Offset.zero, color: Colors.red, width: 3);
      DrawingMemory.release('soru.jpg');

      clock = clock.add(const Duration(minutes: 31));
      expect(DrawingMemory.acquire('soru.jpg').isEmpty, isTrue);
    });

    test('açık görüntüleyicinin çizimi süresi geçse de silinmez', () {
      final open = DrawingMemory.acquire('soru.jpg');
      open.startStroke(Offset.zero, color: Colors.red, width: 3);
      clock = clock.add(const Duration(hours: 1));
      DrawingMemory.acquire('cozum.jpg'); // başka görüntüleyici açılır (eskileri temizler)
      expect(open.strokes, hasLength(1));
      expect(identical(DrawingMemory.acquire('soru.jpg'), open), isTrue);
    });
  });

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

    test('ileri al; yeni çizgi ileri alma geçmişini siler', () {
      final controller = DrawingController();
      controller.startStroke(const Offset(1, 1), color: Colors.red, width: 3);
      controller.endStroke();
      controller.undo();
      expect(controller.isEmpty, isTrue);
      expect(controller.canRedo, isTrue);

      controller.redo();
      expect(controller.strokes, hasLength(1));
      expect(controller.canRedo, isFalse);

      controller.undo();
      controller.startStroke(const Offset(2, 2), color: Colors.blue, width: 3);
      expect(controller.canRedo, isFalse);
    });

    test('tümünü silmek de geri alınır ve ileri alınır', () {
      final controller = DrawingController();
      for (var i = 0; i < 3; i++) {
        controller.startStroke(Offset(i * 10.0, 0), color: Colors.red, width: 3);
        controller.endStroke();
      }
      controller.clear();
      expect(controller.isEmpty, isTrue);

      controller.undo();
      expect(controller.strokes, hasLength(3));
      controller.redo();
      expect(controller.isEmpty, isTrue);
      controller.undo();
      controller.undo(); // son çizgi
      expect(controller.strokes, hasLength(2));
    });

    test('yarım kalan çizgi iptal edilince iz ve geçmiş kalmaz', () {
      final controller = DrawingController();
      controller.startStroke(const Offset(1, 1), color: Colors.red, width: 3);
      controller.endStroke();
      controller.startStroke(const Offset(5, 5), color: Colors.red, width: 3);
      controller.extendStroke(const Offset(9, 9));
      controller.cancelStroke();

      expect(controller.strokes, hasLength(1));
      controller.undo();
      expect(controller.isEmpty, isTrue);
      expect(controller.canUndo, isFalse);
    });

    test('titreşimden gelen çok yakın noktalar eklenmez', () {
      final controller = DrawingController();
      controller.startStroke(Offset.zero, color: Colors.red, width: 10);
      controller.extendStroke(const Offset(1, 0)); // 2 birimden yakın
      controller.extendStroke(const Offset(5, 0));
      expect(controller.strokes.single.points, [Offset.zero, const Offset(5, 0)]);
    });

    test('pürüzsüz yol ilk ve son noktadan geçer', () {
      final path = smoothPath(const [Offset(0, 0), Offset(10, 20), Offset(30, 10), Offset(50, 40)]);
      final bounds = path.getBounds();
      expect(bounds.left, 0);
      expect(bounds.top, 0);
      expect(bounds.right, 50);
      expect(bounds.bottom, 40);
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

    testWidgets('seçili araç ve kalınlık çizgiye geçer', (tester) async {
      final controller = DrawingController();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 300,
            child: DrawingCanvas(
              controller: controller,
              enabled: true,
              color: Colors.yellow,
              tool: DrawingTool.highlighter,
              strokeWidth: 20,
            ),
          ),
        ),
      ));
      await tester.dragFrom(const Offset(50, 50), const Offset(100, 0));
      expect(controller.strokes.single.tool, DrawingTool.highlighter);
      expect(controller.strokes.single.width, 20);
    });

    testWidgets('tablet kalemi algılanınca avuç içi (parmak) çizmez; kalemin silgi ucu siler', (tester) async {
      final controller = DrawingController();
      await tester.pumpWidget(buildCanvas(controller, enabled: true));

      final pen = await tester.startGesture(const Offset(100, 100), kind: PointerDeviceKind.stylus);
      await pen.moveBy(const Offset(30, 0));
      await pen.up();
      expect(controller.strokes, hasLength(1));

      final palm = await tester.startGesture(const Offset(150, 150), pointer: 7);
      await palm.moveBy(const Offset(30, 30));
      await palm.up();
      expect(controller.strokes, hasLength(1), reason: 'kalem varken parmak dokunuşu çizgi bırakmamalı');

      final eraser = await tester.startGesture(const Offset(100, 100), kind: PointerDeviceKind.invertedStylus, pointer: 9);
      await eraser.moveBy(const Offset(30, 0));
      await eraser.up();
      expect(controller.strokes.last.tool, DrawingTool.eraser);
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
