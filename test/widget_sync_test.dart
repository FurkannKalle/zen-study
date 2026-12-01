import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/core/constants.dart';
import 'package:soru_takip_uygulamasi/models/question_model.dart';
import 'package:soru_takip_uygulamasi/providers/question_provider.dart';
import 'package:soru_takip_uygulamasi/services/widget_sync_service.dart';

Question q(int id, String nextReviewDate, {bool archived = false}) => Question(
      id: id,
      imagePath: '/docs/soru_$id.jpg',
      subject: 'Matematik',
      topic: 'Konu',
      exam: 'YKS',
      nextReviewDate: nextReviewDate,
      createdAt: DateTime(2026, 10, 1),
      isLearned: archived ? 1 : 0,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('questionWidgetData', () {
    test('arşivdekiler ve okunamayan tarihler atlanır; zamanlar sıralı epoch ms', () {
      final data = questionWidgetData([
        q(1, '2026-12-03T09:00:00.000'),
        q(2, '2026-12-01T20:00:00.000'),
        q(3, '2026-11-20T10:00:00.000', archived: true),
        q(4, 'bozuk'),
      ], null);
      expect(jsonDecode(data['review_times']!), [
        DateTime(2026, 12, 1, 20).millisecondsSinceEpoch,
        DateTime(2026, 12, 3, 9).millisecondsSinceEpoch,
      ]);
      expect(data['exam_date'], '');
    });

    test('sınav günü saat bilgisi olmadan yazılır', () {
      expect(questionWidgetData([], DateTime(2027, 6, 19, 15, 30))['exam_date'], '2027-06-19');
    });
  });

  group('QuestionProvider widget eşitlemesi', () {
    late List<MethodCall> calls;

    setUp(() {
      WidgetSyncService.resetForTest();
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('home_widget'), (call) async {
        calls.add(call);
        return true;
      });
    });

    Map<String, Object?> saved() => {
          for (final c in calls.where((c) => c.method == 'saveWidgetData'))
            (c.arguments as Map)['id'] as String: (c.arguments as Map)['data'],
        };

    test('liste veritabanından okunmadan widget\'a yazılmaz (yanlışlıkla "tekrar yok" demesin)', () async {
      QuestionProvider().setQuestionsForTest(all: [q(1, '2026-12-01T20:00:00.000')]);
      await pumpEventQueue();
      expect(calls, isEmpty);
    });

    test('yüklenince seçili sınavın tekrar zamanları ve tarihi yazılır, widget yenilenir; aynı veri tekrar yazılmaz', () async {
      SharedPreferences.setMockInitialValues({'selectedExam': 'YKS'});
      final provider = QuestionProvider();
      await provider.loadUserExam();
      provider.setQuestionsForTest(all: [q(1, '2026-12-01T20:00:00.000')], loaded: true);
      await pumpEventQueue();

      expect(saved(), {
        'review_times': jsonEncode([DateTime(2026, 12, 1, 20).millisecondsSinceEpoch]),
        'exam_date': AppConstants.examDates['YKS']!.toIso8601String().substring(0, 10),
      });
      expect(calls.last.method, 'updateWidget');

      calls.clear();
      provider.setFilter('Matematik'); // listeyi değiştirmeyen bir bildirim
      await pumpEventQueue();
      expect(calls, isEmpty);
    });

    test('"Diğer" sınavının tarihi değişince widget güncellenir', () async {
      SharedPreferences.setMockInitialValues({'selectedExam': 'Diğer'});
      final provider = QuestionProvider();
      await provider.loadUserExam();
      provider.setQuestionsForTest(all: [], loaded: true);
      await pumpEventQueue();
      expect(saved()['exam_date'], '');

      calls.clear();
      await provider.saveCustomExamDate(DateTime(2027, 3, 1));
      await pumpEventQueue();
      expect(saved()['exam_date'], '2027-03-01');
    });
  });
}
