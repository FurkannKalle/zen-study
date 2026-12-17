import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants.dart';
import '../../core/responsive.dart';
import '../../providers/question_provider.dart';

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

/// Seri yalnızca okunur (ana sayfa checkStreak ile günceller ve kutlar);
/// son giriş dünden eskiyse seri kopmuştur, gösterilmez
int readableStreak(int storedStreak, String? lastLoginIso, DateTime now) {
  if (lastLoginIso == null) return 0;
  final last = DateTime.tryParse(lastLoginIso);
  if (last == null) return 0;
  final today = DateTime(now.year, now.month, now.day);
  final gap = today.difference(DateTime(last.year, last.month, last.day)).inDays;
  return gap <= 1 ? storedStreak : 0;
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

  int _streak = 0;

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
      if (MediaQuery.of(context).disableAnimations) {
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
      final streak = readableStreak(prefs.getInt('currentStreak') ?? 0, prefs.getString('lastLoginDate'), DateTime.now());
      await prefs.setString(kLastWelcomeDatePref, _dayKey(DateTime.now()));
      if (mounted) setState(() => _streak = streak);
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

  void _goNext() {
    if (_leaving) return;
    _leaving = true;
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 400),
      pageBuilder: (context, animation, secondaryAnimation) => widget.next,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: animation, child: child),
    ));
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
        duration: const Duration(milliseconds: 450),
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
    final quotes = AppConstants.dailyNotes;
    final dayOfYear = now.difference(DateTime(now.year)).inDays;
    final quote = quotes[dayOfYear % quotes.length];
    final dueCount = provider.dueQuestions.length;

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
              duration: const Duration(milliseconds: 1000),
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
            Icon(Icons.spa, size: 96, color: colorScheme.primary),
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
        if (_streak > 0)
          _pill(context, Icons.local_fire_department, Colors.amber, 'Serin $_streak gün'),
        if (!provider.isLoading)
          _pill(
            context,
            Icons.style_outlined,
            colorScheme.primary,
            dueCount > 0 ? 'Bugün $dueCount tekrar var' : 'Bugün tekrar yok',
          ),
      ],
    );
    final quoteText = Text(
      quote,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 15,
        fontStyle: FontStyle.italic,
        height: 1.5,
        color: onSurface.withValues(alpha: 0.75),
      ),
    );
    final startButton = ElevatedButton(
      onPressed: () {
        HapticFeedback.lightImpact();
        _goNext();
      },
      style: ElevatedButton.styleFrom(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
      ),
      child: const Text('Başla', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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
                              quoteText,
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
                        quoteText,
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

  Widget _pill(BuildContext context, IconData icon, Color iconColor, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: iconColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: TextStyle(fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}
