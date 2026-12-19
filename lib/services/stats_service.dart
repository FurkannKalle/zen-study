import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../core/constants.dart';

class FocusSession {
  final DateTime date;
  final int durationMinutes;
  final String? subject;
  final bool isSuccess;

  FocusSession({
    required this.date,
    required this.durationMinutes,
    this.subject,
    required this.isSuccess,
  });

  Map<String, dynamic> toJson() {
    return {
      'date': date.toIso8601String(),
      'durationMinutes': durationMinutes,
      'subject': subject,
      'isSuccess': isSuccess,
    };
  }

  factory FocusSession.fromJson(Map<String, dynamic> json) {
    return FocusSession(
      date: DateTime.parse(json['date']),
      durationMinutes: json['durationMinutes'],
      subject: json['subject'],
      isSuccess: json['isSuccess'],
    );
  }
}

/// Gün gün tamamlanan odak dakikaları (çalışma takvimi); anahtar o günün gece yarısı.
/// Yarıda kalan seanslar diğer grafiklerde olduğu gibi sayılmaz.
Map<DateTime, int> dailyFocusMinutes(Iterable<FocusSession> sessions) {
  final result = <DateTime, int>{};
  for (final s in sessions) {
    if (!s.isSuccess) continue;
    final day = DateTime(s.date.year, s.date.month, s.date.day);
    result[day] = (result[day] ?? 0) + s.durationMinutes;
  }
  return result;
}

class StatsService extends ChangeNotifier {
  static final StatsService instance = StatsService._internal();

  StatsService._internal() {
    _loading = _loadSessions();
  }

  late Future<void> _loading;

  /// Kayıtlı geçmiş okunana kadar bekler. Açılışta seans eklenecekse (ör. ekran kilitliyken biten
  /// odak seansı) önce bu beklenmeli; yoksa boş listeye eklenip kaydedilen seans geçmişi silerdi.
  Future<void> ensureLoaded() => _loading;

  static const String _statsPrefKey = 'focus_sessions_history';
  static const String _pdfCountKey = 'generated_pdf_count';
  
  List<FocusSession> _sessions = [];
  int _generatedPdfCount = 0;
  String? _selectedExam; // Dinamik Sınav Modülü Seçimi İçi
  
  final int weeklyGoalMinutes = 600;

  List<FocusSession> get sessions => List.unmodifiable(_sessions);
  int get generatedPdfCount => _generatedPdfCount;

  int get currentWeekFocusMinutes {
    final now = DateTime.now();
    final startOfWeek = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));
    
    return _sessions
        .where((s) => s.isSuccess && s.date.isAfter(startOfWeek))
        .fold(0, (total, s) => total + s.durationMinutes);
  }

  List<double> get currentWeekDailyMinutes {
    final List<double> dailyMinutes = List.filled(7, 0.0);
    final now = DateTime.now();
    final startOfWeek = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));

    for (var s in _sessions) {
      if (s.isSuccess && s.date.isAfter(startOfWeek)) {
        // weekday: 1 (Monday) to 7 (Sunday)
        // index: 0 (Monday) to 6 (Sunday)
        int index = s.date.weekday - 1;
        dailyMinutes[index] += s.durationMinutes.toDouble();
      }
    }
    return dailyMinutes;
  }

  Map<DateTime, int> get focusMinutesByDay => dailyFocusMinutes(_sessions);

  /// En az bir odak seansının tamamlandığı günler (gece yarısı); seri ve haftalık özet için
  Set<DateTime> get focusDays => focusMinutesByDay.keys.toSet();

  int get totalFocusMinutes {
    return _sessions
        .where((s) => s.isSuccess)
        .fold(0, (total, s) => total + s.durationMinutes);
  }

  double get totalFocusHours => totalFocusMinutes / 60;

  String get currentRank {
    if (totalFocusHours < 5) return "Tohum";
    if (totalFocusHours < 20) return "Fidan";
    if (totalFocusHours < 50) return "Ağaç";
    return "Orman";
  }

  String get smartInsight {
    final dist = subjectDistribution;
    if (dist.isEmpty) {
      return "Odak seanslarına ders etiketi eklediğinde, hangi derse ne kadar zaman ayırdığın burada görünür.";
    }

    String maxSub = "";
    int maxMin = -1;

    for (var entry in dist.entries) {
      if (entry.value > maxMin && entry.key != 'Diğer' && entry.key != 'Genel') {
        maxMin = entry.value;
        maxSub = entry.key;
      }
    }

    // Find the least studied (from core subjects based on exam system)
    String minSub = "";
    int minMin = 99999999;
    
    // Core subjects dynamically fetched via selected exam
    List<String> coreSubjects = [];
    if (_selectedExam != null && AppConstants.examSubjects.containsKey(_selectedExam)) {
      coreSubjects = AppConstants.examSubjects[_selectedExam!]!;
    } else {
      coreSubjects = AppConstants.examSubjects['Diğer']!;
    }
    
    for (var sub in coreSubjects) {
      final subTrimmed = sub.trim();
      final subMin = dist[subTrimmed] ?? 0;
      if (subMin < minMin && subTrimmed != maxSub) {
        minMin = subMin;
        minSub = subTrimmed;
      }
    }

    if (maxSub.isEmpty) {
      return "Odak seanslarına ders etiketi eklediğinde, hangi derse ne kadar zaman ayırdığın burada görünür.";
    }

    double maxHours = maxMin / 60;
    String hoursStr = maxHours.toStringAsFixed(1).replaceAll('.0', '').replaceAll('.', ',');
    
    if (minMin == 0) {
      return "Şimdiye kadar en çok $maxSub çalıştın ($hoursStr saat). $minSub için henüz odak seansın yok.";
    } else {
      return "Şimdiye kadar en çok $maxSub çalıştın ($hoursStr saat). En az zaman ayırdığın ders: $minSub.";
    }
  }

  String getLibrarySmartInsight(Map<String, int> libraryDistribution) {
    if (libraryDistribution.isEmpty) {
      return "Soru ekledikçe kütüphanenle ilgili kısa notlar burada görünür.";
    }

    String maxLibrarySub = "";
    int maxLibraryCount = -1;

    for (var entry in libraryDistribution.entries) {
      final keyTrimmed = entry.key.trim();
      if (entry.value > maxLibraryCount && keyTrimmed != 'Tümü' && keyTrimmed != 'Genel') {
        maxLibraryCount = entry.value;
        maxLibrarySub = keyTrimmed;
      }
    }

    if (maxLibrarySub.isEmpty) return "Soru ekledikçe kütüphanenle ilgili kısa notlar burada görünür.";

    final focusDist = subjectDistribution;
    final int focusMinutes = focusDist[maxLibrarySub] ?? 0;

    if (focusMinutes < 60) {
      return "Kütüphanende en çok $maxLibrarySub sorusu var ($maxLibraryCount). Bu derse şimdiye kadar $focusMinutes dakika odaklandın; sıradaki denemeni bu dersten hazırlayabilirsin.";
    } else {
      return "Kütüphanende en çok $maxLibrarySub sorusu var ($maxLibraryCount) ve bu derse düzenli zaman ayırıyorsun. Bu sorulardan bir deneme hazırlamak iyi bir tekrar olur.";
    }
  }

  int get successfulTreesCount {
    return _sessions.where((s) => s.isSuccess).length;
  }

  int get failedTreesCount {
    return _sessions.where((s) => !s.isSuccess).length;
  }

  Map<String, int> get subjectDistribution {
    final Map<String, int> distribution = {};
    for (var s in _sessions.where((s) => s.isSuccess && s.subject != null)) {
      final sub = s.subject!.trim();
      distribution[sub] = (distribution[sub] ?? 0) + s.durationMinutes;
    }
    return distribution;
  }

  /// Geçmişi SharedPreferences'tan yeniden okur (yedekten geri yükleme sonrası)
  Future<void> reload() => _loadSessions();

  Future<void> _loadSessions() async {
    final prefs = await SharedPreferences.getInstance();
    final String? sessionsJson = prefs.getString(_statsPrefKey);
    _selectedExam = prefs.getString('selectedExam');

    if (sessionsJson != null) {
      try {
        final List<dynamic> decodedList = json.decode(sessionsJson);
        _sessions = decodedList.map((json) => FocusSession.fromJson(json)).toList();

        // Tarihe göre sırala (en yeniden eskiye)
        _sessions.sort((a, b) => b.date.compareTo(a.date));
      } catch (e, stack) {
        // Bozuk kayıt istatistik ekranını çökertmesin; boş geçmişle devam edilir
        _sessions = [];
        Sentry.captureException(e, stackTrace: stack);
      }
    }
    
    _generatedPdfCount = prefs.getInt(_pdfCountKey) ?? 0;
    notifyListeners();
  }

  Future<void> _saveSessions() async {
    // addSession bu metodu beklemediği için hatalar burada yakalanıp raporlanır
    try {
      final prefs = await SharedPreferences.getInstance();
      final List<Map<String, dynamic>> jsonList = _sessions.map((s) => s.toJson()).toList();
      await prefs.setString(_statsPrefKey, json.encode(jsonList));
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
  }

  /// [at]: seansın gerçekte bittiği an (uygulama arka plandayken bitip sonra işlenen seans
  /// takvimde doğru güne yazılsın); verilmezse şimdi
  void addSession(int minutes, String? subject, bool isSuccess, {DateTime? at}) {
    if (minutes <= 0) return;

    final newSession = FocusSession(
      date: at ?? DateTime.now(),
      durationMinutes: minutes,
      subject: subject,
      isSuccess: isSuccess,
    );

    _sessions.insert(0, newSession);
    _sessions.sort((a, b) => b.date.compareTo(a.date)); // geçmiş tarihli seans da sırasına girsin
    _saveSessions();
    notifyListeners();
  }
  
  Future<void> incrementPdfCount() async {
    _generatedPdfCount++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_pdfCountKey, _generatedPdfCount);
    notifyListeners();
  }

  void clearAllStats() async {
    _sessions.clear();
    _generatedPdfCount = 0;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pdfCountKey);
    await _saveSessions();
    notifyListeners();
  }
}
