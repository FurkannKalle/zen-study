import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'image_edit_page.dart';
import '../../providers/question_provider.dart';
import '../../core/constants.dart';
import '../../core/responsive.dart';
import '../../services/compress_service.dart';
import '../../services/image_input_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/answer_editor.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class AddQuestionPage extends StatefulWidget {
  /// Yalnızca testler için: kamera/galeri olmadan seçilmiş (kırpılmış + tam hal) fotoğrafla başlar
  @visibleForTesting
  final ({File cropped, File original})? debugInitialPhoto;

  const AddQuestionPage({super.key, this.debugInitialPhoto});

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
  }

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
      (_category?.trim().isNotEmpty ?? false) ||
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

  // Türkçe "i/ı" harflerinde boş eşleşmeyi önleyen kalkan
  String normalizeTurkish(String text) {
    return text
        .replaceAll('İ', 'i')
        .replaceAll('I', 'ı')
        .toLowerCase();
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

  Future<void> _saveQuestion() async {
    if (_isSaving) return;
    if (_selectedImage == null || _selectedSubject == null || _topic.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fotoğraf, ders ve konu alanlarını doldur.')),
      );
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Soru kaydedildi.',
              style: TextStyle(color: Theme.of(context).colorScheme.onPrimary, fontWeight: FontWeight.bold),
            ),
            backgroundColor: Theme.of(context).colorScheme.primary,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
        );
        Navigator.pop(context);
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

  Widget _buildPage(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Yeni Soru')),
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
        // Android 15+ uygulamayı ekranın altına kadar çizer: "Kaydet" gezinme çubuğunun altında kalmasın.
        // Tablette form ortada, okunaklı genişlikte durur.
        padding: centeredInsets(
          context,
          constraints.maxWidth,
          min: 24,
          maxWidth: _formMaxWidth,
          top: 24,
          bottom: 24 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              onTap: _chooseQuestionImage,
              child: Container(
                height: 280,
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04), // soft shadow
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    )
                  ],
                ),
                child: _selectedImage != null
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(28),
                            child: Image.file(
                              _selectedImage!, 
                              fit: BoxFit.cover,
                              cacheWidth: 400,
                            ),
                          ),
                          Positioned(
                            bottom: 16,
                            right: 16,
                            // Ekran okuyucu ve uzun basış için ad (önceden adsız düğmeydi)
                            child: Tooltip(
                              message: 'Fotoğrafa çiz',
                              child: InkWell(
                                onTap: _openPainter,
                                borderRadius: BorderRadius.circular(30),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1A3626).withValues(alpha: 0.85), // Yarı saydam Orman Yeşili
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.2),
                                        blurRadius: 8,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  // Zemin sabit koyu yeşil, ikon da sabit açık renk (temanın onPrimary'si
                                  // koyu temada koyu kalıp görünmüyordu); simge tekrardaki kalemle aynı
                                  child: const Icon(Icons.draw_outlined, color: Color(0xFFF4F1EA), size: 24),
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_a_photo, size: 64, color: Theme.of(context).colorScheme.secondary),
                          const SizedBox(height: 16),
                          Text(
                            'Soru fotoğrafı eklemek için dokun',
                            textAlign: TextAlign.center, // Büyük yazı boyutunda iki satıra geçince de ortada kalsın
                            style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7)),
                          ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 32),
            Builder(
              builder: (context) {
                final currentSubjects = context.read<QuestionProvider>().currentSubjects;
                // Daha önceki bir seçim yeni listede kalmamışsa Dropdown hata fırlatır, kontrol edelim.
                if (_selectedSubject != null && !currentSubjects.contains(_selectedSubject)) {
                  _selectedSubject = null;
                }
                
                return DropdownButtonFormField<String>(
                  dropdownColor: Theme.of(context).cardColor,
                  decoration: const InputDecoration(labelText: 'Ders'),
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
                  return normalizeTurkish(option).contains(normalizeTurkish(textEditingValue.text));
                });
              },
              onSelected: (String selection) {
                _topic = selection;
              },
              fieldViewBuilder: (BuildContext context, TextEditingController textEditingController, FocusNode focusNode, VoidCallback onFieldSubmitted) {
                return TextFormField(
                  controller: textEditingController,
                  focusNode: focusNode,
                  maxLength: 50, // Kullanıcının UI'ı patlatmasını engellemek için sınır
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                  decoration: const InputDecoration(
                    labelText: 'Konu',
                    hintText: 'Örn: Asal Sayılar',
                  ),
                  onChanged: (value) => _topic = value, // Kendisi manuel de girebilir
                );
              },
              optionsViewBuilder: (context, onSelected, options) {
                return Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                    elevation: 4.0,
                    borderRadius: BorderRadius.circular(12),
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
                prefixIcon: Icon(Icons.edit_note, color: Theme.of(context).colorScheme.secondary),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppConstants.borderRadiusMd),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppConstants.borderRadiusMd),
                  borderSide: BorderSide(color: Theme.of(context).colorScheme.secondary.withValues(alpha: 0.5)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppConstants.borderRadiusMd),
                  borderSide: BorderSide(color: Theme.of(context).colorScheme.primary, width: 2),
                ),
                filled: true,
                fillColor: Theme.of(context).scaffoldBackgroundColor,
              ),
              onChanged: (value) => _note = value,
            ),
            const SizedBox(height: 16),
            Autocomplete<String>(
              optionsBuilder: (TextEditingValue textEditingValue) {
                if (textEditingValue.text.isEmpty) {
                  return const Iterable<String>.empty();
                }
                final uniqueCategories = context.read<QuestionProvider>().uniqueCategories;
                return uniqueCategories.where((String option) {
                  return normalizeTurkish(option).contains(normalizeTurkish(textEditingValue.text));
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
                    prefixIcon: Icon(Icons.label_outline, color: Theme.of(context).colorScheme.secondary),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppConstants.borderRadiusMd)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppConstants.borderRadiusMd),
                      borderSide: BorderSide(color: Theme.of(context).colorScheme.secondary.withValues(alpha: 0.5)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppConstants.borderRadiusMd),
                      borderSide: BorderSide(color: Theme.of(context).colorScheme.primary, width: 2),
                    ),
                    filled: true,
                    fillColor: Theme.of(context).scaffoldBackgroundColor,
                  ),
                  onChanged: (value) => _category = value, 
                );
              },
              optionsViewBuilder: (context, onSelected, options) {
                return Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                    elevation: 4.0,
                    borderRadius: BorderRadius.circular(12),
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
            Text(
              'Cevap ve Çözüm',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurface),
            ),
            const SizedBox(height: 4),
            Text(
              'İsteğe bağlı. Tekrar ederken kendini kontrol etmen için.',
              style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7)),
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
            const SizedBox(height: 48),
            ElevatedButton(
              onPressed: _isSaving ? null : _saveQuestion,
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 20),
              ),
              child: _isSaving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : const Text('Kaydet'),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
