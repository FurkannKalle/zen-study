import 'package:flutter/material.dart';

class AppConstants {
  static const String appName = 'Zen Studyo';

  // Zen Theme Colors
  static const Color backgroundZen = Color(0xFFF9F6F0); // Warm Oat / Beige
  static const Color cardColor = Color(0xFFFFFFFF); // Off-white / Pure white for cards
  
  // Accents (Nature & Coffee Shop)
  static const Color primaryAccent = Color(0xFF2E5C40); // Forest Green
  static const Color secondaryAccent = Color(0xFF8A9A5B); // Sage Green
  
  // Feedback Colors (Swipe logic - Organic)
  static const Color easyColor = Color(0xFF5E8C61); // Leaf Green (Right swipe - Kolay)
  static const Color mediumColor = Color(0xFFC69C6D); // Earth / Mustard (Up swipe - Orta)
  static const Color hardColor = Color(0xFFD96C4A); // Terracotta (Left swipe - Zor)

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
  
  // Sınav Tahmini Tarihleri (2027)
  static final Map<String, DateTime?> examDates = {
    'YKS': DateTime(2027, 6, 19),
    'LGS': DateTime(2027, 6, 6),
    'KPSS': DateTime(2027, 7, 18),
    'AGS': DateTime(2027, 5, 15),
    'ALES': DateTime(2027, 4, 18),
    'YDS': DateTime(2027, 4, 10),
    'TUS': DateTime(2027, 3, 22),
    'DUS': DateTime(2027, 5, 20),
    'DGS': DateTime(2027, 6, 30),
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
