import 'dart:io';
import 'package:flutter/material.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../models/question_model.dart';

/// Tek bir soruyu paylaşma (kütüphane kart menüsü): arkadaşa sormak ya da öğretmene göstermek için.
/// Kişisel not paylaşılmaz; cevap ve çözüm yalnızca istenirse gider.
class QuestionShareService {
  QuestionShareService._();

  /// "Matematik · Türev", istenirse altında "Cevap: C"
  static String shareText(Question question, {required bool withAnswer}) {
    final lines = ['${question.subject} · ${question.topic}'];
    if (withAnswer && question.correctAnswer != null) lines.add('Cevap: ${question.correctAnswer}');
    return lines.join('\n');
  }

  /// Gönderilecek görseller: soru, istenirse çözüm fotoğrafı
  static List<String> sharePaths(Question question, {required bool withAnswer}) => [
        question.imagePath,
        if (withAnswer && question.solutionImagePath != null) question.solutionImagePath!,
      ];

  /// Cevabı/çözümü olan soruda önce ne paylaşılacağı sorulur; yoksa doğrudan soru paylaşılır
  static Future<void> share(BuildContext context, Question question) async {
    var withAnswer = false;
    if (question.hasAnswer) {
      final choice = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (sheetContext) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Paylaş',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Theme.of(sheetContext).colorScheme.onSurface),
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: const Icon(Icons.image_outlined),
                  title: const Text('Yalnızca soru'),
                  subtitle: const Text('Cevap gitmez; arkadaşına sormak için.'),
                  onTap: () => Navigator.pop(sheetContext, false),
                ),
                ListTile(
                  leading: const Icon(Icons.fact_check_outlined),
                  title: const Text('Soru ve çözüm'),
                  subtitle: const Text('Cevap ve çözüm fotoğrafı da gider.'),
                  onTap: () => Navigator.pop(sheetContext, true),
                ),
              ],
            ),
          ),
        ),
      );
      if (choice == null || !context.mounted) return;
      withAnswer = choice;
    }

    final messenger = ScaffoldMessenger.of(context);
    // iPad'de paylaşım penceresinin konumu için gerekli. Kütüphane ızgarasından gelen bağlamın çizim
    // nesnesi kutu değil ızgara (RenderSliverGrid) olabiliyor: o zaman konum verilmez
    final renderObject = context.findRenderObject();
    final box = renderObject is RenderBox && renderObject.hasSize ? renderObject : null;
    final paths = sharePaths(question, withAnswer: withAnswer).where((p) => File(p).existsSync()).toList();
    if (paths.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('Soru fotoğrafı bulunamadı.')));
      return;
    }
    try {
      await SharePlus.instance.share(ShareParams(
        files: [for (final p in paths) XFile(p)],
        text: shareText(question, withAnswer: withAnswer),
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      messenger.showSnackBar(const SnackBar(content: Text('Paylaşım menüsü açılamadı.')));
    }
  }
}
