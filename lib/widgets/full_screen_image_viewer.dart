import 'dart:io';
import 'package:flutter/material.dart';
import 'drawing_canvas.dart';

/// Soru görselini tam ekran gösterir (kütüphane ve tekrar ekranından açılır).
/// Kalem ikonu ile görsel üzerinde geçici karalama yapılabilir; ekran kapanınca çizimler silinir.
class FullScreenImageViewer extends StatefulWidget {
  final String imagePath;
  final String heroTag;

  const FullScreenImageViewer({
    super.key,
    required this.imagePath,
    required this.heroTag,
  });

  @override
  State<FullScreenImageViewer> createState() => _FullScreenImageViewerState();
}

class _FullScreenImageViewerState extends State<FullScreenImageViewer> {
  // Soru görselleri çoğunlukla beyaz kâğıt; kırmızı ve mavi iyi seçilir
  static const List<Color> _penColors = [Color(0xFFE53935), Color(0xFF1E88E5)];
  static const List<String> _penColorNames = ['Kırmızı', 'Mavi'];
  static const double _baseStrokeWidth = 3.0;

  final TransformationController _transformController = TransformationController();
  final DrawingController _drawingController = DrawingController();
  bool _isDrawing = false;
  Color _penColor = _penColors.first;

  @override
  void dispose() {
    _transformController.dispose();
    _drawingController.dispose();
    super.dispose();
  }

  void _toggleDrawing() {
    setState(() => _isDrawing = !_isDrawing);
  }

  @override
  Widget build(BuildContext context) {
    // Yakınlaştırılmışken de çizgi ekranda aynı incelikte görünsün
    final scale = _transformController.value.getMaxScaleOnAxis();

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Center(
            child: Hero(
              tag: widget.heroTag,
              // Karalama açıkken yakınlaştırma/kaydırma kapanır; parmak hareketi çizgiye dönüşür
              child: InteractiveViewer(
                transformationController: _transformController,
                minScale: 1.0,
                maxScale: 4.0,
                panEnabled: !_isDrawing,
                scaleEnabled: !_isDrawing,
                // Çizim katmanı görselle aynı kutuda: yakınlaştırınca çizgiler de birlikte büyür
                child: Stack(
                  children: [
                    Image.file(
                      File(widget.imagePath),
                      fit: BoxFit.contain,
                    ),
                    Positioned.fill(
                      child: DrawingCanvas(
                        controller: _drawingController,
                        enabled: _isDrawing,
                        color: _penColor,
                        strokeWidth: _baseStrokeWidth / scale,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 16,
            right: 16,
            child: Row(
              children: [
                IconButton(
                  tooltip: _isDrawing ? 'Karalamayı kapat' : 'Karalama yap',
                  icon: Icon(
                    _isDrawing ? Icons.edit_off : Icons.edit,
                    color: Colors.white,
                    size: 28,
                  ),
                  onPressed: _toggleDrawing,
                ),
                IconButton(
                  tooltip: 'Kapat',
                  icon: const Icon(Icons.close, color: Colors.white, size: 32),
                  onPressed: () {
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
          ),
          if (_isDrawing)
            Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.of(context).padding.bottom + 16,
              child: _buildToolbar(),
            ),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(32),
        ),
        // Geri al / temizle butonlarının aktifliği çizim değiştikçe güncellenir
        child: ListenableBuilder(
          listenable: _drawingController,
          builder: (context, _) {
            final hasStrokes = !_drawingController.isEmpty;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < _penColors.length; i++) _buildColorDot(_penColors[i], _penColorNames[i]),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Geri al',
                  icon: const Icon(Icons.undo),
                  color: Colors.white,
                  disabledColor: Colors.white38,
                  onPressed: hasStrokes ? _drawingController.undo : null,
                ),
                IconButton(
                  tooltip: 'Temizle',
                  icon: const Icon(Icons.delete_outline),
                  color: Colors.white,
                  disabledColor: Colors.white38,
                  onPressed: hasStrokes ? _drawingController.clear : null,
                ),
                IconButton(
                  tooltip: 'Karalamadan çık',
                  icon: const Icon(Icons.check),
                  color: Colors.white,
                  onPressed: _toggleDrawing,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildColorDot(Color color, String name) {
    final selected = _penColor == color;
    return Semantics(
      button: true,
      selected: selected,
      label: '$name kalem',
      child: GestureDetector(
        onTap: () => setState(() => _penColor = color),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: selected ? 3 : 1),
            ),
          ),
        ),
      ),
    );
  }
}
