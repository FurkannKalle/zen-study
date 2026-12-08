import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/local/database_helper.dart';

/// Kullanıcıya gösterilebilecek (Türkçe) mesaj taşıyan yedekleme hatası
class BackupException implements Exception {
  final String message;
  const BackupException(this.message);

  @override
  String toString() => message;
}

/// Zip'ten okunup doğrulanmış yedek içeriği
class BackupContents {
  final List<Map<String, dynamic>> questions;
  final Map<String, dynamic> prefs;
  final String imagesDir; // Görsellerin açıldığı geçici klasör

  const BackupContents({required this.questions, required this.prefs, required this.imagesDir});
}

/// Uygulama içi yedek: sorular + görseller + istatistik/ayarlar tek bir .zip dosyasında.
///
/// Zip yapısı:
///   manifest.json  -> uygulama kimliği, yedek biçim sürümü, şema sürümü
///   questions.json -> questions tablosunun satırları (imagePath = dosya ismi)
///   prefs.json     -> [prefKeys] içindeki SharedPreferences değerleri
///   images/        -> soru ve çözüm görselleri
class BackupService {
  BackupService._();

  static const String appId = 'zen_study';
  static const int formatVersion = 1;

  /// Yedeğe giren tercihler. 'isFirstTime' ve mağaza puanı sayaçları (ReviewService, 'review_*')
  /// bilerek dışarıda: cihaza özgüler.
  static const List<String> prefKeys = [
    'selectedExam',
    'customExamDate', // "Diğer" sınavı için kullanıcının seçtiği tarih
    'focus_sessions_history',
    'generated_pdf_count',
    'currentStreak',
    'lastLoginDate',
    'dailyReviews',
    'themeMode',
    'isDarkMode', // eski sürümlerin tema anahtarı (eski yedeklerle uyum için)
    'notifications_enabled',
    'notification_hour',
    'notification_minute',
  ];

  /// questions tablosunda NOT NULL olan alanlar; eksikse yedek geçersiz sayılır
  static const List<String> requiredQuestionKeys = [
    'imagePath', 'subject', 'topic', 'exam', 'nextReviewDate',
    'isLearned', 'createdAt', 'interval', 'easeFactor', 'reviewCount',
  ];

  static const String _invalidFileMessage = 'Seçilen dosya geçerli bir Zen Studyo yedeği değil.';

  static String _fileName(String path) => path.split('/').last.split('\\').last;

  /// Yedeğe girecek görsel dosya isimleri: soru fotoğrafı ve varsa çözüm fotoğrafı
  static Set<String> imageFileNamesOf(List<Map<String, dynamic>> rows) {
    return {
      for (final row in rows) ...[
        _fileName(row['imagePath'] as String),
        if (row['solutionImagePath'] is String) _fileName(row['solutionImagePath'] as String),
      ],
    };
  }

  // --- DIŞA AKTARMA ---

  /// Yedek zip'ini geçici klasörde oluşturur ve dosyayı döner (paylaşım menüsüne verilir)
  static Future<File> exportBackup() async {
    final rows = await DatabaseHelper.instance.getAllQuestionRows();
    final docsDir = await getApplicationDocumentsDirectory();
    final tempDir = await getTemporaryDirectory();
    final prefs = await SharedPreferences.getInstance();

    final questions = rows
        .map((row) => {
              ...row,
              'imagePath': _fileName(row['imagePath'] as String),
              if (row['solutionImagePath'] is String)
                'solutionImagePath': _fileName(row['solutionImagePath'] as String),
            })
        .toList();

    final prefsMap = <String, Object>{
      for (final key in prefKeys)
        if (prefs.get(key) != null) key: prefs.get(key)!,
    };

    final imagePaths = imageFileNamesOf(questions)
        .map((name) => p.join(docsDir.path, name))
        .where((path) => File(path).existsSync())
        .toList();

    final manifest = <String, dynamic>{
      'app': appId,
      'formatVersion': formatVersion,
      'schemaVersion': DatabaseHelper.schemaVersion,
      'createdAt': DateTime.now().toIso8601String(),
      'questionCount': questions.length,
    };

    final date = DateTime.now().toIso8601String().substring(0, 10);
    final zipPath = p.join(tempDir.path, 'zen_studyo_yedek_$date.zip');

    await _writeArchiveInBackground(zipPath, manifest, questions, prefsMap, imagePaths);
    return File(zipPath);
  }

  // Ayrı bir fonksiyon: Isolate'a giden closure yalnızca bu parametreleri yakalasın
  static Future<void> _writeArchiveInBackground(
    String zipPath,
    Map<String, dynamic> manifest,
    List<Map<String, dynamic>> questions,
    Map<String, Object> prefs,
    List<String> imagePaths,
  ) {
    return Isolate.run(() => writeArchive(
          zipPath: zipPath,
          manifest: manifest,
          questions: questions,
          prefs: prefs,
          imagePaths: imagePaths,
        ));
  }

  /// Zip'i diske akıtarak yazar (görseller belleğe toplanmaz). Platformdan bağımsız; test edilebilir.
  static Future<void> writeArchive({
    required String zipPath,
    required Map<String, dynamic> manifest,
    required List<Map<String, dynamic>> questions,
    required Map<String, Object> prefs,
    required List<String> imagePaths,
  }) async {
    final existing = File(zipPath);
    if (existing.existsSync()) existing.deleteSync();

    final encoder = ZipFileEncoder();
    encoder.create(zipPath);
    try {
      encoder.addArchiveFile(ArchiveFile.bytes('manifest.json', utf8.encode(jsonEncode(manifest))));
      encoder.addArchiveFile(ArchiveFile.bytes('questions.json', utf8.encode(jsonEncode(questions))));
      encoder.addArchiveFile(ArchiveFile.bytes('prefs.json', utf8.encode(jsonEncode(prefs))));
      for (final path in imagePaths) {
        await encoder.addFile(File(path), 'images/${_fileName(path)}');
      }
    } finally {
      await encoder.close();
    }
  }

  // --- GERİ YÜKLEME ---

  /// Seçilen yedeği doğrular ve mevcut verinin yerine koyar.
  /// Doğrulama başarısızsa ([BackupException]) mevcut veriye hiç dokunulmaz.
  /// Not: Eski görseller burada silinmez; geri yüklemeden sonra çağrılan
  /// QuestionProvider.loadAllQuestions -> GarbageCollectorService, DB'de karşılığı olmayanları temizler.
  static Future<void> restoreBackup(String zipPath) async {
    final tempDir = await getTemporaryDirectory();
    final extractDir = Directory(p.join(tempDir.path, 'zen_restore'));
    if (extractDir.existsSync()) await extractDir.delete(recursive: true);
    await extractDir.create(recursive: true);

    try {
      // 1. Aç ve doğrula (hata olursa hiçbir şey değişmez)
      final contents = await _readArchiveInBackground(zipPath, extractDir.path);

      // 2. Görselleri belge klasörüne kopyala
      final docsDir = await getApplicationDocumentsDirectory();
      await for (final entity in Directory(contents.imagesDir).list()) {
        if (entity is File) {
          await entity.copy(p.join(docsDir.path, _fileName(entity.path)));
        }
      }

      // 3. Soruları tek transaction ile değiştir (hata olursa eski sorular kalır)
      await DatabaseHelper.instance.replaceAllQuestions(contents.questions);

      // 4. Tercihler: yedekte olmayan anahtarlar da silinir (tamamen değiştirme)
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefKeys) {
        final value = contents.prefs[key];
        if (value is bool) {
          await prefs.setBool(key, value);
        } else if (value is int) {
          await prefs.setInt(key, value);
        } else if (value is double) {
          await prefs.setDouble(key, value);
        } else if (value is String) {
          await prefs.setString(key, value);
        } else {
          await prefs.remove(key);
        }
      }
    } finally {
      try {
        if (extractDir.existsSync()) await extractDir.delete(recursive: true);
      } catch (_) {
        // Geçici klasör silinemezse işletim sistemi zamanla temizler
      }
    }
  }

  static Future<BackupContents> _readArchiveInBackground(String zipPath, String extractDir) {
    return Isolate.run(() => readArchive(zipPath, extractDir));
  }

  /// Zip'i açar ve doğrular. Yalnızca bilinen dosyalar okunur; görseller sadece dosya ismiyle
  /// `extractDir/images` altına yazılır (zip-slip / klasör dışına yazma koruması).
  static Future<BackupContents> readArchive(String zipPath, String extractDir) async {
    final imagesDir = Directory(p.join(extractDir, 'images'));
    imagesDir.createSync(recursive: true);

    final input = InputFileStream(zipPath);
    try {
      final Archive archive;
      try {
        archive = ZipDecoder().decodeStream(input);
      } catch (_) {
        throw const BackupException(_invalidFileMessage);
      }

      Object? manifest;
      Object? questions;
      Object? prefs;

      for (final entry in archive) {
        if (!entry.isFile) continue;
        final name = entry.name;
        if (name == 'manifest.json') {
          manifest = _decodeJson(entry);
        } else if (name == 'questions.json') {
          questions = _decodeJson(entry);
        } else if (name == 'prefs.json') {
          prefs = _decodeJson(entry);
        } else if (name.startsWith('images/')) {
          final fileName = _fileName(name);
          if (fileName.isEmpty || fileName.startsWith('.')) continue;
          File(p.join(imagesDir.path, fileName)).writeAsBytesSync(entry.content);
        }
      }
      await archive.clear();

      if (manifest is! Map || manifest['app'] != appId) {
        throw const BackupException(_invalidFileMessage);
      }
      final version = manifest['formatVersion'];
      if (version is! int || version > formatVersion) {
        throw const BackupException('Bu yedek, uygulamanın daha yeni bir sürümüyle oluşturulmuş. Lütfen uygulamayı güncelle.');
      }
      if (questions is! List || prefs is! Map) {
        throw const BackupException(_invalidFileMessage);
      }

      final questionRows = <Map<String, dynamic>>[];
      for (final row in questions) {
        if (row is! Map || !requiredQuestionKeys.every(row.containsKey) || row['imagePath'] is! String) {
          throw const BackupException('Yedek dosyası bozuk: eksik soru bilgisi var.');
        }
        questionRows.add(Map<String, dynamic>.from(row));
      }

      return BackupContents(
        questions: questionRows,
        prefs: Map<String, dynamic>.from(prefs),
        imagesDir: imagesDir.path,
      );
    } finally {
      await input.close();
    }
  }

  static Object? _decodeJson(ArchiveFile entry) {
    try {
      return jsonDecode(utf8.decode(entry.content));
    } catch (_) {
      throw const BackupException(_invalidFileMessage);
    }
  }
}
