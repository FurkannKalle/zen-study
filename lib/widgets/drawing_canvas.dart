import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Karalama araçları
enum DrawingTool { pen, highlighter, eraser }

/// Tek bir darbe (parmak basılıp kaldırılana kadar çizilen çizgi)
class DrawingStroke {
  final DrawingTool tool;
  final Color color;
  final double width;
  final List<Offset> points;

  DrawingStroke({required this.color, required this.width, required this.points, this.tool = DrawingTool.pen});

  Path? _path;
  int _pathPoints = 0;

  /// Yumuşatılmış yol; nokta sayısı değişmedikçe yeniden hesaplanmaz
  Path get path {
    if (_path == null || _pathPoints != points.length) {
      _path = smoothPath(points);
      _pathPoints = points.length;
    }
    return _path!;
  }
}

/// Noktaları ara orta noktalardan geçen ikinci derece eğrilerle birleştirir:
/// hızlı yazıda çizgi köşeli/kırık görünmez
Path smoothPath(List<Offset> points) {
  final path = Path();
  if (points.isEmpty) return path;
  path.moveTo(points.first.dx, points.first.dy);
  if (points.length < 3) {
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    return path;
  }
  for (var i = 1; i < points.length - 1; i++) {
    final p = points[i];
    final next = points[i + 1];
    path.quadraticBezierTo(p.dx, p.dy, (p.dx + next.dx) / 2, (p.dy + next.dy) / 2);
  }
  path.lineTo(points.last.dx, points.last.dy);
  return path;
}

sealed class _Change {}

class _Added extends _Change {
  final DrawingStroke stroke;
  _Added(this.stroke);
}

class _Cleared extends _Change {
  final List<DrawingStroke> strokes;
  _Cleared(this.strokes);
}

/// Darbeleri ve geri al / ileri al geçmişini tutar. "Temizle" de geri alınabilir.
/// Çizimler diske yazılmaz ([DrawingMemory] yalnızca kısa süre bellekte tutar).
class DrawingController extends ChangeNotifier {
  final List<DrawingStroke> _strokes = [];
  final List<_Change> _undo = [];
  final List<_Change> _redo = [];
  DrawingStroke? _active;

  List<DrawingStroke> get strokes => List.unmodifiable(_strokes);
  bool get isEmpty => _strokes.isEmpty;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Şu an çizilmekte olan darbe var mı
  bool get hasActiveStroke => _active != null;

  void startStroke(Offset point, {required Color color, required double width, DrawingTool tool = DrawingTool.pen}) {
    final stroke = DrawingStroke(color: color, width: width, points: [point], tool: tool);
    _active = stroke;
    _strokes.add(stroke);
    _undo.add(_Added(stroke));
    _redo.clear();
    notifyListeners();
  }

  void extendStroke(Offset point) {
    final stroke = _active;
    if (stroke == null) return;
    // Parmak titremesinden gelen çok yakın noktalar çizgiyi pürüzlendirir
    if ((point - stroke.points.last).distance < stroke.width * 0.2) return;
    stroke.points.add(point);
    notifyListeners();
  }

  void endStroke() => _active = null;

  /// Yarım kalan darbeyi iz bırakmadan siler (ör. ikinci parmak değdi, yakınlaştırma başlıyor)
  void cancelStroke() {
    final stroke = _active;
    if (stroke == null) return;
    _active = null;
    _strokes.remove(stroke);
    _undo.removeWhere((change) => change is _Added && change.stroke == stroke);
    notifyListeners();
  }

  void undo() {
    if (_undo.isEmpty) return;
    _active = null;
    final change = _undo.removeLast();
    switch (change) {
      case _Added(:final stroke):
        _strokes.remove(stroke);
      case _Cleared(:final strokes):
        _strokes.insertAll(0, strokes);
    }
    _redo.add(change);
    notifyListeners();
  }

  void redo() {
    if (_redo.isEmpty) return;
    _active = null;
    final change = _redo.removeLast();
    switch (change) {
      case _Added(:final stroke):
        _strokes.add(stroke);
      case _Cleared(:final strokes):
        _strokes.removeWhere(strokes.contains);
    }
    _undo.add(change);
    notifyListeners();
  }

  void clear() {
    if (_strokes.isEmpty) return;
    _active = null;
    _undo.add(_Cleared(List.of(_strokes)));
    _strokes.clear();
    _redo.clear();
    notifyListeners();
  }
}

/// Görüntüleyici kapatılıp açılınca (ör. cevaba bakıp dönünce) karalama kaybolmasın diye
/// görsel başına çizimi bellekte tutar. [keepFor] boyunca dokunulmayan çizim silinir; soru bir
/// sonraki tekrarda temiz gelir. Diske yazılmaz, uygulama kapanınca hepsi gider.
class DrawingMemory {
  DrawingMemory._();

  static const Duration keepFor = Duration(minutes: 30);
  static const int maxEntries = 20;

  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  static final Map<String, _MemoryEntry> _entries = {};

  /// Görselin çizimini verir (yoksa ya da süresi dolduysa boş). Kullanım bitince [release] çağrılmalı.
  static DrawingController acquire(String key) {
    _evict(except: key);
    var entry = _entries[key];
    if (entry != null && entry.users == 0 && now().difference(entry.touched) > keepFor) {
      _entries.remove(key);
      entry.controller.dispose();
      entry = null;
    }
    entry ??= _entries[key] = _MemoryEntry(DrawingController());
    entry.users++;
    entry.touched = now();
    return entry.controller;
  }

  static void release(String key) {
    final entry = _entries[key];
    if (entry == null) return;
    entry.users = (entry.users - 1).clamp(0, 1 << 20);
    entry.touched = now();
    if (entry.controller.isEmpty && !entry.controller.canUndo && entry.users == 0) {
      _entries.remove(key);
      entry.controller.dispose();
    }
  }

  static void _evict({required String except}) {
    final t = now();
    _entries.removeWhere((key, entry) {
      final stale = key != except && entry.users == 0 && t.difference(entry.touched) > keepFor;
      if (stale) entry.controller.dispose();
      return stale;
    });
    // Çok sayıda soruya karalama yapıldıysa en eski kullanılmayanlar bırakılır
    while (_entries.length >= maxEntries) {
      final idle = _entries.entries.where((e) => e.value.users == 0 && e.key != except).toList()
        ..sort((a, b) => a.value.touched.compareTo(b.value.touched));
      if (idle.isEmpty) break;
      _entries.remove(idle.first.key)!.controller.dispose();
    }
  }

  @visibleForTesting
  static void resetForTest() {
    for (final entry in _entries.values) {
      entry.controller.dispose();
    }
    _entries.clear();
    now = DateTime.now;
  }
}

class _MemoryEntry {
  final DrawingController controller;
  int users = 0;
  DateTime touched = DateTime.now();

  _MemoryEntry(this.controller) {
    // Çizim değiştikçe süre yeniden başlar
    controller.addListener(() => touched = DrawingMemory.now());
  }
}

/// Altındaki içeriğin (ör. soru görseli) üzerine serbest çizim katmanı.
///
/// Dokunmalar GestureDetector yerine Listener ile alınır: InteractiveViewer gibi üst bileşenlerin
/// hareket tanıyıcılarıyla yarışmaz ve çizginin başı kaybolmaz. [enabled] kapalıyken dokunma almaz.
/// Tablet kalemi algılanınca parmak dokunuşları çizmez (avuç içi kalem ucuyla birlikte değince iz
/// bırakmasın); kalemin silgi ucu silgi olarak çalışır.
class DrawingCanvas extends StatefulWidget {
  final DrawingController controller;
  final bool enabled;
  final Color color;
  final DrawingTool tool;

  /// Ekrandaki kalınlık; yakınlaştırılmışken de aynı incelikte görünsün diye ölçeğe bölünür
  final double strokeWidth;
  final TransformationController? transformation;

  static const double stylusEraserWidth = 26;

  const DrawingCanvas({
    super.key,
    required this.controller,
    required this.enabled,
    required this.color,
    this.tool = DrawingTool.pen,
    this.strokeWidth = 3.0,
    this.transformation,
  });

  @override
  State<DrawingCanvas> createState() => _DrawingCanvasState();
}

class _DrawingCanvasState extends State<DrawingCanvas> {
  // Yalnızca ilk parmak/kalem çizer; ikinci dokunuş yanlışlıkla çizgi oluşturmasın
  int? _activePointer;
  bool _stylusSeen = false;

  @override
  void didUpdateWidget(covariant DrawingCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _activePointer != null) {
      _activePointer = null;
      widget.controller.endStroke();
    }
  }

  void _onDown(PointerDownEvent event) {
    final isStylus = event.kind == PointerDeviceKind.stylus || event.kind == PointerDeviceKind.invertedStylus;
    if (isStylus) {
      _stylusSeen = true;
    } else if (_stylusSeen && event.kind == PointerDeviceKind.touch) {
      return; // avuç içi
    }
    if (_activePointer != null) return;
    _activePointer = event.pointer;

    final scale = widget.transformation?.value.getMaxScaleOnAxis() ?? 1.0;
    final eraserTip = event.kind == PointerDeviceKind.invertedStylus;
    widget.controller.startStroke(
      event.localPosition,
      color: widget.color,
      width: (eraserTip ? DrawingCanvas.stylusEraserWidth : widget.strokeWidth) / scale,
      tool: eraserTip ? DrawingTool.eraser : widget.tool,
    );
  }

  void _onEnd(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    widget.controller.endStroke();
  }

  @override
  Widget build(BuildContext context) {
    final paint = RepaintBoundary(
      child: CustomPaint(
        painter: _StrokePainter(widget.controller),
        size: Size.infinite,
      ),
    );

    if (!widget.enabled) return IgnorePointer(child: paint);

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      onPointerMove: (event) {
        if (event.pointer == _activePointer) widget.controller.extendStroke(event.localPosition);
      },
      onPointerUp: _onEnd,
      onPointerCancel: _onEnd,
      child: paint,
    );
  }
}

/// Darbeleri [size] boyutlu alana çizer (ekrandaki katman ve görsele işlenmiş dışa aktarma ortak).
/// Çizimler ayrı katmanda: silgi yalnızca çizimi siler, altındaki soru fotoğrafını değil.
void paintStrokes(Canvas canvas, Size size, List<DrawingStroke> strokes) {
  if (strokes.isEmpty) return;
  canvas.saveLayer(Offset.zero & size, Paint());
  for (final stroke in strokes) {
    final paint = Paint()
      ..strokeWidth = stroke.width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (stroke.tool) {
      case DrawingTool.pen:
        paint.color = stroke.color;
      case DrawingTool.highlighter:
        // Yarı saydam: altındaki yazı okunmaya devam eder
        paint.color = stroke.color.withValues(alpha: 0.38);
      case DrawingTool.eraser:
        paint
          ..color = const Color(0xFF000000)
          ..blendMode = BlendMode.clear;
    }

    if (stroke.points.length == 1) {
      // Tek dokunuş: nokta
      canvas.drawCircle(stroke.points.first, stroke.width / 2, paint..style = PaintingStyle.fill);
    } else {
      canvas.drawPath(stroke.path, paint..style = PaintingStyle.stroke);
    }
  }
  canvas.restore();
}

class _StrokePainter extends CustomPainter {
  final DrawingController controller;

  _StrokePainter(this.controller) : super(repaint: controller);

  @override
  void paint(Canvas canvas, Size size) => paintStrokes(canvas, size, controller.strokes);

  @override
  bool shouldRepaint(covariant _StrokePainter oldDelegate) => oldDelegate.controller != controller;
}
