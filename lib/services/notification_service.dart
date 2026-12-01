import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';

/// Günlük hatırlatıcının ilk çalacağı an. Seçilen saat bugün geçtiyse ya da öğrenci bugün zaten
/// soru çözdüyse yarına kayar; sonrasında bildirim her gün aynı saatte tekrarlanır.
DateTime firstReminderTime(DateTime now, int hour, int minute, {required bool studiedToday}) {
  final today = DateTime(now.year, now.month, now.day, hour, minute);
  if (studiedToday || !today.isAfter(now)) {
    return DateTime(now.year, now.month, now.day + 1, hour, minute);
  }
  return today;
}

class NotificationService {
  static final NotificationService instance = NotificationService._();
  final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();

  NotificationService._();

  Future<void> init() async {
    tz.initializeTimeZones();
    // Hatırlatıcı, kullanıcının bulunduğu yerin saatine göre kurulsun (yurt dışındaki kullanıcılar dahil)
    try {
      final localTimezone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(localTimezone.identifier));
    } catch (e, stack) {
      // Saat dilimi okunamazsa veya veritabanında yoksa eski varsayılana (Türkiye saati) dön
      Sentry.captureException(e, stackTrace: stack);
      tz.setLocalLocation(tz.getLocation('Europe/Istanbul'));
    }

    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    // iOS için bildirim izinlerini uygulamanın en başında ekrana zorla atmaması veya atması için false ayarlayıp manuel soracağız.
    const DarwinInitializationSettings iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _notificationsPlugin.initialize(
      settings: initSettings,
    );
  }

  // Cihaza özgü (izin durumu telefona bağlı), bu yüzden BackupService.prefKeys'e girmez
  static const String _permissionAskedPref = 'notification_permission_asked';

  /// Hatırlatıcı iznini yalnızca bir kez, ilgili an geldiğinde (ilk soru kaydedilince) ister.
  /// Kullanıcı reddederse tekrar sorulmaz; Ayarlar'daki hatırlatıcı anahtarı yine izin ister.
  Future<void> requestPermissionsOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_permissionAskedPref) ?? false) return;
      await prefs.setBool(_permissionAskedPref, true);
      await requestPermissions();
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
  }

  /// İzin verildiyse true döner. Sonuç null ise (ör. Android 12 ve altı, izin gerekmez) verilmiş sayılır.
  Future<bool> requestPermissions() async {
    bool? granted;
    if (Platform.isIOS) {
      granted = await _notificationsPlugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
    } else if (Platform.isAndroid) {
      granted = await _notificationsPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    }
    return granted ?? true;
  }

  Future<TimeOfDay> getNotificationTime() async {
    final prefs = await SharedPreferences.getInstance();
    final hour = prefs.getInt('notification_hour') ?? 20;
    final minute = prefs.getInt('notification_minute') ?? 0;
    return TimeOfDay(hour: hour, minute: minute);
  }

  Future<void> saveNotificationTime(TimeOfDay time) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('notification_hour', time.hour);
    await prefs.setInt('notification_minute', time.minute);
  }

  Future<void> cancelAllNotifications() async {
    await _notificationsPlugin.cancelAll();
  }

  /// Kayıtlı saatle hatırlatıcıyı yeniden kurar (ör. günün ilk tekrarından sonra bugünkü bildirimi atlamak için)
  Future<void> reschedule() async {
    final time = await getNotificationTime();
    await scheduleDailyNotification(time.hour, time.minute);
  }

  // Bugün en az bir soru tekrar edildi mi? (StreakProvider'ın 'dailyReviews' kaydı)
  bool _studiedToday(SharedPreferences prefs, DateTime now) {
    final raw = prefs.getString('dailyReviews');
    if (raw == null) return false;
    try {
      final today = DateTime(now.year, now.month, now.day).toIso8601String().substring(0, 10);
      final count = (jsonDecode(raw) as Map)[today];
      return count is int && count > 0;
    } catch (_) {
      return false;
    }
  }

  // Günlük Seri (Streak) koruyucu sabit bildirim
  Future<void> scheduleDailyNotification(int hour, int minute) async {
    // 1. Önce eski bildirimleri temizle
    await _notificationsPlugin.cancelAll();

    // Kullanıcı ayarlardan hatırlatıcıyı kapattıysa (soru yükleme/tekrar/silme sonrası) yeniden kurma
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool('notifications_enabled') ?? true)) return;

    // 2. İlk çalma zamanı: saat geçtiyse ya da bugün zaten soru çözüldüyse yarın
    // (bildirim bugünkü tekrarı hatırlatıyor; o gün zaten çalışan öğrenciye boşuna gitmesin)
    final now = tz.TZDateTime.now(tz.local);
    final first = firstReminderTime(now, hour, minute, studiedToday: _studiedToday(prefs, now));
    final scheduledDate = tz.TZDateTime(tz.local, first.year, first.month, first.day, first.hour, first.minute);

    const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'daily_study_reminder',
      'Günlük hatırlatıcı',
      channelDescription: 'Tekrar yapmadığın günlerde seçtiğin saatte hatırlatır',
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
    );
      
    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails();
    const NotificationDetails details = NotificationDetails(android: androidDetails, iOS: iosDetails);

    await _notificationsPlugin.zonedSchedule(
      id: 0,
      title: 'Bugünkü tekrarın seni bekliyor',
      body: 'Serini sürdürmek için birkaç soruya göz at.',
      scheduledDate: scheduledDate,
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }
}
