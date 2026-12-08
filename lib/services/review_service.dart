import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Mağaza puanı ancak bu kadar farklı günde kullanıldıktan sonra istenir
const int reviewMinUsageDays = 3;

/// Toplamda en fazla bu kadar istenir
const int reviewMaxPrompts = 3;

/// İki istek arasında en az bu kadar süre geçer
const Duration reviewPromptGap = Duration(days: 120);

/// Tekrar destesi bitince sorulması için destede en az bu kadar soru olmalı
/// (ana sayfadan tek bir soruyu açıp bitirmek bir çalışma seansı sayılmaz)
const int reviewMinDeckSize = 3;

/// Puan istenebilir mi: birkaç günlük kullanım, en fazla [reviewMaxPrompts] kez, [reviewPromptGap] arayla
bool shouldAskForReview({
  required int usageDays,
  required int timesAsked,
  required DateTime? lastAskedAt,
  required DateTime now,
}) {
  if (usageDays < reviewMinUsageDays) return false;
  if (timesAsked >= reviewMaxPrompts) return false;
  if (lastAskedAt != null && now.difference(lastAskedAt) < reviewPromptGap) return false;
  return true;
}

/// Mağaza puanı penceresi (Google Play / App Store'un kendi penceresi). Tetikleyiciler: tekrar destesinin
/// bitmesi ve deneme PDF'inin paylaşılması/yazdırılması. Play ve Apple pencereyi kendi kotalarına göre
/// göstermeyebilir; biz yalnızca ne zaman isteyeceğimizi sınırlarız.
///
/// Anahtarlar cihaza özgü, bu yüzden BackupService.prefKeys'e girmez.
class ReviewService {
  static final ReviewService instance = ReviewService._internal();

  ReviewService._internal();

  final InAppReview _inAppReview = InAppReview.instance;

  static const String usageDaysKey = 'review_usage_days';
  static const String lastUsageDayKey = 'review_last_usage_day';
  static const String promptCountKey = 'review_prompt_count';
  static const String lastPromptKey = 'review_last_prompt';
  // Eski sürüm: yalnızca ilk PDF paylaşımında bir kez soruyordu
  static const String _legacyAskedKey = 'has_asked_for_review';

  AppLifecycleListener? _lifecycle;
  bool _asking = false;

  /// Açılışta çağrılır: bugünü kullanım günü sayar, uygulamaya her dönüşte de (telefon uygulamayı
  /// günlerce bellekte tutabilir, yalnızca soğuk açılışı saymak günleri eksik sayardı)
  void start() {
    recordUsageDay();
    _lifecycle ??= AppLifecycleListener(onResume: recordUsageDay);
  }

  /// Bugün daha önce sayılmadıysa kullanım günü sayısını bir artırır
  Future<void> recordUsageDay([DateTime? now]) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final today = _dayKey(now ?? DateTime.now());
      if (prefs.getString(lastUsageDayKey) == today) return;
      await prefs.setString(lastUsageDayKey, today);
      await prefs.setInt(usageDaysKey, (prefs.getInt(usageDaysKey) ?? 0) + 1);
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
  }

  /// Kurallar izin veriyorsa puan penceresini ister; vermiyorsa hiçbir şey yapmaz
  Future<void> maybeAskForReview() async {
    if (_asking) return;
    _asking = true;
    try {
      await recordUsageDay();
      final prefs = await SharedPreferences.getInstance();
      await _migrateLegacy(prefs);

      final now = DateTime.now();
      final ask = shouldAskForReview(
        usageDays: prefs.getInt(usageDaysKey) ?? 0,
        timesAsked: prefs.getInt(promptCountKey) ?? 0,
        lastAskedAt: DateTime.tryParse(prefs.getString(lastPromptKey) ?? ''),
        now: now,
      );
      if (!ask || !await _inAppReview.isAvailable()) return;

      // Özet ekranı ya da paylaşım menüsü yerine otursun diye kısa bir bekleme
      await Future.delayed(const Duration(seconds: 1));
      await _inAppReview.requestReview();
      await prefs.setInt(promptCountKey, (prefs.getInt(promptCountKey) ?? 0) + 1);
      await prefs.setString(lastPromptKey, now.toIso8601String());
    } catch (e, stack) {
      // Puanlama penceresi açılamazsa akış etkilenmez; yalnızca raporlanır
      Sentry.captureException(e, stackTrace: stack);
    } finally {
      _asking = false;
    }
  }

  /// "Uygulamayı Değerlendir": mağaza sayfasını açar (kota yok, kullanıcı kendisi istedi).
  /// iOS'ta App Store numarası gerekir. Açılamazsa false döner.
  Future<bool> openStoreListing({String? appStoreId}) async {
    try {
      await _inAppReview.openStoreListing(appStoreId: appStoreId);
      return true;
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      return false;
    }
  }

  /// Eski sürümde bir kez sorulmuşsa: bir istek sayılır, 120 günlük ara bugünden başlar
  Future<void> _migrateLegacy(SharedPreferences prefs) async {
    if (prefs.getBool(_legacyAskedKey) != true) return;
    if (!prefs.containsKey(promptCountKey)) {
      await prefs.setInt(promptCountKey, 1);
      await prefs.setString(lastPromptKey, DateTime.now().toIso8601String());
    }
    await prefs.remove(_legacyAskedKey);
  }

  static String _dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
