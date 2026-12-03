import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soru_takip_uygulamasi/widgets/drawing_canvas.dart';
import 'package:soru_takip_uygulamasi/widgets/full_screen_image_viewer.dart';

// Dosya yok: görüntüleyici hata görselini (240x240) çizer, tuval onun üstünde ekranın ortasında
const _path = '/yok/soru.jpg';
const _center = Offset(160, 284);

Future<void> _loadQuicksand() async {
  final quicksand = FontLoader('Quicksand');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    quicksand.addFont(rootBundle.load('assets/fonts/Quicksand-$weight.ttf'));
  }
  await quicksand.load();
}

Future<void> _pumpViewer(
  WidgetTester tester, {
  bool draw = false,
  String? answer,
  String? solution,
  VoidCallback? onReveal,
}) async {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(fontFamily: 'Quicksand'),
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => FullScreenImageViewer(
                imagePath: _path,
                heroTag: 'test',
                correctAnswer: answer,
                solutionImagePath: solution,
                startInDrawMode: draw,
                onAnswerRevealed: onReveal,
              ),
            ),
          ),
          child: const Text('AÇ'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('AÇ'));
  await _settleImage(tester);
}

/// Görsel gerçek dosyadan okunur (sahte zamanda bitmez): okuma hatası gerçek zamanda beklenir,
/// ardından hata görseli (240x240) çizilir ve çizim alanı boyut kazanır
Future<void> _settleImage(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await tester.pumpAndSettle();
}

DrawingController _memory() => DrawingMemory.acquire(_path);

void main() {
  setUp(DrawingMemory.resetForTest);
  tearDown(DrawingMemory.resetForTest);

  testWidgets('cevap görüntüleyicide açılır, çözüm düğmesi gelir ve kart haberdar edilir', (tester) async {
    await _loadQuicksand();
    var revealed = false;
    await _pumpViewer(tester, answer: 'C', solution: '/yok/cozum.jpg', onReveal: () => revealed = true);

    expect(find.text('Kalemle çalış'), findsOneWidget);
    expect(find.text('Cevap: C'), findsNothing);
    await tester.tap(find.text('Cevabı göster'));
    await tester.pump();
    expect(find.text('Cevap: C'), findsOneWidget);
    expect(find.text('Çözümü gör'), findsOneWidget);
    expect(revealed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('kalem modu dar ekranda taşmaz; araçlar ve seçenekleri değişir', (tester) async {
    await _loadQuicksand();
    await _pumpViewer(tester, draw: true);

    for (final label in ['Kalem', 'Fosforlu', 'Silgi', 'Bitti']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.bySemanticsLabel('Kırmızı renk'), findsOneWidget);
    expect(find.bySemanticsLabel('Kalın kalem'), findsOneWidget);

    await tester.tap(find.text('Fosforlu'));
    await tester.pump();
    expect(find.bySemanticsLabel('Sarı renk'), findsOneWidget);
    expect(find.bySemanticsLabel('Kırmızı renk'), findsNothing);

    await tester.tap(find.text('Silgi'));
    await tester.pump();
    expect(find.text('Silmek istediğin yerin üzerinden geç.'), findsOneWidget);

    await tester.tap(find.text('Bitti'));
    await tester.pump();
    expect(find.text('Kalemle çalış'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('çizim, geri al / ileri al ve tümünü sil (geri alınabilir)', (tester) async {
    await _pumpViewer(tester, draw: true);
    final drawing = _memory();

    await tester.dragFrom(_center, const Offset(60, 20));
    await tester.pump();
    expect(drawing.strokes, hasLength(1));

    await tester.tap(find.byTooltip('Geri al'));
    await tester.pump();
    expect(drawing.isEmpty, isTrue);
    await tester.tap(find.byTooltip('İleri al'));
    await tester.pump();
    expect(drawing.strokes, hasLength(1));

    await tester.tap(find.byTooltip('Tümünü sil'));
    await tester.pump();
    expect(drawing.isEmpty, isTrue);
    await tester.tap(find.byTooltip('Geri al'));
    await tester.pump();
    expect(drawing.strokes, hasLength(1));
    DrawingMemory.release(_path);
  });

  testWidgets('ikinci parmak hemen değince çizgi iz bırakmaz (yakınlaştırma)', (tester) async {
    await _pumpViewer(tester, draw: true);
    final drawing = _memory();

    final first = await tester.startGesture(_center);
    await first.moveBy(const Offset(10, 0));
    final second = await tester.startGesture(_center + const Offset(60, 60), pointer: 2);
    await tester.pump();
    await first.moveBy(const Offset(-20, -20));
    await second.moveBy(const Offset(20, 20));
    await first.up();
    await second.up();
    await tester.pump();

    expect(drawing.isEmpty, isTrue);
    expect(drawing.canUndo, isFalse);

    // Karşılaştırma: tek parmak aynı hareketle çizer (yani yukarıdaki boşluk çizim alanından değil)
    await tester.dragFrom(_center, const Offset(30, 0));
    await tester.pump();
    expect(drawing.strokes, hasLength(1));
    DrawingMemory.release(_path);
  });

  testWidgets('görüntüleyici kapatılıp açılınca çizim yerinde durur', (tester) async {
    await _pumpViewer(tester, draw: true);
    await tester.dragFrom(_center, const Offset(60, 20));
    await tester.tap(find.byTooltip('Kapat'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('AÇ'));
    await _settleImage(tester);
    final drawing = _memory();
    expect(drawing.strokes, hasLength(1));
    DrawingMemory.release(_path);
  });
}
