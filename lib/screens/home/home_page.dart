import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/question_provider.dart';
import '../../models/question_model.dart';
import '../../core/constants.dart';
import '../../core/responsive.dart';
import '../add_question/add_question_page.dart';
import '../review/review_page.dart';
import '../all_questions/all_questions_page.dart';
import '../exam/exam_builder_page.dart';
import '../../providers/theme_provider.dart';
import '../../providers/streak_provider.dart';
import 'package:flutter/services.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final streakProvider = context.read<StreakProvider>();
      final didIncrease = await streakProvider.checkStreak();
      
      if (didIncrease && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.local_fire_department, color: Colors.amber),
                const SizedBox(width: 8),
                Text(
                  'Serin ${streakProvider.currentStreak} güne ulaştı.', 
                  // Renk verilmezse SnackBar yazısı sayfa zemini renginde çizilir ve kart renginde kaybolur
                  style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurface)
                ),
              ],
            ),
            backgroundColor: Theme.of(context).cardColor,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          )
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= kMediumWidth;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Consumer<QuestionProvider>(
          builder: (context, provider, child) {
            // Spinner yalnızca gösterilecek veri yokken; arka plan yenilemesinde sayfa ve kaydırma konumu korunur
            if (provider.isLoading && provider.dueQuestions.isEmpty && provider.allQuestions.isEmpty) {
              return Center(child: CircularProgressIndicator(color: Theme.of(context).colorScheme.primary));
            }
            // Tablette kartlar ortada, okunaklı genişlikte (kartların kendi 16'lık kenar boşluğu dahil)
            return LayoutBuilder(builder: (context, constraints) {
            final inset = centeredInsets(context, constraints.maxWidth, min: 0, maxWidth: kContentMaxWidth + 32);
            Widget centered(Widget sliver) => SliverPadding(padding: inset, sliver: sliver);
            return CustomScrollView(
              slivers: [
                _buildAppBar(context, inset),

                // Sınav geri sayımı ve günün notu
                centered(SliverToBoxAdapter(
                  child: _buildExamMotivationCard(context, provider.selectedExam, provider.examDate),
                )),

                // Günlük Motivasyon ve Seri Paneli
                centered(SliverToBoxAdapter(
                  child: _buildMotivationCard(context),
                )),

                // Kendi Denemeni Yarat Kartı (AllQuestionsPage - Seçim Modu Yönlendiricisi)
                centered(SliverToBoxAdapter(
                  child: _buildPdfRoutingCard(context),
                )),

                if (provider.dueQuestions.isEmpty)
                  centered(provider.loadFailed && provider.allQuestions.isEmpty
                      ? _buildLoadErrorState(context, provider)
                      : _buildEmptyState(context, hasAnyQuestion: provider.allQuestions.isNotEmpty))
                else
                  centered(_buildDashboardMetrics(context, provider.dueQuestions.length)),
                
                if (provider.dueQuestions.isNotEmpty)
                  SliverPadding(
                    padding: inset.add(const EdgeInsets.symmetric(horizontal: 16)),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final list = provider.dueQuestions;
                          final q = list[index];
                          return _buildQuestionCard(context, q);
                        },
                        childCount: provider.dueQuestions.length,
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 80)),
              ],
            );
            });
          },
        ),
      ),
      // Telefonda ortada yuvarlak düğme; geniş ekranda ortadaki kartların üstüne binmesin diye
      // sağ altta, yazılı
      floatingActionButtonLocation: wide ? FloatingActionButtonLocation.endFloat : FloatingActionButtonLocation.centerFloat,
      floatingActionButton: wide
          ? FloatingActionButton.extended(
              elevation: 4,
              backgroundColor: colorScheme.primary,
              foregroundColor: colorScheme.onPrimary,
              onPressed: _openAddQuestion,
              icon: const Icon(Icons.add),
              label: const Text('Soru ekle', style: TextStyle(fontWeight: FontWeight.bold)),
            )
          : FloatingActionButton(
              tooltip: 'Soru ekle', // ekran okuyucu için ad (önceden adsızdı)
              elevation: 4,
              backgroundColor: colorScheme.primary, // Tema rengi
              onPressed: _openAddQuestion,
              child: Icon(
                Icons.add,
                color: colorScheme.onPrimary,
                size: 32,
              ),
            ),
    );
  }

  void _openAddQuestion() {
    HapticFeedback.lightImpact();
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const AddQuestionPage()),
    );
  }


  Widget _buildAppBar(BuildContext context, EdgeInsets inset) {
    return SliverAppBar(
      // Yatay telefonda kısa ekranın yarısını başlık kaplamasın
      expandedHeight: isShortHeight(MediaQuery.sizeOf(context)) ? 104.0 : 150.0,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      floating: true,
      pinned: true,
      elevation: 0,
      actions: [
        Consumer<ThemeProvider>(
          builder: (context, themeProvider, child) {
            // Görünen temaya göre (Sistem modunda da doğru ikon gösterilir)
            final brightness = Theme.of(context).brightness;
            final isDark = brightness == Brightness.dark;
            return IconButton(
              tooltip: isDark ? 'Açık temaya geç' : 'Koyu temaya geç',
              icon: Icon(
                isDark ? Icons.light_mode : Icons.dark_mode_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              onPressed: () {
                HapticFeedback.selectionClick();
                themeProvider.toggleFrom(brightness);
              },
            );
          },
        ),
        IconButton(
          // Ekran okuyucu ve uzun basış için ad (önceden adsız düğmeydi)
          tooltip: 'Tüm sorularım',
          icon: Icon(Icons.grid_view_rounded, color: Theme.of(context).colorScheme.primary),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const AllQuestionsPage()),
            );
          },
        ),
        SizedBox(width: 8 + inset.right),
      ],
      flexibleSpace: FlexibleSpaceBar(
        // Başlık ve düğmeler ortadaki kartlarla aynı hizada
        titlePadding: EdgeInsets.only(left: 20 + inset.left, bottom: 16),
        title: Text(
          'Kütüphanem',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }

  Widget _buildPdfRoutingCard(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            final provider = context.read<QuestionProvider>();
            if (provider.allQuestions.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: const Text(
                    'Deneme oluşturmak için önce kütüphanene soru ekle.',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  backgroundColor: Theme.of(context).colorScheme.primary, // Yeşil ton
                  behavior: SnackBarBehavior.floating,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  duration: const Duration(seconds: 3),
                ),
              );
            } else {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const ExamBuilderPage()),
              );
            }
          },
          child: Builder(builder: (context) {
            final colorScheme = Theme.of(context).colorScheme;
            final ready = context.select<QuestionProvider, int>((p) => p.allQuestions.where((q) => q.isLearned == 0).length);
            return Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colorScheme.primary.withValues(alpha: 0.15)),
                boxShadow: [
                  BoxShadow(color: colorScheme.primary.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 4)),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(color: colorScheme.primary, borderRadius: BorderRadius.circular(14)),
                    child: Icon(Icons.description_outlined, color: colorScheme.onPrimary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Deneme Oluştur',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Sorularından yazdırılabilir bir deneme hazırla.',
                          style: TextStyle(fontSize: 13, height: 1.3, color: colorScheme.onSurface.withValues(alpha: 0.7)),
                        ),
                        if (ready > 0) ...[
                          const SizedBox(height: 6),
                          Text(
                            '$ready soru hazır',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colorScheme.primary),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: colorScheme.primary),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildExamMotivationCard(BuildContext context, String? selectedExam, DateTime? examDate) {
    final DateTime now = DateTime.now();
    // Karşılama ekranıyla aynı takvim günü hesabı; sınav günü ve sonrası gizlenir
    final int? daysLeft = daysUntil(examDate, now);
    final bool showCountdown = selectedExam != null && daysLeft != null && daysLeft > 0;

    final int quoteIndex = now.day % AppConstants.dailyNotes.length;
    final String quote = AppConstants.dailyNotes[quoteIndex];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.15)),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            )
          ],
        ),
        child: Column(
          children: [
            if (showCountdown) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.hourglass_bottom, color: Theme.of(context).colorScheme.primary, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    '${examCountdownLabel(selectedExam)} ',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.85),
                    ),
                  ),
                  Text(
                    '$daysLeft gün',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12.0),
                child: Divider(height: 1, thickness: 1, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.1)),
              ),
            ],
            Text(
              quote,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontStyle: FontStyle.italic,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMotivationCard(BuildContext context) {
    return Consumer<StreakProvider>(
      builder: (context, streakProvider, child) {
        final int streak = streakProvider.currentStreak;
        
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                )
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                // Büyük sistem yazı boyutunda başlık alt satıra geçsin, seri rozeti kartın dışına itilmesin
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Bu hafta',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Günlük tekrarların',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary, // Koyu Orman Yeşili
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.local_fire_department, color: Colors.amber, size: 20),
                      const SizedBox(width: 6),
                      Text(
                        '$streak gün',
                        style: TextStyle(
                          color: Theme.of(context).scaffoldBackgroundColor, // Yulaf
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            // Haftalık Etkinlik Raporu (Yedi Gün)
            FutureBuilder<List<Map<String, dynamic>>>(
              future: streakProvider.getWeeklyActivity(),
              builder: (context, snapshot) {
                final weeklyData = snapshot.data ?? _weeklySkeleton;
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: weeklyData.map((dayData) {
                    final isToday = dayData['isToday'] as bool;
                    final count = dayData['count'] as int;
                    final hasActivity = count > 0;
                    
                    return Column(
                      children: [
                        Text(
                          dayData['dayName'],
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: isToday ? FontWeight.bold : FontWeight.w500,
                            // İnce ve 0.6 saydam yazı koyu kartta okunmuyordu (2,3:1); bugün kalınlığıyla ayrışır
                            color: Theme.of(context).colorScheme.primary.withValues(alpha: isToday ? 1.0 : 0.9),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: hasActivity ? Theme.of(context).colorScheme.primary : Colors.transparent,
                            border: Border.all(
                              color: hasActivity 
                                  ? Theme.of(context).colorScheme.primary 
                                  : Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
                              width: 1.5,
                            ),
                          ),
                          child: hasActivity 
                              ? Icon(Icons.eco, size: 14, color: Theme.of(context).scaffoldBackgroundColor)
                              : null,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          hasActivity ? '$count' : '-',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                );
              }
            ),
          ],
        ),
          ),
        );
      },
    );
  }

  Widget _buildDashboardMetrics(BuildContext context, int count) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Theme.of(context).colorScheme.primary, Theme.of(context).colorScheme.secondary],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.15),
                blurRadius: 15,
                offset: const Offset(0, 8),
              )
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // onPrimary: açık temada krem, koyu temada koyu yeşil (açık yeşil zeminde beyaz okunmuyordu)
              Text(
                'Bugün tekrar edilecek',
                style: TextStyle(color: Theme.of(context).colorScheme.onPrimary.withValues(alpha: 0.8), fontSize: 16),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$count soru',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  ElevatedButton(
                    onPressed: () {
                      final dueQuestions = context.read<QuestionProvider>().dueQuestions;
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => ReviewPage(questions: dueQuestions),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
                      foregroundColor: Theme.of(context).colorScheme.primary,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                      elevation: 0,
                    ),
                    child: const Text('Başla'),
                  )
                ],
              )
            ],
          ),
        ),
      ),
    );
  }

  // Haftalık veriler yüklenene kadar gösterilen yer tutucu (aynı yükseklik, aktivite yok)
  static const List<Map<String, dynamic>> _weeklySkeleton = [
    {'dayName': 'Pzt', 'count': 0, 'isToday': false},
    {'dayName': 'Sal', 'count': 0, 'isToday': false},
    {'dayName': 'Çar', 'count': 0, 'isToday': false},
    {'dayName': 'Per', 'count': 0, 'isToday': false},
    {'dayName': 'Cum', 'count': 0, 'isToday': false},
    {'dayName': 'Cmt', 'count': 0, 'isToday': false},
    {'dayName': 'Paz', 'count': 0, 'isToday': false},
  ];

  /// Veritabanı okunamadığında: boş kütüphane gibi görünmesin, tekrar deneme sunulsun
  Widget _buildLoadErrorState(BuildContext context, QuestionProvider provider) {
    final colorScheme = Theme.of(context).colorScheme;
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.sync_problem, size: 64, color: colorScheme.primary.withValues(alpha: 0.5)),
              const SizedBox(height: 16),
              Text(
                'Soruların şu an yüklenemedi.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: colorScheme.onSurface.withValues(alpha: 0.75)),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: provider.isLoading ? null : provider.retryLoad,
                icon: const Icon(Icons.refresh),
                label: const Text('Tekrar dene'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Bugün tekrar edilecek soru yokken: kütüphane tamamen boşsa ilk soruya yönlendirir,
  /// değilse günün işinin bittiğini kutlar (önceden iki durumda da "ilk sorunu ekle" yazıyordu)
  Widget _buildEmptyState(BuildContext context, {required bool hasAnyQuestion}) {
    final colorScheme = Theme.of(context).colorScheme;
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                hasAnyQuestion ? Icons.check_circle_outline : Icons.energy_savings_leaf_outlined,
                size: 80,
                color: colorScheme.primary.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 24),
              Text(
                hasAnyQuestion
                    ? "Bugünlük tekrarların bitti.\nYeni tekrarlar zamanı gelince burada görünür."
                    : "Henüz soru eklemedin.\nYapamadığın bir sorunun fotoğrafını çekerek başla.",
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontStyle: FontStyle.italic,
                  fontSize: 16,
                  color: colorScheme.onSurface.withValues(alpha: 0.7),
                  height: 1.5,
                ),
              ),
              if (!hasAnyQuestion) ...[
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    Navigator.push(context, MaterialPageRoute(builder: (context) => const AddQuestionPage()));
                  },
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: const Text('İlk sorunu ekle', style: TextStyle(fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Son tekrardaki zorluk: aralık 1 gün = Zor, 3 = Orta, 7+ = Kolay (bkz. nextReviewInterval); hiç tekrar edilmediyse Yeni
  ({String label, Color color}) _difficultyOf(Question question, BuildContext context) {
    if (question.reviewCount == 0) {
      return (label: 'Yeni', color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5));
    }
    if (question.interval <= 1) return (label: 'Zor', color: AppConstants.hardColor);
    if (question.interval <= 3) return (label: 'Orta', color: AppConstants.mediumColor);
    return (label: 'Kolay', color: AppConstants.easyColor);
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
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04), // soft shadow
            blurRadius: 10,
            offset: const Offset(0, 4),
          )
        ],
      ),
      // Zemin rengi Material'da: renkli bir kutu ListTile'ın dokunma dalgasını örtüyordu
      child: Material(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
        isThreeLine: true, // Alt yazı iki satır: konu + zorluk/gecikme
        contentPadding: const EdgeInsets.all(12),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => ReviewPage(questions: [question]),
            ),
          );
        },
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 60,
            height: 60,
            child: Image.file(
              File(question.imagePath),
              fit: BoxFit.cover,
              cacheWidth: 400, // OOM Koruması
              errorBuilder: (context, error, stackTrace) => Icon(Icons.style, color: Theme.of(context).colorScheme.secondary),
            ),
          ),
        ),
        title: Text(
          question.subject,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Theme.of(context).colorScheme.onSurface),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              question.topic,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: onSurface.withValues(alpha: 0.7)),
            ),
            const SizedBox(height: 6),
            // Zorluk noktası + ne zamandır bekliyor: öğrenci önceliğini bir bakışta görsün
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: difficulty.color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Text(
                  '${difficulty.label} · ${_dueText(question)}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: onSurface.withValues(alpha: 0.7)),
                ),
              ],
            ),
          ],
        ),
        trailing: Icon(Icons.chevron_right, color: onSurface.withValues(alpha: 0.4)),
        ),
      ),
    );
  }


}
