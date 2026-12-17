import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../../widgets/drawing_canvas.dart';
import '../../widgets/drawing_surface.dart';
import '../../widgets/drawing_toolbar.dart';

/// Görsele [strokes] çizimini işler. [displaySize]: çizimin yapıldığı, ekrandaki görsel kutusu;
/// çizgiler görselin gerçek piksel ölçeğine büyütülür.
Future<ui.Image> renderDrawingOnImage(ui.Image image, Size displaySize, List<DrawingStroke> strokes) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImage(image, Offset.zero, Paint()..filterQuality = FilterQuality.high);
  final scale = image.width / displaySize.width;
  canvas.scale(scale);
  paintStrokes(canvas, displaySize, strokes);
  return recorder.endRecording().toImage(image.width, image.height);
}

/// Soru eklerken fotoğrafın üzerine çizim: tekrar ekranındaki kalemle aynı araçlar (kalem, fosforlu
/// kalem, silgi, geri al / ileri al, tümünü sil, iki parmakla yakınlaştırma). "Kaydet" çizimi
/// görsele işleyip yeni dosyanın yolunu döner; çizim yoksa ya da vazgeçilirse null (görsel aynı kalır).
class ImageEditPage extends StatefulWidget {
  final File imageFile;

  const ImageEditPage({super.key, required this.imageFile});

  @override
  State<ImageEditPage> createState() => _ImageEditPageState();
}

class _ImageEditPageState extends State<ImageEditPage> {
  final DrawingController _drawing = DrawingController();
  final DrawingToolController _tools = DrawingToolController();
  final GlobalKey _contentKey = GlobalKey();
  bool _saving = false;

  @override
  void dispose() {
    _drawing.dispose();
    _tools.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (_drawing.isEmpty) {
      navigator.pop();
      return;
    }
    final displaySize = _contentKey.currentContext?.size;
    if (displaySize == null || displaySize.isEmpty) {
      navigator.pop();
      return;
    }
    setState(() => _saving = true);
    try {
      final codec = await ui.instantiateImageCodec(await widget.imageFile.readAsBytes());
      final source = (await codec.getNextFrame()).image;
      final painted = await renderDrawingOnImage(source, displaySize, _drawing.strokes);
      final bytes = await painted.toByteData(format: ui.ImageByteFormat.png);
      source.dispose();
      painted.dispose();
      if (bytes == null) throw StateError('Çizim görsele işlenemedi');

      // Belge klasörüne yazılır; kaydedilen soru kendi sıkıştırılmış kopyasını alır,
      // bu ara dosyayı çöp toplayıcı sonra siler
      final docDir = await getApplicationDocumentsDirectory();
      final file = File('${docDir.path}/painted_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      navigator.pop(file.path);
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(const SnackBar(content: Text('Çizim kaydedilemedi. Lütfen tekrar dene.')));
    }
  }

  /// Kaydedilmemiş çizim varken geri: yanlışlıkla emek kaybolmasın
  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Çizim kaydedilmesin mi?'),
        content: const Text('Fotoğrafa yaptığın çizim silinecek.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Sil ve çık'),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return ListenableBuilder(
      listenable: _drawing,
      builder: (context, child) => PopScope(
        canPop: _drawing.isEmpty || _saving,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;
          final navigator = Navigator.of(context);
          if (await _confirmDiscard()) navigator.pop();
        },
        child: child!,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: DrawingSurface(
                imagePath: widget.imageFile.path,
                drawing: _drawing,
                tools: _tools,
                drawingEnabled: !_saving,
                contentKey: _contentKey,
              ),
            ),
            Positioned(
              top: padding.top + 8,
              // Yatay telefonda çentik / sistem çubuğu tarafındaki pay
              left: padding.left + 8,
              right: padding.right + 8,
              child: Row(
                children: [
                  DrawingRoundButton(icon: Icons.close, tooltip: 'Vazgeç', onPressed: () => Navigator.maybePop(context)),
                  const Spacer(),
                  DrawingHistoryButtons(drawing: _drawing),
                ],
              ),
            ),
            Positioned(
              left: padding.left + 12,
              right: padding.right + 12,
              bottom: padding.bottom + 12,
              child: DrawingToolbar(tools: _tools, doneLabel: 'Kaydet', onDone: _save),
            ),
            if (_saving)
              const Positioned.fill(
                child: ColoredBox(
                  color: Color(0x66000000),
                  child: Center(child: CircularProgressIndicator(color: Colors.white)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
