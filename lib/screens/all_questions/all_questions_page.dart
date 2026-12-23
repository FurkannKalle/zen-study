import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/question_provider.dart';
import '../../models/question_model.dart';
import '../../core/motion.dart';
import '../../core/responsive.dart';
import '../../core/tab_back_handler.dart';
import '../../core/turkish_text.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/full_screen_image_viewer.dart';
import '../exam/exam_builder_page.dart';
import '../add_question/add_question_page.dart';
import '../review/review_page.dart';
import '../../widgets/answer_editor.dart';
import '../../widgets/question_details_editor.dart';
import '../../services/question_share_service.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Aramaya uyan sorular: yazılan her kelime ders, konu, not ya da etikette geçmeli
List<Question> searchQuestions(List<Question> questions, String query) {
  final words = searchKey(query).split(' ').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return questions;
  return questions.where((q) {
    final text = searchKey('${q.subject} ${q.topic} ${q.category ?? ''} ${q.note ?? ''}');
    return words.every(text.contains);
  }).toList();
}

/// Kütüphane sekmesi; [pickMode] ile deneme için soru seçme ekranı
class AllQuestionsPage extends StatefulWidget {
  /// Deneme Oluştur'daki "Soruları elle seç": seçim bitince liste geri döner (PDF'e geçilmez)
  final bool pickMode;
  final List<Question>? initialSelection;

  const AllQuestionsPage({super.key, this.pickMode = false, this.initialSelection});

  @override
  State<AllQuestionsPage> createState() => _AllQuestionsPageState();
}

class _AllQuestionsPageState extends State<AllQuestionsPage> implements TabBackHandler {
  bool _isSelectionMode = false;
  // Aktif (çalışılan) / Arşiv (öğrenilen) görünümü
  bool _showArchived = false;
  List<Question> _selectedQuestions = [];
  bool _isSearching = false;
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Liste provider'da zaten güncel tutuluyor (ekleme/tekrar/silme/sınav değişimi); her açılışta
    // DB'yi baştan okumak, bildirimi yeniden kurmak ve görsel temizliği tetiklemek gereksizdi.
    _isSelectionMode = widget.pickMode;
    if (widget.initialSelection != null) _selectedQuestions = List.of(widget.initialSelection!);
  }

  // Kimliğe göre: provider listeyi yeniden okuduysa nesneler değişse de seçim korunur
  bool _isSelected(Question question) => _selectedQuestions.any((q) => q.id == question.id);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Ekranda görünen sorular: ders/etiket filtresi, Aktif/Arşiv ve arama. "Tümünü seç" ve
  /// "Tekrar et" de bu listeyi kullanır.
  List<Question> _visible(QuestionProvider provider) =>
      searchQuestions(libraryView(provider.filteredQuestions, archived: _showArchived), _search.text);

  // Geri tuşu önce seçimi, sonra aramayı kapatır
  @override
  bool handleBack() {
    if (_isSelectionMode && !widget.pickMode) {
      _closeSelection();
      return true;
    }
    if (_isSearching) {
      _closeSearch();
      return true;
    }
    return false;
  }

  void _closeSelection() => setState(() {
        _isSelectionMode = false;
        _selectedQuestions.clear();
      });

  void _closeSearch() => setState(() {
        _isSearching = false;
        _search.clear();
      });

  void _openAddQuestion() {
    HapticFeedback.lightImpact();
    Navigator.push(context, MaterialPageRoute(builder: (context) => const AddQuestionPage()));
  }

  /// Görünenlerin hepsi seçiliyse bırakır, değilse eksikleri ekler (başka filtrede seçilenler korunur)
  void _toggleSelectAll() {
    final visible = _visible(context.read<QuestionProvider>());
    setState(() {
      if (visible.every(_isSelected)) {
        final ids = visible.map((q) => q.id).toSet();
        _selectedQuestions.removeWhere((q) => ids.contains(q.id));
      } else {
        _selectedQuestions = [..._selectedQuestions, ...visible.where((q) => !_isSelected(q))];
      }
    });
  }

  PreferredSizeWidget _buildAppBar() {
    final String title;
    if (widget.pickMode && _selectedQuestions.isEmpty) {
      title = 'Soru Seç';
    } else {
      title = _isSelectionMode ? '${_selectedQuestions.length} Soru Seçildi' : 'Kütüphane';
    }
    return AppBar(
      title: _isSearching
          ? TextField(
              controller: _search,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Konu, not ya da etiket ara',
                isDense: true,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(tooltip: 'Aramayı kapat', icon: const Icon(Icons.close), onPressed: _closeSearch),
              ),
            )
          : Text(title),
      leading: _isSelectionMode
          ? IconButton(
              tooltip: widget.pickMode ? 'Vazgeç' : 'Seçimi kapat',
              icon: Icon(widget.pickMode ? Icons.arrow_back : Icons.close),
              onPressed: widget.pickMode ? () => Navigator.pop(context) : _closeSelection,
            )
          : null,
      actions: [
        if (!_isSearching)
          IconButton(
            tooltip: 'Ara',
            icon: const Icon(Icons.search),
            onPressed: () => setState(() => _isSearching = true),
          ),
        if (_isSelectionMode)
          TextButton(onPressed: _toggleSelectAll, child: const Text('Tümünü seç'))
        else if (!_isSearching)
          // Soru ekleme gezinme çubuğunun ortasında (MainLayout); burada ikinci bir düğme yok
          TextButton(
            onPressed: () {
              HapticFeedback.lightImpact();
              setState(() => _isSelectionMode = true);
            },
            child: const Text('Seç'),
          ),
        const SizedBox(width: 8),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _buildAppBar(),
      body: SafeArea(
        child: Consumer<QuestionProvider>(
          builder: (context, provider, child) {
            // Spinner yalnızca gösterilecek veri yokken; yenileme sırasında ızgara ve kaydırma konumu korunur
            if (provider.isLoading && provider.allQuestions.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (provider.allQuestions.isEmpty) {
              if (provider.loadFailed) {
                return EmptyState(
                  icon: Icons.sync_problem,
                  title: 'Soruların şu an yüklenemedi',
                  body: 'Soruların telefonunda duruyor. Yeniden okumayı deneyebilirsin.',
                  action: OutlinedButton.icon(
                    onPressed: provider.isLoading ? null : provider.retryLoad,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Tekrar dene'),
                  ),
                );
              }
              return EmptyState(
                icon: Icons.photo_library_outlined,
                title: 'Henüz soru yok',
                body: 'Yapamadığın soruların fotoğrafını çekerek kütüphaneni oluştur.',
                action: FilledButton.icon(
                  onPressed: _openAddQuestion,
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: const Text('İlk sorunu ekle'),
                ),
              );
            }
            final subjects = provider.filterSubjects;
            final questions = _visible(provider);
            final categories = ['Tümü', ...provider.uniqueCategories];
            final archivedTotal = libraryView(provider.allQuestions, archived: true).length;
            final activeTotal = provider.allQuestions.length - archivedTotal;

            final header = <Widget>[
                // Aktif (çalışılan) / Arşiv (öğrenilen) geçişi; tablette ekran boyu uzamasın
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: CenteredContent(
                    maxWidth: 560,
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
                ),
                _buildFilterRow(subjects, provider.selectedSubject, provider.setFilter),
                // Etiketler: dersten ayırt edilsin diye etiket simgesiyle
                if (categories.length > 1)
                  _buildFilterRow(categories, provider.selectedCategory, provider.setCategoryFilter, icon: Icons.label_outline),
                if (!_isSelectionMode && !_showArchived && questions.isNotEmpty) _buildReviewButton(questions),
                const SizedBox(height: 8),
            ];
            // Seçimdeki "Deneme oluştur" düğmesi son satırın üstüne binmesin
            final gridPadding = EdgeInsets.only(left: 16, right: 16, bottom: _isSelectionMode ? 96 : 24);
            // Sütun sayısı genişliğe göre: telefonda 2, tablette 3–6 (kart boyu her ekranda benzer kalır)
            const gridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              childAspectRatio: 0.75, // Dikdörtgen Pinterest görünümü
            );
            final emptyView = _buildEmptyView(activeTotal: activeTotal, archivedTotal: archivedTotal);

            // Yatay telefonda filtreler ızgarayla birlikte kayar: sabit kalsalar ızgaraya yer kalmıyordu
            if (isShortHeight(MediaQuery.sizeOf(context))) {
              return CustomScrollView(
                slivers: [
                  for (final widget in header) SliverToBoxAdapter(child: widget),
                  if (questions.isEmpty)
                    SliverToBoxAdapter(child: emptyView)
                  else
                    SliverPadding(
                      padding: gridPadding,
                      sliver: SliverGrid(
                        gridDelegate: gridDelegate,
                        delegate: SliverChildBuilderDelegate(
                          (context, index) => _buildQuestionCard(context, questions[index]),
                          childCount: questions.length,
                        ),
                      ),
                    ),
                ],
              );
            }
            return Column(
              children: [
                ...header,
                // GridView Alanı (görünüm boşsa nedenine göre mesaj)
                Expanded(
                  child: questions.isEmpty
                      ? emptyView
                      : GridView.builder(
                          padding: gridPadding,
                          gridDelegate: gridDelegate,
                          itemCount: questions.length,
                          itemBuilder: (context, index) => _buildQuestionCard(context, questions[index]),
                        ),
                ),
              ],
            );
          },
        ),
      ),
      floatingActionButton: _isSelectionMode && _selectedQuestions.isNotEmpty
          ? FloatingActionButton.extended(
              heroTag: null, // Bugün sekmesinin düğmesiyle aynı ağaçta
              onPressed: () {
                HapticFeedback.lightImpact();
                if (widget.pickMode) {
                  Navigator.pop(context, List<Question>.of(_selectedQuestions));
                  return;
                }
                // Sıra, sayfa düzeni, cevaplar ve önizleme Deneme Oluştur ekranında (100 soru sınırı orada)
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => ExamBuilderPage(initialSelection: List.of(_selectedQuestions))),
                );
              },
              icon: Icon(widget.pickMode ? Icons.check : Icons.description_outlined),
              label: Text(widget.pickMode ? 'Seç (${_selectedQuestions.length})' : 'Deneme oluştur (${_selectedQuestions.length})'),
            )
          : null,
    );
  }

  /// Ekranda görünen (seçili ders/etiket, Aktif) soruları sırası gelmeden tekrar et; ör. sınavdan
  /// önce bir dersin hepsini gözden geçirmek için. İşaretlemeler normal tekrar gibi kaydedilir.
  /// Arşivdekiler zaten biliniyor; tekrara almak için önce arşivden çıkarılır (düğme Arşiv'de yok).
  /// Izgaranın üstünde kendi satırında: yüzen düğme dururken son görünen kartın tarihini örtüyordu.
  Widget _buildReviewButton(List<Question> visible) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: OutlinedButton.icon(
          onPressed: () {
            HapticFeedback.lightImpact();
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => ReviewPage(questions: visible)),
            );
          },
          icon: const Icon(Icons.replay),
          label: Text('Tekrar et (${visible.length})'),
        ),
      ),
    );
  }

  /// Yana kayan tek satır filtre (dersler ya da etiketler)
  Widget _buildFilterRow(List<String> values, String selected, ValueChanged<String> onSelected, {IconData? icon}) {
    final colorScheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          for (final value in values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                avatar: icon == null || value == 'Tümü'
                    ? null
                    : Icon(icon, size: 16, color: value == selected ? colorScheme.onPrimary : colorScheme.onSurfaceVariant),
                label: Text(value),
                selected: value == selected,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (isSelected) {
                  if (isSelected) onSelected(value);
                },
              ),
            ),
        ],
      ),
    );
  }

  /// Ders, konu, not, etiket: yanlış derse eklenen soru silinip yeniden eklenmek zorunda kalmasın
  Future<void> _editDetails(Question question) async {
    final messenger = ScaffoldMessenger.of(context);
    final updated = await showQuestionDetailsSheet(context, question);
    if (updated == null) return;
    messenger.showSnackBar(const SnackBar(content: Text('Soru güncellendi.')));
  }

  void _toggleSelection(Question question) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_isSelected(question)) {
        _selectedQuestions.removeWhere((q) => q.id == question.id);
        // Soru seçme ekranında (pickMode) seçim modu açık kalır
        if (_selectedQuestions.isEmpty && !widget.pickMode) {
          _isSelectionMode = false;
        }
      } else {
        _selectedQuestions.add(question);
      }
    });
  }

  Widget _buildQuestionCard(BuildContext context, Question question) {
    final bool isSelected = _isSelected(question);
    final colorScheme = Theme.of(context).colorScheme;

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
        duration: motion(context, const Duration(milliseconds: 150)),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16),
          border: isSelected
              ? Border.all(color: colorScheme.primary, width: 3)
              : Border.all(color: colorScheme.outlineVariant),
        ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(isSelected ? 13 : 15),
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
                          alignment: Alignment.topLeft, // Sorunun başı görünsün, ortası değil
                          cacheWidth: 400, // RAM Optimizasyonu
                          errorBuilder: (context, error, stackTrace) => ColoredBox(
                            color: colorScheme.surfaceContainerHighest,
                            child: Icon(Icons.image_not_supported_outlined, color: colorScheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                      // Etiket fotoğrafın altında: üstte sorunun ilk satırını örtüyordu
                      if (question.category?.trim().isNotEmpty == true)
                        Positioned(
                          left: 8,
                          right: 8,
                          bottom: 8,
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Theme.of(context).cardColor.withValues(alpha: 0.92),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: colorScheme.outlineVariant),
                              ),
                              child: Text(
                                question.category!.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: colorScheme.onSurface, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                        ),
                      // Seçim katmanı: anında belirmek yerine kısa bir solma + büyüme ile gelir
                      IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: isSelected ? 1.0 : 0.0,
                          duration: motion(context, const Duration(milliseconds: 150)),
                          child: Container(
                            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
                            child: Align(
                              alignment: Alignment.topRight,
                              child: Padding(
                                padding: const EdgeInsets.all(8.0),
                                child: AnimatedScale(
                                  scale: isSelected ? 1.0 : 0.6,
                                  duration: motion(context, const Duration(milliseconds: 150)),
                                  curve: Curves.easeOutBack,
                                  child: Icon(Icons.check_circle, color: colorScheme.onPrimary, size: 28),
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
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: colorScheme.primary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        question.topic,
                        maxLines: 1, // Kırpmayı önlemek için tek satır
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: colorScheme.onSurface),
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
                    } else if (value == 'details') {
                      _editDetails(question);
                    } else if (value == 'share') {
                      QuestionShareService.share(context, question);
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
                    const PopupMenuItem(
                      value: 'details',
                      child: ListTile(
                        leading: Icon(Icons.edit_note),
                        title: Text('Bilgileri düzenle'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'share',
                      child: ListTile(
                        leading: Icon(Icons.share_outlined),
                        title: Text('Paylaş'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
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
      color = Theme.of(context).colorScheme.primary;
    } else {
      text = "$diff gün sonra";
      color = Theme.of(context).colorScheme.onSurfaceVariant;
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
    Widget? action;
    if (_showArchived && archivedTotal == 0) {
      icon = Icons.inventory_2_outlined;
      title = 'Arşivin boş';
      body = 'Artık bildiğin soruları kartın ⋮ menüsünden ya da tekrar ekranındaki '
          '"Bu soruyu artık biliyorum" düğmesiyle buraya kaldırabilirsin.';
    } else if (!_showArchived && activeTotal == 0) {
      icon = Icons.check_circle_outline;
      title = 'Tüm sorularını öğrendin';
      body = 'Arşivde $archivedTotal soru var. Yeni sorular ekleyerek devam edebilirsin.';
    } else {
      icon = Icons.search_off;
      title = _search.text.trim().isEmpty ? 'Bu filtrede soru yok' : 'Aramana uyan soru yok';
      body = 'Farklı bir ders, etiket ya da kelime deneyebilirsin.';
      action = TextButton(
        onPressed: () {
          context.read<QuestionProvider>()
            ..setFilter('Tümü')
            ..setCategoryFilter('Tümü');
          _closeSearch();
        },
        child: const Text('Filtreleri temizle'),
      );
    }
    return EmptyState(icon: icon, title: title, body: body, action: action);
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
        content: const Text('Soru silindi.'),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Geri al',
          onPressed: () {
            provider.undoDelete();
          },
        ),
      ),
    );

    // Kimi platformlarda (Örn: Windows Desktop) erişilebilirlik gereği
    // action barındıran SnackBar'lar otomatik kapanmaz. Bunu 4 saniye sonra acımasızca zorluyoruz:
    final closeTimer = Timer(const Duration(seconds: 4), () {
      snackBarController.close();
    });

    snackBarController.closed.then((reason) {
      // Erken kapandıysa (Geri al, yeni bir silme) zamanlayıcı sonraki bildirimi kapatmasın
      closeTimer.cancel();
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
