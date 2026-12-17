import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../core/constants.dart';
import '../models/question_model.dart';
import '../providers/question_provider.dart';

/// Türkçe büyük/küçük harf farkı aramayı bölmesin ("Işık" = "ışık")
String _normalize(String text) => text.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();

/// Soru bilgilerini (ders, konu, not, etiket) düzenleyen alt pencere. Kaydedilirse güncel soruyu,
/// vazgeçilirse null döner. Sınırlar soru ekleme ekranıyla aynı (konu 50, not 300, etiket 30).
Future<Question?> showQuestionDetailsSheet(BuildContext context, Question question) {
  return showModalBottomSheet<Question>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _QuestionDetailsSheet(question: question),
  );
}

class _QuestionDetailsSheet extends StatefulWidget {
  final Question question;
  const _QuestionDetailsSheet({required this.question});

  @override
  State<_QuestionDetailsSheet> createState() => _QuestionDetailsSheetState();
}

class _QuestionDetailsSheetState extends State<_QuestionDetailsSheet> {
  late final Question _current;
  late String _subject;
  late String _topic;
  late final TextEditingController _note;
  late String _category;
  bool _topicError = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Destedeki kopya eski olabilir; bellekteki en güncel hali göster
    _current = context.read<QuestionProvider>().questionById(widget.question.id) ?? widget.question;
    _subject = _current.subject;
    _topic = _current.topic;
    _note = TextEditingController(text: _current.note ?? '');
    _category = _current.category ?? '';
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_topic.trim().isEmpty) {
      setState(() => _topicError = true);
      return;
    }
    setState(() => _saving = true);
    // Async boşluklardan önce alınır (BuildContext await sonrası kullanılmaz)
    final provider = context.read<QuestionProvider>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final updated = await provider.updateDetails(
        _current,
        subject: _subject,
        topic: _topic,
        note: _note.text,
        category: _category,
      );
      navigator.pop(updated);
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(const SnackBar(content: Text('Soru güncellenemedi. Lütfen tekrar dene.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final provider = context.read<QuestionProvider>();
    // Soru başka bir sınavın ya da "Genel"in dersindeyse o ders de listede olsun (yoksa açılır liste hata verir)
    final subjects = [
      ...provider.currentSubjects,
      if (!provider.currentSubjects.contains(_current.subject)) _current.subject,
    ];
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
                'Soru Bilgileri',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                initialValue: _subject,
                dropdownColor: Theme.of(context).cardColor,
                // Açılan liste de alanlar gibi yuvarlak (varsayılanı 2 px, neredeyse köşeli)
                borderRadius: BorderRadius.circular(AppConstants.borderRadiusMd),
                decoration: const InputDecoration(labelText: 'Ders'),
                items: [for (final s in subjects) DropdownMenuItem(value: s, child: Text(s))],
                onChanged: (value) {
                  if (value != null) setState(() => _subject = value);
                },
              ),
              const SizedBox(height: 16),
              _suggestingField(
                label: 'Konu',
                initial: _topic,
                maxLength: 50,
                errorText: _topicError ? 'Konu boş olamaz.' : null,
                options: () => provider.getUniqueTopicsForSubject(_subject),
                onChanged: (value) => setState(() {
                  _topic = value;
                  if (value.trim().isNotEmpty) _topicError = false;
                }),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _note,
                maxLines: 3,
                minLines: 1,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Not (isteğe bağlı)',
                  hintText: 'Örn: Formülü karıştırdım, işlem hatası yaptım',
                ),
              ),
              const SizedBox(height: 8),
              _suggestingField(
                label: 'Etiket (isteğe bağlı)',
                initial: _category,
                maxLength: 30,
                options: () => provider.uniqueCategories,
                onChanged: (value) => _category = value,
              ),
              const SizedBox(height: 16),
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

  /// Önceki konu/etiketlerden öneri sunan metin alanı (soru eklemedeki gibi)
  Widget _suggestingField({
    required String label,
    required String initial,
    required int maxLength,
    required List<String> Function() options,
    required ValueChanged<String> onChanged,
    String? errorText,
  }) {
    return Autocomplete<String>(
      initialValue: TextEditingValue(text: initial),
      optionsBuilder: (value) {
        if (value.text.isEmpty) return const Iterable<String>.empty();
        final query = _normalize(value.text);
        return options().where((o) => _normalize(o).contains(query) && o != value.text);
      },
      onSelected: onChanged,
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) => TextField(
        controller: controller,
        focusNode: focusNode,
        maxLength: maxLength,
        decoration: InputDecoration(labelText: label, errorText: errorText),
        onChanged: onChanged,
      ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(AppConstants.borderRadiusMd),
          clipBehavior: Clip.antiAlias, // kayan liste köşelerden taşmasın
          color: Theme.of(context).cardColor,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: 200, maxWidth: MediaQuery.of(context).size.width - 40),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [
                for (final option in options)
                  InkWell(
                    onTap: () => onSelected(option),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(option, style: const TextStyle(fontWeight: FontWeight.bold)),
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
