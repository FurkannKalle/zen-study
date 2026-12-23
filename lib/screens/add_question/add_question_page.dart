import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'image_edit_page.dart';
import '../../models/question_model.dart';
import '../../providers/question_provider.dart';
import '../../core/constants.dart';
import '../../core/motion.dart';
import '../../core/responsive.dart';
import '../../core/turkish_text.dart';
import '../../services/compress_service.dart';
import '../../services/image_input_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/answer_editor.dart';
import '../../widgets/app_card.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class AddQuestionPage extends StatefulWidget {
  /// "Kaydet ve yeni ekle": aynı denemeden art arda eklerken ders ve etiket yeniden seçilmesin
  final String? initialSubject;
  final String? initialCategory;

  /// Yalnızca testler için: kamera/galeri olmadan seçilmiş (kırpılmış + tam hal) fotoğrafla başlar
  @visibleForTesting
  final ({File cropped, File original})? debugInitialPhoto;

  const AddQuestionPage({super.key, this.initialSubject, this.initialCategory, this.debugInitialPhoto});

  @override
  State<AddQuestionPage> createState() => _AddQuestionPageState();
}

class _AddQuestionPageState extends State<AddQuestionPage> {
  // Tablette formun en büyük genişliği (fotoğraf alanı ve alanlar boydan boya uzamasın)
  static const double _formMaxWidth = 640;

  File? _selectedImage;
  // Soru fotoğrafının kırpılmamış tam hali: "Soru fotoğrafında çözüm de var" bunu çözüm yapar
  File? _originalPhoto;

  /// Çözüm fotoğrafı, soru fotoğrafının tam hali mi
  bool get _solutionFromPhoto =>
      _originalPhoto != null && _solutionImage != null && _solutionImage!.path == _originalPhoto!.path;

  @override
  void initState() {
    super.initState();
    final photo = widget.debugInitialPhoto;
    if (photo != null) {
      _selectedImage = photo.cropped;
      _originalPhoto = photo.original;
    }
    _selectedSubject = widget.initialSubject ?? _lastUsedSubject(context.read<QuestionProvider>().allQuestions);
    _category = widget.initialCategory;
  }

  /// Öğrenci çoğunlukla aynı dersten ekler: son eklenen sorunun dersi seçili gelir
  static String? _lastUsedSubject(List<Question> questions) {
    if (questions.isEmpty) return null;
    return questions.reduce((a, b) => b.createdAt.isAfter(a.createdAt) ? b : a).subject;
  }

  // Eksik alanla kaydetmeye basıldı: eksikler kendi yerinde gösterilir
  bool _showErrors = false;
  final GlobalKey _photoKey = GlobalKey();

  String? _selectedSubject;
  String _topic = '';
  String? _category;
  String? _note;

  // İsteğe bağlı cevap bilgisi
  String? _correctAnswer;
  File? _solutionImage; // kırpıldı, kayıtta kalıcı klasöre taşınır

  // Kayıt sürerken ikinci dokunuş aynı soruyu iki kez kaydetmesin
  bool _isSaving = false;

  bool get _hasUnsavedInput =>
      _selectedImage != null ||
      _topic.trim().isNotEmpty ||
      (_note?.trim().isNotEmpty ?? false) ||
      (_category?.trim() ?? '') != (widget.initialCategory ?? '') ||
      _correctAnswer != null ||
      _solutionImage != null;

  /// Geri tuşu: girilen bir şey varsa yanlışlıkla kaybolmasın diye sorulur
  Future<void> _onBackPressed() async {
    if (_isSaving) return;
    if (_hasUnsavedInput) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Kaydetmeden çıkılsın mı?'),
          content: const Text('Seçtiğin fotoğraf ve yazdıkların silinecek.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Vazgeç'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
              child: const Text('Çık'),
            ),
          ],
        ),
      );
      if (discard != true) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _chooseQuestionImage() async {
    final source = await ImageInputService.chooseSource(context);
    if (source != null) _pickImage(source);
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final photo = await ImageInputService.pickAndCropKeepingOriginal(source, cropTitle: 'Soruyu kırp');
      if (photo == null) return;

      if (mounted) {
        setState(() {
          // Çözüm eski fotoğrafın tam haliyse yeni fotoğrafınkine geçer (anahtar açık kalır)
          if (_solutionFromPhoto) _solutionImage = photo.original;
          _selectedImage = photo.cropped;
          _originalPhoto = photo.original;
        });
      }
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: const Text('Görsel alınamadı. Lütfen tekrar dene.')),
        );
      }
    }
  }

  Future<void> _pickSolution() async {
    final source = await ImageInputService.chooseSource(context);
    if (source == null) return;
    try {
      final File? croppedFile = await ImageInputService.pickAndCrop(source, cropTitle: 'Çözümü kırp');
      if (croppedFile != null && mounted) setState(() => _solutionImage = croppedFile);
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Görsel alınamadı. Lütfen tekrar dene.')),
        );
      }
    }
  }

  Future<void> _openPainter() async {
    if (_selectedImage == null) return;

    try {
      final String? editedImagePath = await Navigator.push<String?>(
        context,
        MaterialPageRoute(
          builder: (context) => ImageEditPage(imageFile: _selectedImage!),
        ),
      );

      if (editedImagePath != null && mounted) {
        setState(() {
          _selectedImage = File(editedImagePath);
        });
      }
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Çizim ekranı açılamadı. Lütfen tekrar dene.')),
        );
      }
    }
  }

  /// [addAnother]: kaydedince aynı ders ve etiketle boş bir ekleme ekranı açılır
  Future<void> _saveQuestion({bool addAnother = false}) async {
    if (_isSaving) return;
    if (_selectedImage == null || _selectedSubject == null || _topic.trim().isEmpty) {
      setState(() => _showErrors = true);
      // Üç zorunlu alan da sayfanın başında; kullanıcı aşağıdaysa hatayı görsün
      Scrollable.ensureVisible(_photoKey.currentContext!, duration: motion(context, const Duration(milliseconds: 250)));
      return;
    }

    // Provider, async boşluklardan önce alınır (BuildContext await sonrası kullanılmaz)
    final questionProvider = context.read<QuestionProvider>();
    setState(() => _isSaving = true);

    try {
      // Sıkıştır ve kalıcı klasöre kaydet (G/Ç arka planda); çözüm fotoğrafı da aynı yoldan
      final String finalImagePath = await CompressService.persistImage(_selectedImage!);
      final String? solutionPath = _solutionImage == null
          ? null
          : await CompressService.persistImage(_solutionImage!, prefix: 'solution');

      await questionProvider.addQuestion(
        imagePath: finalImagePath,
        subject: _selectedSubject!,
        topic: _topic.trim(), // Sadece boşluklardan oluşan konu isimlerini temizledik
        note: _note?.trim().isNotEmpty == true ? _note?.trim() : null,

        category: _category?.trim().isNotEmpty == true ? _category?.trim() : null,
        correctAnswer: _correctAnswer,
        solutionImagePath: solutionPath,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Soru kaydedildi.')));
        final navigator = Navigator.of(context);
        if (addAnother) {
          navigator.pushReplacement(MaterialPageRoute(
            builder: (_) => AddQuestionPage(initialSubject: _selectedSubject, initialCategory: _category?.trim()),
          ));
        } else {
          navigator.pop();
        }
      }
      // Hatırlatıcı izni ilk kayıttan sonra bir kez istenir (açılışta değil)
      NotificationService.instance.requestPermissionsOnce();
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Soru kaydedilemedi. Lütfen tekrar dene.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _onBackPressed();
      },
      child: _buildPage(context),
    );
  }

  /// Fotoğraf kutusunun genişliği (form ortada en fazla [_formMaxWidth], yanlarda 24 boşluk)
  double _previewWidth(BuildContext context) =>
      (MediaQuery.sizeOf(context).width - 48).clamp(0.0, _formMaxWidth);

  /// Telefonda 280. Tablette kutu genişlikle uzar: geniş ve alçak kalınca dikey bir sorunun yalnızca
  /// ortadaki şeridi görünüyordu. Yatay telefonda ekran kısa, 280 kalır.
  double _previewHeight(BuildContext context) {
    if (isShortHeight(MediaQuery.sizeOf(context))) return 280;
    return (_previewWidth(context) * 0.7).clamp(280.0, 440.0);
  }

  Widget _buildPage(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Yeni Soru')),
      bottomNavigationBar: _buildSaveBar(context),
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
        // Tablette form ortada, okunaklı genişlikte durur.
        padding: centeredInsets(
          context,
          constraints.maxWidth,
          min: 24,
          maxWidth: _formMaxWidth,
          top: 24,
          bottom: 24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppCard(
              key: _photoKey,
              padding: EdgeInsets.zero,
              onTap: _chooseQuestionImage,
              child: SizedBox(
                height: _previewHeight(context),
                child: _selectedImage != null
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          // Kırpılan soru tamamıyla görünür: eksik kalan şık kaydetmeden fark edilsin
                          Image.file(
                            _selectedImage!,
                            fit: BoxFit.contain,
                            // Kutunun gerçek piksel genişliğinde çöz (sabit 400 tablette bulanıktı)
                            cacheWidth: (_previewWidth(context) * MediaQuery.devicePixelRatioOf(context)).round(),
                          ),
                          Positioned(
                            bottom: 12,
                            right: 12,
                            // Tekrar kartındaki kalem düğmesiyle aynı görünüm
                            child: Material(
                              color: Colors.black.withValues(alpha: 0.55),
                              shape: const CircleBorder(),
                              child: IconButton(
                                tooltip: 'Fotoğrafa çiz',
                                icon: const Icon(Icons.draw_outlined, color: Colors.white),
                                onPressed: _openPainter,
                              ),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_a_photo_outlined, size: 56, color: Theme.of(context).colorScheme.primary),
                          const SizedBox(height: 16),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              'Soru fotoğrafı eklemek için dokun',
                              textAlign: TextAlign.center, // Büyük yazı boyutunda iki satıra geçince de ortada kalsın
                              style: TextStyle(fontSize: 15, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            if (_showErrors && _selectedImage == null)
              Padding(
                padding: const EdgeInsets.only(left: 16, top: 8),
                child: Text(
                  'Soru fotoğrafı ekle.',
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 24),
            Builder(
              builder: (context) {
                final currentSubjects = context.read<QuestionProvider>().currentSubjects;
                // Daha önceki bir seçim yeni listede kalmamışsa Dropdown hata fırlatır, kontrol edelim.
                if (_selectedSubject != null && !currentSubjects.contains(_selectedSubject)) {
                  _selectedSubject = null;
                }
                
                return DropdownButtonFormField<String>(
                  dropdownColor: Theme.of(context).cardColor,
                  // Açılan liste de alanlar gibi yuvarlak (varsayılanı 2 px, neredeyse köşeli)
                  borderRadius: BorderRadius.circular(AppConstants.borderRadiusMd),
                  decoration: InputDecoration(
                    labelText: 'Ders',
                    errorText: _showErrors && _selectedSubject == null ? 'Ders seç.' : null,
                  ),
                  initialValue: _selectedSubject,
                  items: currentSubjects.map((subject) {
                    return DropdownMenuItem(value: subject, child: Text(subject, style: TextStyle(color: Theme.of(context).colorScheme.onSurface)));
                  }).toList(),
                  onChanged: (value) => setState(() => _selectedSubject = value),
                );
              },
            ),
            const SizedBox(height: 16),
            Autocomplete<String>(
              optionsBuilder: (TextEditingValue textEditingValue) {
                if (textEditingValue.text.isEmpty || _selectedSubject == null) {
                  return const Iterable<String>.empty();
                }
                final uniqueTopics = context.read<QuestionProvider>().getUniqueTopicsForSubject(_selectedSubject!);
                return uniqueTopics.where((String option) {
                  return searchKey(option).contains(searchKey(textEditingValue.text));
                });
              },
              onSelected: (String selection) => setState(() => _topic = selection),
              fieldViewBuilder: (BuildContext context, TextEditingController textEditingController, FocusNode focusNode, VoidCallback onFieldSubmitted) {
                return TextFormField(
                  controller: textEditingController,
                  focusNode: focusNode,
                  maxLength: 50, // Kullanıcının UI'ı patlatmasını engellemek için sınır
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                  decoration: InputDecoration(
                    labelText: 'Konu',
                    hintText: 'Örn: Asal Sayılar',
                    errorText: _showErrors && _topic.trim().isEmpty ? 'Konu yaz.' : null,
                  ),
                  // Kendisi manuel de girebilir; hata yazısı yazdıkça kalksın
                  onChanged: (value) => _showErrors ? setState(() => _topic = value) : _topic = value,
                );
              },
              optionsViewBuilder: (context, onSelected, options) {
                return Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                    elevation: 4.0,
                    borderRadius: BorderRadius.circular(AppConstants.borderRadiusMd),
                    clipBehavior: Clip.antiAlias, // kayan liste köşelerden taşmasın
                    color: Theme.of(context).cardColor,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: 200, 
                        maxWidth: MediaQuery.of(context).size.width - 48, // Ekran genişliği paddinglerden kurtulmuş şekilde
                      ),
                      child: ListView.builder(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        itemCount: options.length,
                        itemBuilder: (BuildContext context, int index) {
                          final String option = options.elementAt(index);
                          return InkWell(
                            onTap: () {
                              onSelected(option);
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Text(
                                option,
                                style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.bold),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              maxLines: 3,
              minLines: 1,
              maxLength: 300,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              decoration: InputDecoration(
                labelText: 'Not (isteğe bağlı)',
                hintText: 'Örn: Formülü karıştırdım, işlem hatası yaptım',
                prefixIcon: const Icon(Icons.edit_note),
              ),
              onChanged: (value) => _note = value,
            ),
            const SizedBox(height: 16),
            Autocomplete<String>(
              initialValue: TextEditingValue(text: _category ?? ''),
              optionsBuilder: (TextEditingValue textEditingValue) {
                if (textEditingValue.text.isEmpty) {
                  return const Iterable<String>.empty();
                }
                final uniqueCategories = context.read<QuestionProvider>().uniqueCategories;
                return uniqueCategories.where((String option) {
                  return searchKey(option).contains(searchKey(textEditingValue.text));
                });
              },
              onSelected: (String selection) {
                _category = selection;
              },
              fieldViewBuilder: (BuildContext context, TextEditingController textEditingController, FocusNode focusNode, VoidCallback onFieldSubmitted) {
                return TextFormField(
                  controller: textEditingController,
                  focusNode: focusNode,
                  maxLength: 30,
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                  decoration: InputDecoration(
                    labelText: 'Etiket (isteğe bağlı)',
                    hintText: 'Örn: Deneme 1, Çıkmış Sorular',
                    prefixIcon: const Icon(Icons.label_outline),
                  ),
                  onChanged: (value) => _category = value, 
                );
              },
              optionsViewBuilder: (context, onSelected, options) {
                return Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                    elevation: 4.0,
                    borderRadius: BorderRadius.circular(AppConstants.borderRadiusMd),
                    clipBehavior: Clip.antiAlias, // kayan liste köşelerden taşmasın
                    color: Theme.of(context).cardColor,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: 200, maxWidth: MediaQuery.of(context).size.width - 48),
                      child: ListView.builder(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        itemCount: options.length,
                        itemBuilder: (BuildContext context, int index) {
                          final String option = options.elementAt(index);
                          return InkWell(
                            onTap: () => onSelected(option),
                            child: Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Text(option, style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontWeight: FontWeight.bold)),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
            // İsteğe bağlı: tekrar ederken kendini kontrol etmek için doğru şık ve çözüm
            const SizedBox(height: 24),
            Text('Cevap ve Çözüm', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'İsteğe bağlı. Tekrar ederken kendini kontrol etmen için.',
              style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            AnswerChoicePicker(
              value: _correctAnswer,
              onChanged: (value) => setState(() => _correctAnswer = value),
            ),
            // Kitapta sorunun üstünde çözülmüş sayfa: soru kısmı kırpıldı, tam hali çözüm olsun
            // (ikinci kez fotoğraf çekmeye gerek kalmasın)
            if (_originalPhoto != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Soru fotoğrafında çözüm de var', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text(
                  'Kırpmadan önceki tam hali çözüm olarak saklanır; tekrar ederken gizli kalır.',
                  style: TextStyle(fontSize: 13),
                ),
                value: _solutionFromPhoto,
                onChanged: (value) => setState(() => _solutionImage = value ? _originalPhoto : null),
              ),
            const SizedBox(height: 12),
            SolutionPhotoField(
              imagePath: _solutionImage?.path,
              onAdd: _pickSolution,
              onRemove: () => setState(() => _solutionImage = null),
            ),
          ],
        ),
      ),
      ),
    );
  }

  /// Kaydet düğmeleri: uzun formda aşağı kaydırmadan hep görünür
  Widget _buildSaveBar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 14);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: CenteredContent(
          maxWidth: _formMaxWidth,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: OutlinedButton(
                    onPressed: _isSaving ? null : () => _saveQuestion(addAnother: true),
                    style: OutlinedButton.styleFrom(padding: padding),
                    child: const Text('Kaydet ve yeni ekle', textAlign: TextAlign.center),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _isSaving ? null : _saveQuestion,
                    style: FilledButton.styleFrom(padding: padding),
                    child: _isSaving
                        ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                        : const Text('Kaydet'),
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
