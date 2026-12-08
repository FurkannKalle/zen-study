import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../../services/review_service.dart';
import '../../services/stats_service.dart';

/// Dosya adı: başlıktan, dosya sistemlerinde sorun çıkaran karakterler alt çizgi
String examFileName(String title) {
  final cleaned = title.trim().replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_').replaceAll(RegExp(r'_+'), '_');
  final base = cleaned.replaceAll(RegExp(r'^_|_$'), '');
  return '${base.isEmpty ? 'Deneme' : base}.pdf';
}

/// Deneme PDF'i paylaşılmadan önce uygulama içinde sayfa sayfa önizlenir; Paylaş / Yazdır.
class ExamPreviewPage extends StatefulWidget {
  final Uint8List bytes;
  final String title;
  final int questionCount;

  const ExamPreviewPage({super.key, required this.bytes, required this.title, required this.questionCount});

  @override
  State<ExamPreviewPage> createState() => _ExamPreviewPageState();
}

class _ExamPreviewPageState extends State<ExamPreviewPage> {
  bool _counted = false;

  /// İlk paylaşım/yazdırmada deneme sayılır; kurallar izin verirse mağaza puanı istenir
  /// (birkaç günlük kullanımdan sonra, en fazla 3 kez, 120 gün arayla: ReviewService)
  void _markUsed() {
    if (_counted) return;
    _counted = true;
    StatsService.instance.incrementPdfCount();
    ReviewService.instance.maybeAskForReview();
  }

  Future<void> _share() async {
    HapticFeedback.lightImpact();
    try {
      await Printing.sharePdf(bytes: widget.bytes, filename: examFileName(widget.title));
      if (mounted) _markUsed();
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      _showError('Paylaşım menüsü açılamadı.');
    }
  }

  Future<void> _print() async {
    HapticFeedback.lightImpact();
    try {
      final printed = await Printing.layoutPdf(onLayout: (_) async => widget.bytes, name: widget.title);
      if (printed && mounted) _markUsed();
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      _showError('Yazdırma açılamadı.');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(20),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '${widget.questionCount} soru · Önizleme',
              style: TextStyle(fontSize: 13, color: colorScheme.onSurface.withValues(alpha: 0.7)),
            ),
          ),
        ),
      ),
      body: PdfPreview(
        build: (_) async => widget.bytes,
        useActions: false,
        allowPrinting: false,
        allowSharing: false,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        pdfFileName: examFileName(widget.title),
        scrollViewDecoration: BoxDecoration(color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5)),
        pdfPreviewPageDecoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 8, offset: const Offset(0, 3))],
        ),
        loadingWidget: const Center(child: CircularProgressIndicator()),
        onError: (context, error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Önizleme gösterilemedi. Yine de paylaşabilir ya da yazdırabilirsin.', textAlign: TextAlign.center),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _print,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('Yazdır', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _share,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Paylaş', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
