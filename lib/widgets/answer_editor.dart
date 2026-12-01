import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../models/question_model.dart';
import '../providers/question_provider.dart';
import '../services/compress_service.dart';
import '../services/image_input_service.dart';

/// Doğru cevap seçenekleri (LGS'de D'ye kadar, YKS/KPSS'de E'ye kadar)
const List<String> answerChoices = ['A', 'B', 'C', 'D', 'E'];

/// A–E şık seçici; seçili şıkka yeniden dokunmak seçimi kaldırır (cevap isteğe bağlı)
class AnswerChoicePicker extends StatelessWidget {
  final String? value;
  final ValueChanged<String?> onChanged;

  const AnswerChoicePicker({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final choice in answerChoices)
          ChoiceChip(
            label: Text(choice),
            selected: value == choice,
            showCheckmark: false,
            onSelected: (_) => onChanged(value == choice ? null : choice),
            labelStyle: TextStyle(
              fontWeight: FontWeight.bold,
              color: value == choice ? colorScheme.onPrimary : colorScheme.onSurface,
            ),
            selectedColor: colorScheme.primary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: value == choice ? colorScheme.primary : colorScheme.secondary.withValues(alpha: 0.5)),
            ),
          ),
      ],
    );
  }
}

/// Çözüm fotoğrafı alanı: yoksa ekleme düğmesi, varsa küçük önizleme ile değiştir/kaldır
class SolutionPhotoField extends StatelessWidget {
  final String? imagePath;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  const SolutionPhotoField({super.key, required this.imagePath, required this.onAdd, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (imagePath == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: const Text('Çözüm fotoğrafı ekle'),
        ),
      );
    }
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.file(
            File(imagePath!),
            width: 72,
            height: 72,
            fit: BoxFit.cover,
            cacheWidth: 216,
            errorBuilder: (context, error, stackTrace) => Container(
              width: 72,
              height: 72,
              color: colorScheme.surfaceContainerHighest,
              child: Icon(Icons.image_not_supported_outlined, color: colorScheme.secondary),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Çözüm fotoğrafı eklendi',
            style: TextStyle(color: colorScheme.onSurface.withValues(alpha: 0.75)),
          ),
        ),
        TextButton(onPressed: onAdd, child: const Text('Değiştir')),
        IconButton(
          tooltip: 'Çözüm fotoğrafını kaldır',
          icon: Icon(Icons.close, color: colorScheme.error),
          onPressed: onRemove,
        ),
      ],
    );
  }
}

/// Mevcut bir sorunun doğru cevabını ve çözüm fotoğrafını düzenleyen alt sayfa
/// (kütüphane kart menüsü ve tekrar ekranı). Kaydedilirse güncel soruyu, vazgeçilirse null döner.
Future<Question?> showAnswerEditorSheet(BuildContext context, Question question) {
  return showModalBottomSheet<Question>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _AnswerEditorSheet(question: question),
  );
}

class _AnswerEditorSheet extends StatefulWidget {
  final Question question;
  const _AnswerEditorSheet({required this.question});

  @override
  State<_AnswerEditorSheet> createState() => _AnswerEditorSheetState();
}

class _AnswerEditorSheetState extends State<_AnswerEditorSheet> {
  late final Question _current;
  String? _answer;
  File? _newSolution; // seçildi ama henüz kalıcı klasöre kaydedilmedi
  bool _solutionRemoved = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Destedeki kopya eski olabilir; bellekteki en güncel hali göster
    _current = context.read<QuestionProvider>().questionById(widget.question.id) ?? widget.question;
    _answer = _current.correctAnswer;
  }

  String? get _shownSolution => _newSolution?.path ?? (_solutionRemoved ? null : _current.solutionImagePath);

  Future<void> _pickSolution() async {
    final source = await ImageInputService.chooseSource(context);
    if (source == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await ImageInputService.pickAndCrop(source, cropTitle: 'Çözümü kırp');
      if (file != null && mounted) {
        setState(() {
          _newSolution = file;
          _solutionRemoved = false;
        });
      }
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      messenger.showSnackBar(const SnackBar(content: Text('Görsel alınamadı. Lütfen tekrar dene.')));
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    // Async boşluklardan önce alınır (BuildContext await sonrası kullanılmaz)
    final provider = context.read<QuestionProvider>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      String? solution = _solutionRemoved ? null : _current.solutionImagePath;
      if (_newSolution != null) {
        solution = await CompressService.persistImage(_newSolution!, prefix: 'solution');
      }
      final updated = await provider.updateAnswer(_current, correctAnswer: _answer, solutionImagePath: solution);
      navigator.pop(updated);
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(const SnackBar(content: Text('Cevap kaydedilemedi. Lütfen tekrar dene.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final labelStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: colorScheme.onSurface);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Cevap ve Çözüm',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
              ),
              const SizedBox(height: 6),
              Text(
                'İkisi de isteğe bağlı. Tekrar ederken kendini kontrol etmen için.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: colorScheme.onSurface.withValues(alpha: 0.7)),
              ),
              const SizedBox(height: 20),
              Text('Doğru cevap', style: labelStyle),
              const SizedBox(height: 8),
              AnswerChoicePicker(value: _answer, onChanged: (value) => setState(() => _answer = value)),
              const SizedBox(height: 20),
              Text('Çözüm', style: labelStyle),
              const SizedBox(height: 8),
              SolutionPhotoField(
                imagePath: _shownSolution,
                onAdd: _pickSolution,
                onRemove: () => setState(() {
                  _newSolution = null;
                  _solutionRemoved = true;
                }),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                child: _saving
                    ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : const Text('Kaydet'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
