import 'dart:async';
import 'dart:convert';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:timezone/data/latest_all.dart' as tz;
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

/// Hatırlatıcının önümüzdeki 7 günü, her gün için ayrı bildirim. Bildirim paketi "her gün" tekrarında verilen
/// günü yok sayıp yalnızca saate baktığı için bugün ancak günler ayrı kurulunca atlanabiliyor.
/// [weekly]: her hafta tekrarlanır. Bugün atlandıysa haftaya bugün tek seferliktir: haftalık kurulsa paket
/// onu bugüne çekerdi. Uygulama her açılışta yeniden kurduğu için o gün de sonra haftalık tekrara döner.
List<({DateTime time, bool weekly})> reminderSchedule(DateTime now, int hour, int minute, {required bool studiedToday}) {
  final first = firstReminderTime(now, hour, minute, studiedToday: studiedToday);
  final skipsToday = first != firstReminderTime(now, hour, minute, studiedToday: false);
  return [
    for (var i = 0; i < 7; i++)
      (time: DateTime(first.year, first.month, first.day + i, hour, minute), weekly: !(skipsToday && i == 6)),
  ];
}

/// Telefonun bildirdiği saat dilimi. Tam veritabanı (latest_all) gerekli: küçük olanda (latest)
/// Europe/Amsterdam, Europe/Stockholm gibi dilimler yok, hatırlatıcı Türkiye saatine kayıyordu.
tz.Location timeZoneLocation(String identifier) {
  if (!tz.timeZoneDatabase.isInitialized) tz.initializeTimeZones();
  return tz.getLocation(identifier);
}

class NotificationService {
  static final NotificationService instance = NotificationService._();
  final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();

  NotificationService._();

  // Bildirim kimlikleri: her biri yalnızca kendi kimliğiyle iptal edilir (cancelAll kullanılmaz)
  static const List<int> _dailyReminderIds = [0, 1, 2, 3, 4, 5, 6]; // bkz. reminderSchedule
  static const int _focusTimerId = 100; // kilit ekranındaki geri sayım
  static const int _focusDoneId = 101; // seans/mola bitti

  /// Durum çubuğu simgesi (assets/branding/build_assets.py üretir) ve bildirimdeki vurgu rengi
  static const String _statusIcon = '@drawable/ic_stat_zen';
  static const Color _iconTint = Color(0xFF2E5C40);

  /// Odak bildirimlerinin yükü: dokununca uygulama Odak sekmesinde açılır
  static const String focusPayload = 'focus';

  final StreamController<void> _focusTaps = StreamController<void>.broadcast();

  /// Uygulama açıkken (arka planda) odak bildirimine dokunuldu; MainLayout Odak sekmesine geçer.
  /// Soğuk açılış main.dart'ta [launchedFromFocusNotification] ile ele alınır.
  Stream<void> get focusTaps => _focusTaps.stream;

  /// Uygulama bir odak bildirimine dokunularak mı açıldı
  Future<bool> launchedFromFocusNotification() async {
    try {
      final details = await _notificationsPlugin.getNotificationAppLaunchDetails();
      return (details?.didNotificationLaunchApp ?? false) &&
          details?.notificationResponse?.payload == focusPayload;
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      return false;
    }
  }

  Future<void> init() async {
    // Hatırlatıcı, kullanıcının bulunduğu yerin saatine göre kurulsun (yurt dışındaki kullanıcılar dahil)
    try {
      final localTimezone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(timeZoneLocation(localTimezone.identifier));
    } catch (e, stack) {
      // Saat dilimi okunamazsa veya veritabanında yoksa eski varsayılana (Türkiye saati) dön
      Sentry.captureException(e, stackTrace: stack);
      tz.setLocalLocation(timeZoneLocation('Europe/Istanbul'));
    }

    // Durum çubuğu simgesi tek renk siluet olmalı (uygulama ikonu beyaz lekeye dönüşüyordu).
    // R8 kaynak küçültmesi silmesin diye res/raw/keep.xml'de tutuluyor.
    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings(_statusIcon);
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
      onDidReceiveNotificationResponse: (response) {
        if (response.payload == focusPayload) _focusTaps.add(null);
      },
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

  /// Yalnızca günlük hatırlatıcıyı kaldırır (odak sayacı bildirimlerine dokunmaz)
  Future<void> cancelDailyReminder() async {
    _reminderRun++;
    await _cancelReminders();
  }

  Future<void> _cancelReminders() async {
    for (final id in _dailyReminderIds) {
      await _notificationsPlugin.cancel(id: id);
    }
  }

  // Tekrar işaretlenince hatırlatıcı art arda iki kez kurulur; yenisi başlayınca eskisi yarıda bırakılır,
  // böylece iki kurulumun günleri birbirine karışmaz
  int _reminderRun = 0;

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

  // --- ODAK SAYACI (yalnızca Android) ---

  /// Kilit ekranında ve bildirim panelinde kalan süre + bitişte sesli bildirim.
  /// Geri sayımı Android'in kronometresi yapar, uygulama uyusa da süre doğru kalır;
  /// sayaç bildirimi bitiş anında kendiliğinden kalkar ([AndroidNotificationDetails.timeoutAfter]).
  /// Bitiş bildirimi zamanlanmış bildirimdir: ekran uzun süre kapalıysa Android biraz geciktirebilir.
  Future<void> showFocusTimer({
    required DateTime endsAt,
    required bool isBreak,
    required int minutes,
    String? subject,
  }) async {
    if (!Platform.isAndroid) return;
    final remaining = endsAt.difference(DateTime.now());
    if (remaining <= Duration.zero) return;
    try {
      // Kanal önceliği "varsayılan" olmalı: düşük öncelikli ("sessiz") bildirimleri Android varsayılan
      // ayarla kilit ekranında gizliyor. Ses ve titreşim kanalda kapalı, bildirim de sessiz gönderilir.
      // (Kanal önceliği sonradan değiştirilemediği için düşük öncelikli ilk deneme kanalı 'focus_timer'
      // yerine yeni kimlik kullanılıyor.)
      final timer = AndroidNotificationDetails(
        'focus_countdown',
        'Odak sayacı',
        channelDescription: 'Odak seansı ve mola sürerken kalan süreyi kilit ekranında gösterir',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        playSound: false,
        enableVibration: false,
        ongoing: true,
        autoCancel: false,
        onlyAlertOnce: true,
        silent: true,
        showWhen: true,
        when: endsAt.millisecondsSinceEpoch,
        usesChronometer: true,
        chronometerCountDown: true,
        timeoutAfter: remaining.inMilliseconds,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.stopwatch,
        icon: _statusIcon,
        color: _iconTint,
      );
      await _notificationsPlugin.show(
        id: _focusTimerId,
        title: isBreak ? 'Mola' : 'Odaklanma sürüyor',
        body: isBreak
            ? '5 dakikalık mola'
            : (subject != null ? '$subject · $minutes dakikalık seans' : '$minutes dakikalık seans'),
        notificationDetails: NotificationDetails(android: timer),
        payload: focusPayload,
      );

      const done = AndroidNotificationDetails(
        'focus_done',
        'Odak seansı bitişi',
        channelDescription: 'Odak seansı ya da mola bittiğinde haber verir',
        importance: Importance.high,
        priority: Priority.high,
        visibility: NotificationVisibility.public,
        icon: _statusIcon,
        color: _iconTint,
      );
      await _notificationsPlugin.zonedSchedule(
        id: _focusDoneId,
        title: isBreak ? 'Mola bitti' : 'Seans tamamlandı',
        body: isBreak
            ? 'Hazır olduğunda yeni bir seansa başlayabilirsin.'
            : 'Ormanına bir ağaç eklendi. Şimdi 5 dakika mola verebilirsin.',
        scheduledDate: tz.TZDateTime.from(endsAt, tz.local),
        notificationDetails: const NotificationDetails(android: done),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: focusPayload,
      );
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
  }

  /// Sayaç bildirimini kaldırır. [keepDoneAlert]: seans uygulama arka plandayken bittiyse
  /// "Seans tamamlandı" bildirimi kalsın (kullanıcı ekrana bakmıyor).
  Future<void> cancelFocusTimer({bool keepDoneAlert = false}) async {
    if (!Platform.isAndroid) return;
    try {
      await _notificationsPlugin.cancel(id: _focusTimerId);
      if (!keepDoneAlert) await _notificationsPlugin.cancel(id: _focusDoneId);
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
  }

  // Günlük Seri (Streak) koruyucu sabit bildirim
  Future<void> scheduleDailyNotification(int hour, int minute) async {
    // 1. Önce eski hatırlatıcıyı kaldır. cancelAll kullanılmaz: tekrar/silme sonrası yeniden kurulurken
    // çalışan odak seansının kilit ekranı sayacını da silerdi.
    final run = ++_reminderRun;
    await _cancelReminders();

    // Kullanıcı ayarlardan hatırlatıcıyı kapattıysa (soru yükleme/tekrar/silme sonrası) yeniden kurma
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool('notifications_enabled') ?? true)) return;

    // 2. İlk çalma zamanı: saat geçtiyse ya da bugün zaten soru çözüldüyse yarın
    // (bildirim bugünkü tekrarı hatırlatıyor; o gün zaten çalışan öğrenciye boşuna gitmesin)
    final now = tz.TZDateTime.now(tz.local);
    final days = reminderSchedule(now, hour, minute, studiedToday: _studiedToday(prefs, now));

    const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'daily_study_reminder',
      'Günlük hatırlatıcı',
      channelDescription: 'Tekrar yapmadığın günlerde seçtiğin saatte hatırlatır',
      importance: Importance.high,
      priority: Priority.high,
      icon: _statusIcon,
      color: _iconTint,
      // Her günün kimliği ayrı: görülmeyen hatırlatma ertesi günkünün altında birikmesin
      timeoutAfter: 23 * 60 * 60 * 1000,
    );
      
    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails();
    const NotificationDetails details = NotificationDetails(android: androidDetails, iOS: iosDetails);

    for (final (i, day) in days.indexed) {
      if (run != _reminderRun) return;
      final t = day.time;
      await _notificationsPlugin.zonedSchedule(
        id: _dailyReminderIds[i],
        title: 'Bugünkü tekrarın seni bekliyor',
        body: 'Bir tekrar serini sürdürmeye yeter.',
        scheduledDate: tz.TZDateTime(tz.local, t.year, t.month, t.day, t.hour, t.minute),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: day.weekly ? DateTimeComponents.dayOfWeekAndTime : null,
      );
    }
  }
}
