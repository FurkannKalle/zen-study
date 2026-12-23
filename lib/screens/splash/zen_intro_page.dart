import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants.dart';
import '../../core/motion.dart';
import '../../core/responsive.dart';
import '../../models/question_model.dart';
import '../../providers/question_provider.dart';
import '../../providers/streak_provider.dart' show advanceStreak;
import '../../widgets/brand_mark.dart';
import '../../widgets/streak_pill.dart';
import '../review/review_page.dart';

/// Günlük karşılamanın en son gösterildiği gün (yyyy-MM-dd)
const String kLastWelcomeDatePref = 'lastWelcomeDate';

String _dayKey(DateTime d) => d.toIso8601String().substring(0, 10);

/// Günlük karşılama bugün henüz gösterilmediyse true
bool shouldShowDailyWelcome(String? lastShownDay, DateTime now) => lastShownDay != _dayKey(now);

/// Saate göre selam
String greetingFor(DateTime now) {
  final h = now.hour;
  if (h >= 5 && h < 12) return 'Günaydın';
  if (h >= 12 && h < 18) return 'İyi günler';
  if (h >= 18 && h < 23) return 'İyi akşamlar';
  return 'İyi geceler';
}

/// Karşılamada gösterilecek seri: kayıtlı değere arada kaçırılan günler işlenir. Yalnızca okunur;
/// kaydı ana sayfa sorular yüklenince günceller ([StreakProvider.refresh]).
int readableStreak(int storedStreak, String? lastDayIso, DateTime now, {DateTime? earliestDue}) {
  final lastDay = DateTime.tryParse(lastDayIso ?? '');
  if (lastDay == null) return 0;
  return advanceStreak(streak: storedStreak, lastDay: lastDay, activeDays: const {}, earliestDue: earliestDue, today: now).streak;
}

/// Açılış: her seferinde kısa bir "Nefes" logo animasyonu, günün ilk açılışında ek olarak
/// günlük karşılama (selam + sınava kalan gün halkası + seri + bekleyen sorular + günün sözü).
/// Yerel açılış ekranıyla aynı zemin ve logo ile başlar ki geçiş kesintisiz görünsün.
class ZenIntroPage extends StatefulWidget {
  final Widget next;
  final bool showDailyWelcome;

  const ZenIntroPage({super.key, required this.next, required this.showDailyWelcome});

  @override
  State<ZenIntroPage> createState() => _ZenIntroPageState();
}

class _ZenIntroPageState extends State<ZenIntroPage> with SingleTickerProviderStateMixin {
  // Yerel açılış ekranıyla aynı renkler (pubspec.yaml -> flutter_native_splash)
  static const Color _splashLight = Color(0xFFF4F1EA);
  static const Color _splashDark = Color(0xFF0F1F16);

  late final AnimationController _breath;
  late final Animation<double> _scale;
  bool _showWelcome = false;
  bool _leaving = false;

  int _storedStreak = 0;
  String? _streakDay;

  @override
  void initState() {
    super.initState();
    _breath = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
    // Tek bir nefes: hafifçe büyür, yerine oturur
    _scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.92, end: 1.06).chain(CurveTween(curve: Curves.easeOut)), weight: 55),
      TweenSequenceItem(tween: Tween(begin: 1.06, end: 1.0).chain(CurveTween(curve: Curves.easeInOut)), weight: 45),
    ]).animate(_breath);

    if (widget.showDailyWelcome) _loadWelcomeData();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // "Animasyonları azalt" açıksa nefes oynatılmaz
      if (reduceMotion(context)) {
        _afterBreath();
      } else {
        _breath.forward().whenComplete(_afterBreath);
      }
    });
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  Future<void> _loadWelcomeData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final streak = prefs.getInt('currentStreak') ?? 0;
      final streakDay = prefs.getString('lastLoginDate');
      await prefs.setString(kLastWelcomeDatePref, _dayKey(DateTime.now()));
      if (mounted) {
        setState(() {
          _storedStreak = streak;
          _streakDay = streakDay;
        });
      }
    } catch (_) {
      // Karşılama verisi okunamazsa seri rozeti gösterilmez; akış etkilenmez
    }
  }

  void _afterBreath() {
    if (!mounted || _leaving) return;
    if (widget.showDailyWelcome && !_showWelcome) {
      setState(() => _showWelcome = true);
    } else {
      _goNext();
    }
  }

  /// [review] verilirse ana ekranın üstünde doğrudan bugünün tekrarı açılır (geri dönünce ana ekran)
  void _goNext({List<Question>? review}) {
    if (_leaving) return;
    _leaving = true;
    final navigator = Navigator.of(context);
    navigator.pushReplacement(PageRouteBuilder(
      transitionDuration: motion(context, const Duration(milliseconds: 400)),
      pageBuilder: (context, animation, secondaryAnimation) => widget.next,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: animation, child: child),
    ));
    if (review != null) navigator.push(MaterialPageRoute(builder: (_) => ReviewPage(questions: review)));
  }

  /// Dokununca: nefes sürüyorsa atla; karşılamadaysa uygulamaya geç
  void _onTap() {
    if (_showWelcome) {
      HapticFeedback.lightImpact();
      _goNext();
    } else {
      _breath.stop();
      _afterBreath();
    }
  }

  @override
  Widget build(BuildContext context) {
    final platformDark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final splashBg = platformDark ? _splashDark : _splashLight;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _onTap,
      child: AnimatedSwitcher(
        duration: motion(context, const Duration(milliseconds: 450)),
        child: _showWelcome
            ? _buildWelcome(context)
            : Scaffold(
                key: const ValueKey('breath'),
                backgroundColor: splashBg,
                body: Center(
                  child: ScaleTransition(
                    scale: _scale,
                    // Yerel açılış ekranıyla aynı görsel ve boy (240 dp tuval, işaret ~120 dp; pubspec.yaml)
                    child: Image.asset(
                      platformDark ? 'assets/splash_logo_dark.png' : 'assets/splash_logo.png',
                      width: 240,
                      height: 240,
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildWelcome(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final onSurface = colorScheme.onSurface;
    final now = DateTime.now();
    final provider = context.watch<QuestionProvider>();
    final exam = provider.selectedExam;
    final daysLeft = daysUntil(provider.examDate, now);
    final due = provider.dueQuestions;
    final streak = readableStreak(_storedStreak, _streakDay, now, earliestDue: provider.earliestReview);

    final greeting = Text(
      greetingFor(now),
      style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: onSurface),
    );
    // Sınava kalan gün halkası (tarihi olmayan sınavlarda yaprak)
    final ring = SizedBox(
      width: 180,
      height: 180,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (daysLeft != null)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: (1 - daysLeft / 365).clamp(0.02, 1.0)),
              duration: motion(context, const Duration(milliseconds: 1000)),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => SizedBox.expand(
                child: CircularProgressIndicator(
                  value: value,
                  strokeWidth: 8,
                  strokeCap: StrokeCap.round,
                  color: colorScheme.primary,
                  backgroundColor: colorScheme.primary.withValues(alpha: 0.12),
                ),
              ),
            ),
          if (daysLeft != null)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$daysLeft',
                  style: TextStyle(
                    fontSize: 44,
                    fontWeight: FontWeight.bold,
                    color: onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  'gün kaldı',
                  style: TextStyle(fontSize: 14, color: onSurface.withValues(alpha: 0.75)),
                ),
              ],
            )
          else
            const BrandMark(size: 120),
        ],
      ),
    );
    final ringWithLabel = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ring,
        if (daysLeft != null) ...[
          const SizedBox(height: 12),
          Text(
            examCountdownLabel(exam),
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: onSurface.withValues(alpha: 0.8)),
          ),
        ],
      ],
    );
    final pills = Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 12,
      children: [
        // Sorular yüklenmeden serinin sürüp sürmediği bilinmez
        if (streak > 0 && !provider.isLoading) StreakPill('Serin $streak gün'),
        if (!provider.isLoading) _duePill(context, due.isEmpty ? 'Bugün tekrar yok' : 'Bugün ${due.length} tekrar var'),
      ],
    );
    final noteText = Text(
      dailyNoteFor(now),
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 15, height: 1.5, color: onSurface.withValues(alpha: 0.75)),
    );
    void start({List<Question>? review}) {
      HapticFeedback.lightImpact();
      _goNext(review: review);
    }

    // Bekleyen tekrar varsa ana düğme doğrudan ona götürür (önceden "Başla" yalnızca ana sayfayı açıyordu)
    final startButton = due.isEmpty
        ? FilledButton(onPressed: start, child: const Text('Başla'))
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(onPressed: () => start(review: due), child: const Text('Tekrara başla')),
              const SizedBox(height: 4),
              TextButton(onPressed: start, child: const Text('Ana sayfaya geç')),
            ],
          );

    return Scaffold(
      key: const ValueKey('welcome'),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final area = constraints.biggest;
            // Yatay telefonda halka solda, yazılar ve düğme sağda: alt alta "Başla" ekranın dışında kalıyordu
            final Widget content = isWideLandscape(area) && isShortHeight(area)
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ringWithLabel,
                      const SizedBox(width: 48),
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              greeting,
                              const SizedBox(height: 20),
                              pills,
                              const SizedBox(height: 20),
                              noteText,
                              const SizedBox(height: 24),
                              startButton,
                            ],
                          ),
                        ),
                      ),
                    ],
                  )
                // Tablette günün notu ekran boyu tek satıra yayılmasın
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        greeting,
                        const SizedBox(height: 32),
                        ringWithLabel,
                        const SizedBox(height: 28),
                        pills,
                        const SizedBox(height: 32),
                        noteText,
                        const SizedBox(height: 40),
                        startButton,
                      ],
                    ),
                  );
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight - 48),
                child: Center(child: content),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _duePill(BuildContext context, String text) {
    final color = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: ShapeDecoration(color: color.withValues(alpha: 0.1), shape: const StadiumBorder()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.style_outlined, size: 18, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}
