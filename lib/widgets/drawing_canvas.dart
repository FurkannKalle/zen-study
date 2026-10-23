import 'package:flutter/material.dart';

/// Tek bir kalem darbesi (parmak basılıp kaldırılana kadar çizilen çizgi)
class DrawingStroke {
  final Color color;
  final double width;
  final List<Offset> points;

  DrawingStroke({required this.color, required this.width, required this.points});
}

/// Çizgileri tutar; geri alma ve temizleme sunar. Çizimler geçicidir, diske yazılmaz.
class DrawingController extends ChangeNotifier {
  final List<DrawingStroke> _strokes = [];

  List<DrawingStroke> get strokes => List.unmodifiable(_strokes);
  bool get isEmpty => _strokes.isEmpty;

  void startStroke(Offset point, {required Color color, required double width}) {
    _strokes.add(DrawingStroke(color: color, width: width, points: [point]));
    notifyListeners();
  }

  void extendStroke(Offset point) {
    if (_strokes.isEmpty) return;
    _strokes.last.points.add(point);
    notifyListeners();
  }

  void undo() {
    if (_strokes.isEmpty) return;
    _strokes.removeLast();
    notifyListeners();
  }

  void clear() {
    if (_strokes.isEmpty) return;
    _strokes.clear();
    notifyListeners();
  }
}

/// Altındaki içeriğin (ör. soru görseli) üzerine serbest çizim katmanı.
///
/// Dokunmalar GestureDetector yerine Listener ile alınır: böylece InteractiveViewer gibi
/// üst bileşenlerin hareket tanıyıcılarıyla yarışmaz ve çizginin başı kaybolmaz.
/// [enabled] kapalıyken katman dokunma almaz; alttaki yakınlaştırma/kaydırma çalışır.
class DrawingCanvas extends StatefulWidget {
  final DrawingController controller;
  final bool enabled;
  final Color color;
  final double strokeWidth;

  const DrawingCanvas({
    super.key,
    required this.controller,
    required this.enabled,
    required this.color,
    this.strokeWidth = 3.0,
  });

  @override
  State<DrawingCanvas> createState() => _DrawingCanvasState();
}

class _DrawingCanvasState extends State<DrawingCanvas> {
  // Yalnızca ilk parmak çizer; ikinci parmak yanlışlıkla çizgi oluşturmasın
  int? _activePointer;

  @override
  Widget build(BuildContext context) {
    final paint = CustomPaint(
      painter: _StrokePainter(widget.controller),
      size: Size.infinite,
    );

    if (!widget.enabled) {
      _activePointer = null;
      return IgnorePointer(child: paint);
    }

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (_activePointer != null) return;
        _activePointer = event.pointer;
        widget.controller.startStroke(event.localPosition, color: widget.color, width: widget.strokeWidth);
      },
      onPointerMove: (event) {
        if (event.pointer != _activePointer) return;
        widget.controller.extendStroke(event.localPosition);
      },
      onPointerUp: (event) {
        if (event.pointer == _activePointer) _activePointer = null;
      },
      onPointerCancel: (event) {
        if (event.pointer == _activePointer) _activePointer = null;
      },
      child: paint,
    );
  }
}

class _StrokePainter extends CustomPainter {
  final DrawingController controller;

  _StrokePainter(this.controller) : super(repaint: controller);

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in controller.strokes) {
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      if (stroke.points.length == 1) {
        // Tek dokunuş: nokta olarak çiz
        canvas.drawCircle(stroke.points.first, stroke.width / 2, paint..style = PaintingStyle.fill);
        continue;
      }

      final path = Path()..moveTo(stroke.points.first.dx, stroke.points.first.dy);
      for (final point in stroke.points.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(path, paint..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _StrokePainter oldDelegate) => oldDelegate.controller != controller;
}
