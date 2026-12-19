import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:confetti/confetti.dart';
import 'package:provider/provider.dart';
import '../../core/app_colors.dart';
import '../../core/responsive.dart';
import '../../core/turkish_text.dart';
import '../../models/question_model.dart';
import '../../services/stats_service.dart';
import '../../providers/question_provider.dart';
import '../review/review_page.dart';
import '../../widgets/app_card.dart';
import '../../widgets/settings_button.dart';
import '../../widgets/study_calendar.dart';

/// Grafik dilimleri: değere göre büyükten küçüğe. [maxSlices]'tan fazla kalem varsa en büyük
/// (maxSlices - 1) tanesi gösterilir, kalanlar tek bir "Diğer" diliminde toplanır.
/// Böylece paletteki her renk tek bir derse ait olur (önceden 7. dersten itibaren renkler tekrar ediyordu).
List<MapEntry<String, int>> groupForChart(Map<String, int> distribution, {int maxSlices = 6}) {
  final sorted = distribution.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  if (sorted.length <= maxSlices) return sorted;

  final top = sorted.take(maxSlices - 1).toList();
  final otherTotal = sorted.skip(maxSlices - 1).fold(0, (sum, e) => sum + e.value);
  return [...top, MapEntry('Diğer', otherTotal)];
}

/// Bir konunun özeti: aktif (arşivde olmayan) soruları ve en son "Zor" denenlerin sayısı
class TopicStruggle {
  final String subject;
  final String topic;
  final List<Question> questions; // en yeni önce
  final int hardCount;

  const TopicStruggle({required this.subject, required this.topic, required this.questions, required this.hardCount});

  int get count => questions.length;
}

/// En çok zorlandığın konular: arşivdekiler hariç, ders + konu bazında. Önce en son "Zor" denen
/// soru sayısına, sonra soru sayısına, eşitlikte en yeni soruya göre sıralanır. Tek sorulu ve hiç
/// "Zor" denmemiş konular alınmaz ki liste rastgele konularla dolmasın.
List<TopicStruggle> hardestTopics(List<Question> questions, {int limit = 5}) {
  final groups = <String, List<Question>>{};
  for (final q in questions) {
    if (q.isLearned != 0 || q.topic.trim().isEmpty) continue;
    groups.putIfAbsent('${q.subject}\u0000${normalizeTurkish(q.topic)}', () => []).add(q);
  }

  final topics = <TopicStruggle>[];
  for (final group in groups.values) {
    group.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final hard = group.where(lastMarkedHard).length;
    if (group.length < 2 && hard == 0) continue;
    // Görünen ad, en son eklenen sorudaki yazılış
    topics.add(TopicStruggle(subject: group.first.subject, topic: group.first.topic.trim(), questions: group, hardCount: hard));
  }

  topics.sort((a, b) {
    if (a.hardCount != b.hardCount) return b.hardCount.compareTo(a.hardCount);
    if (a.count != b.count) return b.count.compareTo(a.count);
    return b.questions.first.createdAt.compareTo(a.questions.first.createdAt);
  });
  return topics.take(limit).toList();
}

class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  late ConfettiController _confettiController;
  bool _hasPlayedConfetti = false;

  @override
  void initState() {
    super.initState();
    _confettiController = ConfettiController(duration: const Duration(seconds: 3));
  }

  @override
  void dispose() {
    _confettiController.dispose();
    super.dispose();
  }

  void _checkGoalAndPlayConfetti(double progress) {
    if (progress >= 1.0 && !_hasPlayedConfetti) {
      _hasPlayedConfetti = true;
      _confettiController.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Ormanım'),
          actions: const [SettingsButton(), SizedBox(width: 4)],
          bottom: TabBar(
            labelColor: Theme.of(context).colorScheme.primary,
            unselectedLabelColor: Theme.of(context).colorScheme.onSurfaceVariant,
            indicatorColor: Theme.of(context).colorScheme.primary,
            // Yatay telefonda simgesiz: sekmeler kısa ekranın üçte birini kaplamasın
            tabs: isShortHeight(MediaQuery.sizeOf(context))
                ? const [Tab(text: 'Odak'), Tab(text: 'Soru Dağılımı')]
                : const [
                    Tab(icon: Icon(Icons.timer_outlined), text: 'Odak'),
                    Tab(icon: Icon(Icons.pie_chart_outline), text: 'Soru Dağılımı'),
                  ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildZenFocusTab(context),
            _buildLibraryTab(context),
          ],
        ),
      ),
    );
  }

  Widget _buildZenFocusTab(BuildContext context) {
    return Stack(
      children: [
        ListenableBuilder(
          listenable: StatsService.instance,
          builder: (context, child) {
            final stats = StatsService.instance;
            
            double progress = stats.currentWeekFocusMinutes / stats.weeklyGoalMinutes;
            WidgetsBinding.instance.addPostFrameCallback((_) {
               _checkGoalAndPlayConfetti(progress);
            });

            // Tablette kartlar ortada, okunaklı genişlikte
            return CenteredScrollView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildZenRank(context, stats),
                  const SizedBox(height: 16),
                  _buildWeeklyGoalCard(context, stats, progress),
                  const SizedBox(height: 16),
                  _buildSummaryCards(context, stats),
                  const SizedBox(height: 16),
                  _buildSubjectChart(context, stats),
                  const SizedBox(height: 16),
                  _buildDailyBarChart(context, stats),
                  const SizedBox(height: 16),
                  StudyCalendar(minutesByDay: stats.focusMinutesByDay),
                  const SizedBox(height: 16),
                  _buildPersonalForest(context, stats),
                  const SizedBox(height: 16),
                  _buildInsight(context, stats.smartInsight),
                  const SizedBox(height: 24),
                ],
              ),
            );
          },
        ),
        Align(
          alignment: Alignment.topCenter,
          child: ConfettiWidget(
            confettiController: _confettiController,
            blastDirectionality: BlastDirectionality.explosive,
            shouldLoop: false,
            colors: [
              Theme.of(context).colorScheme.primary,
              Theme.of(context).colorScheme.secondary,
              AppColors.of(context).easy,
              AppColors.of(context).streak,
            ],
          ),
        ),
      ],
    );
  }

  /// Başlıklı kart: grafikler, ağaçlar ve listeler
  Widget _titledCard(BuildContext context, {required String title, Widget? action, required List<Widget> children}) {
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
              ?action,
            ],
          ),
          ...children,
        ],
      ),
    );
  }

  /// Verisi olmayan grafiğin yerindeki açıklama
  Widget _emptyNote(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, height: 1.4, color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }

  Widget _buildWeeklyGoalCard(BuildContext context, StatsService stats, double progress) {
    final double clampedProgress = progress.clamp(0.0, 1.0);
    final isCompleted = clampedProgress >= 1.0;
    
    // Converting minutes to hours formatting
    String formatMinutesToHours(int totalMins) {
      double hours = totalMins / 60;
      if (hours.truncateToDouble() == hours) {
        return "${hours.toInt()} saat";
      }
      return "${hours.toStringAsFixed(1).replaceAll('.', ',')} saat";
    }

    final colorScheme = Theme.of(context).colorScheme;
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Dar ekran / büyük yazı tipinde iki metin yan yana sığmayabilir: başlık esner, alt satıra geçer
              Expanded(
                child: Text(
                  'Haftalık Hedef: ${formatMinutesToHours(stats.weeklyGoalMinutes)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${formatMinutesToHours(stats.currentWeekFocusMinutes)} / ${formatMinutesToHours(stats.weeklyGoalMinutes)}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: clampedProgress,
              minHeight: 12,
              backgroundColor: colorScheme.primary.withValues(alpha: 0.12),
            ),
          ),
          if (isCompleted) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.check_circle, size: 20, color: colorScheme.primary),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Haftalık hedefini tamamladın',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: colorScheme.primary),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummaryCards(BuildContext context, StatsService stats) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _buildSingleCard(
          context: context,
          title: 'Toplam Süre',
          value: '${stats.totalFocusMinutes} dk',
          icon: Icons.timer_outlined,
        ),
        _buildSingleCard(
          context: context,
          title: 'Tamamlanan',
          value: '${stats.successfulTreesCount}',
          icon: Icons.park,
        ),
        _buildSingleCard(
          context: context,
          title: 'Yarıda Kalan',
          value: '${stats.failedTreesCount}',
          icon: Icons.local_florist,
          iconColor: Theme.of(context).colorScheme.outline,
        ),
      ],
    );
  }

  Widget _buildSingleCard({
    required BuildContext context,
    required String title,
    required String value,
    required IconData icon,
    Color? iconColor,
  }) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: AppCard(
          child: Column(
          children: [
            Icon(icon, color: iconColor ?? Theme.of(context).colorScheme.primary, size: 26),
            const SizedBox(height: 12),
            // Büyük sistem yazı boyutunda dar kutuda kelime ortadan bölünmesin ("Tamamlan-an");
            // sığmazsa tek satırda hafifçe küçülür, normal boyutta hiçbir şey değişmez
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                title,
                maxLines: 1,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
          ),
        ),
      ),
    );
  }

  Widget _buildSubjectChart(BuildContext context, StatsService stats) {
    final distribution = stats.subjectDistribution;

    return _titledCard(
      context,
      title: 'Derslere Göre Odak Süresi',
      children: distribution.isEmpty
          ? [_emptyNote(context, 'Henüz veri yok.\nOdak seansına ders etiketi eklediğinde burada görünür.')]
          : _donutWithLegend(
              context,
              distribution,
              centerSpaceRadius: 50,
              centerUnit: 'dk',
              formatValue: (value) => '$value dk',
            ),
    );
  }

  List<Widget> _donutWithLegend(
    BuildContext context,
    Map<String, int> distribution, {
    required double centerSpaceRadius,
    required String centerUnit,
    required String Function(int) formatValue,
  }) {
    final entries = groupForChart(distribution);
    return [
      const SizedBox(height: 20),
      _buildDonut(
        context,
        entries,
        centerSpaceRadius: centerSpaceRadius,
        centerValue: '${distribution.values.fold(0, (sum, v) => sum + v)}',
        centerUnit: centerUnit,
      ),
      const SizedBox(height: 20),
      Wrap(
        spacing: 16,
        runSpacing: 12,
        alignment: WrapAlignment.center,
        children: _buildLegends(context, entries, formatValue),
      ),
    ];
  }

  /// "Diğer" dilimi nötr renkte; diğerleri paletten sırayla (en fazla 5 + Diğer = renk tekrarı yok)
  Color _sliceColor(BuildContext context, List<MapEntry<String, int>> entries, int index) {
    final colors = AppColors.of(context);
    if (entries[index].key == 'Diğer' && index == entries.length - 1 && entries.length > 1) return colors.chartOther;
    return index < colors.chart.length ? colors.chart[index] : colors.chartOther;
  }

  /// Dilim üzerinde yazı yok (açık dilimlerde beyaz yazı okunmuyordu); değerler açıklamada, toplam ortada
  Widget _buildDonut(
    BuildContext context,
    List<MapEntry<String, int>> entries, {
    required double centerSpaceRadius,
    required String centerValue,
    required String centerUnit,
  }) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return SizedBox(
      height: 200,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(
            PieChartData(
              sectionsSpace: 2,
              centerSpaceRadius: centerSpaceRadius,
              borderData: FlBorderData(show: false),
              sections: [
                for (var i = 0; i < entries.length; i++)
                  PieChartSectionData(
                    color: _sliceColor(context, entries, i),
                    value: entries[i].value.toDouble(),
                    showTitle: false,
                    radius: 40,
                  ),
              ],
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                centerValue,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(centerUnit, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _buildLegends(BuildContext context, List<MapEntry<String, int>> entries, String Function(int) formatValue) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return [
      for (var i = 0; i < entries.length; i++)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(shape: BoxShape.circle, color: _sliceColor(context, entries, i)),
            ),
            const SizedBox(width: 8),
            Text(
              entries[i].key,
              style: TextStyle(fontSize: 12, color: onSurface, fontWeight: FontWeight.w600),
            ),
            Text(
              ' · ${formatValue(entries[i].value)}',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
    ];
  }

  Widget _buildDailyBarChart(BuildContext context, StatsService stats) {
    final dailyMinutes = stats.currentWeekDailyMinutes;
    double maxMinutes = 0;
    for (var m in dailyMinutes) {
      if (m > maxMinutes) maxMinutes = m;
    }

    // Y ekseninde güzel durması için maxMinutes'u biraz yuvarlayalım (örneğin %20 boşluk bırakalım üstten)
    final maxY = maxMinutes == 0 ? 60.0 : maxMinutes * 1.2;

    return _titledCard(
      context,
      title: 'Bu Haftaki Odak Süresi',
      children: [
          const SizedBox(height: 20),
          SizedBox(
            height: 200,
            child: BarChart(
              BarChartData(
                maxY: maxY,
                minY: 0,
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (group) => Theme.of(context).colorScheme.surface,
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      return BarTooltipItem(
                        '${rod.toY.toInt()} dk',
                        TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontWeight: FontWeight.bold,
                        ),
                      );
                    },
                  ),
                ),
                titlesData: FlTitlesData(
                  show: true,
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)), // Y eksenini gizliyoruz (grid gibi)
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (value, meta) {
                        const days = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
                        if (value >= 0 && value < 7) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 8.0),
                            child: Text(
                              days[value.toInt()],
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        }
                        return const SizedBox.shrink();
                      },
                    ),
                  ),
                ),
                gridData: FlGridData(
                  show: false, // Arka plan çizgilerini gizle
                ),
                borderData: FlBorderData(show: false),
                barGroups: List.generate(7, (index) {
                  final minutes = dailyMinutes[index];
                  final isMax = minutes == maxMinutes && maxMinutes > 0;
                  return BarChartGroupData(
                    x: index,
                    barRods: [
                      BarChartRodData(
                        toY: minutes,
                        color: isMax 
                            ? Theme.of(context).colorScheme.primary 
                            : Theme.of(context).colorScheme.primary.withValues(alpha: 0.45),
                        width: 22,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                      ),
                    ],
                  );
                }),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPersonalForest(BuildContext context, StatsService stats) {
    final colorScheme = Theme.of(context).colorScheme;
    return _titledCard(
      context,
      title: 'Ağaçların',
      action: stats.sessions.isEmpty
          ? null
          : TextButton(
              onPressed: () => _showClearDataDialog(context, stats),
              style: TextButton.styleFrom(foregroundColor: colorScheme.error),
              child: const Text('Temizle'),
            ),
      children: [
        if (stats.sessions.isEmpty)
          _emptyNote(context, 'Tamamladığın her odak seansı burada bir ağaç olarak görünür.')
        else ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final session in stats.sessions)
                session.isSuccess
                    ? Icon(Icons.park, color: colorScheme.primary, size: 32)
                    : Icon(Icons.local_florist, color: colorScheme.outline, size: 28),
            ],
          ),
        ],
      ],
    );
  }

  void _showClearDataDialog(BuildContext context, StatsService stats) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Odak geçmişi silinsin mi?'),
        content: const Text('Tüm odak seansların ve ağaçların silinecek. Bu işlem geri alınamaz.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () {
              // Pencere kapanmadan önce alınır (kapandıktan sonra bu bağlam geçersiz olur)
              final messenger = ScaffoldMessenger.of(context);
              stats.clearAllStats();
              Navigator.pop(context);
              messenger.showSnackBar(
                const SnackBar(content: Text('Odak geçmişi silindi.')),
              );
            },
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
  }

  Widget _buildZenRank(BuildContext context, StatsService stats) {
    return Column(
      children: [
        Text(
          'Seviyen',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          stats.currentRank,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.primary,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Toplam odak: ${stats.totalFocusHours.toStringAsFixed(1).replaceAll(".", ",")} saat',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  /// Sayfanın sonundaki kısa yorum
  Widget _buildInsight(BuildContext context, String text) {
    final colorScheme = Theme.of(context).colorScheme;
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lightbulb_outline, color: colorScheme.primary, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 14, height: 1.4, color: colorScheme.onSurface)),
          ),
        ],
      ),
    );
  }

  /// Kütüphane sekmesi: en çok zorlandığın konular; konuya dokununca o konunun soruları tekrar edilir
  Widget _buildHardestTopicsCard(BuildContext context, List<TopicStruggle> topics) {
    return _titledCard(
      context,
      title: 'En Çok Zorlandığın Konular',
      children: [
        const SizedBox(height: 6),
        Text(
          topics.isEmpty
              ? 'Bir konudan birden fazla soru ekledikçe ya da tekrar ederken "Zor" dedikçe burada görünür.'
              : 'En son "Zor" dediğin ve en çok soru eklediğin konular. Dokununca o konuyu tekrar edersin.',
          style: TextStyle(fontSize: 13, height: 1.4, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        if (topics.isNotEmpty) const SizedBox(height: 8),
        for (final (index, topic) in topics.indexed) ...[
          if (index > 0) const Divider(height: 1),
          _buildTopicRow(context, topic),
        ],
      ],
    );
  }

  Widget _buildTopicRow(BuildContext context, TopicStruggle topic) {
    final colorScheme = Theme.of(context).colorScheme;
    final onSurface = colorScheme.onSurface;
    const tabular = [FontFeature.tabularFigures()];
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        HapticFeedback.lightImpact();
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ReviewPage(questions: topic.questions)),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    topic.topic,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: onSurface),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${topic.subject} · ${topic.count} soru',
                    style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant, fontFeatures: tabular),
                  ),
                ],
              ),
            ),
            if (topic.hardCount > 0) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: colorScheme.error.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${topic.hardCount} Zor',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: colorScheme.error, fontFeatures: tabular),
                ),
              ),
            ],
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  Widget _buildLibraryTab(BuildContext context) {
    return Consumer<QuestionProvider>(
      builder: (context, provider, child) {
        final allQuestions = provider.allQuestions;
        final int totalCount = allQuestions.length;
        final int learnedCount = allQuestions.where((q) => q.isLearned != 0).length;
        
        final now = DateTime.now();
        final startOfWeek = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));
        final int weeklyCount = allQuestions.where((q) => q.createdAt.isAfter(startOfWeek)).length;
        
        final Map<String, int> distribution = {};
        for (var q in allQuestions) {
          distribution[q.subject] = (distribution[q.subject] ?? 0) + 1;
        }

        return ListenableBuilder(
          listenable: StatsService.instance,
          builder: (context, child) {
            final stats = StatsService.instance;
            return CenteredScrollView(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Üretim Panosu
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildSingleCard(
                        context: context,
                        title: 'Toplam Soru',
                        value: '$totalCount',
                        icon: Icons.inventory_2_outlined,
                      ),
                      _buildSingleCard(
                        context: context,
                        title: 'Bu Hafta Eklenen',
                        value: '+$weeklyCount',
                        icon: Icons.add_photo_alternate_outlined,
                      ),
                      _buildSingleCard(
                        context: context,
                        title: 'Oluşturulan PDF',
                        value: '${stats.generatedPdfCount}',
                        icon: Icons.picture_as_pdf_outlined,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  
                  // Kütüphane Dağılımı (Donut Chart)
                  _titledCard(
                    context,
                    title: 'Derslere Göre Sorular',
                    children: [
                      if (distribution.isEmpty)
                        _emptyNote(context, 'Kütüphanende henüz soru yok.')
                      else
                        ..._donutWithLegend(
                          context,
                          distribution,
                          centerSpaceRadius: 60,
                          centerUnit: 'soru',
                          formatValue: (value) => '$value',
                        ),
                      // Arşive kaldırılan (artık bilinen) sorular
                      if (learnedCount > 0) ...[
                        const SizedBox(height: 16),
                        Text(
                          '$learnedCount soru öğrenildi ve arşivde',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.primary),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),

                  if (totalCount > 0) ...[
                    _buildHardestTopicsCard(context, hardestTopics(allQuestions)),
                    const SizedBox(height: 16),
                  ],

                  // Kütüphane notu
                  _buildInsight(context, stats.getLibrarySmartInsight(distribution)),
                  const SizedBox(height: 24),
                ],
              ),
            );
          }
        );
      },
    );
  }
}
