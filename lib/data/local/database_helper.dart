import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../../models/question_model.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  /// Şema sürümü; yedek dosyasının manifest'ine de yazılır
  static const int schemaVersion = 8;

  /// questions tablosunun kolonları (yedekten gelen bilinmeyen alanlar bunlarla süzülür)
  static const List<String> questionColumns = [
    'id', 'imagePath', 'subject', 'topic', 'exam', 'note', 'category',
    'nextReviewDate', 'isLearned', 'createdAt', 'interval', 'easeFactor', 'reviewCount',
    'correctAnswer', 'solutionImagePath',
  ];

  static String _fileNameOf(String path) => path.split('/').last.split('\\').last;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('questions.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: schemaVersion,
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
    );
  }

  Future _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE questions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        imagePath TEXT NOT NULL,
        subject TEXT NOT NULL,
        topic TEXT NOT NULL,
        exam TEXT NOT NULL,
        note TEXT,
        category TEXT,
        nextReviewDate TEXT NOT NULL,
        isLearned INTEGER NOT NULL,
        createdAt TEXT NOT NULL,
        interval INTEGER NOT NULL,
        easeFactor REAL NOT NULL,
        reviewCount INTEGER NOT NULL,
        correctAnswer TEXT,
        solutionImagePath TEXT
      )
    ''');

    // Performans için indekslemeler (Binlerce kayıtta anlık arama / filtreleme)
    await db.execute('CREATE INDEX IF NOT EXISTS idx_exam ON questions (exam)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_category ON questions (category)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_created_at ON questions (createdAt)');
    // Günü gelen sorular (dueQuestions) için compound (bileşik) indeks
    await db.execute('CREATE INDEX IF NOT EXISTS idx_due_questions ON questions (nextReviewDate, isLearned)');
  }

  Future _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      try {
        await db.execute("ALTER TABLE questions ADD COLUMN exam TEXT DEFAULT 'Genel'");
      } catch (e, stack) {
        Sentry.captureException(e, stackTrace: stack);
        // Kolon zaten eklenmişse hata yoksayılır
      }
    }
    if (oldVersion < 3) {
      try {
        await db.execute("ALTER TABLE questions ADD COLUMN note TEXT");
      } catch (e, stack) {
        Sentry.captureException(e, stackTrace: stack);
        // Kolon zaten eklenmişse hata yoksayılır
      }
    }
    if (oldVersion < 4) {
      try {
        await db.execute("ALTER TABLE questions ADD COLUMN category TEXT");
      } catch (e, stack) {
        Sentry.captureException(e, stackTrace: stack);
        // Kolon zaten eklenmişse hata yoksayılır
      }
    }
    if (oldVersion < 5) {
      try {
        await db.execute("ALTER TABLE questions ADD COLUMN createdAt TEXT");
      } catch (e, stack) {
        Sentry.captureException(e, stackTrace: stack);
        // Kolon zaten eklenmişse hata yoksayılır
      }
    }
    if (oldVersion < 6) {
      try {
        // Eski kullanıcılardan veri kaybetmemek için toplu indeks göçü (Batch Migration)
        final batch = db.batch();
        batch.execute('CREATE INDEX IF NOT EXISTS idx_exam ON questions (exam)');
        batch.execute('CREATE INDEX IF NOT EXISTS idx_category ON questions (category)');
        batch.execute('CREATE INDEX IF NOT EXISTS idx_created_at ON questions (createdAt)');
        batch.execute('CREATE INDEX IF NOT EXISTS idx_due_questions ON questions (nextReviewDate, isLearned)');
        await batch.commit();
      } catch (e, stack) {
        Sentry.captureException(e, stackTrace: stack);
        // İndeksler oluşturulamazsa tablo silinmesin diye fail-safe
      }
    }
    if (oldVersion < 7) {
      try {
        // Göreli (Relative) Dosya Yolu göçü: Absolute path'leri sadece dosya ismine daraltma
        final batch = db.batch();
        final List<Map<String, dynamic>> questions = await db.query('questions');
        for (var q in questions) {
          String imagePath = q['imagePath'] as String;
          if (imagePath.contains('/') || imagePath.contains('\\')) {
            // Sadece dosya ismini alma algoritması (Örn. my_image.jpg)
            String newPath = imagePath.split('/').last.split('\\').last;
            batch.update(
              'questions',
              {'imagePath': newPath},
              where: 'id = ?',
              whereArgs: [q['id']],
            );
          }
        }
        await batch.commit(noResult: true);
      } catch (e, stack) {
        Sentry.captureException(e, stackTrace: stack);
        // fail-safe
      }
    }
    if (oldVersion < 8) {
      // İsteğe bağlı doğru şık ve çözüm fotoğrafı: yalnızca boş kolon eklenir, mevcut satırlar değişmez
      for (final column in ['correctAnswer', 'solutionImagePath']) {
        try {
          await db.execute('ALTER TABLE questions ADD COLUMN $column TEXT');
        } catch (e, stack) {
          Sentry.captureException(e, stackTrace: stack);
          // Kolon zaten eklenmişse hata yoksayılır
        }
      }
    }
  }

  // DB'ye her zaman sadece dosya ismi (göreli yol) yazılır; RAM'deki mutlak yol diske sızmaz
  Map<String, dynamic> _toDbMap(Question question) {
    final map = question.toMap();
    map['imagePath'] = _fileNameOf(question.imagePath);
    final solution = question.solutionImagePath;
    map['solutionImagePath'] = solution == null ? null : _fileNameOf(solution);
    return map;
  }

  Future<int> insertQuestion(Question question) async {
    final db = await instance.database;
    return await db.insert('questions', _toDbMap(question));
  }

  // --- YEDEKLEME ---

  /// Yedeğe yazılmak üzere tüm satırları DB'deki haliyle döner (imagePath = dosya ismi)
  Future<List<Map<String, dynamic>>> getAllQuestionRows() async {
    final db = await instance.database;
    return await db.query('questions', orderBy: 'id ASC');
  }

  /// Yedekten geri yükleme: tüm sorular tek transaction içinde değiştirilir.
  /// Herhangi bir satır eklenemezse işlem geri alınır ve mevcut veri korunur.
  Future<void> replaceAllQuestions(List<Map<String, dynamic>> rows) async {
    final db = await instance.database;
    await db.transaction((txn) async {
      await txn.delete('questions');
      final batch = txn.batch();
      for (final row in rows) {
        final clean = <String, dynamic>{
          for (final column in questionColumns)
            if (row.containsKey(column)) column: row[column],
        };
        clean['imagePath'] = _fileNameOf(clean['imagePath'] as String);
        final solution = clean['solutionImagePath'];
        clean['solutionImagePath'] = solution is String ? _fileNameOf(solution) : null;
        batch.insert('questions', clean);
      }
      await batch.commit(noResult: true);
    });
  }
  
  Future<List<Question>> getDueQuestions() async {
    final db = await instance.database;
    final String nowStr = DateTime.now().toIso8601String();
    
    final maps = await db.query(
      'questions',
      where: 'nextReviewDate <= ? AND isLearned = ?',
      whereArgs: [nowStr, 0],
      orderBy: 'nextReviewDate ASC',
    );

    if (maps.isNotEmpty) {
      return maps.map((map) => Question.fromMap(map)).toList();
    } else {
      return [];
    }
  }

  Future<List<Question>> getAllQuestions() async {
    final db = await instance.database;
    // En son eklenen soru en üstte çıksın diye createdAt DESC yaptık
    final maps = await db.query(
      'questions',
      orderBy: 'createdAt DESC',
    );

    if (maps.isNotEmpty) {
      return maps.map((map) => Question.fromMap(map)).toList();
    } else {
      return [];
    }
  }

  Future<int> updateQuestion(Question question) async {
    final db = await instance.database;
    return await db.update(
      'questions',
      _toDbMap(question),
      where: 'id = ?',
      whereArgs: [question.id],
    );
  }
  
  Future<int> deleteQuestion(int id) async {
    final db = await instance.database;
    return await db.delete(
      'questions',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future close() async {
    final db = await instance.database;
    db.close();
  }
}
