import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'drawing_canvas.dart';

/// Soru (ya da çözüm) görselini tam ekran gösterir; kütüphane ve tekrar ekranından açılır.
///
/// "Kalemle çalış" ile görsel üzerinde karalama yapılır: kalem, fosforlu kalem, silgi, geri al /
/// ileri al. Tek parmak çizer, iki parmak yakınlaştırır/kaydırır. Çizim [DrawingMemory] sayesinde
/// görüntüleyici kapatılıp açılınca (ör. cevaba bakınca) kaybolmaz; 30 dakika sonra silinir.
/// Doğru cevap ve çözüm verilirse soruyu çözerken buradan da kontrol edilebilir.
class FullScreenImageViewer extends StatefulWidget {
  final String imagePath;
  final String heroTag;
  final String? correctAnswer;
  final String? solutionImagePath;

  /// Tekrar kartındaki kalem düğmesi doğrudan çizim modunda açar
  final bool startInDrawMode;

  /// Kartta cevap zaten açıldıysa burada da açık gelir
  final bool answerRevealed;
  final VoidCallback? onAnswerRevealed;

  const FullScreenImageViewer({
    super.key,
    required this.imagePath,
    required this.heroTag,
    this.correctAnswer,
    this.solutionImagePath,
    this.startInDrawMode = false,
    this.answerRevealed = false,
    this.onAnswerRevealed,
  });

  @override
  State<FullScreenImageViewer> createState() => _FullScreenImageViewerState();
}

class _PenColor {
  final Color color;
  final String name;
  const _PenColor(this.color, this.name);
}

class _FullScreenImageViewerState extends State<FullScreenImageViewer> {
  // Soru görselleri çoğunlukla beyaz kâğıt: koyu, doygun renkler iyi seçilir
  static const List<_PenColor> _penColors = [
    _PenColor(Color(0xFFE53935), 'Kırmızı'),
    _PenColor(Color(0xFF1E88E5), 'Mavi'),
    _PenColor(Color(0xFF212121), 'Siyah'),
    _PenColor(Color(0xFF2E7D32), 'Yeşil'),
  ];
  static const List<_PenColor> _highlightColors = [
    _PenColor(Color(0xFFFFD600), 'Sarı'),
    _PenColor(Color(0xFF00E676), 'Yeşil'),
    _PenColor(Color(0xFFFF4081), 'Pembe'),
  ];
  static const List<double> _penSizes = [2, 3.5, 6];
  static const List<String> _penSizeNames = ['İnce', 'Orta', 'Kalın'];
  static const double _highlighterWidth = 20;
  static const double _eraserWidth = 26;

  final TransformationController _transform = TransformationController();
  late final DrawingController _drawing;

  late bool _isDrawing = widget.startInDrawMode;
  late bool _revealed = widget.answerRevealed;
  DrawingTool _tool = DrawingTool.pen;
  Color _penColor = _penColors.first.color;
  int _penSize = 1;
  Color _highlightColor = _highlightColors.first.color;

  // İki parmak: çizim durur, yakınlaştırma/kaydırma çalışır
  final Set<int> _pointers = {};
  DateTime? _firstDownAt;
  bool _pinching = false;
  TapDownDetails? _doubleTapDown;

  @override
  void initState() {
    super.initState();
    _drawing = DrawingMemory.acquire(widget.imagePath);
  }

  @override
  void dispose() {
    _transform.dispose();
    DrawingMemory.release(widget.imagePath);
    super.dispose();
  }

  void _setDrawing(bool value) {
    HapticFeedback.selectionClick();
    setState(() => _isDrawing = value);
  }

  void _selectTool(DrawingTool tool) {
    HapticFeedback.selectionClick();
    setState(() => _tool = tool);
  }

  void _reveal() {
    HapticFeedback.lightImpact();
    setState(() => _revealed = true);
    widget.onAnswerRevealed?.call();
  }

  void _openSolution() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FullScreenImageViewer(
          imagePath: widget.solutionImagePath!,
          heroTag: '${widget.heroTag}_solution',
        ),
      ),
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_pointers.length == 1) _firstDownAt = DateTime.now();
    if (_isDrawing && _pointers.length == 2 && !_pinching) {
      // Yakınlaştırmaya başlarken ilk parmağın az önce başlattığı çizgi kazaradır, iz bırakmasın;
      // bir süredir çiziliyorsa korunur
      final age = DateTime.now().difference(_firstDownAt ?? DateTime.now());
      if (age < const Duration(milliseconds: 400)) {
        _drawing.cancelStroke();
      } else {
        _drawing.endStroke();
      }
      setState(() => _pinching = true);
    }
  }

  void _onPointerUp(PointerEvent event) {
    _pointers.remove(event.pointer);
    if (_pointers.isEmpty && _pinching) setState(() => _pinching = false);
  }

  /// Çift dokunuş: 2,5 kat yakınlaştırır, yakınsa eski haline döner (yalnızca çizim kapalıyken)
  void _onDoubleTap() {
    final position = _doubleTapDown?.localPosition;
    if (position == null) return;
    if (_transform.value.getMaxScaleOnAxis() > 1.01) {
      _transform.value = Matrix4.identity();
    } else {
      const scale = 2.5;
      _transform.value = Matrix4.identity()
        ..translateByDouble(-position.dx * (scale - 1), -position.dy * (scale - 1), 0, 1)
        ..scaleByDouble(scale, scale, 1, 1);
    }
  }

  double get _strokeWidth => switch (_tool) {
        DrawingTool.pen => _penSizes[_penSize],
        DrawingTool.highlighter => _highlighterWidth,
        DrawingTool.eraser => _eraserWidth,
      };

  Color get _strokeColor => _tool == DrawingTool.highlighter ? _highlightColor : _penColor;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Listener(
        onPointerDown: _onPointerDown,
        onPointerUp: _onPointerUp,
        onPointerCancel: _onPointerUp,
        child: Stack(
          children: [
            Center(
              child: Hero(
                tag: widget.heroTag,
                child: GestureDetector(
                  onDoubleTapDown: _isDrawing ? null : (details) => _doubleTapDown = details,
                  onDoubleTap: _isDrawing ? null : _onDoubleTap,
                  child: InteractiveViewer(
                    transformationController: _transform,
                    minScale: 1.0,
                    maxScale: 5.0,
                    // Çizerken tek parmak kaydırmaz (çizer); iki parmak değince kaydırma da açılır
                    panEnabled: !_isDrawing || _pinching,
                    // Çizim katmanı görselle aynı kutuda: yakınlaştırınca çizgiler de birlikte büyür
                    child: Stack(
                      children: [
                        Image.file(
                          File(widget.imagePath),
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) => const SizedBox(
                            width: 240,
                            height: 240,
                            child: Icon(Icons.image_not_supported_outlined, color: Colors.white54, size: 48),
                          ),
                        ),
                        Positioned.fill(
                          child: DrawingCanvas(
                            controller: _drawing,
                            enabled: _isDrawing && !_pinching,
                            tool: _tool,
                            color: _strokeColor,
                            strokeWidth: _strokeWidth,
                            transformation: _transform,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: padding.top + 8,
              left: 8,
              right: 8,
              child: _buildTopBar(),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: padding.bottom + 12,
              child: _isDrawing ? _buildToolbar() : _buildViewActions(),
            ),
          ],
        ),
      ),
    );
  }

  // --- Üst çubuk: kapat, cevap, (çizerken) geri al / ileri al / temizle ---

  Widget _buildTopBar() {
    return Row(
      children: [
        _roundIcon(
          icon: Icons.close,
          tooltip: 'Kapat',
          onPressed: () => Navigator.pop(context),
        ),
        Expanded(
          child: Center(
            child: _revealed && widget.correctAnswer != null
                ? Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      'Cevap: ${widget.correctAnswer}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
        if (_isDrawing)
          ListenableBuilder(
            listenable: _drawing,
            builder: (context, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _roundIcon(icon: Icons.undo, tooltip: 'Geri al', onPressed: _drawing.canUndo ? _drawing.undo : null),
                const SizedBox(width: 4),
                _roundIcon(icon: Icons.redo, tooltip: 'İleri al', onPressed: _drawing.canRedo ? _drawing.redo : null),
                const SizedBox(width: 4),
                _roundIcon(
                  icon: Icons.delete_sweep_outlined,
                  tooltip: 'Tümünü sil',
                  onPressed: _drawing.isEmpty
                      ? null
                      : () {
                          HapticFeedback.mediumImpact();
                          _drawing.clear();
                        },
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _roundIcon({required IconData icon, required String tooltip, required VoidCallback? onPressed}) {
    return Material(
      color: Colors.black.withValues(alpha: 0.55),
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        icon: Icon(icon),
        color: Colors.white,
        disabledColor: Colors.white38,
        onPressed: onPressed,
      ),
    );
  }

  // --- Alt: görüntüleme modu ---

  Widget _buildViewActions() {
    final hasAnswer = widget.correctAnswer != null || widget.solutionImagePath != null;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 10,
      children: [
        _pillButton(icon: Icons.draw_outlined, label: 'Kalemle çalış', onPressed: () => _setDrawing(true), primary: true),
        if (hasAnswer && !_revealed) _pillButton(icon: Icons.visibility_outlined, label: 'Cevabı göster', onPressed: _reveal),
        if (_revealed && widget.solutionImagePath != null)
          _pillButton(icon: Icons.image_outlined, label: 'Çözümü gör', onPressed: _openSolution),
      ],
    );
  }

  Widget _pillButton({required IconData icon, required String label, required VoidCallback onPressed, bool primary = false}) {
    return Material(
      color: primary ? Colors.white : Colors.black.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: primary ? Colors.black : Colors.white),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(fontWeight: FontWeight.w600, color: primary ? Colors.black : Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- Alt: çizim modu araç çubuğu ---

  Widget _buildToolbar() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1C).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 44, child: Center(child: _buildToolOptions())),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _toolButton(DrawingTool.pen, Icons.edit, 'Kalem'),
                  _toolButton(DrawingTool.highlighter, Icons.border_color, 'Fosforlu'),
                  _toolButton(DrawingTool.eraser, null, 'Silgi'),
                  _labeledButton(
                    icon: const Icon(Icons.check, color: Colors.white),
                    label: 'Bitti',
                    selected: false,
                    onTap: () => _setDrawing(false),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Seçili araca göre renk / kalınlık; boş tuvalde kısa kullanım ipucu
  Widget _buildToolOptions() {
    switch (_tool) {
      case DrawingTool.pen:
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final pen in _penColors)
                _colorDot(pen, selected: _penColor == pen.color, onTap: () => setState(() => _penColor = pen.color)),
              Container(width: 1, height: 24, margin: const EdgeInsets.symmetric(horizontal: 8), color: Colors.white24),
              for (var i = 0; i < _penSizes.length; i++) _sizeDot(i),
            ],
          ),
        );
      case DrawingTool.highlighter:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final marker in _highlightColors)
              _colorDot(marker, selected: _highlightColor == marker.color, onTap: () => setState(() => _highlightColor = marker.color)),
          ],
        );
      case DrawingTool.eraser:
        return const Text(
          'Silmek istediğin yerin üzerinden geç.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, fontSize: 13),
        );
    }
  }

  Widget _colorDot(_PenColor pen, {required bool selected, required VoidCallback onTap}) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${pen.name} renk',
      child: InkResponse(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        radius: 22,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: pen.color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: selected ? 3 : 1),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sizeDot(int index) {
    final selected = _penSize == index;
    final diameter = 6.0 + _penSizes[index] * 2;
    return Semantics(
      button: true,
      selected: selected,
      label: '${_penSizeNames[index]} kalem',
      child: InkResponse(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _penSize = index);
        },
        radius: 22,
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? Colors.white.withValues(alpha: 0.18) : Colors.transparent,
          ),
          child: Container(
            width: diameter,
            height: diameter,
            decoration: BoxDecoration(color: _penColor, shape: BoxShape.circle, border: Border.all(color: Colors.white54)),
          ),
        ),
      ),
    );
  }

  Widget _toolButton(DrawingTool tool, IconData? icon, String label) {
    final selected = _tool == tool;
    final color = selected ? Colors.black : Colors.white;
    return _labeledButton(
      icon: icon != null ? Icon(icon, color: color) : CustomPaint(size: const Size(24, 24), painter: _EraserIconPainter(color)),
      label: label,
      selected: selected,
      onTap: () => _selectTool(tool),
    );
  }

  Widget _labeledButton({required Widget icon, required String label, required bool selected, required VoidCallback onTap}) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 48,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(17),
                ),
                child: icon,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(color: Colors.white.withValues(alpha: selected ? 1 : 0.75), fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Malzeme ikon setinde silgi yok: eğik, iki parçalı bir silgi silueti
class _EraserIconPainter extends CustomPainter {
  final Color color;
  _EraserIconPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    canvas.save();
    canvas.translate(12 * s, 12 * s);
    canvas.rotate(-0.785398); // -45°
    final body = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 18 * s, height: 9 * s), Radius.circular(2 * s));
    final outline = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * s;
    canvas.drawRRect(body, outline);
    // Uç kısmı dolu
    final tip = RRect.fromLTRBAndCorners(-9 * s, -4.5 * s, -2 * s, 4.5 * s, topLeft: Radius.circular(2 * s), bottomLeft: Radius.circular(2 * s));
    canvas.drawRRect(tip, Paint()..color = color);
    canvas.restore();
    // Taban çizgisi
    canvas.drawLine(Offset(11 * s, 21 * s), Offset(21 * s, 21 * s), outline);
  }

  @override
  bool shouldRepaint(covariant _EraserIconPainter oldDelegate) => oldDelegate.color != color;
}
