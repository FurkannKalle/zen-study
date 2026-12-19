import 'dart:async';
import 'dart:convert';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'device_state.dart';
import 'notification_service.dart';
import 'stats_service.dart';

/// Bitiş anına kalan tam saniye; yukarı yuvarlanır (başta 25:00, bir saniye sonra 24:59)
int secondsLeft(DateTime endsAt, DateTime now) {
  final ms = endsAt.difference(now).inMilliseconds;
  return ms <= 0 ? 0 : (ms + 999) ~/ 1000;
}

/// Odak seansında uygulamadan çıkınca tanınan süre (güç tuşuyla kilitlemek çıkış sayılmaz)
const Duration focusLeaveTolerance = Duration(seconds: 10);

/// Çalışan seansın telefonda saklanan hali. Ekran kapalıyken Android uygulamayı uyutabilir ya da
/// bellekten atabilir; seans bitiş anına göre tutulduğu için süre kaymaz, seans da kaybolmaz.
class FocusSnapshot {
  final DateTime endsAt;
  final int minutes;
  final String? subject;
  final bool isBreak;

  /// Uygulamadan çıkıldığı an (kilitleme değil); geri dönülünce temizlenir
  final DateTime? leftAt;

  const FocusSnapshot({required this.endsAt, required this.minutes, this.subject, required this.isBreak, this.leftAt});

  Map<String, dynamic> toJson() => {
        'endsAt': endsAt.millisecondsSinceEpoch,
        'minutes': minutes,
        'subject': subject,
        'isBreak': isBreak,
        'leftAt': leftAt?.millisecondsSinceEpoch,
      };

  factory FocusSnapshot.fromJson(Map<String, dynamic> json) => FocusSnapshot(
        endsAt: DateTime.fromMillisecondsSinceEpoch(json['endsAt'] as int),
        minutes: json['minutes'] as int,
        subject: json['subject'] as String?,
        isBreak: json['isBreak'] as bool,
        leftAt: json['leftAt'] == null ? null : DateTime.fromMillisecondsSinceEpoch(json['leftAt'] as int),
      );

  /// Çıkışın seansı bitireceği an; çıkış yoksa ya da seans o andan önce zaten bitiyorsa null
  DateTime? get failsAt {
    if (isBreak || leftAt == null) return null;
    final deadline = leftAt!.add(focusLeaveTolerance);
    return deadline.isBefore(endsAt) ? deadline : null;
  }
}

enum FocusOutcome { running, completed, breakOver, failed }

/// Seansa dönüldüğünde (ya da uygulama yeniden açıldığında) ne olmuş sayılır
FocusOutcome resolveFocus(FocusSnapshot s, DateTime now) {
  final failsAt = s.failsAt;
  if (failsAt != null && !now.isBefore(failsAt)) return FocusOutcome.failed;
  if (!now.isBefore(s.endsAt)) return s.isBreak ? FocusOutcome.breakOver : FocusOutcome.completed;
  return FocusOutcome.running;
}

class FocusService extends ChangeNotifier with WidgetsBindingObserver {
  static final FocusService _instance = FocusService._internal();

  static FocusService get instance => _instance;

  /// Açılışta yarım kalan seansın işlenmesi bitince tamamlanır. Seri hesabı bunu bekler: gece biten
  /// seans dünün etkinliği sayılsın (servise hiç dokunulmadıysa hazır sayılır).
  static Future<void> sessionRestored = Future.value();

  /// Çalışan seansın kaydı (cihaza özgü, yedeğe girmez)
  static const String _snapshotPref = 'focus_active_session';

  int _selectedMinutes = 25;
  int get selectedMinutes => _selectedMinutes;

  final ValueNotifier<int> remainingSecondsNotifier = ValueNotifier<int>(25 * 60);
  int get remainingSeconds => remainingSecondsNotifier.value;
  set remainingSeconds(int value) => remainingSecondsNotifier.value = value;

  bool isRunning = false;
  bool isFailed = false;
  bool isCompleted = false;
  bool isBreakTime = false; // Mola modunda mı?
  bool hasFailedFocus = false; // Kullanıcı 10 saniyelik toleransı aştı mı?
  Timer? _penaltyTimer;

  DateTime? _endsAt; // çalışan seansın/molanın bitiş anı
  DateTime? _leftAt; // uygulamadan çıkıldığı an (kilitleme sayılmaz)
  bool _inForeground = true;

  void setDuration(int minutes) {
    if (!isRunning) {
      _selectedMinutes = minutes;
      remainingSeconds = minutes * 60;
      notifyListeners();
    }
  }

  IconData get plantIcon {
    if (_selectedMinutes <= 15) return Icons.local_florist;
    if (_selectedMinutes <= 30) return Icons.eco;
    if (_selectedMinutes <= 50) return Icons.park;
    return Icons.forest;
  }

  String get plantName {
    if (_selectedMinutes <= 15) return 'Filiz';
    if (_selectedMinutes <= 30) return 'Fidan';
    if (_selectedMinutes <= 50) return 'Ağaç';
    return 'Ulu ağaç';
  }

  String? _selectedSubject;
  String? get selectedSubject => _selectedSubject;

  void setSubject(String? subject) {
    _selectedSubject = subject;
    notifyListeners();
  }

  final AudioPlayer _audioPlayer = AudioPlayer();
  String _selectedSound = 'sessiz';

  String get selectedSound => _selectedSound;

  void setSelectedSound(String sound) {
    _selectedSound = sound;
    if (isRunning) {
      _playAmbientSound();
    } else {
      _previewSound();
    }
    notifyListeners();
  }

  Timer? _previewTimer;

  /// Sayaç çalışmıyorken seçilen sesi 3 sn dinletir (kullanıcı ne seçtiğini duysun)
  void _previewSound() {
    _previewTimer?.cancel();
    _playAmbientSound(); // 'sessiz' seçildiyse çalan önizlemeyi durdurur
    if (_selectedSound == 'sessiz') return;
    _previewTimer = Timer(const Duration(seconds: 3), () {
      if (!isRunning) _stopAmbientSound();
    });
  }

  /// Tamamlanan her odak seansında artar; sayfa bunu dinleyip kutlama gösterir
  final ValueNotifier<int> completedFocusCount = ValueNotifier<int>(0);

  /// Geçerli seansın (odak veya mola) toplam süresi
  int get totalSeconds => isBreakTime ? 5 * 60 : _selectedMinutes * 60;

  /// 0..1 arası ilerleme (ilerleme halkası için)
  double get progress {
    if (isCompleted && !isRunning) return 1.0; // Seans bitti, mola henüz başlamadı: halka dolu kalsın
    if (!isRunning) return 0.0;
    return (1 - remainingSeconds / totalSeconds).clamp(0.0, 1.0);
  }

  Timer? _timer;

  FocusService._internal() {
    _audioPlayer.setReleaseMode(ReleaseMode.loop);
    WidgetsBinding.instance.addObserver(this);
    sessionRestored = _restoreSession();
  }

  void _playAmbientSound() async {
    if (_selectedSound != 'sessiz') {
      await _audioPlayer.play(AssetSource('sounds/$_selectedSound.mp3'));
    } else {
      await _audioPlayer.stop();
    }
  }

  void _stopAmbientSound() async {
    await _audioPlayer.stop();
  }

  FocusSnapshot? get _snapshot => _endsAt == null
      ? null
      : FocusSnapshot(
          endsAt: _endsAt!,
          minutes: _selectedMinutes,
          subject: _selectedSubject,
          isBreak: isBreakTime,
          leftAt: _leftAt,
        );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _inForeground = state == AppLifecycleState.resumed;
    if (!isRunning) return;

    if (state == AppLifecycleState.resumed) {
      _onReturn();
      return;
    }
    // Molada ceza yok; sayaç bildirimde sürer
    if (isBreakTime || hasFailedFocus) return;

    if (_leftAt == null) {
      // Başka uygulamaya geçildi ya da ekran kilitlendi: hemen bitirmek yerine 10 sn şans ver
      _leftAt = DateTime.now();
      _penaltyTimer?.cancel();
      _penaltyTimer = Timer(focusLeaveTolerance, _onPenaltyTimeout);
      _persist();
    }
    // Bildirim paneli yalnızca "inactive" yapar; uygulama gerçekten arka plana geçtiyse kilit kontrolü
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      _checkLockAfterLeaving(_leftAt!);
    }
  }

  /// Güç tuşuyla kilitlemek çıkış sayılmaz: seans sürer, süre kilit ekranında görünür.
  /// Ekran durumu kapanırken kısa bir gecikmeyle oturduğu için biraz beklenir.
  void _checkLockAfterLeaving(DateTime leftAt) {
    Future.delayed(const Duration(milliseconds: 700), () async {
      if (_leftAt != leftAt || !isRunning) return;
      if (await DeviceState.isLocked()) {
        if (_leftAt == leftAt) _clearLeave();
      } else {
        // Başka uygulamaya geçildi: seans tehlikede. Uygulama bu arada kapanırsa "Seans tamamlandı"
        // bildirimi yanlış olmasın diye kaldırılır; 10 sn içinde dönülürse yeniden kurulur.
        NotificationService.instance.cancelFocusTimer();
      }
    });
  }

  void _clearLeave() {
    _penaltyTimer?.cancel();
    _leftAt = null;
    _persist();
  }

  void _onPenaltyTimeout() {
    // 10 saniye sonunda kullanıcı sisteme dönmediyse sayacı tamamen öldür
    hasFailedFocus = true;
    failTimer(at: _leftAt?.add(focusLeaveTolerance));
    notifyListeners();
  }

  /// Uygulamaya dönüldü: uyuyan zamanlayıcılar çalışmamış olabilir, sonucu bitiş anlarından hesapla
  void _onReturn() {
    final snapshot = _snapshot;
    if (snapshot == null) return;
    switch (resolveFocus(snapshot, DateTime.now())) {
      case FocusOutcome.failed:
        _onPenaltyTimeout();
      case FocusOutcome.completed:
      case FocusOutcome.breakOver:
        _finishPhase(at: snapshot.endsAt);
      case FocusOutcome.running:
        if (_leftAt != null) _clearLeave();
        _tick();
        // Çıkışta kaldırılmış olabilir; sayaç bildirimi ve bitiş bildirimi yeniden kurulur
        _showNotification();
    }
  }

  void startTimer() {
    isRunning = true;
    isFailed = false;
    isCompleted = false;
    hasFailedFocus = false;
    _penaltyTimer?.cancel();
    _leftAt = null;
    _previewTimer?.cancel(); // Önizleme sayacı ortam sesini erken kesmesin
    WakelockPlus.enable(); // Ekranın donanım uyku moduna geçmesini engeller

    // Mola 5 dakika, odak kullanıcının seçtiği süre. Süre bitiş anına göre tutulur (ekran kapalıyken kaymasın)
    remainingSeconds = totalSeconds;
    _endsAt = DateTime.now().add(Duration(seconds: totalSeconds));
    _playAmbientSound();
    notifyListeners();
    _startTicker();
    _persist();
    _showNotification();
  }

  void _startTicker() {
    _timer?.cancel();
    // Her saniye yalnızca ValueNotifier güncellenir; tüm sayfayı çizen notifyListeners() çağrılmaz
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    final endsAt = _endsAt;
    if (!isRunning || endsAt == null) return;
    remainingSeconds = secondsLeft(endsAt, DateTime.now());
    if (remainingSeconds == 0) _finishPhase(at: endsAt);
  }

  void _showNotification() {
    final endsAt = _endsAt;
    if (endsAt == null) return;
    NotificationService.instance.showFocusTimer(
      endsAt: endsAt,
      isBreak: isBreakTime,
      minutes: _selectedMinutes,
      subject: _selectedSubject,
    );
  }

  /// Odak ya da mola süresi doldu
  void _finishPhase({DateTime? at}) {
    _timer?.cancel();
    _penaltyTimer?.cancel();
    isRunning = false;
    _endsAt = null;
    _leftAt = null;
    WakelockPlus.disable(); // Pili korumak için ekran kilidi motorunu durdur

    HapticFeedback.mediumImpact();

    if (!isBreakTime) {
      // Odak süresi bitti, ağaç yetiştirdi ve molaya geçiş hazırlığı
      isCompleted = true;
      StatsService.instance.addSession(_selectedMinutes, _selectedSubject, true, at: at);

      isBreakTime = true;
      remainingSeconds = 5 * 60; // 5 dakika mola
      completedFocusCount.value++;
    } else {
      // Mola bitti, normal duruma dönüş
      isBreakTime = false;
      isCompleted = false;
      remainingSeconds = _selectedMinutes * 60;
    }

    _stopAmbientSound();
    _clearPersisted();
    // Kullanıcı ekrandaysa bitişi zaten görüyor; arka plandaysa "bitti" bildirimi kalsın
    NotificationService.instance.cancelFocusTimer(keepDoneAlert: !_inForeground);
    notifyListeners();
  }

  void stopTimer() {
    // Molayı erken bitirmek başarısızlık değildir: fidan kurumaz, istatistiğe yazılmaz
    if (isBreakTime) {
      skipBreak();
      return;
    }
    failTimer();
  }

  /// Çalışan seansı/molayı durdurur: zamanlayıcılar, ses, ekran kilidi, kayıt ve bildirimler
  void _stopSession() {
    _timer?.cancel();
    _penaltyTimer?.cancel();
    _endsAt = null;
    _leftAt = null;
    _stopAmbientSound();
    WakelockPlus.disable();
    _clearPersisted();
    NotificationService.instance.cancelFocusTimer();
  }

  /// Molayı bitirir/atlar ve yeni bir odak seansına hazırlar
  void skipBreak() {
    _stopSession();
    isRunning = false;
    isBreakTime = false;
    isCompleted = false;
    isFailed = false;
    remainingSeconds = _selectedMinutes * 60;
    notifyListeners();
  }

  /// [at]: seansın bittiği an (uygulama arka plandayken bittiyse takvimde doğru güne yazılsın)
  void failTimer({DateTime? at}) {
    // Eğer gerçekten sayaç işliyordu da fail edildiyse başarısızlığa yaz.
    if (isRunning) {
      StatsService.instance.addSession(_selectedMinutes, _selectedSubject, false, at: at);
    }
    _stopSession();

    isRunning = false;
    isFailed = true;
    isBreakTime = false;
    notifyListeners();
  }

  void resetTimer() {
    _stopSession();
    isRunning = false;
    isFailed = false;
    isCompleted = false;
    isBreakTime = false;
    _selectedSubject = null;
    remainingSeconds = _selectedMinutes * 60;
    notifyListeners();
  }

  String get formattedTime {
    int m = remainingSeconds ~/ 60;
    int s = remainingSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  // --- Çalışan seansın kaydı ---

  Future<void> _persist() async {
    final snapshot = _snapshot;
    if (snapshot == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_snapshotPref, jsonEncode(snapshot.toJson()));
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
  }

  Future<void> _clearPersisted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_snapshotPref);
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
  }

  /// Uygulama, çalışan bir seans varken kapandıysa (ör. ekran kilitliyken Android bellekten attı)
  /// açılışta seansı sürdürür ya da bitmiş/yarıda kalmış olarak işler
  Future<void> _restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_snapshotPref);
      if (raw == null || isRunning) return;
      final snapshot = FocusSnapshot.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      // Seans eklemeden önce geçmiş okunmalı; yoksa kaydedilen tek seans geçmişin üstüne yazılırdı
      await StatsService.instance.ensureLoaded();
      if (isRunning) return; // bu arada yeni seans başlatıldı

      _selectedMinutes = snapshot.minutes;
      _selectedSubject = snapshot.subject;
      isBreakTime = snapshot.isBreak;
      _endsAt = snapshot.endsAt;
      _leftAt = snapshot.leftAt;
      isRunning = true;

      final outcome = resolveFocus(snapshot, DateTime.now());
      switch (outcome) {
        case FocusOutcome.failed:
          hasFailedFocus = true;
          failTimer(at: snapshot.failsAt);
        case FocusOutcome.completed:
        case FocusOutcome.breakOver:
          // Uygulama açık: bitişi ekranda görüyor, bekleyen bildirimler kalkar
          _finishPhase(at: snapshot.endsAt);
        case FocusOutcome.running:
          // Uygulama açıldı: tolerans içinde dönülmüş sayılır
          _leftAt = null;
          remainingSeconds = secondsLeft(snapshot.endsAt, DateTime.now());
          WakelockPlus.enable();
          _startTicker();
          _persist();
          _showNotification();
          notifyListeners();
      }
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      _clearPersisted();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _penaltyTimer?.cancel();
    _previewTimer?.cancel();
    completedFocusCount.dispose();
    WakelockPlus.disable();
    _audioPlayer.dispose();
    super.dispose();
  }

  void resetPenalty() {
    hasFailedFocus = false;
    notifyListeners();
  }
}
