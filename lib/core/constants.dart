import 'package:flutter/material.dart';

/// Sınava kalan tam takvim günü (sınav günü 0; geçmişse ya da tarih yoksa null)
int? daysUntil(DateTime? examDate, DateTime now) {
  if (examDate == null) return null;
  final today = DateTime(now.year, now.month, now.day);
  final exam = DateTime(examDate.year, examDate.month, examDate.day);
  final days = exam.difference(today).inDays;
  return days < 0 ? null : days;
}

/// Geri sayım metni: "YKS sınavına"; "Diğer" için yalnızca "Sınavına" ("Diğer sınavına" garip okunur).
/// Sınav adına ek getirilmez ("YKS'ye" / "TUS'a" ayrımı gerekmesin).
String examCountdownLabel(String? exam) =>
    exam == null || exam == 'Diğer' ? 'Sınavına' : '$exam sınavına';

/// Günün notu: karşılama ekranı ve ana sayfa aynı gün aynı cümleyi gösterir
String dailyNoteFor(DateTime now) {
  // UTC: yaz saati geçişi gün sayısını kaydırmasın
  final dayOfYear = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(now.year)).inDays;
  return AppConstants.dailyNotes[dayOfYear % AppConstants.dailyNotes.length];
}

class AppConstants {
  static const String appName = 'Zen Studyo';

  // Mağaza ve destek (Ayarlar > Destek)
  static const String playStoreUrl = 'https://play.google.com/store/apps/details?id=com.zenstudyo.app';

  /// App Store Connect'te uygulama oluşturulunca verilen sayısal numara (ör. '6741234567').
  /// Boşken iOS'ta "Uygulamayı Değerlendir" gizli, "Arkadaşınla Paylaş" Play bağlantısını verir.
  static const String? appStoreId = null;

  /// "Geri Bildirim Gönder" adresi (uygulamaya özel destek adresi; gizlilik politikasındaki iletişim adresiyle aynı)
  static const String supportEmail = 'zennstudy.app@gmail.com';

  // Zen Theme Colors
  static const Color backgroundZen = Color(0xFFF9F6F0); // Warm Oat / Beige
  static const Color cardColor = Color(0xFFFFFFFF); // Off-white / Pure white for cards
  
  // Accents (Nature & Coffee Shop)
  static const Color primaryAccent = Color(0xFF2E5C40); // Forest Green
  static const Color secondaryAccent = Color(0xFF8A9A5B); // Sage Green
  
  // Zorluk, seri ve grafik renkleri temaya göre değişir: lib/core/app_colors.dart

  // Typography Base
  static const Color textPrimary = Color(0xFF1A3626); // Very Dark Forest Green
  static const Color textSecondary = Color(0xFF3E2723); // Dark Brown

  // Zen Layout Constants
  static const double borderRadiusLg = 24.0;
  static const double borderRadiusMd = 16.0;

  // Tüm Türkiye Sınav ve Ders Hiyerarşisi
  static const Map<String, List<String>> examSubjects = {
    'YKS': ['Türkçe', 'Matematik', 'Geometri', 'Fizik', 'Kimya', 'Biyoloji', 'Tarih', 'Coğrafya', 'Felsefe', 'Din Kültürü', 'Yabancı Dil'],
    'LGS': ['Türkçe', 'Matematik', 'Fen Bilimleri', 'İnkılap Tarihi', 'İngilizce', 'Din Kültürü'],
    'KPSS': ['Türkçe', 'Matematik', 'Tarih', 'Coğrafya', 'Vatandaşlık', 'Eğitim Bilimleri', 'ÖABT (Alan Bilgisi)'],
    'AGS': ['Sözel Yetenek', 'Sayısal Yetenek', 'Eğitim Bilimleri', 'Alan Eğitimi'],
    'ALES': ['Türkçe (Sözel)', 'Matematik (Sayısal)', 'Sözel Mantık', 'Sayısal Mantık'],
    'YDS': ['Kelime Bilgisi', 'Gramer', 'Cümle Tamamlama', 'Çeviri', 'Paragraf', 'Diyalog'],
    'TUS': ['Anatomi', 'Fizyoloji-Histoloji', 'Biyokimya', 'Mikrobiyoloji', 'Patoloji', 'Farmakoloji', 'Dahiliye', 'Pediatri', 'Cerrahi', 'Kadın Doğum', 'Küçük Stajlar'],
    'DUS': ['Temel Bilimler', 'Protetik Diş', 'Restoratif Diş', 'Ağız ve Çene Cerrahisi', 'Ortodonti', 'Endodonti', 'Periodontoloji', 'Pedodonti', 'Ağız ve Çene Radyolojisi'],
    'DGS': ['Sayısal Yetenek', 'Sözel Yetenek'],
    'Diğer': ['Genel Yetenek', 'Genel Kültür', 'Yabancı Dil', 'Alan Bilgisi']
  };
  
  // 2027 sınav tarihleri: ÖSYM 2027 takvimi (28.10.2026) ve MEB 2027 takvimi (LGS, 30.10.2026).
  // Birden çok oturumu olan sınavlarda ilk oturum yazılı. Her yıl yeni takvimle güncellenmeli;
  // tarih geçince geri sayım gizlenir. "Diğer" için tarihi kullanıcı seçer
  // (QuestionProvider.examDate / customExamDate).
  static final Map<String, DateTime?> examDates = {
    'YKS': DateTime(2027, 6, 19), // TYT; AYT/YDT 20 Haziran
    'LGS': DateTime(2027, 6, 13),
    'KPSS': DateTime(2027, 9, 12), // A Grubu Genel Yetenek-Genel Kültür
    'AGS': DateTime(2027, 5, 8), // MEB-AGS; ÖABT 9 Mayıs
    'ALES': DateTime(2027, 4, 18), // ALES/1; sonraki oturumlar 11 Temmuz, 28 Kasım
    'YDS': DateTime(2027, 3, 28), // YDS/1; YDS/2 21 Kasım
    'TUS': DateTime(2027, 3, 27), // 1. dönem; 2. dönem 22 Ağustos
    'DUS': DateTime(2027, 10, 24),
    'DGS': DateTime(2027, 7, 18),
    'Diğer': null,
  };

  // Günün notu: ana sayfada ve karşılama ekranında gösterilen kısa cümleler.
  // Bilerek kimseye mal edilmez: doğrulanamayan alıntı ve yanlış atıf olmasın.
  static const List<String> dailyNotes = [
    'Bugün tek bir konuyu gerçekten anlamak, on konuyu yarım bırakmaktan iyidir.',
    'Yanlış yaptığın soru, sınavdan önce yakaladığın bir hatadır.',
    'Her gün biraz çalışmak, arada bir çok çalışmaktan daha kalıcıdır.',
    'Takıldığın soruya bir kez daha bak; ikinci bakış çoğu zaman yeter.',
    'Önce sıradaki soru. Gerisi, sırası gelince.',
    'Bir konuyu kendine anlatabiliyorsan, onu öğrenmişsindir.',
    'Tekrar etmediğin bilgi uzun süre seninle kalmaz.',
    'Mola vermek de çalışmanın bir parçasıdır.',
    'En çok, zorlandığın sorulardan öğrenirsin.',
    'Sınava kalan her gün, küçük bir adım için yeterlidir.',
  ];
}
