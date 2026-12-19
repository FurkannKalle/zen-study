import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants.dart';
import '../../models/question_model.dart';
import '../../data/local/database_helper.dart';
import '../../services/notification_service.dart';
import '../../services/garbage_collector_service.dart';
import '../../services/widget_sync_service.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Soru şu an tekrar listesinde olmalı mı? (DatabaseHelper.getDueQuestions ile aynı kural:
/// arşivde değil ve tekrar zamanı gelmiş)
bool isDueForReview(Question question, DateTime now) {
  if (question.isLearned != 0) return false;
  final due = DateTime.tryParse(question.nextReviewDate);
  return due != null && !due.isAfter(now);
}

/// Kolay işaretlendikçe uzayan aralıklar (gün)
const List<int> easyIntervalSteps = [7, 14, 30, 60];

/// Tekrardan sonraki aralık (gün). Zor her zaman 1, Orta her zaman 3 gün; art arda "Kolay"
/// dedikçe aralık 7 → 14 → 30 → 60 diye uzar, böylece bilinen sorular giderek seyrekleşir.
/// Aralık son zorluğu da anlatır (1 = Zor, 3 = Orta, 7+ = Kolay): ana sayfadaki etiket ve
/// [shouldSuggestArchive] buna dayanır, bu yüzden Zor/Orta değerleri sabit kalmalı.
int nextReviewInterval(int currentInterval, int difficulty) {
  if (difficulty == 0) return 1;
  if (difficulty == 1) return 3;
  for (final step in easyIntervalSteps) {
    if (step > currentInterval) return step;
  }
  return easyIntervalSteps.last;
}

/// Son tekrarda "Zor" denmiş mi (aralık 1 gün yalnızca Zor'dan gelir; hiç tekrar edilmemiş soru Yeni'dir)
bool lastMarkedHard(Question question) => question.reviewCount > 0 && question.interval <= 1;

/// Art arda ikinci "Kolay"da arşiv nazikçe önerilir. Aralığı 7 gün ve üstü olan bir soru en son
/// "Kolay" işaretlenmiştir (7+ gün yalnızca Kolay'dan gelir, bkz. [nextReviewInterval]).
bool shouldSuggestArchive(Question beforeReview, int difficulty) {
  return difficulty == 2 &&
      beforeReview.isLearned == 0 &&
      beforeReview.reviewCount >= 1 &&
      beforeReview.interval >= 7;
}

/// Kütüphanenin Aktif / Arşiv görünümü
List<Question> libraryView(List<Question> questions, {required bool archived}) {
  return questions.where((q) => (q.isLearned != 0) == archived).toList();
}

class QuestionProvider with ChangeNotifier {
  List<Question> _dueQuestions = [];
  List<Question> _allQuestions = [];
  // Aynı anda birden fazla yükleme olabilir (açılışta due + all); biri bitince spinner erken kapanmasın
  int _activeLoads = 0;

  // Getter sonuçları önbellekte tutulur; her build'de listeler baştan filtrelenmez.
  // Listeleri/filtreleri değiştiren her yol notifyListeners() çağırdığı için önbellek orada sıfırlanır.
  List<Question>? _dueCache;
  List<Question>? _allCache;
  List<Question>? _filteredCache;
  List<String>? _filterSubjectsCache;
  List<String>? _uniqueCategoriesCache;

  @override
  void notifyListeners() {
    _dueCache = null;
    _allCache = null;
    _filteredCache = null;
    _filterSubjectsCache = null;
    _uniqueCategoriesCache = null;
    super.notifyListeners();
    // Widget'taki bekleyen tekrar ve geri sayım: her değişiklik buradan geçtiği için hiçbir yol
    // (tekrar, arşiv, silme, sınav/tarih değişikliği) atlanmaz. İlk tam yüklemeden önce, yükleme
    // sürerken ve okuma hatasında gönderilmez ki widget yanlışlıkla "tekrar yok" demesin.
    if (_hasLoadedAll && !isLoading && !_loadFailed) {
      WidgetSyncService.pushQuestionData(allQuestions, examDate);
    }
  }

  /// Soru listesi en az bir kez veritabanından tam okundu mu
  bool _hasLoadedAll = false;

  /// Başarılı tam okuma sayısı. Ana sayfa her yeni okumada seriyi güncel tekrar tarihleriyle hesaplar.
  int _loadCount = 0;
  int get loadCount => _loadCount;

  /// Seçili sınavın aktif soruları içinde en erken tekrar zamanı (soru yoksa null)
  DateTime? get earliestReview {
    DateTime? earliest;
    for (final q in allQuestions) {
      if (q.isLearned != 0) continue;
      final due = DateTime.tryParse(q.nextReviewDate);
      if (due != null && (earliest == null || due.isBefore(earliest))) earliest = due;
    }
    return earliest;
  }

  bool _matchesExam(Question q) => _selectedExam == null || q.exam == _selectedExam || q.exam == 'Genel';

  List<Question> get dueQuestions =>
      _dueCache ??= List.unmodifiable(_dueQuestions.where(_matchesExam));

  List<Question> get allQuestions =>
      _allCache ??= List.unmodifiable(_allQuestions.where(_matchesExam));

  bool get isLoading => _activeLoads > 0;

  // Onboarding / Sınav Seçimi
  String? _selectedExam;
  String? get selectedExam => _selectedExam;

  /// "Diğer" sınavının resmi tarihi yok; kullanıcı kendi tarihini seçer (yyyy-MM-dd)
  static const String customExamDatePref = 'customExamDate';
  DateTime? _customExamDate;
  DateTime? get customExamDate => _customExamDate;

  /// Seçili sınavın tarihi: "Diğer" için kullanıcının seçtiği, diğerleri için resmi takvim
  DateTime? get examDate =>
      _selectedExam == 'Diğer' ? _customExamDate : AppConstants.examDates[_selectedExam];

  Future<void> saveCustomExamDate(DateTime? date) async {
    _customExamDate = date == null ? null : DateTime(date.year, date.month, date.day);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_customExamDate == null) {
        await prefs.remove(customExamDatePref);
      } else {
        await prefs.setString(customExamDatePref, _customExamDate!.toIso8601String().substring(0, 10));
      }
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    } finally {
      notifyListeners();
    }
  }

  List<String> get currentSubjects {
    if (_selectedExam != null && AppConstants.examSubjects.containsKey(_selectedExam)) {
      return AppConstants.examSubjects[_selectedExam]!;
    }
    return AppConstants.examSubjects['Diğer']!;
  }

  Future<void> loadUserExam() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _selectedExam = prefs.getString('selectedExam');
      _customExamDate = DateTime.tryParse(prefs.getString(customExamDatePref) ?? '');
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      debugPrint("Sınav tercihi okuma hatası: $e");
    } finally {
      notifyListeners();
    }
  }

  Future<void> saveUserExam(String exam) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('selectedExam', exam);
      _selectedExam = exam;
      _selectedSubject = 'Tümü'; // Yeni sınava geçince filtre sıfırlansın
      await loadDueQuestions();
      await loadAllQuestions();
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      debugPrint("Sınav tercihi kaydetme hatası: $e");
    } finally {
      notifyListeners();
    }
  }

  // Filtreleme State'leri
  String _selectedSubject = 'Tümü';
  String get selectedSubject => _selectedSubject;
  String _selectedCategory = 'Tümü';
  String get selectedCategory => _selectedCategory;

  void setFilter(String subject) {
    _selectedSubject = subject;
    notifyListeners();
  }

  void setCategoryFilter(String category) {
    _selectedCategory = category;
    notifyListeners();
  }

  // Menü için Ders Listesi
  List<String> get filterSubjects {
    return _filterSubjectsCache ??= List.unmodifiable({'Tümü', ...allQuestions.map((q) => q.subject)});
  }

  // Seçili derse ve kategoriye göre filtrelenmiş veriler
  List<Question> get filteredQuestions {
    return _filteredCache ??= List.unmodifiable(allQuestions.where((q) =>
        (_selectedSubject == 'Tümü' || q.subject == _selectedSubject) &&
        (_selectedCategory == 'Tümü' || q.category == _selectedCategory)));
  }

  // Belirli bir ders için daha önce girilen benzersiz (unique) konular
  List<String> getUniqueTopicsForSubject(String subject) {
    final Set<String> topics = {};
    for (var q in allQuestions) {
      if (q.subject == subject) {
        topics.add(q.topic);
      }
    }
    return topics.toList()..sort();
  }

  // Seçili sınav için (veya genel) benzersiz kategorileri döndürür
  List<String> get uniqueCategories {
    if (_uniqueCategoriesCache != null) return _uniqueCategoriesCache!;
    final Set<String> categories = {};
    for (var q in allQuestions) {
      if (q.category != null && q.category!.trim().isNotEmpty) {
        categories.add(q.category!.trim());
      }
    }
    return _uniqueCategoriesCache = List.unmodifiable(categories.toList()..sort());
  }

  // DB satırlarındaki dosya ismini güncel belge dizinine bağlar
  List<Question> _withAbsolutePaths(List<Question> rawQuestions, String basePath) {
    return rawQuestions.map((q) {
      // Eski kayıtlarda mutlak yol kalmış olabilir; iOS konteyner yolu değişse de görsel bulunsun diye
      // her zaman dosya ismini güncel dizine bağlıyoruz
      final String fileName = q.imagePath.split('/').last.split('\\').last;
      final String? solutionName = q.solutionImagePath?.split('/').last.split('\\').last;
      return q.copyWith(
        imagePath: '$basePath/$fileName',
        solutionImagePath: solutionName == null ? null : '$basePath/$solutionName',
      );
    }).toList();
  }

  // Veritabanı okunamadıysa ana sayfa "Henüz soru eklemedin" yerine "Tekrar dene" gösterir
  bool _loadFailed = false;
  bool get loadFailed => _loadFailed;

  /// Ana sayfadaki "Tekrar dene": iki listeyi de yeniden okur
  Future<void> retryLoad() async {
    _loadFailed = false;
    notifyListeners();
    await loadDueQuestions();
    await loadAllQuestions();
  }

  Future<void> loadDueQuestions() async {
    _activeLoads++;
    notifyListeners();

    try {
      final rawQuestions = await DatabaseHelper.instance.getDueQuestions();
      final directory = await getApplicationDocumentsDirectory();
      _dueQuestions = _withAbsolutePaths(rawQuestions, directory.path);
    } catch (e, stack) {
      // Hata yutulmaz: raporlanır ve ekranda tekrar deneme sunulur (eski liste korunur)
      _loadFailed = true;
      Sentry.captureException(e, stackTrace: stack);
    } finally {
      // DB hatasında da spinner sonsuza kadar dönmesin
      _activeLoads--;
      notifyListeners();
    }
  }

  Future<void> loadAllQuestions() async {
    _activeLoads++;
    notifyListeners();

    try {
      final rawQuestions = await DatabaseHelper.instance.getAllQuestions();
      final directory = await getApplicationDocumentsDirectory();
      _allQuestions = _withAbsolutePaths(rawQuestions, directory.path);
      _hasLoadedAll = true;
      _loadCount++;
    } catch (e, stack) {
      _loadFailed = true;
      Sentry.captureException(e, stackTrace: stack);
      // Liste okunamadıysa çöp toplayıcı çalışmamalı: eksik listeyle gerçek görselleri silebilir
      return;
    } finally {
      // DB hatasında da spinner sonsuza kadar dönmesin
      _activeLoads--;
      notifyListeners();
    }

    // Veritabanı okunduğunda/değiştiğinde bildirim saatlerini yeni tabloya göre kur.
    final time = await NotificationService.instance.getNotificationTime();
    NotificationService.instance.scheduleDailyNotification(time.hour, time.minute);

    // Açılış süresini yavaşlatmamak için (Fire and Forget) arka planda sessiz çalışacak şekilde çöpleri temizle
    GarbageCollectorService.cleanOrphanedImages(_allQuestions);
  }

  Future<void> addQuestion({
    required String imagePath,
    required String subject,
    required String topic,
    String? note,
    String? category, // İsteğe bağlı
    String? correctAnswer, // İsteğe bağlı: 'A'–'E'
    String? solutionImagePath, // İsteğe bağlı: kaydedilmiş çözüm fotoğrafı
  }) async {
    final now = DateTime.now();
    // Path üzerinden sadece dosya ismini izole et (Göreli/Relative)
    final String safeImagePath = imagePath.split('/').last.split('\\').last;
    
    // İlk eklemede direkt review için hazır olsun diye bugünü veriyoruz.
    final newQuestion = Question(
      imagePath: safeImagePath,
      subject: subject,
      topic: topic,
      exam: _selectedExam ?? 'Diğer',
      note: note,
      category: category,
      nextReviewDate: now.toIso8601String(),
      createdAt: now,
      correctAnswer: correctAnswer,
      solutionImagePath: solutionImagePath, // DB'ye yazılırken dosya ismine indirgenir
    );

    await DatabaseHelper.instance.insertQuestion(newQuestion);
    await loadDueQuestions();
    await loadAllQuestions();
  }

  // Zorluk: { 0: Zordu, 1: Orta, 2: Kolaydı }
  Future<void> reviewQuestion(Question question, int difficultyOption) async {
    final int newInterval = nextReviewInterval(question.interval, difficultyOption);
    double newEaseFactor = question.easeFactor;
    int isLearned = question.isLearned;

    if (difficultyOption == 0) { // Zordu
      newEaseFactor = (newEaseFactor - 0.2).clamp(1.3, 5.0);
    }

    final DateTime nextDate = DateTime.now().add(Duration(days: newInterval));
    
    final updatedQuestion = question.copyWith(
      nextReviewDate: nextDate.toIso8601String(),
      interval: newInterval,
      easeFactor: newEaseFactor,
      reviewCount: question.reviewCount + 1,
      isLearned: isLearned,
    );

    await DatabaseHelper.instance.updateQuestion(updatedQuestion);
    
    // Gözden geçirilmiş soruyu bugünkü listeden çıkar
    _dueQuestions.removeWhere((q) => q.id == question.id);
    
    // Tüm sorular listesinde de eskisini bulup yeni haliyle değiştiriyoruz
    final index = _allQuestions.indexWhere((q) => q.id == question.id);
    if (index != -1) {
      _allQuestions[index] = updatedQuestion;
    }
    
    notifyListeners();
    final time = await NotificationService.instance.getNotificationTime();
    NotificationService.instance.scheduleDailyNotification(time.hour, time.minute);
  }

  /// Yalnızca testler için: veritabanına gitmeden listeleri doldurur.
  /// [loaded] veritabanından okunmuş gibi davranır (widget eşitlemesi de çalışır).
  @visibleForTesting
  void setQuestionsForTest({required List<Question> all, List<Question> due = const [], bool loaded = false}) {
    _allQuestions = List.of(all);
    _dueQuestions = List.of(due);
    if (loaded) {
      _hasLoadedAll = true;
      _loadCount++;
    }
    notifyListeners();
  }

  // --- ARŞİV ("Artık biliyorum") ---

  /// Bellekteki en güncel hali (ör. tekrar sonrası değişen tarih/aralık); yoksa null
  Question? questionById(int? id) {
    for (final q in _allQuestions) {
      if (q.id == id) return q;
    }
    return null;
  }

  /// Sorunun yeni durumunu kaydeder; tekrar listesine üyeliğini DB sorgusuyla aynı kuralla yeniden belirler
  Future<void> _saveQuestionState(Question updated) async {
    await DatabaseHelper.instance.updateQuestion(updated);

    final index = _allQuestions.indexWhere((q) => q.id == updated.id);
    if (index != -1) _allQuestions[index] = updated;

    _dueQuestions.removeWhere((q) => q.id == updated.id);
    if (isDueForReview(updated, DateTime.now())) {
      _dueQuestions
        ..add(updated)
        ..sort((a, b) => a.nextReviewDate.compareTo(b.nextReviewDate));
    }
    notifyListeners();
  }

  /// "Artık biliyorum": soru tekrar listesinden çıkar, kütüphanede Arşiv'e geçer.
  /// Geri alma için sorunun arşivlemeden önceki halini döndürür.
  Future<Question> archiveQuestion(Question question) async {
    final before = questionById(question.id) ?? question;
    await _saveQuestionState(before.copyWith(isLearned: 1));
    return before;
  }

  /// Arşivden çıkarır; soru bugünden itibaren yeniden tekrar listesine girer
  Future<void> unarchiveQuestion(Question question) {
    final current = questionById(question.id) ?? question;
    return _saveQuestionState(current.copyWith(isLearned: 0, nextReviewDate: DateTime.now().toIso8601String()));
  }

  /// Arşivlemeyi geri alır: sorunun [archiveQuestion]'dan dönen önceki halini aynen geri yazar
  Future<void> restoreQuestionState(Question before) => _saveQuestionState(before);

  // --- CEVAP VE ÇÖZÜM ---

  /// Doğru şıkkı ve çözüm fotoğrafını kaydeder (ikisi de isteğe bağlı, null temizler).
  /// Bellekteki en güncel hal üzerine yazılır: tekrar destesindeki eski kopya aralığı geri almasın.
  /// Değişen ya da kaldırılan eski çözüm fotoğrafının dosyası silinir. Güncel soruyu döner.
  Future<Question> updateAnswer(Question question, {String? correctAnswer, String? solutionImagePath}) async {
    final current = questionById(question.id) ?? question;
    final updated = current.withAnswer(correctAnswer: correctAnswer, solutionImagePath: solutionImagePath);
    await _saveQuestionState(updated);

    final String? oldSolution = current.solutionImagePath;
    if (oldSolution != null && oldSolution != solutionImagePath) {
      try {
        final file = File(oldSolution);
        if (await file.exists()) await file.delete();
      } catch (e, stack) {
        // Silinemezse çöp toplayıcı sonraki açılışta temizler
        Sentry.captureException(e, stackTrace: stack);
      }
    }
    return updated;
  }

  /// Soru bilgilerini düzenler (kütüphane kart menüsü). Bellekteki güncel soruya yazılır ki eski
  /// bir kopya tekrar aralığını geri almasın; boş not/etiket kaldırılır.
  Future<Question> updateDetails(Question question, {required String subject, required String topic, String? note, String? category}) async {
    final current = questionById(question.id) ?? question;
    String? clean(String? value) => (value == null || value.trim().isEmpty) ? null : value.trim();
    final updated = current.withDetails(subject: subject, topic: topic.trim(), note: clean(note), category: clean(category));
    await _saveQuestionState(updated);
    return updated;
  }

  Question? _tempDeletedQuestion;
  int? _tempDeletedIndex;

  void softDeleteQuestion(Question question) {
    _tempDeletedQuestion = question;
    _tempDeletedIndex = _allQuestions.indexWhere((q) => q.id == question.id);
    if (_tempDeletedIndex == -1) _tempDeletedIndex = null;
    
    _allQuestions.removeWhere((q) => q.id == question.id);
    _dueQuestions.removeWhere((q) => q.id == question.id);
    notifyListeners();
  }

  void undoDelete() {
    if (_tempDeletedQuestion != null) {
      if (_tempDeletedIndex != null && _tempDeletedIndex! >= 0 && _tempDeletedIndex! <= _allQuestions.length) {
        _allQuestions.insert(_tempDeletedIndex!, _tempDeletedQuestion!);
      } else {
        _allQuestions.add(_tempDeletedQuestion!);
      }
      
      loadDueQuestions(); // Veritabanından sıfırlanıp dueList'e de düşmesini garantileriz
      notifyListeners();
      
      _tempDeletedQuestion = null;
      _tempDeletedIndex = null;
    }
  }

  Future<void> hardDeleteQuestion(int id, String imagePath, {String? solutionImagePath}) async {
    // 1. Veritabanından kalıcı sil
    await DatabaseHelper.instance.deleteQuestion(id);

    // 2. Fiziksel sızıntıyı önle (soru ve varsa çözüm fotoğrafı)
    for (final path in [imagePath, ?solutionImagePath]) {
      try {
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e, stack) {
        Sentry.captureException(e, stackTrace: stack);
        debugPrint("Fiziksel dosya silinirken uyarı alındı: $e");
      }
    }

    if (_tempDeletedQuestion?.id == id) {
      _tempDeletedQuestion = null;
      _tempDeletedIndex = null;
    }

    final time = await NotificationService.instance.getNotificationTime();
    NotificationService.instance.scheduleDailyNotification(time.hour, time.minute);
  }
}
