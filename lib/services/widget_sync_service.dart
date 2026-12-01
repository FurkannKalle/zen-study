import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../models/question_model.dart';

/// Widget'a giden soru verisi. Sayı yerine ham zamanlar gönderilir: Kotlin tarafı
/// (ZenWidgetProvider) her güncellemede (en az 30 dk'da bir) bekleyen tekrarları ve sınava
/// kalan günü kendisi hesaplar, böylece uygulama açılmasa da widget güncel kalır.
///   review_times: arşivde olmayan soruların tekrar zamanları (epoch ms, JSON dizi, sıralı)
///   exam_date:    sınav günü (yyyy-MM-dd) ya da tarih yoksa boş
Map<String, String> questionWidgetData(Iterable<Question> questions, DateTime? examDate) {
  final times = questions
      .where((q) => q.isLearned == 0)
      .map((q) => DateTime.tryParse(q.nextReviewDate)?.millisecondsSinceEpoch)
      .whereType<int>()
      .toList()
    ..sort();
  return {
    'review_times': json.encode(times),
    'exam_date': examDate == null ? '' : DateTime(examDate.year, examDate.month, examDate.day).toIso8601String().substring(0, 10),
  };
}

class WidgetSyncService {
  WidgetSyncService._();

  static String? _lastPushed;

  /// Seçili sınavın soruları ve tarihi; veri değişmediyse widget'a yeniden yazılmaz
  static Future<void> pushQuestionData(Iterable<Question> questions, DateTime? examDate) async {
    final data = questionWidgetData(questions, examDate);
    final signature = '${data['review_times']}|${data['exam_date']}';
    if (signature == _lastPushed) return;
    _lastPushed = signature;
    try {
      for (final entry in data.entries) {
        await HomeWidget.saveWidgetData<String>(entry.key, entry.value);
      }
      await HomeWidget.updateWidget(name: 'ZenWidgetProvider', iOSName: 'ZenWidget');
    } catch (e, stack) {
      _lastPushed = null; // bir sonraki değişiklikte yeniden denensin
      Sentry.captureException(e, stackTrace: stack);
    }
  }

  @visibleForTesting
  static void resetForTest() => _lastPushed = null;
}
