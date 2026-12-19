import 'package:flutter/material.dart';

/// ColorScheme'de karşılığı olmayan anlam renkleri (zorluk, seri, grafik). Her ton temaya göre ayrı
/// seçildi: kart, sayfa zemini ve kendi soluk zemini üstünde yazı olarak da en az 4,5:1 okunur
/// (test/app_colors_test.dart). Önceki tek tonlu renkler açık temada 1,5–3:1'e düşüyordu.
class AppColors {
  final Color hard;
  final Color medium;
  final Color easy;

  /// Zorluk renginin üstüne yazılan metin (kaydırma etiketi)
  final Color onDifficulty;

  /// Seri alevi
  final Color streak;

  /// Grafik dilimleri, sabit sırayla; altıncı kalem "Diğer" ([chartOther])
  final List<Color> chart;
  final Color chartOther;

  const AppColors._({
    required this.hard,
    required this.medium,
    required this.easy,
    required this.onDifficulty,
    required this.streak,
    required this.chart,
    required this.chartOther,
  });

  static const AppColors light = AppColors._(
    hard: Color(0xFFA84226), // Terakota
    medium: Color(0xFF7F551B), // Toprak
    easy: Color(0xFF376B3C), // Yaprak
    onDifficulty: Colors.white,
    streak: Color(0xFF8A5200), // Kehribar
    // Yan yana dilimler renk körlüğünde de ayrışır (önceki altı yeşil tondan ikisi 1,05:1 idi)
    chart: [Color(0xFF2E7D4F), Color(0xFF4A7FC1), Color(0xFFBF6A22), Color(0xFF8B57A5), Color(0xFFA8801A)],
    chartOther: Color(0xFF8C948A),
  );

  static const AppColors dark = AppColors._(
    hard: Color(0xFFEF9A7E),
    medium: Color(0xFFDDB883),
    easy: Color(0xFF8CC492),
    onDifficulty: Color(0xFF0F1F16),
    streak: Color(0xFFF0BC55),
    chart: [Color(0xFF4FAE7B), Color(0xFF5C93DB), Color(0xFFD0802F), Color(0xFFB072C6), Color(0xFFA99230)],
    chartOther: Color(0xFF7E8F84),
  );

  static AppColors of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? dark : light;

  /// 0 = Zor, 1 = Orta, 2 = Kolay
  Color difficulty(int value) => switch (value) { 0 => hard, 1 => medium, _ => easy };
}
