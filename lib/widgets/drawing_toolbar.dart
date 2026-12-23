import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/motion.dart';
import 'drawing_canvas.dart';

class PenColor {
  final Color color;
  final String name;
  const PenColor(this.color, this.name);
}

/// Seçili çizim aracı, renk ve kalınlık (tam ekran görüntüleyici ve soru ekleme düzenleyicisi ortak)
class DrawingToolController extends ChangeNotifier {
  // Soru görselleri çoğunlukla beyaz kâğıt: koyu, doygun renkler iyi seçilir
  static const List<PenColor> penColors = [
    PenColor(Color(0xFFE53935), 'Kırmızı'),
    PenColor(Color(0xFF1E88E5), 'Mavi'),
    PenColor(Color(0xFF212121), 'Siyah'),
    PenColor(Color(0xFF2E7D32), 'Yeşil'),
  ];
  static const List<PenColor> highlightColors = [
    PenColor(Color(0xFFFFD600), 'Sarı'),
    PenColor(Color(0xFF00E676), 'Yeşil'),
    PenColor(Color(0xFFFF4081), 'Pembe'),
  ];
  static const List<double> penSizes = [2, 3.5, 6];
  static const List<String> penSizeNames = ['İnce', 'Orta', 'Kalın'];
  static const double highlighterWidth = 20;
  static const double eraserWidth = 26;

  DrawingTool _tool = DrawingTool.pen;
  Color _penColor = penColors.first.color;
  int _penSize = 1;
  Color _highlightColor = highlightColors.first.color;

  DrawingTool get tool => _tool;
  Color get penColor => _penColor;
  int get penSize => _penSize;
  Color get highlightColor => _highlightColor;

  /// Ekrandaki kalınlık (yakınlaştırmaya göre tuval ayarlar)
  double get strokeWidth => switch (_tool) {
        DrawingTool.pen => penSizes[_penSize],
        DrawingTool.highlighter => highlighterWidth,
        DrawingTool.eraser => eraserWidth,
      };

  Color get strokeColor => _tool == DrawingTool.highlighter ? _highlightColor : _penColor;

  void selectTool(DrawingTool tool) => _set(() => _tool = tool);
  void selectPenColor(Color color) => _set(() => _penColor = color);
  void selectPenSize(int index) => _set(() => _penSize = index);
  void selectHighlightColor(Color color) => _set(() => _highlightColor = color);

  void _set(VoidCallback change) {
    HapticFeedback.selectionClick();
    change();
    notifyListeners();
  }
}

/// Koyu zeminde yuvarlak simge düğmesi (kapat, geri al, ileri al, tümünü sil)
class DrawingRoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const DrawingRoundButton({super.key, required this.icon, required this.tooltip, required this.onPressed});

  @override
  Widget build(BuildContext context) {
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
}

/// Geri al / ileri al / tümünü sil ("Tümünü sil" de geri alınabilir)
class DrawingHistoryButtons extends StatelessWidget {
  final DrawingController drawing;

  const DrawingHistoryButtons({super.key, required this.drawing});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: drawing,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DrawingRoundButton(icon: Icons.undo, tooltip: 'Geri al', onPressed: drawing.canUndo ? drawing.undo : null),
          const SizedBox(width: 4),
          DrawingRoundButton(icon: Icons.redo, tooltip: 'İleri al', onPressed: drawing.canRedo ? drawing.redo : null),
          const SizedBox(width: 4),
          DrawingRoundButton(
            icon: Icons.delete_sweep_outlined,
            tooltip: 'Tümünü sil',
            onPressed: drawing.isEmpty
                ? null
                : () {
                    HapticFeedback.mediumImpact();
                    drawing.clear();
                  },
          ),
        ],
      ),
    );
  }
}

/// Alt araç çubuğu: üstte seçili araca göre renk/kalınlık, altta Kalem / Fosforlu / Silgi ve
/// bitirme düğmesi ([doneLabel]: görüntüleyicide "Bitti", düzenleyicide "Kaydet")
class DrawingToolbar extends StatelessWidget {
  final DrawingToolController tools;
  final String doneLabel;
  final VoidCallback onDone;

  const DrawingToolbar({super.key, required this.tools, required this.onDone, this.doneLabel = 'Bitti'});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1C).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(24),
          ),
          child: ListenableBuilder(
            listenable: tools,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(height: 44, child: Center(child: _buildOptions())),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _toolButton(DrawingTool.pen, Icons.edit, 'Kalem'),
                    _toolButton(DrawingTool.highlighter, Icons.border_color, 'Fosforlu'),
                    _toolButton(DrawingTool.eraser, null, 'Silgi'),
                    _LabeledButton(
                      icon: const Icon(Icons.check, color: Colors.white),
                      label: doneLabel,
                      selected: false,
                      onTap: onDone,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOptions() {
    switch (tools.tool) {
      case DrawingTool.pen:
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final pen in DrawingToolController.penColors)
                _ColorDot(pen: pen, selected: tools.penColor == pen.color, onTap: () => tools.selectPenColor(pen.color)),
              Container(width: 1, height: 24, margin: const EdgeInsets.symmetric(horizontal: 8), color: Colors.white24),
              for (var i = 0; i < DrawingToolController.penSizes.length; i++) _sizeDot(i),
            ],
          ),
        );
      case DrawingTool.highlighter:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final marker in DrawingToolController.highlightColors)
              _ColorDot(
                pen: marker,
                selected: tools.highlightColor == marker.color,
                onTap: () => tools.selectHighlightColor(marker.color),
              ),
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

  Widget _sizeDot(int index) {
    final selected = tools.penSize == index;
    final diameter = 6.0 + DrawingToolController.penSizes[index] * 2;
    return Semantics(
      button: true,
      selected: selected,
      label: '${DrawingToolController.penSizeNames[index]} kalem',
      child: InkResponse(
        onTap: () => tools.selectPenSize(index),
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
            decoration: BoxDecoration(color: tools.penColor, shape: BoxShape.circle, border: Border.all(color: Colors.white54)),
          ),
        ),
      ),
    );
  }

  Widget _toolButton(DrawingTool tool, IconData? icon, String label) {
    final selected = tools.tool == tool;
    final color = selected ? Colors.black : Colors.white;
    return _LabeledButton(
      icon: icon != null ? Icon(icon, color: color) : CustomPaint(size: const Size(24, 24), painter: _EraserIconPainter(color)),
      label: label,
      selected: selected,
      onTap: () => tools.selectTool(tool),
    );
  }
}

class _ColorDot extends StatelessWidget {
  final PenColor pen;
  final bool selected;
  final VoidCallback onTap;

  const _ColorDot({required this.pen, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${pen.name} renk',
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: AnimatedContainer(
            duration: motion(context, const Duration(milliseconds: 150)),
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
}

class _LabeledButton extends StatelessWidget {
  final Widget icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _LabeledButton({required this.icon, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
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
                duration: motion(context, const Duration(milliseconds: 150)),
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
    final outline = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * s;
    canvas.save();
    canvas.translate(12 * s, 12 * s);
    canvas.rotate(-0.785398); // -45°
    final body = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 18 * s, height: 9 * s), Radius.circular(2 * s));
    canvas.drawRRect(body, outline);
    final tip = RRect.fromLTRBAndCorners(-9 * s, -4.5 * s, -2 * s, 4.5 * s, topLeft: Radius.circular(2 * s), bottomLeft: Radius.circular(2 * s));
    canvas.drawRRect(tip, Paint()..color = color);
    canvas.restore();
    canvas.drawLine(Offset(11 * s, 21 * s), Offset(21 * s, 21 * s), outline);
  }

  @override
  bool shouldRepaint(covariant _EraserIconPainter oldDelegate) => oldDelegate.color != color;
}
