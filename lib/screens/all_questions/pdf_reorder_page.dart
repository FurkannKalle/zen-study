import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/responsive.dart';
import '../../models/question_model.dart';
import '../../widgets/app_card.dart';

class PdfReorderPage extends StatefulWidget {
  final List<Question> selectedQuestions;

  const PdfReorderPage({super.key, required this.selectedQuestions});

  @override
  State<PdfReorderPage> createState() => _PdfReorderPageState();
}

class _PdfReorderPageState extends State<PdfReorderPage> {
  late List<Question> _currentList;

  @override
  void initState() {
    super.initState();
    _currentList = List.from(widget.selectedQuestions);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Soru Sırası')),
      body: LayoutBuilder(
        builder: (context, constraints) => ReorderableListView.builder(
          // Son soru "Tamam" düğmesinin altında kalmasın
          padding: centeredInsets(context, constraints.maxWidth, top: 8, bottom: 96),
          header: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Sırayı değiştirmek için soruyu basılı tutup sürükle.',
              style: TextStyle(fontSize: 14, color: colorScheme.onSurfaceVariant),
            ),
          ),
          itemCount: _currentList.length,
          // onReorderItem, newIndex'i çıkarılan öğeye göre zaten düzeltilmiş verir
          onReorderItem: (oldIndex, newIndex) {
            setState(() {
              final item = _currentList.removeAt(oldIndex);
              _currentList.insert(newIndex, item);
            });
          },
          itemBuilder: (context, index) {
            final question = _currentList[index];
            return Padding(
              key: ValueKey(question.id ?? question.imagePath),
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      File(question.imagePath),
                      width: 50,
                      height: 50,
                      fit: BoxFit.cover,
                      alignment: Alignment.topLeft,
                      cacheWidth: 150, // Maksimum RAM verimliliği
                      errorBuilder: (_, _, _) => Container(width: 50, height: 50, color: colorScheme.surfaceContainerHighest),
                    ),
                  ),
                  title: Text('${index + 1}. ${question.subject}', style: Theme.of(context).textTheme.titleSmall),
                  subtitle: Text(question.topic),
                  trailing: Icon(Icons.drag_handle, color: colorScheme.onSurfaceVariant),
                ),
              ),
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.pop(context, _currentList),
        icon: const Icon(Icons.check),
        label: const Text('Tamam'),
      ),
    );
  }
}
