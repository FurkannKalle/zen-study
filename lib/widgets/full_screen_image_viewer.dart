import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'drawing_canvas.dart';
import 'drawing_surface.dart';
import 'drawing_toolbar.dart';

/// Soru (ya da çözüm) görselini tam ekran gösterir; kütüphane ve tekrar ekranından açılır.
///
/// "Kalemle çalış" ile görsel üzerinde karalama yapılır: kalem, fosforlu kalem, silgi, geri al /
/// ileri al. Tek parmak çizer, iki parmak yakınlaştırır/kaydırır ([DrawingSurface]). Çizim
/// [DrawingMemory] sayesinde görüntüleyici kapatılıp açılınca (ör. cevaba bakınca) kaybolmaz;
/// 30 dakika sonra silinir. Doğru cevap ve çözüm verilirse soruyu çözerken buradan da kontrol edilir.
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

class _FullScreenImageViewerState extends State<FullScreenImageViewer> {
  late final DrawingController _drawing;
  final DrawingToolController _tools = DrawingToolController();
  late bool _isDrawing = widget.startInDrawMode;
  late bool _revealed = widget.answerRevealed;

  @override
  void initState() {
    super.initState();
    _drawing = DrawingMemory.acquire(widget.imagePath);
  }

  @override
  void dispose() {
    _tools.dispose();
    DrawingMemory.release(widget.imagePath);
    super.dispose();
  }

  void _setDrawing(bool value) {
    HapticFeedback.selectionClick();
    setState(() => _isDrawing = value);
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

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: DrawingSurface(
              imagePath: widget.imagePath,
              heroTag: widget.heroTag,
              drawing: _drawing,
              tools: _tools,
              drawingEnabled: _isDrawing,
            ),
          ),
          Positioned(
            top: padding.top + 8,
            // Yatay telefonda çentik / sistem çubuğu tarafındaki pay
            left: padding.left + 8,
            right: padding.right + 8,
            child: Row(
              children: [
                DrawingRoundButton(icon: Icons.close, tooltip: 'Kapat', onPressed: () => Navigator.pop(context)),
                Expanded(child: Center(child: _buildAnswerBadge())),
                if (_isDrawing) DrawingHistoryButtons(drawing: _drawing),
              ],
            ),
          ),
          Positioned(
            left: padding.left + 12,
            right: padding.right + 12,
            bottom: padding.bottom + 12,
            child: _isDrawing
                ? DrawingToolbar(tools: _tools, onDone: () => _setDrawing(false))
                : _buildViewActions(),
          ),
        ],
      ),
    );
  }

  Widget _buildAnswerBadge() {
    if (!_revealed || widget.correctAnswer == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        'Cevap: ${widget.correctAnswer}',
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
      ),
    );
  }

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
}
