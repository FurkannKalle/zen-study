import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Hata raporları (Sentry) tercihi: Ayarlar > "Hata Raporları". Varsayılan açık.
/// Kapalıyken Sentry açılışta hiç başlatılmaz (main.dart), kapatıldığı anda da durur.
/// Cihaza özgü, bu yüzden BackupService.prefKeys'e girmez.
class CrashReporting {
  CrashReporting._();

  static const String prefKey = 'crash_reports_enabled';

  /// Tercih okunamazsa açık sayılır (açılış bu yüzden durmasın)
  static Future<bool> isEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(prefKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Kapatınca Sentry hemen durur. Açınca bir sonraki açılışta başlar (çalışırken yeniden başlatılmaz).
  static Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefKey, enabled);
    if (!enabled) await Sentry.close();
  }
}
