import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/services/review_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 7, 12);

  group('shouldAskForReview', () {
    bool ask({int usageDays = 3, int timesAsked = 0, DateTime? lastAskedAt}) =>
        shouldAskForReview(usageDays: usageDays, timesAsked: timesAsked, lastAskedAt: lastAskedAt, now: now);

    test('birkaç günlük kullanımdan önce sorulmaz', () {
      expect(ask(usageDays: 0), isFalse);
      expect(ask(usageDays: 2), isFalse);
      expect(ask(usageDays: 3), isTrue);
    });

    test('en fazla 3 kez sorulur', () {
      expect(ask(timesAsked: 2, lastAskedAt: now.subtract(const Duration(days: 200))), isTrue);
      expect(ask(timesAsked: 3, lastAskedAt: now.subtract(const Duration(days: 400))), isFalse);
    });

    test('iki istek arasında en az 120 gün olur', () {
      expect(ask(timesAsked: 1, lastAskedAt: now.subtract(const Duration(days: 119))), isFalse);
      expect(ask(timesAsked: 1, lastAskedAt: now.subtract(const Duration(days: 120))), isTrue);
    });
  });

  group('ReviewService', () {
    late List<String> calls;
    late bool available;

    setUp(() {
      calls = [];
      available = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.britannio.in_app_review'),
        (call) async {
          calls.add(call.method);
          return call.method == 'isAvailable' ? available : null;
        },
      );
    });

    test('kullanım günü aynı gün bir kez sayılır', () async {
      SharedPreferences.setMockInitialValues({});
      await ReviewService.instance.recordUsageDay(DateTime(2026, 12, 1, 9));
      await ReviewService.instance.recordUsageDay(DateTime(2026, 12, 1, 22));
      await ReviewService.instance.recordUsageDay(DateTime(2026, 12, 2, 8));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(ReviewService.usageDaysKey), 2);
    });

    test('yeterli kullanım yoksa pencere istenmez', () async {
      SharedPreferences.setMockInitialValues({ReviewService.usageDaysKey: 1});
      await ReviewService.instance.maybeAskForReview();
      expect(calls, isNot(contains('requestReview')));
    });

    test('istenince sayılır, 120 gün dolmadan tekrar istenmez, sonra yine istenir', () async {
      SharedPreferences.setMockInitialValues({ReviewService.usageDaysKey: 5});
      await ReviewService.instance.maybeAskForReview();
      expect(calls.where((c) => c == 'requestReview'), hasLength(1));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(ReviewService.promptCountKey), 1);
      expect(prefs.getString(ReviewService.lastPromptKey), isNotNull);

      await ReviewService.instance.maybeAskForReview();
      expect(calls.where((c) => c == 'requestReview'), hasLength(1));

      final longAgo = DateTime.now().subtract(const Duration(days: 121)).toIso8601String();
      await prefs.setString(ReviewService.lastPromptKey, longAgo);
      await ReviewService.instance.maybeAskForReview();
      expect(calls.where((c) => c == 'requestReview'), hasLength(2));
      expect(prefs.getInt(ReviewService.promptCountKey), 2);
    });

    test('üç kez sorulduysa bir daha sorulmaz', () async {
      SharedPreferences.setMockInitialValues({
        ReviewService.usageDaysKey: 30,
        ReviewService.promptCountKey: 3,
        ReviewService.lastPromptKey: DateTime(2025, 1, 1).toIso8601String(),
      });
      await ReviewService.instance.maybeAskForReview();
      expect(calls, isNot(contains('requestReview')));
    });

    test('mağaza penceresi kullanılamıyorsa istek sayılmaz', () async {
      available = false;
      SharedPreferences.setMockInitialValues({ReviewService.usageDaysKey: 5});
      await ReviewService.instance.maybeAskForReview();
      expect(calls, isNot(contains('requestReview')));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(ReviewService.promptCountKey), isNull);
    });

    test('eski sürümde bir kez sorulduysa bu bir istek sayılır ve 120 gün beklenir', () async {
      SharedPreferences.setMockInitialValues({'has_asked_for_review': true, ReviewService.usageDaysKey: 10});
      await ReviewService.instance.maybeAskForReview();
      expect(calls, isNot(contains('requestReview')));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(ReviewService.promptCountKey), 1);
      expect(prefs.containsKey('has_asked_for_review'), isFalse);
    });
  });
}
