import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../../core/responsive.dart';
import '../../models/question_model.dart';
import '../../providers/question_provider.dart';
import '../../services/pdf_service.dart';
import '../all_questions/all_questions_page.dart';
import '../all_questions/pdf_reorder_page.dart';
import 'exam_preview_page.dart';

/// Tek denemedeki en fazla soru: PDF üretirken tüm görseller aynı anda bellekte tutulur
const int maxExamQuestions = 100;

/// Hızlı seçimde soruların kaynağı
enum ExamSource { all, hard, due }

/// Kaynağa ve derse göre aday sorular, en yeni önce. Arşivdekiler hızlı seçime girmez
/// (bilinen sorular; istenirse elle seçilir).
List<Question> examPool(List<Question> all, List<Question> due, ExamSource source, {String? subject}) {
  final Iterable<Question> base = switch (source) {
    ExamSource.all => all.where((q) => q.isLearned == 0),
    ExamSource.hard => all.where((q) => q.isLearned == 0 && lastMarkedHard(q)),
    ExamSource.due => due.where((q) => q.isLearned == 0),
  };
  final pool = (subject == null ? base : base.where((q) => q.subject == subject)).toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return pool;
}

/// Adaylardan [count] soru: karıştırma kapalıysa en yeniler, açıksa [shuffleSeed] ile rastgele
/// seçim ve sıra (aynı tohum aynı denemeyi verir; ekran her çizildiğinde seçim değişmesin)
List<Question> pickExamQuestions(List<Question> pool, {required int count, int? shuffleSeed}) {
  final list = List.of(pool);
  if (shuffleSeed != null) list.shuffle(Random(shuffleSeed));
  return list.take(count.clamp(0, list.length).toInt()).toList();
}

/// "Deneme Oluştur": soruları hızlıca (kaynak + ders + sayı) ya da elle seç, sayfa düzenini ve
/// cevap bölümlerini ayarla, PDF'i uygulama içinde önizleyip paylaş/yazdır.
class ExamBuilderPage extends StatefulWidget {
  /// Kütüphanede elle seçilip gelindiyse o sorular (sırasıyla)
  final List<Question>? initialSelection;

  const ExamBuilderPage({super.key, this.initialSelection});

  @override
  State<ExamBuilderPage> createState() => _ExamBuilderPageState();
}

class _ExamBuilderPageState extends State<ExamBuilderPage> {
  final TextEditingController _title = TextEditingController();

  ExamSource _source = ExamSource.all;
  String? _subject;
  int? _count; // null: varsayılan (en fazla 20)
  int? _shuffleSeed;
  List<Question>? _manual; // elle seçilen ya da sıralanan sorular (sırası korunur)

  int _perPage = 2;
  bool _solutionSpace = false;
  bool _bubbles = true;
  bool _answerKey = true;
  bool _solutions = true;
  bool _notes = true;
  bool _building = false;

  @override
  void initState() {
    super.initState();
    _manual = widget.initialSelection == null ? null : List.of(widget.initialSelection!);
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  List<Question> _sourcePool(QuestionProvider provider, ExamSource source, {String? subject}) =>
      examPool(provider.allQuestions, provider.dueQuestions, source, subject: subject);

  List<Question> _selection(QuestionProvider provider) {
    if (_manual != null) return _manual!;
    final pool = _sourcePool(provider, _source, subject: _subject);
    final count = (_count ?? 20).clamp(0, min(pool.length, maxExamQuestions)).toInt();
    return pickExamQuestions(pool, count: count, shuffleSeed: _shuffleSeed);
  }

  Future<void> _pickManually(List<Question> current) async {
    final picked = await Navigator.push<List<Question>>(
      context,
      MaterialPageRoute(builder: (_) => AllQuestionsPage(pickMode: true, initialSelection: current)),
    );
    if (picked != null && mounted) setState(() => _manual = picked);
  }

  Future<void> _reorder(List<Question> current) async {
    final reordered = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PdfReorderPage(selectedQuestions: current)),
    );
    if (reordered is List<Question> && mounted) setState(() => _manual = reordered);
  }

  Future<void> _preview(List<Question> questions) async {
    if (questions.length > maxExamQuestions) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tek denemede en fazla $maxExamQuestions soru olabilir.')),
      );
      return;
    }
    HapticFeedback.lightImpact();
    setState(() => _building = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final title = _title.text.trim().isEmpty ? 'Deneme' : _title.text.trim();
    try {
      final bytes = await PdfService.buildExam(
        questions,
        ExamOptions(
          title: title,
          questionsPerPage: _perPage,
          solutionSpace: _solutionSpace,
          answerBubbles: _bubbles,
          answerKey: _answerKey,
          solutions: _solutions,
          notes: _notes,
        ),
      );
      if (!mounted) return;
      setState(() => _building = false);
      navigator.push(MaterialPageRoute(
        builder: (_) => ExamPreviewPage(bytes: bytes, title: title, questionCount: questions.length),
      ));
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) setState(() => _building = false);
      messenger.showSnackBar(const SnackBar(content: Text('Deneme hazırlanamadı. Lütfen tekrar dene.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<QuestionProvider>();
    final selection = _selection(provider);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Deneme Oluştur')),
      // Tablette seçenekler ortada, okunaklı genişlikte (kaydırma bütün ekranda çalışır)
      body: LayoutBuilder(builder: (context, constraints) => ListView(
        padding: centeredInsets(context, constraints.maxWidth, top: 8, bottom: 24),
        children: [
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 60,
            decoration: InputDecoration(
              labelText: 'Deneme başlığı',
              hintText: 'Örn: TYT Matematik tekrar',
              counterText: '',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 20),
          _sectionTitle(context, 'Sorular'),
          if (_manual == null) ..._buildQuickPick(context, provider) else _buildManualInfo(context, selection),
          const SizedBox(height: 12),
          _buildSelectionStrip(context, selection),
          const SizedBox(height: 24),
          _sectionTitle(context, 'Sayfa Düzeni'),
          _buildLayoutPicker(context),
          const SizedBox(height: 4),
          _switch(
            title: 'Çözüm için boşluk',
            subtitle: 'Sorunun altına işlem yapman için kareli alan ekler.',
            value: _solutionSpace,
            onChanged: (v) => setState(() => _solutionSpace = v),
          ),
          _switch(
            title: 'Şık işaretleme alanı',
            subtitle: 'Her sorunun altına A–E halkaları ekler (LGS sorularında A–D).',
            value: _bubbles,
            onChanged: (v) => setState(() => _bubbles = v),
          ),
          const SizedBox(height: 16),
          _sectionTitle(context, 'Cevaplar'),
          ..._buildAnswerOptions(selection),
        ],
      )),
      bottomNavigationBar: SafeArea(
        top: false,
        child: CenteredContent(
          child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: selection.isEmpty || _building ? null : () => _preview(selection),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            icon: _building
                ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5, color: colorScheme.onPrimary))
                : const Icon(Icons.visibility_outlined),
            label: Text(
              _building ? 'Hazırlanıyor…' : (selection.isEmpty ? 'Soru seç' : 'Önizle (${selection.length} soru)'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
        ),
        ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          title,
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurface),
        ),
      );

  // --- Hızlı seçim: kaynak, ders, sayı, karıştır ---

  List<Widget> _buildQuickPick(BuildContext context, QuestionProvider provider) {
    final colorScheme = Theme.of(context).colorScheme;
    final sourcePool = _sourcePool(provider, _source);
    final subjects = <String>{for (final q in sourcePool) q.subject}.toList()..sort();
    final pool = _sourcePool(provider, _source, subject: _subject);
    final maxCount = min(pool.length, maxExamQuestions);
    final count = (_count ?? 20).clamp(0, maxCount).toInt();

    String label(ExamSource source, String text) => '$text (${_sourcePool(provider, source).length})';

    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (source, text) in [
            (ExamSource.all, 'Tümü'),
            (ExamSource.hard, 'Zor dediklerin'),
            (ExamSource.due, 'Bugünün tekrarları'),
          ])
            ChoiceChip(
              label: Text(label(source, text)),
              selected: _source == source,
              showCheckmark: false, // ders çipleriyle aynı görünüm
              onSelected: (_) {
                HapticFeedback.selectionClick();
                setState(() {
                  _source = source;
                  // Yeni kaynakta bu ders yoksa filtre kalkar
                  if (_subject != null && !_sourcePool(provider, source).any((q) => q.subject == _subject)) _subject = null;
                });
              },
            ),
        ],
      ),
      if (subjects.length > 1) ...[
        const SizedBox(height: 12),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final subject in <String?>[null, ...subjects])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(subject ?? 'Tüm dersler'),
                    selected: _subject == subject,
                    showCheckmark: false,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _subject = subject);
                    },
                  ),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 8),
      if (pool.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            _source == ExamSource.hard
                ? 'Henüz "Zor" dediğin soru yok. Tekrar ederken zor bulduklarını işaretledikçe burada toplanır.'
                : _source == ExamSource.due
                    ? 'Bugün sırası gelen soru yok.'
                    : 'Bu seçimde soru yok.',
            style: TextStyle(color: colorScheme.onSurface.withValues(alpha: 0.7)),
          ),
        )
      else ...[
        Row(
          children: [
            Text('Soru sayısı', style: TextStyle(fontWeight: FontWeight.w600, color: colorScheme.onSurface)),
            const Spacer(),
            Text(
              '$count / ${pool.length}',
              style: TextStyle(fontWeight: FontWeight.bold, color: colorScheme.primary, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ),
        if (maxCount > 1)
          Slider(
            value: count.toDouble(),
            min: 1,
            max: maxCount.toDouble(),
            divisions: maxCount - 1,
            label: '$count',
            onChanged: (v) => setState(() => _count = v.round()),
          ),
        _switch(
          title: 'Karıştır',
          subtitle: _shuffleSeed == null ? 'Kapalıyken en yeni sorular sırayla gelir.' : 'Sorular rastgele seçilip sıralandı.',
          value: _shuffleSeed != null,
          onChanged: (v) => setState(() => _shuffleSeed = v ? Random().nextInt(1 << 31) : null),
        ),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => _pickManually(_selection(provider)),
          icon: const Icon(Icons.checklist),
          label: const Text('Soruları elle seç'),
        ),
      ),
    ];
  }

  Widget _buildManualInfo(BuildContext context, List<Question> selection) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.checklist, color: colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${selection.length} soru elle seçildi',
              style: TextStyle(fontWeight: FontWeight.w600, color: colorScheme.onSurface),
            ),
          ),
          TextButton(onPressed: () => _pickManually(selection), child: const Text('Değiştir')),
          IconButton(
            tooltip: 'Hızlı seçime dön',
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _manual = null),
          ),
        ],
      ),
    );
  }

  /// Seçilen soruların küçük resimleri; "Sırala" sırayı değiştirir
  Widget _buildSelectionStrip(BuildContext context, List<Question> selection) {
    if (selection.isEmpty) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: min(selection.length, 30),
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      File(selection[i].imagePath),
                      width: 56,
                      height: 64,
                      fit: BoxFit.cover,
                      cacheWidth: 168,
                      errorBuilder: (_, _, _) => Container(width: 56, height: 64, color: colorScheme.surfaceContainerHighest),
                    ),
                  ),
                  Positioned(
                    left: 4,
                    top: 4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(6)),
                      child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: selection.length < 2 ? null : () => _reorder(selection),
          icon: const Icon(Icons.swap_vert, size: 18),
          label: const Text('Sırala'),
        ),
      ],
    );
  }

  // --- Sayfa düzeni: küçük sayfa çizimli kartlar ---

  Widget _buildLayoutPicker(BuildContext context) {
    return Row(
      children: [
        for (var n = 1; n <= 4; n++) ...[
          if (n > 1) const SizedBox(width: 8),
          Expanded(child: _layoutCard(context, n)),
        ],
      ],
    );
  }

  Widget _layoutCard(BuildContext context, int n) {
    final colorScheme = Theme.of(context).colorScheme;
    final selected = _perPage == n;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Sayfa başına $n soru',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _perPage = n);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? colorScheme.primary.withValues(alpha: 0.10) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? colorScheme.primary : colorScheme.onSurface.withValues(alpha: 0.2), width: selected ? 2 : 1),
          ),
          child: Column(
            children: [
              CustomPaint(
                size: const Size(34, 46),
                painter: _MiniPagePainter(n, selected ? colorScheme.primary : colorScheme.onSurface.withValues(alpha: 0.45)),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$n soru',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                    color: selected ? colorScheme.primary : colorScheme.onSurface.withValues(alpha: 0.75),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- Cevaplar ---

  List<Widget> _buildAnswerOptions(List<Question> selection) {
    final withAnswer = selection.where((q) => q.correctAnswer != null).length;
    final withSolution = selection.where((q) => q.solutionImagePath != null).length;
    final withNote = selection.where((q) => q.note?.trim().isNotEmpty == true).length;
    String count(int n, String what) => n == 0 ? 'Seçtiğin sorularda $what yok.' : '$n sorunun $what var; sona eklenir.';
    return [
      _switch(
        title: 'Cevap anahtarı',
        subtitle: count(withAnswer, 'cevabı'),
        value: _answerKey && withAnswer > 0,
        onChanged: withAnswer == 0 ? null : (v) => setState(() => _answerKey = v),
      ),
      _switch(
        title: 'Çözüm fotoğrafları',
        subtitle: count(withSolution, 'çözüm fotoğrafı'),
        value: _solutions && withSolution > 0,
        onChanged: withSolution == 0 ? null : (v) => setState(() => _solutions = v),
      ),
      _switch(
        title: 'Notlar',
        subtitle: count(withNote, 'notu'),
        value: _notes && withNote > 0,
        onChanged: withNote == 0 ? null : (v) => setState(() => _notes = v),
      ),
    ];
  }

  Widget _switch({required String title, required String subtitle, required bool value, required ValueChanged<bool>? onChanged}) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 13)),
      value: value,
      onChanged: onChanged,
    );
  }
}

/// Sayfa düzeni kartındaki küçük A4 sayfası: n soru kutusu (4'te 2x2)
class _MiniPagePainter extends CustomPainter {
  final int count;
  final Color color;
  _MiniPagePainter(this.count, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final page = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(3));
    canvas.drawRRect(page, Paint()..color = color.withValues(alpha: 0.12));
    canvas.drawRRect(page, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2);
    final fill = Paint()..color = color.withValues(alpha: 0.55);
    const pad = 4.0;
    const gap = 3.0;
    final inner = Rect.fromLTRB(pad, pad, size.width - pad, size.height - pad);
    if (count == 4) {
      final w = (inner.width - gap) / 2;
      final h = (inner.height - gap) / 2;
      for (var r = 0; r < 2; r++) {
        for (var c = 0; c < 2; c++) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTWH(inner.left + c * (w + gap), inner.top + r * (h + gap), w, h), const Radius.circular(1.5)),
            fill,
          );
        }
      }
      return;
    }
    final h = (inner.height - gap * (count - 1)) / count;
    for (var i = 0; i < count; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(inner.left, inner.top + i * (h + gap), inner.width, h), const Radius.circular(1.5)),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniPagePainter oldDelegate) => oldDelegate.count != count || oldDelegate.color != color;
}
