import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/app_colors.dart';
import '../../core/constants.dart';
import '../../core/motion.dart';
import '../../core/responsive.dart';
import '../../models/question_model.dart';
import '../../providers/question_provider.dart';
import '../../providers/streak_provider.dart';
import '../../providers/theme_provider.dart';
import '../../widgets/app_card.dart';
import '../../widgets/settings_button.dart';
import '../../widgets/streak_pill.dart';
import '../add_question/add_question_page.dart';
import '../exam/exam_builder_page.dart';
import '../review/review_page.dart';

/// Bugün sekmesi. Sıra önem sırasıdır: bekleyen tekrar, haftalık özet ve seri, sonra deneme.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// Bekleyen sorulardan ilk kaçı gösterilir; gerisi "Tümünü göster" ile açılır ki uzun liste
  /// sayfanın geri kalanını erişilmez yapmasın
  static const int _duePreviewCount = 3;

  late final QuestionProvider _questions;
  int _seenLoadCount = 0;
  bool _storedStreakShown = false;
  bool _showAllDue = false;

  @override
  void initState() {
    super.initState();
    _questions = context.read<QuestionProvider>();
    _questions.addListener(_refreshStreak);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshStreak());
  }

  @override
  void dispose() {
    _questions.removeListener(_refreshStreak);
    super.dispose();
  }

  /// Seri, sorular her tam okunduğunda bir kez hesaplanır (kaçırılan günlerde bekleyen tekrar var mıydı)
  void _refreshStreak() {
    if (!mounted) return;
    final streak = context.read<StreakProvider>();
    if (_questions.loadCount != _seenLoadCount) {
      _seenLoadCount = _questions.loadCount;
      streak.refresh(_questions.earliestReview);
    } else if (_questions.loadFailed && _seenLoadCount == 0 && !_storedStreakShown) {
      // Sorular okunamadan seri hesaplanmaz: bekleyen tekrar yok sanılıp kaçırılan günler affedilirdi
      _storedStreakShown = true;
      streak.showStored();
    }
  }

  void _openAddQuestion() {
    HapticFeedback.lightImpact();
    Navigator.push(context, MaterialPageRoute(builder: (context) => const AddQuestionPage()));
  }

  void _openReview(List<Question> questions) {
    Navigator.push(context, MaterialPageRoute(builder: (context) => ReviewPage(questions: questions)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bugün'),
        actions: [
          Consumer<ThemeProvider>(
            builder: (context, themeProvider, child) {
              // Görünen temaya göre (Sistem modunda da doğru ikon gösterilir)
              final brightness = Theme.of(context).brightness;
              final isDark = brightness == Brightness.dark;
              return IconButton(
                tooltip: isDark ? 'Açık temaya geç' : 'Koyu temaya geç',
                icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  themeProvider.toggleFrom(brightness);
                },
              );
            },
          ),
          const SettingsButton(),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Consumer<QuestionProvider>(
          builder: (context, provider, child) {
            // Spinner yalnızca gösterilecek veri yokken; arka plan yenilemesinde sayfa ve kaydırma konumu korunur
            if (provider.isLoading && provider.dueQuestions.isEmpty && provider.allQuestions.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            final due = provider.dueQuestions;
            final visibleDue = _showAllDue ? due.length : due.length.clamp(0, _duePreviewCount);
            // Tablette kartlar ortada, okunaklı genişlikte
            return LayoutBuilder(builder: (context, constraints) {
              final inset = centeredInsets(context, constraints.maxWidth);
              Widget section(Widget child, {double top = 16}) => SliverPadding(
                    padding: inset.copyWith(top: top),
                    sliver: SliverToBoxAdapter(child: child),
                  );
              return CustomScrollView(
                slivers: [
                  if (_countdownText(provider) case final countdown?) section(_buildCountdown(context, countdown), top: 0),
                  section(_animatedTodayCard(context, provider), top: 12),
                  if (due.isNotEmpty) ...[
                    section(Text('Bekleyen Sorular', style: Theme.of(context).textTheme.titleMedium), top: 24),
                    SliverPadding(
                      padding: inset.copyWith(top: 12),
                      sliver: SliverList.separated(
                        itemCount: visibleDue,
                        separatorBuilder: (context, index) => const SizedBox(height: 8),
                        itemBuilder: (context, index) => _buildQuestionCard(context, due[index]),
                      ),
                    ),
                    if (due.length > _duePreviewCount)
                      section(
                        Center(
                          child: TextButton(
                            onPressed: () => setState(() => _showAllDue = !_showAllDue),
                            child: Text(_showAllDue ? 'Daha az göster' : 'Tümünü göster (${due.length})'),
                          ),
                        ),
                        top: 4,
                      ),
                  ],
                  section(_buildWeekCard(context, hasDue: due.isNotEmpty), top: due.isEmpty ? 16 : 20),
                  section(_buildExamCard(context, provider)),
                  section(
                    Text(
                      dailyNoteFor(DateTime.now()),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, height: 1.45, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                    top: 24,
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              );
            });
          },
        ),
      ),
      // "Soru ekle" burada yüzen düğme değil, gezinme çubuğunda (MainLayout): yüzen düğme
      // telefonda kaydırılan kartların yazısını örtüyordu
    );
  }

  /// "YKS sınavına 183 gün"; sınav günü, sonrası ve tarihi olmayan sınavlarda gizli
  String? _countdownText(QuestionProvider provider) {
    final daysLeft = daysUntil(provider.examDate, DateTime.now());
    if (provider.selectedExam == null || daysLeft == null || daysLeft <= 0) return null;
    return '${examCountdownLabel(provider.selectedExam)} $daysLeft gün';
  }

  Widget _buildCountdown(BuildContext context, String text) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      children: [
        Icon(Icons.event_outlined, size: 18, color: color),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  /// Kart türü değişince (ör. son tekrar bitti) kartlar solarak yer değiştirir, boy farkı kayarak kapanır
  Widget _animatedTodayCard(BuildContext context, QuestionProvider provider) {
    final duration = motion(context, const Duration(milliseconds: 300));
    final switcher = AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      child: _buildTodayCard(context, provider),
    );
    // AnimatedSize sıfır süreyle yerleşim sırasında kendini yeniden kirletir (debug'da hata);
    // animasyonlar kapalıyken boy zaten anında değişir
    if (duration == Duration.zero) return switcher;
    return AnimatedSize(
      duration: duration,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: switcher,
    );
  }

  /// Sayfanın tek ana kartı: bekleyen tekrar, biten gün, boş kütüphane ya da yükleme hatası
  Widget _buildTodayCard(BuildContext context, QuestionProvider provider) {
    final due = provider.dueQuestions;
    if (due.isNotEmpty) return _buildDueCard(context, due);
    if (provider.loadFailed && provider.allQuestions.isEmpty) {
      return _buildMessageCard(
        context,
        icon: Icons.sync_problem,
        title: 'Soruların şu an yüklenemedi',
        body: 'Soruların telefonunda duruyor. Yeniden okumayı deneyebilirsin.',
        action: OutlinedButton.icon(
          onPressed: provider.isLoading ? null : provider.retryLoad,
          icon: const Icon(Icons.refresh),
          label: const Text('Tekrar dene'),
        ),
      );
    }
    if (provider.allQuestions.isEmpty) {
      return _buildMessageCard(
        context,
        icon: Icons.add_a_photo_outlined,
        title: 'Henüz soru eklemedin',
        body: 'Yapamadığın bir sorunun fotoğrafını çekerek başla. Tekrar zamanı gelince burada görünür.',
        action: FilledButton(onPressed: _openAddQuestion, child: const Text('İlk sorunu ekle')),
      );
    }
    return _buildMessageCard(
      context,
      icon: Icons.check_circle_outline,
      title: 'Bugünlük tekrarların bitti',
      body: 'Yeni tekrarlar zamanı gelince burada görünür.',
    );
  }

  Widget _buildDueCard(BuildContext context, List<Question> due) {
    final colorScheme = Theme.of(context).colorScheme;
    return AppCard(
      key: const ValueKey('due'), // sayı değişince değil, kart türü değişince geçiş olur
      color: colorScheme.primary,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bugün tekrar edilecek',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: colorScheme.onPrimary.withValues(alpha: 0.85)),
                ),
                const SizedBox(height: 2),
                // Büyük yazı boyutunda düğmeyi itmesin
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${due.length} soru',
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colorScheme.onPrimary, foregroundColor: colorScheme.primary),
            onPressed: () => _openReview(due),
            child: const Text('Başla'),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageCard(BuildContext context, {required IconData icon, required String title, required String body, Widget? action}) {
    final theme = Theme.of(context);
    return AppCard(
      key: ValueKey(title),
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 28, color: theme.colorScheme.primary),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(body, style: TextStyle(fontSize: 14, height: 1.4, color: theme.colorScheme.onSurfaceVariant)),
                if (action != null) ...[const SizedBox(height: 16), action],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Kuralı da anlatır: seriyi yalnızca tekrar ya da tamamlanan odak seansı uzatır
  String _streakText(StreakProvider streak, {required bool hasDue}) {
    if (streak.activeToday) return 'Bugün seriye eklendi.';
    if (streak.currentStreak == 0) return 'Bir tekrar yap ya da bir odak seansı bitir, serin başlasın.';
    if (hasDue) return 'Bugün bir tekrar ya da odak seansı serini uzatır.';
    return 'Bugün bekleyen tekrarın yok, serin korunuyor.';
  }

  Widget _buildWeekCard(BuildContext context, {required bool hasDue}) {
    final theme = Theme.of(context);
    return Consumer<StreakProvider>(
      builder: (context, streak, child) => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                // Büyük sistem yazı boyutunda başlık alt satıra geçsin, seri rozeti kartın dışına itilmesin
                Expanded(child: Text('Bu Hafta', style: theme.textTheme.titleMedium)),
                if (streak.currentStreak > 0) ...[
                  const SizedBox(width: 12),
                  StreakPill('${streak.currentStreak} gün'),
                ],
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _streakText(streak, hasDue: hasDue),
              style: TextStyle(fontSize: 13, height: 1.35, color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: streak.getWeeklyActivity(),
              builder: (context, snapshot) => Row(
                children: [
                  for (final day in snapshot.data ?? _weeklySkeleton)
                    Expanded(child: _buildWeekDay(context, day, placeholder: snapshot.data == null)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWeekDay(BuildContext context, Map<String, dynamic> day, {required bool placeholder}) {
    final colorScheme = Theme.of(context).colorScheme;
    final isToday = day['isToday'] as bool;
    final count = day['count'] as int;
    final active = count > 0 || day['focus'] as bool;
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            day['dayName'] as String,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isToday ? FontWeight.bold : FontWeight.w500,
              color: isToday ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 6),
        _WeekDayDot(active: active, isToday: isToday, placeholder: placeholder),
        const SizedBox(height: 6),
        // Yalnızca odak seansı yapılan gün de seriye sayılır; neden işaretli olduğu görünsün
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            count > 0 ? '$count' : (active ? 'odak' : '-'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: active ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  // Haftalık veriler yüklenene kadar gösterilen yer tutucu (aynı yükseklik, aktivite yok)
  static final List<Map<String, dynamic>> _weeklySkeleton = [
    for (final name in ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'])
      {'dayName': name, 'count': 0, 'focus': false, 'isToday': false},
  ];

  Widget _buildExamCard(BuildContext context, QuestionProvider provider) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final ready = provider.allQuestions.where((q) => q.isLearned == 0).length;
    return AppCard(
      onTap: () {
        if (provider.allQuestions.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Deneme oluşturmak için önce kütüphanene soru ekle.')),
          );
        } else {
          Navigator.push(context, MaterialPageRoute(builder: (context) => const ExamBuilderPage()));
        }
      },
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: colorScheme.secondaryContainer, borderRadius: BorderRadius.circular(12)),
            child: Icon(Icons.description_outlined, color: colorScheme.onSecondaryContainer),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Deneme Oluştur', style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  ready > 0 ? '$ready sorundan yazdırılabilir bir deneme hazırla.' : 'Sorularından yazdırılabilir bir deneme hazırla.',
                  style: TextStyle(fontSize: 13, height: 1.35, color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }

  /// Son tekrardaki zorluk: aralık 1 gün = Zor, 3 = Orta, 7+ = Kolay (bkz. nextReviewInterval); hiç tekrar edilmediyse Yeni
  ({String label, Color color}) _difficultyOf(Question question, BuildContext context) {
    final colors = AppColors.of(context);
    if (question.reviewCount == 0) return (label: 'Yeni', color: Theme.of(context).colorScheme.outline);
    if (question.interval <= 1) return (label: 'Zor', color: colors.hard);
    if (question.interval <= 3) return (label: 'Orta', color: colors.medium);
    return (label: 'Kolay', color: colors.easy);
  }

  /// Bu listedeki sorular bugün ya da daha önce tekrar edilmeliydi
  String _dueText(Question question) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime.parse(question.nextReviewDate);
    final lateDays = today.difference(DateTime(due.year, due.month, due.day)).inDays;
    return lateDays <= 0 ? 'Bugün' : '$lateDays gün gecikti';
  }

  Widget _buildQuestionCard(BuildContext context, Question question) {
    final difficulty = _difficultyOf(question, context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return AppCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        isThreeLine: true, // Alt yazı iki satır: konu + zorluk/gecikme
        titleAlignment: ListTileTitleAlignment.center, // Ok işareti kartın ortasında dursun
        contentPadding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        onTap: () => _openReview([question]),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 56,
            height: 56,
            child: Image.file(
              File(question.imagePath),
              fit: BoxFit.cover,
              alignment: Alignment.topLeft, // Sorunun başı görünsün, ortası değil
              cacheWidth: 400, // OOM Koruması
              errorBuilder: (context, error, stackTrace) => ColoredBox(
                color: colorScheme.surfaceContainerHighest,
                child: Icon(Icons.image_not_supported_outlined, color: colorScheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
        title: Text(question.subject, style: theme.textTheme.titleSmall),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              question.topic,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            // Zorluk noktası + ne zamandır bekliyor: öğrenci önceliğini bir bakışta görsün
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: difficulty.color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '${difficulty.label} · ${_dueText(question)}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ],
        ),
        trailing: Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// Haftanın bir gününün dairesi. Gün etkinleşince (o günün ilk tekrarı ya da odak seansı) daire dolar
/// ve onay işareti belirir. Bu çoğunlukla tekrar ekranı açıkken olur; alttaki sayfanın animasyonları o
/// sırada durur (TickerMode kapalı), bu yüzden dolma sayfa yeniden göründüğünde oynatılır.
/// Yükleme yer tutucusundan gelen ilk veri ve günün boşalması animasyonsuzdur.
class _WeekDayDot extends StatefulWidget {
  final bool active;
  final bool isToday;
  final bool placeholder;

  const _WeekDayDot({required this.active, required this.isToday, required this.placeholder});

  @override
  State<_WeekDayDot> createState() => _WeekDayDotState();
}

class _WeekDayDotState extends State<_WeekDayDot> with SingleTickerProviderStateMixin {
  // İlk ~0,3 sn bekler: tekrar ekranı kapanırken dolma onun altında kalmasın
  static const _fillCurve = Interval(0.4, 1, curve: Curves.easeOutCubic);
  static const _checkCurve = Interval(0.55, 1, curve: Curves.easeOutBack);

  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
    value: widget.active ? 1 : 0,
  );
  bool _pending = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _playIfVisible();
  }

  @override
  void didUpdateWidget(_WeekDayDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active) return;
    if (!widget.active || oldWidget.placeholder || reduceMotion(context)) {
      _pending = false;
      _fill.value = widget.active ? 1 : 0;
    } else {
      _pending = true;
      _playIfVisible();
    }
  }

  void _playIfVisible() {
    if (_pending && TickerMode.valuesOf(context).enabled) {
      _pending = false;
      _fill.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Bekleyen dolma varken daire boş görünür; dolma oynayınca dolar
    return AnimatedBuilder(
      animation: _fill,
      builder: (context, _) {
        final fill = _pending ? 0.0 : _fillCurve.transform(_fill.value);
        final check = _pending ? 0.0 : _checkCurve.transform(_fill.value);
        return Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            // Saydamdan değil, aynı rengin saydamından başlar (ara tonlar grileşmesin)
            color: Color.lerp(colorScheme.primary.withValues(alpha: 0), colorScheme.primary, fill),
            border: Border.all(
              color: Color.lerp(widget.isToday ? colorScheme.primary : colorScheme.outlineVariant, colorScheme.primary, fill)!,
              width: 1.5,
            ),
          ),
          child: check > 0
              ? Opacity(
                  opacity: check.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: 0.6 + 0.4 * check,
                    child: Icon(Icons.check, size: 16, color: colorScheme.onPrimary),
                  ),
                )
              : null,
        );
      },
    );
  }
}
