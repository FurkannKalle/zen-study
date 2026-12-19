import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soru_takip_uygulamasi/providers/streak_provider.dart';
import 'package:soru_takip_uygulamasi/services/stats_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('advanceStreak', () {
    final today = DateTime(2026, 10, 14);
    DateTime day(int d) => DateTime(2026, 10, d);

    ({int streak, DateTime lastDay}) run({
      int streak = 5,
      DateTime? lastDay,
      Set<DateTime> active = const {},
      DateTime? due,
    }) =>
        advanceStreak(streak: streak, lastDay: lastDay ?? day(13), activeDays: active, earliestDue: due, today: today);

    test('bugün tekrar ya da odak yapıldıysa bir uzar', () {
      expect(run(active: {today}), (streak: 6, lastDay: today));
    });

    test('bugün henüz bir şey yapılmadıysa seri durur, gün kapanmaz', () {
      expect(run(due: day(10)), (streak: 5, lastDay: day(13)));
    });

    test('bekleyen tekrar varken boş geçen gün sıfırlar', () {
      expect(run(lastDay: day(12), due: day(12)), (streak: 0, lastDay: day(13)));
    });

    test('bekleyen tekrar yokken boş geçen günler bozmaz', () {
      expect(run(lastDay: day(9)), (streak: 5, lastDay: day(13)));
      // Tekrarın zamanı ancak bugün geldi: dün yapılacak bir şey yoktu
      expect(run(lastDay: day(9), due: today), (streak: 5, lastDay: day(13)));
    });

    test('tekrar gün içinde beliren soru o günü kaçırılmış saydırmaz', () {
      expect(run(lastDay: day(12), due: DateTime(2026, 10, 13, 23)).streak, 5);
    });

    test('sıfırlandıktan sonra bugünkü etkinlikle yeniden başlar', () {
      expect(run(lastDay: day(10), due: day(8), active: {today}), (streak: 1, lastDay: today));
    });

    test('aradaki etkin günler sayılır', () {
      expect(run(lastDay: day(11), active: {day(12), today}), (streak: 7, lastDay: today));
    });

    test('aynı gün ikinci kez hesaplanınca artmaz', () {
      expect(run(streak: 6, lastDay: today, active: {today}), (streak: 6, lastDay: today));
    });

    test('ilk kullanım', () {
      expect(advanceStreak(streak: 0, lastDay: null, activeDays: {}, earliestDue: null, today: today).streak, 0);
      expect(advanceStreak(streak: 0, lastDay: null, activeDays: {today}, earliestDue: null, today: today).streak, 1);
    });

    test('telefonun saati geri alındıysa seri donmaz', () {
      expect(run(lastDay: day(20)).lastDay, today);
    });
  });

  group('StreakProvider', () {
    String key(DateTime d) => d.toIso8601String().substring(0, 10);
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);

    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('home_widget'), (call) async => null);
    });

    Future<StreakProvider> load(Map<String, Object> prefs, {DateTime? due}) async {
      SharedPreferences.setMockInitialValues(prefs);
      await StatsService.instance.reload();
      final provider = StreakProvider();
      addTearDown(provider.dispose);
      await provider.refresh(due);
      return provider;
    }

    test('eski sürümden gelen seri korunur, uygulamayı açmak uzatmaz', () async {
      final provider = await load({'currentStreak': 12, 'lastLoginDate': yesterday.toIso8601String()});
      expect(provider.currentStreak, 12);
      expect(provider.activeToday, isFalse);
      expect(provider.increasedToday, isFalse);
    });

    test('ilk tekrar uzatır, ikincisi uzatmaz; geri almalar seriyi ve sayıyı düzeltir', () async {
      final provider = await load({'currentStreak': 3, 'lastLoginDate': yesterday.toIso8601String()});
      await provider.incrementDailyReview();
      expect((provider.currentStreak, provider.increasedToday), (4, true));
      await provider.incrementDailyReview();
      expect(provider.currentStreak, 4);

      await provider.undoDailyReview();
      expect((provider.currentStreak, provider.activeToday), (4, true)); // bir tekrar daha var
      await provider.undoDailyReview();
      expect((provider.currentStreak, provider.activeToday, provider.increasedToday), (3, false, false));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('currentStreak'), 3);
      expect((json.decode(prefs.getString('dailyReviews')!) as Map)[key(now)], 0);
      // Yeniden tekrar yapınca yine uzar
      await provider.incrementDailyReview();
      expect(provider.currentStreak, 4);
    });

    test('tamamlanan odak seansı da uzatır, yarıda kalan uzatmaz', () async {
      final provider = await load({'currentStreak': 3, 'lastLoginDate': yesterday.toIso8601String()});
      StatsService.instance.addSession(25, 'Fizik', false);
      await pumpEventQueue();
      expect(provider.currentStreak, 3);
      StatsService.instance.addSession(25, 'Fizik', true);
      await pumpEventQueue();
      expect(provider.currentStreak, 4);
      final week = await provider.getWeeklyActivity();
      expect(week.singleWhere((d) => d['isToday'] as bool)['focus'], isTrue);
    });

    test('eşzamanlı iki tekrar günü bir kez sayar', () async {
      final provider = await load({'currentStreak': 3, 'lastLoginDate': yesterday.toIso8601String()});
      await Future.wait([provider.incrementDailyReview(), provider.incrementDailyReview()]);
      expect(provider.currentStreak, 4);
    });

    test('sorular okunamadıysa kayıtlı seri gösterilir, değiştirilmez', () async {
      SharedPreferences.setMockInitialValues({'currentStreak': 9, 'lastLoginDate': '2026-01-01T00:00:00.000'});
      final provider = StreakProvider();
      await provider.showStored();
      expect(provider.currentStreak, 9);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('lastLoginDate'), '2026-01-01T00:00:00.000');
    });
  });
}
