import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../../providers/question_provider.dart';
import '../../models/question_model.dart';
import '../../core/constants.dart';
import '../../widgets/full_screen_image_viewer.dart';
import '../../services/pdf_service.dart';
import '../../services/stats_service.dart';
import 'pdf_reorder_page.dart';
import '../add_question/add_question_page.dart';
import '../review/review_page.dart';
import '../../widgets/answer_editor.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class AllQuestionsPage extends StatefulWidget {
  final bool startInSelectionMode;

  const AllQuestionsPage({super.key, this.startInSelectionMode = false});

  @override
  State<AllQuestionsPage> createState() => _AllQuestionsPageState();
}

class _AllQuestionsPageState extends State<AllQuestionsPage> {
  static const int _maxPdfQuestions = 100;
  bool _isSelectionMode = false;
  // Aktif (çalışılan) / Arşiv (öğrenilen) görünümü
  bool _showArchived = false;
  List<Question> _selectedQuestions = [];

  @override
  void initState() {
    super.initState();
    // Liste provider'da zaten güncel tutuluyor (ekleme/tekrar/silme/sınav değişimi); her açılışta
    // DB'yi baştan okumak, bildirimi yeniden kurmak ve görsel temizliği tetiklemek gereksizdi.
    _isSelectionMode = widget.startInSelectionMode;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isSelectionMode ? '${_selectedQuestions.length} Soru Seçildi' : 'Tüm Sorularım'),
        leading: _isSelectionMode
            ? IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  setState(() {
                    _isSelectionMode = false;
                    _selectedQuestions.clear();
                  });
                },
              )
            : null,
        actions: [
          if (!_isSelectionMode)
            TextButton.icon(
              icon: const Icon(Icons.picture_as_pdf, size: 18),
              label: const Text("PDF oluştur", style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: () {
                HapticFeedback.lightImpact();
                setState(() {
                  _isSelectionMode = true;
                });
              },
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.primary,
              ),
            )
          else
            TextButton(
              onPressed: () {
                final provider = context.read<QuestionProvider>();
                // Ekranda görünen (filtrelenmiş + Aktif/Arşiv) listeyi toptan seç
                final visible = libraryView(provider.filteredQuestions, archived: _showArchived);
                setState(() {
                  if (_selectedQuestions.length == visible.length) {
                    _selectedQuestions.clear();
                  } else {
                    _selectedQuestions = List.from(visible);
                  }
                });
              },
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.primary,
              ),
              child: const Text("Tümünü seç", style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Consumer<QuestionProvider>(
          builder: (context, provider, child) {
            // Spinner yalnızca gösterilecek veri yokken; yenileme sırasında ızgara ve kaydırma konumu korunur
            if (provider.isLoading && provider.allQuestions.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (provider.allQuestions.isEmpty) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.photo_library_outlined, size: 80, color: Theme.of(context).colorScheme.secondary.withValues(alpha: 0.8)),
                    const SizedBox(height: 24),
                    const Text(
                      "Henüz soru yok",
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      "Yapamadığın soruların fotoğrafını çekerek kütüphaneni oluştur.",
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7), fontSize: 16),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton.icon(
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        Navigator.push(context, MaterialPageRoute(builder: (context) => const AddQuestionPage()));
                      },
                      icon: const Icon(Icons.add_a_photo_outlined),
                      label: const Text('İlk sorunu ekle', style: TextStyle(fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        foregroundColor: Theme.of(context).colorScheme.onPrimary,
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                      ),
                    ),
                  ],
                ),
              );
            }
            final subjects = provider.filterSubjects;
            final questions = libraryView(provider.filteredQuestions, archived: _showArchived);
            final categories = ['Tümü', ...provider.uniqueCategories];
            final archivedTotal = libraryView(provider.allQuestions, archived: true).length;
            final activeTotal = provider.allQuestions.length - archivedTotal;

            return Column(
              children: [
                // Aktif (çalışılan) / Arşiv (öğrenilen) geçişi
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(value: false, label: Text('Aktif ($activeTotal)'), icon: const Icon(Icons.style_outlined)),
                        ButtonSegment(value: true, label: Text('Arşiv ($archivedTotal)'), icon: const Icon(Icons.inventory_2_outlined)),
                      ],
                      selected: {_showArchived},
                      showSelectedIcon: false,
                      onSelectionChanged: (selection) {
                        HapticFeedback.selectionClick();
                        setState(() => _showArchived = selection.first);
                      },
                    ),
                  ),
                ),
                // Yatay Kaydırılabilir ChoiceChip (Ders Filtresi)
                Container(
                  height: 60,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: subjects.length,
                    itemBuilder: (context, index) {
                      final subject = subjects[index];
                      final isSelected = subject == provider.selectedSubject;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8.0, top: 12, bottom: 12),
                        child: ChoiceChip(
                          label: Text(subject),
                          selected: isSelected,
                          onSelected: (selected) {
                            if (selected) provider.setFilter(subject);
                          },
                          labelStyle: TextStyle(
                            color: isSelected ? Theme.of(context).scaffoldBackgroundColor : Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                          selectedColor: Theme.of(context).colorScheme.onSurface,
                          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                            side: BorderSide(
                              color: isSelected ? Theme.of(context).colorScheme.onSurface : Theme.of(context).colorScheme.secondary,
                            ),
                          ),
                          showCheckmark: false, // Zen için temiz bir görünüm
                        ),
                      );
                    },
                  ),
                ),
                // Kategori Filtresi (Etiketler)
                if (categories.length > 1) 
                  Container(
                    height: 50,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: categories.length,
                      itemBuilder: (context, index) {
                        final category = categories[index];
                        final isSelected = category == provider.selectedCategory;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8.0, top: 4, bottom: 8),
                          child: ChoiceChip(
                            label: Text(category, style: const TextStyle(fontSize: 12)),
                            selected: isSelected,
                            onSelected: (selected) {
                              if (selected) provider.setCategoryFilter(category);
                            },
                            labelStyle: TextStyle(
                              color: isSelected ? Theme.of(context).scaffoldBackgroundColor : Theme.of(context).colorScheme.onSurface,
                              fontWeight: FontWeight.bold,
                            ),
                            selectedColor: Theme.of(context).colorScheme.primary,
                            backgroundColor: Theme.of(context).colorScheme.secondary.withValues(alpha: 0.1),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent),
                            ),
                            showCheckmark: false,
                          ),
                        );
                      },
                    ),
                  ),
                // GridView Alanı (görünüm boşsa nedenine göre mesaj)
                Expanded(
                  child: questions.isEmpty
                      ? _buildEmptyView(activeTotal: activeTotal, archivedTotal: archivedTotal)
                      : GridView.builder(
                    // Alttaki "Tekrar et" / "Deneme oluştur" düğmesi son satırın üstüne binmesin
                    padding: const EdgeInsets.only(left: 16, right: 16, bottom: 96),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                      childAspectRatio: 0.75, // Dikdörtgen Pinterest görünümü
                    ),
                    itemCount: questions.length,
                    itemBuilder: (context, index) {
                      return _buildQuestionCard(context, questions[index]);
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
      floatingActionButton: _isSelectionMode && _selectedQuestions.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () async {
                HapticFeedback.lightImpact();
                // Tüm görseller PDF üretiminde aynı anda bellekte tutulur; çok büyük seçimler cihazı çökertebilir
                if (_selectedQuestions.length > _maxPdfQuestions) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Tek denemede en fazla $_maxPdfQuestions soru seçebilirsin.')),
                  );
                  return;
                }
                final reorderedList = await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => PdfReorderPage(selectedQuestions: _selectedQuestions),
                  ),
                );

                if (!context.mounted) return;
                if (reorderedList != null && reorderedList is List<Question>) {
                  _showLayoutSelectionSheet(context, reorderedList);
                }
              },
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).scaffoldBackgroundColor,
              icon: const Icon(Icons.picture_as_pdf),
              label: Text('Deneme oluştur (${_selectedQuestions.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
            )
          : _isSelectionMode
              ? null
              : _buildReviewFab(context, context.watch<QuestionProvider>()),
    );
  }

  /// Ekranda görünen (seçili ders/etiket, Aktif) soruları sırası gelmeden tekrar et; ör. sınavdan
  /// önce bir dersin hepsini gözden geçirmek için. İşaretlemeler normal tekrar gibi kaydedilir.
  Widget? _buildReviewFab(BuildContext context, QuestionProvider provider) {
    // Arşivdekiler zaten biliniyor; tekrara almak için önce arşivden çıkarılır
    if (_showArchived) return null;
    final visible = libraryView(provider.filteredQuestions, archived: false);
    if (visible.isEmpty) return null;
    return FloatingActionButton.extended(
      onPressed: () {
        HapticFeedback.lightImpact();
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => ReviewPage(questions: visible)),
        );
      },
      backgroundColor: Theme.of(context).colorScheme.primary,
      foregroundColor: Theme.of(context).scaffoldBackgroundColor,
      icon: const Icon(Icons.replay),
      label: Text('Tekrar et (${visible.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
    );
  }

  void _showLayoutSelectionSheet(BuildContext context, List<Question> finalQuestions) {
    final TextEditingController titleController = TextEditingController();
    bool leaveSpaceForSolution = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (BuildContext bottomSheetContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(bottomSheetContext).viewInsets.bottom,
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Deneme Ayarları',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurface),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: titleController,
                        decoration: InputDecoration(
                          labelText: "Deneme başlığı (isteğe bağlı)",
                          hintText: "Örn: TYT Matematik Zor Sorular",
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Theme.of(context).colorScheme.primary, width: 2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Çözüm için boşluk bırak', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        subtitle: const Text('Sorunun altına işlem yapabilmen için soluk çizgili bir alan ekler.', style: TextStyle(fontSize: 12)),
                        value: leaveSpaceForSolution,
                        activeThumbColor: Theme.of(context).colorScheme.primary,
                        onChanged: (bool value) {
                          setModalState(() {
                            leaveSpaceForSolution = value;
                          });
                        },
                      ),
                      const SizedBox(height: 8),
                      _buildLayoutOption(
                        context: bottomSheetContext,
                        title: 'Sayfa başına 1 soru (büyük)',
                        icon: Icons.crop_square,
                        pdfValue: 1,
                        titleController: titleController,
                        leaveSpaceForSolution: leaveSpaceForSolution,
                        finalQuestions: finalQuestions,
                      ),
                      _buildLayoutOption(
                        context: bottomSheetContext,
                        title: 'Sayfa başına 2 soru',
                        icon: Icons.view_agenda_outlined,
                        pdfValue: 2,
                        titleController: titleController,
                        leaveSpaceForSolution: leaveSpaceForSolution,
                        finalQuestions: finalQuestions,
                      ),
                      _buildLayoutOption(
                        context: bottomSheetContext,
                        title: 'Sayfa başına 3 soru',
                        icon: Icons.view_list_outlined,
                        pdfValue: 3,
                        titleController: titleController,
                        leaveSpaceForSolution: leaveSpaceForSolution,
                        finalQuestions: finalQuestions,
                      ),
                      _buildLayoutOption(
                        context: bottomSheetContext,
                        title: 'Sayfa başına 4 soru (küçük)',
                        icon: Icons.grid_view,
                        pdfValue: 4,
                        titleController: titleController,
                        leaveSpaceForSolution: leaveSpaceForSolution,
                        finalQuestions: finalQuestions,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildLayoutOption({required BuildContext context, required String title, required IconData icon, required int pdfValue, required TextEditingController titleController, required bool leaveSpaceForSolution, required List<Question> finalQuestions}) {
    return ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      onTap: () {
        final customTitle = titleController.text.trim();
        Navigator.pop(context); // bottom sheet'i kapat
        _generatePDF(pdfValue, customTitle, leaveSpaceForSolution, finalQuestions);
      },
    );
  }

  Future<void> _generatePDF(int questionsPerPage, String customTitle, bool leaveSpaceForSolution, List<Question> finalQuestions) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return Dialog(
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 20),
                const Text("PDF hazırlanıyor…"),
              ],
            ),
          ),
        );
      },
    );
    try {
      await PdfService.generateAndPrintExam(finalQuestions, questionsPerPage: questionsPerPage, customTitle: customTitle, leaveSpaceForSolution: leaveSpaceForSolution, context: context);
                  
      if (mounted) {
        HapticFeedback.mediumImpact();
        StatsService.instance.incrementPdfCount();
        setState(() {
          _isSelectionMode = false;
          _selectedQuestions.clear();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Deneme hazır: ${finalQuestions.length} soruluk PDF oluşturuldu.',
              style: TextStyle(color: Theme.of(context).colorScheme.onPrimary, fontWeight: FontWeight.bold),
            ),
            backgroundColor: Theme.of(context).colorScheme.primary,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
        );
      }
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('PDF oluşturulamadı. Lütfen tekrar dene.')),
        );
      }
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop(); // Sonsuz Loading ekranını her şartta yok et (Kritik)
      }
    }
  }

  void _toggleSelection(Question question) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedQuestions.contains(question)) {
        _selectedQuestions.remove(question);
        if (_selectedQuestions.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedQuestions.add(question);
      }
    });
  }

  Widget _buildQuestionCard(BuildContext context, Question question) {
    final bool isSelected = _selectedQuestions.contains(question);

    return GestureDetector(
      onLongPress: () {
        if (!_isSelectionMode) {
          HapticFeedback.mediumImpact();
          setState(() {
            _isSelectionMode = true;
            _selectedQuestions.add(question);
          });
        }
      },
      onTap: () {
        if (_isSelectionMode) {
          _toggleSelection(question);
        } else {
          _showFullScreenImage(context, question);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16),
          border: isSelected  
              ? Border.all(color: Theme.of(context).colorScheme.primary, width: 3)
              : null,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05), // Zen soft shadow
              blurRadius: 10,
              offset: const Offset(0, 4),
            )
          ],
        ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Üst Resim Alanı
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Hero(
                        tag: 'library_image_${question.id}',
                        child: Image.file(
                          File(question.imagePath),
                          fit: BoxFit.cover,
                          cacheWidth: 400, // RAM Optimizasyonu
                          errorBuilder: (context, error, stackTrace) => Icon(Icons.broken_image, color: Theme.of(context).colorScheme.secondary),
                        ),
                      ),
                      // Seçim katmanı: anında belirmek yerine kısa bir solma + büyüme ile gelir
                      IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: isSelected ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 150),
                          child: Container(
                            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
                            child: Align(
                              alignment: Alignment.topRight,
                              child: Padding(
                                padding: const EdgeInsets.all(8.0),
                                child: AnimatedScale(
                                  scale: isSelected ? 1.0 : 0.6,
                                  duration: const Duration(milliseconds: 150),
                                  curve: Curves.easeOutBack,
                                  child: Icon(Icons.check_circle, color: Theme.of(context).scaffoldBackgroundColor, size: 28),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Alt Yazı Alanı
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 10.0),
                  color: Theme.of(context).cardColor,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        question.subject,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.bold, 
                          fontSize: 14, 
                          color: Theme.of(context).colorScheme.primary, // Tematik Vurgu rengi
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        question.topic,
                        maxLines: 1, // Kırpmayı önlemek için tek satır
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12, 
                          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.8),
                        ),
                      ),
                      const SizedBox(height: 6),
                      // Tarih Zaman Damgası
                      Row(
                        children: [
                          Icon(Icons.access_time, size: 12, color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.65)),
                          const SizedBox(width: 4),
                          Text(
                            DateFormat('dd.MM.yyyy - HH:mm').format(question.createdAt),
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.65),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      // Arşivdeki soruların tekrar zamanı yok: "Öğrenildi" gösterilir
                      if (question.isLearned != 0) _buildLearnedBadge() else _buildTimeRemainingWidget(question.nextReviewDate),
                    ],
                  ),
                ),
              ],
            ),
            // Kart menüsü (Sağ üst - seçim modunda değilse). Önceki ~30px silme düğmesi yanlışlıkla
            // basılmaya çok açıktı; silme artık menüde ve "Geri al" SnackBar'ı korunuyor.
            if (!_isSelectionMode)
              Positioned(
                top: 0,
                right: 0,
                child: PopupMenuButton<String>(
                  tooltip: 'Soru seçenekleri',
                  icon: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Theme.of(context).cardColor.withValues(alpha: 0.85),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.more_vert, size: 20, color: Theme.of(context).colorScheme.onSurface),
                  ),
                  onSelected: (value) {
                    if (value == 'select') {
                      HapticFeedback.mediumImpact();
                      setState(() {
                        _isSelectionMode = true;
                        _selectedQuestions.add(question);
                      });
                    } else if (value == 'archive') {
                      _archiveFromLibrary(question);
                    } else if (value == 'unarchive') {
                      _unarchiveFromLibrary(question);
                    } else if (value == 'answer') {
                      showAnswerEditorSheet(context, question);
                    } else if (value == 'delete') {
                      _handleSoftDelete(context, question);
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'select',
                      child: ListTile(
                        leading: Icon(Icons.check_circle_outline),
                        title: Text('Seç'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    // Arşiv: bilinen soru tekrarlardan çıkar / arşivden geri döner
                    if (question.isLearned == 0)
                      const PopupMenuItem(
                        value: 'archive',
                        child: ListTile(
                          leading: Icon(Icons.inventory_2_outlined),
                          title: Text('Öğrendim, arşive kaldır'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      )
                    else
                      const PopupMenuItem(
                        value: 'unarchive',
                        child: ListTile(
                          leading: Icon(Icons.unarchive_outlined),
                          title: Text('Arşivden çıkar'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    // Doğru şık ve çözüm fotoğrafı (mevcut sorulara sonradan eklemek için)
                    PopupMenuItem(
                      value: 'answer',
                      child: ListTile(
                        leading: const Icon(Icons.fact_check_outlined),
                        title: Text(question.hasAnswer ? 'Cevabı düzenle' : 'Cevap ve çözüm ekle'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: ListTile(
                        leading: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
                        title: Text('Sil', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              ),
            // Soru Kategorisi Rozeti (Etiket/Pill)
            if (question.category?.trim().isNotEmpty == true)
              Positioned(
                top: 8,
                left: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.secondary.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 4, offset: const Offset(0, 2))
                    ]
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.label_outline, size: 12, color: Theme.of(context).scaffoldBackgroundColor),
                      const SizedBox(width: 4),
                      Text(
                        question.category!,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).scaffoldBackgroundColor, 
                          fontWeight: FontWeight.bold
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildTimeRemainingWidget(String nextReviewDateStr) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    
    final reviewDate = DateTime.parse(nextReviewDateStr);
    final reviewDay = DateTime(reviewDate.year, reviewDate.month, reviewDate.day);
    
    final diff = reviewDay.difference(today).inDays;
    
    String text;
    Color color;
    
    if (diff <= 0) {
      text = "Bugün";
      color = Theme.of(context).colorScheme.error; // Terakota: temaya göre okunur koyuluk
    } else if (diff == 1) {
      text = "Yarın";
      color = Theme.of(context).colorScheme.secondary; // Adaçayı Yeşili dengi
    } else {
      text = "$diff gün sonra";
      color = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6); // Muted Kahve / Gri dengi
    }

    return Row(
      children: [
        Icon(Icons.access_time, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  /// Aktif/Arşiv görünümü boşken: neden boş olduğunu ve ne yapılabileceğini söyler
  Widget _buildEmptyView({required int activeTotal, required int archivedTotal}) {
    final IconData icon;
    final String title;
    final String body;
    if (_showArchived && archivedTotal == 0) {
      icon = Icons.inventory_2_outlined;
      title = 'Arşivin boş';
      body = 'Artık bildiğin soruları kartın ⋮ menüsünden ya da tekrar ekranındaki '
          '"Bu soruyu artık biliyorum" düğmesiyle buraya kaldırabilirsin.';
    } else if (!_showArchived && activeTotal == 0) {
      icon = Icons.emoji_events_outlined;
      title = 'Tüm sorularını öğrendin';
      body = 'Arşivde $archivedTotal soru var. Yeni sorular ekleyerek devam edebilirsin.';
    } else {
      icon = Icons.filter_alt_off_outlined;
      title = 'Bu filtrede soru yok';
      body = 'Farklı bir ders ya da etiket seçmeyi dene.';
    }

    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.6)),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: onSurface)),
            const SizedBox(height: 8),
            Text(body, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.4, color: onSurface.withValues(alpha: 0.7))),
          ],
        ),
      ),
    );
  }

  Widget _buildLearnedBadge() {
    final color = Theme.of(context).colorScheme.primary;
    return Row(
      children: [
        Icon(Icons.check_circle, size: 14, color: color),
        const SizedBox(width: 4),
        Text('Öğrenildi', style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.bold)),
      ],
    );
  }

  void _showUndoSnack(String message, VoidCallback onUndo) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        action: SnackBarAction(label: 'Geri al', onPressed: onUndo),
      ));
  }

  Future<void> _archiveFromLibrary(Question question) async {
    final provider = context.read<QuestionProvider>();
    HapticFeedback.mediumImpact();
    try {
      final before = await provider.archiveQuestion(question);
      if (!mounted) return;
      _showUndoSnack('Arşive kaldırıldı. Bu soru artık tekrarlarında çıkmayacak.', () => provider.restoreQuestionState(before));
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Soru arşive kaldırılamadı. Lütfen tekrar dene.')));
      }
    }
  }

  Future<void> _unarchiveFromLibrary(Question question) async {
    final provider = context.read<QuestionProvider>();
    final before = provider.questionById(question.id) ?? question;
    HapticFeedback.mediumImpact();
    try {
      await provider.unarchiveQuestion(question);
      if (!mounted) return;
      _showUndoSnack('Arşivden çıkarıldı. Bugünkü tekrarlarına eklendi.', () => provider.restoreQuestionState(before));
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Soru arşivden çıkarılamadı. Lütfen tekrar dene.')));
      }
    }
  }

  void _handleSoftDelete(BuildContext context, Question question) {
    final provider = context.read<QuestionProvider>();
    provider.softDeleteQuestion(question);

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    
    final snackBarController = ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Soru silindi.', style: TextStyle(color: Theme.of(context).scaffoldBackgroundColor, fontWeight: FontWeight.bold)),
        backgroundColor: Theme.of(context).colorScheme.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Geri al',
          textColor: AppConstants.hardColor,
          onPressed: () {
            provider.undoDelete();
          },
        ),
      ),
    );

    // Kimi platformlarda (Örn: Windows Desktop) erişilebilirlik gereği
    // action barındıran SnackBar'lar otomatik kapanmaz. Bunu 4 saniye sonra acımasızca zorluyoruz:
    Timer(const Duration(seconds: 4), () {
      snackBarController.close();
    });

    snackBarController.closed.then((reason) {
      if (reason != SnackBarClosedReason.action) {
        provider.hardDeleteQuestion(question.id!, question.imagePath, solutionImagePath: question.solutionImagePath);
      }
    });
  }

  void _showFullScreenImage(BuildContext context, Question question) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FullScreenImageViewer(
          imagePath: question.imagePath,
          heroTag: 'library_image_${question.id}',
          correctAnswer: question.correctAnswer,
          solutionImagePath: question.solutionImagePath,
        ),
      ),
    );
  }
}
