import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:home_widget/home_widget.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../services/focus_service.dart';
import '../services/notification_service.dart';
import '../services/stats_service.dart';

DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// Seriyi [lastDay]'den (hesaplanmış son gün) bugüne ilerletir. Kural:
/// - En az bir tekrar ya da tamamlanmış odak seansı olan her gün seriyi 1 uzatır.
/// - Güne bekleyen tekrarla başlanıp hiçbiri yapılmadıysa seri sıfırlanır.
/// - Bekleyen tekrar yoksa boş gün seriyi bozmaz (ne uzatır ne keser).
/// Bugün henüz bitmediği için yalnızca uzatabilir. [earliestDue]: en erken tekrar zamanı; aradaki
/// günlerde tekrar yapılmadığı için o günlerde de geçerlidir.
({int streak, DateTime lastDay}) advanceStreak({
  required int streak,
  required DateTime? lastDay,
  required Set<DateTime> activeDays,
  required DateTime? earliestDue,
  required DateTime today,
}) {
  today = _dayOf(today);
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  if (lastDay == null) {
    return activeDays.contains(today) ? (streak: 1, lastDay: today) : (streak: 0, lastDay: yesterday);
  }
  var settled = _dayOf(lastDay);
  // Telefonun saati geri alındıysa gelecekteki kayıt seriyi o güne kadar dondurmasın
  if (settled.isAfter(today)) settled = today;
  final firstDue = earliestDue == null ? null : _dayOf(earliestDue);
  for (var day = DateTime(settled.year, settled.month, settled.day + 1);
      !day.isAfter(today);
      day = DateTime(day.year, day.month, day.day + 1)) {
    if (activeDays.contains(day)) {
      streak++;
      settled = day;
    } else if (day.isBefore(today)) {
      if (firstDue != null && firstDue.isBefore(day)) streak = 0;
      settled = day;
    }
  }
  return (streak: streak, lastDay: settled);
}

class StreakProvider with ChangeNotifier {
  static const String _streakPref = 'currentStreak';

  // Adı eski sürümden: önceden uygulamanın son açıldığı gün, artık serinin hesaplandığı son gün
  static const String _lastDayPref = 'lastLoginDate';

  int _currentStreak = 0;
  int get currentStreak => _currentStreak;

  /// Bugün bir tekrar ya da odak seansı yapıldı mı
  bool _activeToday = false;
  bool get activeToday => _activeToday;

  // Seriyi bugün uzatmadan önceki değer; günün tek tekrarı geri alınırsa buna dönülür
  ({DateTime day, int streak})? _beforeToday;

  /// Seri bugün uzadı mı (oturum özetinde "güne ulaştı" demek için)
  bool get increasedToday => _beforeToday?.day == _dayOf(DateTime.now());

  DateTime? _earliestDue;
  bool _listening = false;
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_listening) StatsService.instance.removeListener(_onStatsChanged);
    super.dispose();
  }

  // Tamamlanan odak seansı da seriyi uzatır
  void _onStatsChanged() => _advance();

  /// Kaçırılan günleri ve bugünü hesaba katar. Sorular her tam okunduğunda (açılış, gün değişimi,
  /// sınav değişimi, yedekten geri yükleme) güncel [earliestDue] ile çağrılır; tekrar yapıldıkça
  /// çağrılmaz, yoksa az önce çözülen soru dünkü boşluğu gizlerdi.
  Future<void> refresh(DateTime? earliestDue) async {
    _earliestDue = earliestDue;
    await FocusService.sessionRestored; // gece biten seans dünün etkinliği sayılsın
    await _advance();
    if (!_listening && !_disposed) {
      _listening = true;
      StatsService.instance.addListener(_onStatsChanged);
    }
  }

  /// Sorular okunamadıysa seri hesaplanamaz; son kayıtlı değer gösterilir
  Future<void> showStored() async {
    final prefs = await SharedPreferences.getInstance();
    _currentStreak = prefs.getInt(_streakPref) ?? 0;
    notifyListeners();
  }

  Future<void> _advance() async {
    await StatsService.instance.ensureLoaded();
    final prefs = await SharedPreferences.getInstance();
    // Buradan yazmaya kadar await yok: eş zamanlı iki çağrı aynı günü iki kez saymasın
    final today = _dayOf(DateTime.now());
    final activeDays = _activeDays(prefs);
    final stored = prefs.getInt(_streakPref) ?? 0;
    final storedDay = DateTime.tryParse(prefs.getString(_lastDayPref) ?? '');
    final result = advanceStreak(
      streak: stored,
      lastDay: storedDay,
      activeDays: activeDays,
      earliestDue: _earliestDue,
      today: today,
    );
    _currentStreak = result.streak;
    _activeToday = activeDays.contains(today);
    if (result.lastDay == today && (storedDay == null || _dayOf(storedDay).isBefore(today))) {
      _beforeToday = (day: today, streak: result.streak - 1);
    }
    await _save(prefs, result.streak, result.lastDay);
    await _updateHomeWidget();
    notifyListeners();
  }

  Future<void> _save(SharedPreferences prefs, int streak, DateTime lastDay) =>
      Future.wait([prefs.setInt(_streakPref, streak), prefs.setString(_lastDayPref, lastDay.toIso8601String())]);

  Set<DateTime> _activeDays(SharedPreferences prefs) => {
        ...StatsService.instance.focusDays,
        for (final entry in _decodeDailyReviews(prefs.getString('dailyReviews')).entries)
          if (entry.value is int && entry.value > 0)
            if (DateTime.tryParse(entry.key) case final day?) _dayOf(day),
      };

  Future<void> incrementDailyReview() async {
    final count = await _changeTodayCount(1);
    await _advance(); // Seri ve widget'taki bugünkü sayı hemen güncellensin

    // Günün ilk tekrarı: "Bugünkü tekrarın seni bekliyor" hatırlatıcısı bugün çalmasın, yarına kaysın
    if (count == 1) await _rescheduleReminder();
  }

  /// Tekrar ekranında son işaretleme geri alındı: bugünkü sayı bir azalır. Günün tek etkinliği oysa
  /// seri de bugünden önceki değerine döner.
  Future<void> undoDailyReview() async {
    final count = await _changeTodayCount(-1);
    final prefs = await SharedPreferences.getInstance();
    final today = _dayOf(DateTime.now());
    final before = _beforeToday;
    _activeToday = _activeDays(prefs).contains(today);
    if (!_activeToday && before != null && before.day == today) {
      _currentStreak = before.streak;
      _beforeToday = null;
      await _save(prefs, before.streak, DateTime(today.year, today.month, today.day - 1));
    }
    await _updateHomeWidget();
    notifyListeners();
    if (count == 0) await _rescheduleReminder();
  }

  /// Bugünkü tekrar sayısını değiştirir ve yeni sayıyı döner
  Future<int> _changeTodayCount(int delta) async {
    final prefs = await SharedPreferences.getInstance();
    final String todayDate = DateTime.now().toIso8601String().substring(0, 10);
    final dailyReviews = _decodeDailyReviews(prefs.getString('dailyReviews'));
    final int count = ((dailyReviews[todayDate] as int? ?? 0) + delta).clamp(0, 1 << 31);
    dailyReviews[todayDate] = count;

    // Haftalık özet, widget ve seri için yeterli; sınırsız büyümesin diye son 90 gün tutulur
    final cutoff = DateTime.now().subtract(const Duration(days: 90)).toIso8601String().substring(0, 10);
    dailyReviews.removeWhere((date, _) => date.compareTo(cutoff) < 0);
    await prefs.setString('dailyReviews', json.encode(dailyReviews));
    return count;
  }

  Future<void> _rescheduleReminder() async {
    try {
      await NotificationService.instance.reschedule();
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
  }

  // Bozuk/okunamayan kayıtta uygulamayı çökertmek yerine boş geçmişle devam et
  Map<String, dynamic> _decodeDailyReviews(String? raw) {
    if (raw == null) return {};
    try {
      return Map<String, dynamic>.from(json.decode(raw) as Map);
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      return {};
    }
  }

  /// Pazartesiden pazara: o günkü tekrar sayısı ve odak seansı tamamlanıp tamamlanmadığı
  Future<List<Map<String, dynamic>>> getWeeklyActivity() async {
    final prefs = await SharedPreferences.getInstance();
    await StatsService.instance.ensureLoaded();
    final focusDays = StatsService.instance.focusDays;
    final dailyReviews = _decodeDailyReviews(prefs.getString('dailyReviews'));

    List<Map<String, dynamic>> weeklyData = [];
    final now = DateTime.now();
    
    // Dart'ta DateTime.weekday: 1=Pzt, 7=Paz
    int daysSinceMonday = now.weekday - 1;
    final monday = now.subtract(Duration(days: daysSinceMonday));

    final dayNames = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];

    for (int i = 0; i < 7; i++) {
        final currentDay = monday.add(Duration(days: i));
        final dateString = currentDay.toIso8601String().substring(0, 10);
        
        weeklyData.add({
            'date': dateString,
            'dayName': dayNames[i],
            'count': dailyReviews[dateString] ?? 0,
            'focus': focusDays.contains(_dayOf(currentDay)),
            'isToday': dateString == now.toIso8601String().substring(0, 10),
        });
    }

    return weeklyData;
  }

  Future<void> _updateHomeWidget() async {
    try {
      final List<Map<String, dynamic>> weekData = await getWeeklyActivity();
      // Seri henüz hesaplanmadıysa bellekteki değer 0'dır; kayıtlı seriyi kullan
      final prefs = await SharedPreferences.getInstance();
      final streak = prefs.getInt('currentStreak') ?? _currentStreak;
      final Map<String, int> daysMap = {};
      
      for (var day in weekData) {
        daysMap[day['dayName'] as String] = day['count'] as int;
      }
      
      final String jsonPayload = json.encode({
        'streak': streak,
        'days': daysMap
      });
      
      await HomeWidget.saveWidgetData<String>('weekly_stats', jsonPayload);
      await HomeWidget.updateWidget(name: 'ZenWidgetProvider', iOSName: 'ZenWidget');
    } catch (e, stack) {
      // Widget güncellenemezse uygulama etkilenmez; yalnızca raporlanır
      Sentry.captureException(e, stackTrace: stack);
    }
  }
}
