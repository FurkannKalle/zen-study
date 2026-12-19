import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/core/app_colors.dart';
import 'package:soru_takip_uygulamasi/providers/theme_provider.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({})); // ThemeProvider tercihi okur

  for (final dark in [false, true]) {
    final name = dark ? 'koyu' : 'açık';
    final colors = dark ? AppColors.dark : AppColors.light;
    ThemeData theme() => dark ? ThemeProvider().darkTheme : ThemeProvider().lightTheme;

    test('$name tema: zorluk ve seri renkleri kartta, sayfada ve kendi soluk zemininde okunur', () {
      final surfaces = [theme().cardColor, theme().scaffoldBackgroundColor];
      for (final color in [colors.hard, colors.medium, colors.easy, colors.streak]) {
        for (final surface in surfaces) {
          expect(contrast(color, surface), greaterThanOrEqualTo(4.5), reason: '$color / $surface');
          final tint = Color.alphaBlend(color.withValues(alpha: 0.12), surface);
          expect(contrast(color, tint), greaterThanOrEqualTo(4.5), reason: '$color / soluk zemin');
        }
      }
      // Kaydırma etiketi
      for (final color in [colors.hard, colors.medium, colors.easy]) {
        expect(contrast(colors.onDifficulty, color), greaterThanOrEqualTo(4.5), reason: '$color üstünde yazı');
      }
    });

    test('$name tema: grafik dilimleri karttan ayrışır', () {
      for (final color in [...colors.chart, colors.chartOther]) {
        expect(contrast(color, theme().cardColor), greaterThanOrEqualTo(3.0), reason: '$color');
      }
    });

    test('$name tema: ikincil yazı ve dolgulu düğme okunur', () {
      final scheme = theme().colorScheme;
      for (final surface in [theme().cardColor, theme().scaffoldBackgroundColor, scheme.surfaceContainerHighest]) {
        expect(contrast(scheme.onSurfaceVariant, surface), greaterThanOrEqualTo(4.5), reason: '$surface');
        expect(contrast(scheme.primary, surface), greaterThanOrEqualTo(4.5), reason: 'primary / $surface');
      }
      expect(contrast(scheme.onPrimary, scheme.primary), greaterThanOrEqualTo(4.5));
      expect(contrast(scheme.onSecondaryContainer, scheme.secondaryContainer), greaterThanOrEqualTo(4.5));
      expect(contrast(scheme.inversePrimary, scheme.inverseSurface), greaterThanOrEqualTo(4.5)); // "Geri al"
      // Bugün kartındaki küçük yazı: onPrimary'nin %85'i
      final faded = Color.alphaBlend(scheme.onPrimary.withValues(alpha: 0.85), scheme.primary);
      expect(contrast(faded, scheme.primary), greaterThanOrEqualTo(4.5));
    });
  }
}
