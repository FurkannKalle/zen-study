import 'dart:io';
import 'package:flutter/material.dart';
import 'drawing_canvas.dart';
import 'drawing_toolbar.dart';

/// Görsel + üzerine çizim katmanı (tam ekran görüntüleyici ve soru ekleme düzenleyicisi ortak).
///
/// Bütün alanı kaplar, görseli ortalar. Çizim açıkken tek parmak çizer, iki parmak yakınlaştırır ve
/// kaydırır: parmaklar burada sayılır (ikinci parmak görselin dışına, siyah alana da değebilir);
/// ikinci parmak gelince az önce başlamış çizgi kazara sayılıp silinir. Çizim kapalıyken normal
/// yakınlaştırma/kaydırma ve çift dokunuşla yakınlaştırma çalışır.
class DrawingSurface extends StatefulWidget {
  final String imagePath;
  final DrawingController drawing;
  final DrawingToolController tools;
  final bool drawingEnabled;
  final String? heroTag;

  /// Görselin ekrandaki kutusu (dışa aktarırken çizim koordinatlarını görsel pikseline çevirmek için)
  final GlobalKey? contentKey;

  const DrawingSurface({
    super.key,
    required this.imagePath,
    required this.drawing,
    required this.tools,
    required this.drawingEnabled,
    this.heroTag,
    this.contentKey,
  });

  @override
  State<DrawingSurface> createState() => _DrawingSurfaceState();
}

class _DrawingSurfaceState extends State<DrawingSurface> {
  final TransformationController _transform = TransformationController();
  final Set<int> _pointers = {};
  DateTime? _firstDownAt;
  bool _pinching = false;
  TapDownDetails? _doubleTapDown;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_pointers.length == 1) _firstDownAt = DateTime.now();
    if (widget.drawingEnabled && _pointers.length == 2 && !_pinching) {
      // Yakınlaştırmaya başlarken ilk parmağın az önce başlattığı çizgi kazaradır, iz bırakmasın;
      // bir süredir çiziliyorsa korunur
      final age = DateTime.now().difference(_firstDownAt ?? DateTime.now());
      if (age < const Duration(milliseconds: 400)) {
        widget.drawing.cancelStroke();
      } else {
        widget.drawing.endStroke();
      }
      setState(() => _pinching = true);
    }
  }

  void _onPointerUp(PointerEvent event) {
    _pointers.remove(event.pointer);
    if (_pointers.isEmpty && _pinching) setState(() => _pinching = false);
  }

  /// Çift dokunuş: 2,5 kat yakınlaştırır, yakınsa eski haline döner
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

  @override
  Widget build(BuildContext context) {
    Widget image = Image.file(
      File(widget.imagePath),
      fit: BoxFit.contain,
      errorBuilder: (context, error, stackTrace) => const SizedBox(
        width: 240,
        height: 240,
        child: Icon(Icons.image_not_supported_outlined, color: Colors.white54, size: 48),
      ),
    );
    if (widget.heroTag != null) image = Hero(tag: widget.heroTag!, child: image);

    return Listener(
      onPointerDown: _onPointerDown,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerUp,
      child: GestureDetector(
        onDoubleTapDown: widget.drawingEnabled ? null : (details) => _doubleTapDown = details,
        onDoubleTap: widget.drawingEnabled ? null : _onDoubleTap,
        child: InteractiveViewer(
          transformationController: _transform,
          minScale: 1.0,
          maxScale: 5.0,
          // Çizerken tek parmak kaydırmaz (çizer); iki parmak değince kaydırma da açılır
          panEnabled: !widget.drawingEnabled || _pinching,
          child: Center(
            // Çizim katmanı görselle aynı kutuda: yakınlaştırınca çizgiler de birlikte büyür
            child: Stack(
              key: widget.contentKey,
              children: [
                image,
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: widget.tools,
                    builder: (context, _) => DrawingCanvas(
                      controller: widget.drawing,
                      enabled: widget.drawingEnabled && !_pinching,
                      tool: widget.tools.tool,
                      color: widget.tools.strokeColor,
                      strokeWidth: widget.tools.strokeWidth,
                      transformation: _transform,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
