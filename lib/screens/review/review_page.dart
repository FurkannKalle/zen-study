import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:flutter_card_swiper/flutter_card_swiper.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../../models/question_model.dart';
import '../../providers/question_provider.dart';
import '../../providers/streak_provider.dart';
import '../../core/constants.dart';
import '../../core/responsive.dart';
import '../../services/review_service.dart';
import '../../widgets/answer_editor.dart';
import '../../widgets/full_screen_image_viewer.dart';
import '../../widgets/scratchpad_overlay.dart';

/// Kart sürüklenirken hangi zorluğun gösterileceği: sağ = Kolay (2), sol = Zor (0), yukarı = Orta (1).
/// [strength] 0..1 arası belirginliktir (100 = kaydırma eşiği). Çok küçük hareketlerde ve aşağı yönde null döner.
({int difficulty, double strength})? swipeHintFor(int percentX, int percentY) {
  final ax = percentX.abs();
  final ay = percentY.abs();
  if (ax < 10 && ay < 10) return null;

  if (ax >= ay) {
    return (difficulty: percentX > 0 ? 2 : 0, strength: (ax / 100).clamp(0.0, 1.0));
  }
  if (percentY > 0) return null; // Aşağı yön kapalı
  return (difficulty: 1, strength: (ay / 100).clamp(0.0, 1.0));
}

class ReviewPage extends StatefulWidget {
  final List<Question> questions;

  const ReviewPage({super.key, required this.questions});

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  final CardSwiperController controller = CardSwiperController();
  late List<Question> _deck;
  int _currentIndex = 0;
  bool isScratchpadActive = false;
  bool _finished = false;
  // Oturum özeti için: 0 = Zor, 1 = Orta, 2 = Kolay
  final Map<int, int> _results = {0: 0, 1: 0, 2: 0};
  int _archivedCount = 0;
  // Cevabı açılmış kartlar (soru id'si); açılana kadar doğru şık gizli kalır
  final Set<int?> _revealed = {};

  @override
  void initState() {
    super.initState();
    _deck = List.from(widget.questions);
  }

  @override
  void dispose() {
    // Kart destesinin olay akışını (StreamController) kapatır
    controller.dispose();
    super.dispose();
  }

  /// Cevap ekle / düzenle: kaydedilirse destedeki kart da güncellenir ve cevap açık gösterilir
  Future<void> _editAnswer(Question question) async {
    final updated = await showAnswerEditorSheet(context, question);
    if (updated == null || !mounted) return;
    setState(() {
      final index = _deck.indexWhere((q) => q.id == updated.id);
      if (index != -1) _deck[index] = updated;
      _revealed.add(updated.id);
    });
  }

  /// Soru görseli tam ekran; [draw] doğrudan kalemle açar. Cevap orada da gösterilebilir;
  /// orada açılırsa kartta da açık görünür.
  void _openViewer(Question question, {bool draw = false}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FullScreenImageViewer(
          imagePath: question.imagePath,
          heroTag: 'review_image_${question.id}',
          correctAnswer: question.correctAnswer,
          solutionImagePath: question.solutionImagePath,
          startInDrawMode: draw,
          answerRevealed: _revealed.contains(question.id),
          onAnswerRevealed: () {
            if (mounted) setState(() => _revealed.add(question.id));
          },
        ),
      ),
    );
  }

  /// Kartta en fazla üç satır görünen notun tamamı (not 300 karaktere kadar olabilir)
  void _showFullNote(String note) {
    final colorScheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.lightbulb_outline, color: colorScheme.secondary, size: 22),
                  const SizedBox(width: 8),
                  Text('Not', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: colorScheme.onSurface)),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                note,
                style: TextStyle(fontSize: 16, height: 1.5, color: colorScheme.onSurface.withValues(alpha: 0.85)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Tarih satırının sağındaki cevap düğmesi: cevap yoksa "Cevap ekle", varsa önce gizli
  /// ("Cevabı göster"), açılınca düzenleme. Ayrı satır yerine burada: kart küçük ekranda uzamasın.
  Widget _buildAnswerAction(Question question) {
    if (!question.hasAnswer) {
      return TextButton.icon(
        onPressed: () => _editAnswer(question),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Cevap ekle'),
      );
    }
    if (!_revealed.contains(question.id)) {
      return TextButton.icon(
        onPressed: () => setState(() => _revealed.add(question.id)),
        icon: const Icon(Icons.visibility_outlined, size: 18),
        label: const Text('Cevabı göster'),
      );
    }
    return IconButton(
      tooltip: 'Cevabı düzenle',
      icon: Icon(Icons.edit_outlined, size: 20, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7)),
      onPressed: () => _editAnswer(question),
    );
  }

  /// Açılan cevap: doğru şık ve çözüm fotoğrafı düğmesi, fotoğrafın alt kısmına biner
  Widget _buildRevealedAnswer(Question question) {
    final colorScheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (question.correctAnswer != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: colorScheme.primary,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 6, offset: const Offset(0, 3))],
            ),
            child: Text(
              'Doğru cevap: ${question.correctAnswer}',
              style: TextStyle(color: colorScheme.onPrimary, fontWeight: FontWeight.bold),
            ),
          ),
        if (question.solutionImagePath != null)
          ElevatedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => FullScreenImageViewer(
                  imagePath: question.solutionImagePath!,
                  heroTag: 'review_solution_${question.id}',
                ),
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).cardColor,
              foregroundColor: colorScheme.primary,
            ),
            icon: const Icon(Icons.image_outlined, size: 18),
            label: const Text('Çözümü gör'),
          ),
      ],
    );
  }

  bool _onSwipe(
    int previousIndex,
    int? currentIndex,
    CardSwiperDirection direction,
  ) {
    if (_deck.isEmpty || previousIndex >= _deck.length) return false;
    
    final question = _deck[previousIndex];

    // Aşağı yön sürüklemeyle kapalı; yalnızca "Biliyorum" düğmesinden gelir: soru arşive kaldırılır
    if (direction == CardSwiperDirection.bottom) {
      HapticFeedback.mediumImpact();
      _archive(question, context.read<QuestionProvider>(), ScaffoldMessenger.of(context));
      context.read<StreakProvider>().incrementDailyReview();
      setState(() {
        _currentIndex = previousIndex + 1;
        _archivedCount++;
      });
      return true;
    }

    int difficulty = 1;
    if (direction == CardSwiperDirection.right) {
      difficulty = 2;
    } else if (direction == CardSwiperDirection.left) {
      difficulty = 0;
    }

    HapticFeedback.lightImpact();
    // Kart destesindeki hal tekrar öncesi haldir: art arda ikinci "Kolay" mı?
    final suggestArchive = shouldSuggestArchive(question, difficulty);
    context.read<QuestionProvider>().reviewQuestion(question, difficulty);
    context.read<StreakProvider>().incrementDailyReview();

    // Kütüphanenin (flutter_card_swiper) çökmesini engellemek için mevcut durumu takip ediyoruz
    setState(() {
      _currentIndex = previousIndex + 1;
      _results[difficulty] = _results[difficulty]! + 1;
    });

    if (suggestArchive) _suggestArchive(question);
    return true;
  }

  // --- ARŞİV ("Artık biliyorum") ---

  // provider ve messenger çağıran tarafından verilir: öneri mesajındaki "Arşivle"ye
  // kullanıcı tekrar ekranından çıktıktan sonra da basabilir (o anda bu sayfanın context'i geçersizdir)
  Future<void> _archive(Question question, QuestionProvider provider, ScaffoldMessengerState messenger) async {
    try {
      final before = await provider.archiveQuestion(question);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: const Text('Arşive kaldırıldı. Bu soru artık tekrarlarında çıkmayacak.'),
          action: SnackBarAction(
            label: 'Geri al',
            onPressed: () => _undoArchive(provider, messenger, before),
          ),
        ));
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) setState(() => _archivedCount = (_archivedCount - 1).clamp(0, _deck.length));
      messenger.showSnackBar(const SnackBar(content: Text('Soru arşive kaldırılamadı. Lütfen tekrar dene.')));
    }
  }

  // Sayfa kapanmış olabilir: provider ve messenger önceden alınır
  Future<void> _undoArchive(QuestionProvider provider, ScaffoldMessengerState messenger, Question before) async {
    try {
      await provider.restoreQuestionState(before);
      if (mounted) setState(() => _archivedCount = (_archivedCount - 1).clamp(0, _deck.length));
      messenger.showSnackBar(const SnackBar(content: Text('Soru tekrar listene geri döndü.')));
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
  }

  /// Art arda ikinci "Kolay": arşivi nazikçe öner (karar kullanıcıda)
  void _suggestArchive(Question question) {
    final provider = context.read<QuestionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('Bu soruyu art arda kolay buldun. Arşive kaldırmak ister misin?'),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Arşivle',
          onPressed: () {
            if (mounted) setState(() => _archivedCount++);
            _archive(question, provider, messenger);
          },
        ),
      ));
  }

  @override
  Widget build(BuildContext context) {
    // Kütüphane kalan kart sayısından fazla gösterim isterse assert fırlattığı için dinamik tutuyoruz.
    int remaining = _deck.length - _currentIndex;
    int displayCount = remaining > 3 ? 3 : (remaining <= 0 ? 1 : remaining);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tekrar'),
        actions: [
          // İlerleme sayacı (ör. 3 / 12)
          if (_deck.isNotEmpty && !_finished)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Text(
                  '${(_currentIndex + 1).clamp(1, _deck.length)} / ${_deck.length}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.note_alt_outlined), // boş hesap kâğıdı; soru üzerine çizim "draw" simgesini kullanır
            tooltip: 'Karalama kağıdı',
            onPressed: () {
              setState(() {
                isScratchpadActive = !isScratchpadActive;
              });
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          SafeArea(
            child: _deck.isEmpty
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.spa_outlined, size: 64, color: Theme.of(context).colorScheme.secondary),
                    const SizedBox(height: 16),
                    Text(
                      "Tekrar edilecek soru yok.",
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                ),
              )
            : _finished
            ? _buildSummary()
            : Column(
                children: [
                  LinearProgressIndicator(
                    value: _currentIndex / _deck.length,
                    minHeight: 3,
                    backgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) => _buildDeckArea(constraints, displayCount),
                    ),
                  ),
                ],
              ),
          ),
          
          ScratchpadOverlay(
            isVisible: isScratchpadActive,
            onClose: () {
              setState(() {
                isScratchpadActive = false;
              });
            },
          ),
        ],
      ),
    );
  }

  // Dikey ekranda kartın en büyük genişliği; tablette bundan geniş kart fotoğrafı fazla kırpıyordu
  static const double _deckMaxWidth = 600;

  /// Kart destesi ve Zor / Orta / Kolay düğmeleri. Dikeyde düğmeler altta, kart tablette sınırlı
  /// genişlikte; yatay ekranda (telefon ya da tablet) kart solda, düğmeler sağda.
  Widget _buildDeckArea(BoxConstraints constraints, int displayCount) {
    final size = Size(constraints.maxWidth, constraints.maxHeight);
    final short = isShortHeight(size);
    Widget swiper(double width, double height) => Center(
          heightFactor: 1, // kartın boyu kadar; dikeyde kart ve düğmeler ekranın ortasında birlikte durur
          child: SizedBox(
            width: width,
            height: height,
            child: _buildSwiper(displayCount, short: short),
          ),
        );

    if (isWideLandscape(size)) {
      const panelWidth = 220.0;
      final deckWidth = math.min(constraints.maxWidth - panelWidth, 1000.0);
      return Row(
        children: [
          Expanded(child: swiper(deckWidth, constraints.maxHeight)),
          SizedBox(width: panelWidth, child: _buildSideLegend()),
        ],
      );
    }
    final deckWidth = math.min(constraints.maxWidth, _deckMaxWidth);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: LayoutBuilder(
            // Genişliği sınırlanan kart (tablet) boyuna da çok uzamasın: fotoğraf daha az kırpılır
            builder: (context, deck) => swiper(
              deckWidth,
              constraints.maxWidth > _deckMaxWidth ? math.min(deck.maxHeight, deckWidth * 1.35) : deck.maxHeight,
            ),
          ),
        ),
        CenteredContent(maxWidth: _deckMaxWidth, child: _buildLegend()),
      ],
    );
  }

  Widget _buildSwiper(int displayCount, {required bool short}) {
    return CardSwiper(
                      controller: controller,
                      cardsCount: _deck.length,
                      onSwipe: _onSwipe,
                      numberOfCardsDisplayed: displayCount,
                      // Aşağı kaydırmanın karşılığı yok; yalnızca Zor / Orta / Kolay yönleri
                      allowedSwipeDirection: const AllowedSwipeDirection.only(left: true, right: true, up: true),
                      onEnd: () {
                        HapticFeedback.mediumImpact();
                        setState(() => _finished = true);
                        // Bir çalışma seansı bitti: kurallar izin verirse mağaza puanı istenir
                        if (_deck.length >= reviewMinDeckSize) ReviewService.instance.maybeAskForReview();
                      },
                      // Kısa (yatay) ekranda arkadaki kartlar daha az yer kaplasın
                      backCardOffset: Offset(0, short ? 14 : 30),
                      padding: EdgeInsets.symmetric(horizontal: 24.0, vertical: short ? 10.0 : 16.0),
                      cardBuilder: (context, index, percentThresholdX, percentThresholdY) {
                        return _buildCardWidget(_deck[index], percentThresholdX, percentThresholdY);
                      },
                    );
  }

  /// Yatay ekranda kartın sağındaki dikey düğme sütunu
  Widget _buildSideLegend() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildLegendItem(Icons.energy_savings_leaf_outlined, AppConstants.hardColor, "Zor\n(Sola)", CardSwiperDirection.left, compact: true),
            _buildLegendItem(Icons.water_drop_outlined, AppConstants.mediumColor, "Orta\n(Yukarı)", CardSwiperDirection.top, compact: true),
            _buildLegendItem(Icons.eco_rounded, AppConstants.easyColor, "Kolay\n(Sağa)", CardSwiperDirection.right, compact: true),
            const SizedBox(height: 8),
            _buildArchiveButton(),
          ],
        ),
      ),
    );
  }

  // Bilinen soruyu arşive kaldırır: kart aşağı doğru "kaldırılır" (bu yön sürüklemeyle kapalı)
  Widget _buildArchiveButton() {
    return TextButton.icon(
      onPressed: () => controller.swipe(CardSwiperDirection.bottom),
      icon: const Icon(Icons.check_circle_outline),
      label: const Text('Bu soruyu artık biliyorum', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold)),
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.primary,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    );
  }

  Widget _buildLegend() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0, top: 16.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildLegendItem(Icons.energy_savings_leaf_outlined, AppConstants.hardColor, "Zor\n(Sola)", CardSwiperDirection.left),
              _buildLegendItem(Icons.water_drop_outlined, AppConstants.mediumColor, "Orta\n(Yukarı)", CardSwiperDirection.top),
              _buildLegendItem(Icons.eco_rounded, AppConstants.easyColor, "Kolay\n(Sağa)", CardSwiperDirection.right),
            ],
          ),
          const SizedBox(height: 8),
          _buildArchiveButton(),
        ],
      ),
    );
  }

  // Kaydırmaya alternatif: daireye dokunmak kartı o yöne gönderir (tek el / erişilebilirlik).
  // [compact]: yatay ekrandaki yan sütun için daire solda, yazı sağında.
  Widget _buildLegendItem(IconData icon, Color color, String text, CardSwiperDirection direction, {bool compact = false}) {
    final label = text.split('\n').first;
    final circle = CircleAvatar(
      radius: compact ? 22 : 28,
      backgroundColor: color.withValues(alpha: 0.15),
      child: Icon(icon, color: color, size: compact ? 22 : 28),
    );
    final caption = Text(
      text,
      textAlign: compact ? TextAlign.start : TextAlign.center,
      style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7), fontWeight: FontWeight.bold),
    );
    return Semantics(
      button: true,
      label: '$label olarak işaretle',
      child: InkWell(
        onTap: () => controller.swipe(direction),
        customBorder: compact ? const StadiumBorder() : const CircleBorder(),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: compact
              ? Row(children: [circle, const SizedBox(width: 12), Flexible(child: caption)])
              : Column(children: [circle, const SizedBox(height: 8), caption]),
        ),
      ),
    );
  }

  /// Sürüklerken kartın üzerinde beliren Zor / Orta / Kolay etiketi
  Widget? _buildSwipeHint(Question question, int percentX, int percentY) {
    final hint = swipeHintFor(percentX, percentY);
    if (hint == null) return null;
    // Bu kartın bu seçimle kaç gün sonra döneceği (Kolay art arda dedikçe uzar)
    final days = nextReviewInterval(question.interval, hint.difficulty);
    final when = days == 1 ? 'Yarın tekrar' : '$days gün sonra';

    final Color color;
    final String label;
    final Color textColor;
    switch (hint.difficulty) {
      case 0:
        color = AppConstants.hardColor;
        label = 'ZOR';
        textColor = Colors.white;
      case 1:
        color = AppConstants.mediumColor;
        label = 'ORTA';
        textColor = AppConstants.textSecondary; // Hardal zeminde beyaz okunmuyor
      default:
        color = AppConstants.easyColor;
        label = 'KOLAY';
        textColor = Colors.white;
    }
    final opacity = hint.strength;

    return IgnorePointer(
      child: Container(
        color: color.withValues(alpha: 0.18 * opacity),
        alignment: Alignment.topCenter,
        padding: const EdgeInsets.only(top: 32),
        child: Opacity(
          opacity: opacity,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(color: textColor, fontSize: 20, fontWeight: FontWeight.bold, letterSpacing: 1.5),
                ),
                Text(
                  when,
                  style: TextStyle(color: textColor, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Deste bitince gösterilen oturum özeti
  Widget _buildSummary() {
    final total = _results.values.fold(0, (sum, count) => sum + count);
    final hard = _results[0]!;
    final streak = context.watch<StreakProvider>().currentStreak;
    final onSurface = Theme.of(context).colorScheme.onSurface;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.spa, size: 72, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              'Oturum tamamlandı',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: onSurface),
            ),
            const SizedBox(height: 8),
            Text(
              total > 0 ? '$total soru tekrar edildi' : 'Bu oturumda hiç tekrar yapılmadı',
              style: TextStyle(fontSize: 16, color: onSurface.withValues(alpha: 0.75)),
            ),
            if (_archivedCount > 0) ...[
              const SizedBox(height: 6),
              Text(
                '$_archivedCount soru arşive kaldırıldı',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.primary),
              ),
            ],
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildSummaryCount('Zor', _results[0]!, AppConstants.hardColor),
                _buildSummaryCount('Orta', _results[1]!, AppConstants.mediumColor),
                _buildSummaryCount('Kolay', _results[2]!, AppConstants.easyColor),
              ],
            ),
            if (hard > 0) ...[
              const SizedBox(height: 20),
              Text(
                'Zor işaretlediğin $hard soru yarın tekrar karşına çıkacak.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: onSurface.withValues(alpha: 0.75)),
              ),
            ],
            if (streak > 0) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.local_fire_department, color: Colors.amber, size: 20),
                    const SizedBox(width: 6),
                    Text('Serin $streak gün', style: TextStyle(fontWeight: FontWeight.bold, color: onSurface)),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
              ),
              child: const Text('Ana sayfaya dön', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCount(String label, int count, Color color) {
    return Column(
      children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: color.withValues(alpha: 0.15),
          child: Text(
            '$count',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: TextStyle(fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.75))),
      ],
    );
  }

  Widget _buildCardWidget(Question question, [int percentX = 0, int percentY = 0]) {
    final swipeHint = _buildSwipeHint(question, percentX, percentY);
    return Container(
      // Key ile sarmak, swiper'ın kartları birbirinden net olarak ayırmasını sağlar. 
      key: ValueKey(question.id),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 20,
            spreadRadius: 2,
            offset: const Offset(0, 10),
          )
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          children: [
            LayoutBuilder(builder: (context, cardConstraints) {
              final photo = _buildCardPhoto(question);
              // Yatay (geniş) kartta bilgiler sağda: altta kalsalar fotoğrafa yalnızca ince bir şerit kalıyordu
              if (cardConstraints.maxWidth > cardConstraints.maxHeight * 1.15) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: photo),
                    SizedBox(
                      width: (cardConstraints.maxWidth * 0.4).clamp(200.0, 340.0),
                      // Sığmazsa alttan kırpılır; kaydırılamaz, kartın kaydırma hareketiyle çakışmasın
                      child: ColoredBox(
                        color: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0.9),
                        child: SingleChildScrollView(
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(20),
                          child: _buildCardInfo(question),
                        ),
                      ),
                    ),
                  ],
                );
              }
              return Column(
                children: [
                  Expanded(child: photo),
                  // Alt Bilgi Şeridi: kartın en fazla %60'ı, fotoğrafa yer kalsın. Çok küçük ekran + büyük
                  // yazıda alttan kırpılır; kaydırılamaz, kartın kaydırma hareketiyle çakışmasın.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: cardConstraints.maxHeight * 0.6),
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      child: Container(
                        decoration: BoxDecoration(
                          // Saydam başlangıç zemin renginin kendisi: Colors.transparent saydam siyahtır ve geçiş
                          // ortada griye çalar
                          gradient: LinearGradient(
                            colors: [
                              Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0),
                              Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0.9),
                            ],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                        padding: const EdgeInsets.all(24),
                        child: _buildCardInfo(question),
                      ),
                    ),
                  ),
                ],
              );
            }),
            if (swipeHint != null) Positioned.fill(child: swipeHint),
          ],
        ),
      ),
    );
  }

  /// Kartın fotoğraf alanı: etiket, kalem düğmesi ve açılan cevap fotoğrafın üstüne biner
  Widget _buildCardPhoto(Question question) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: Theme.of(context).cardColor),
        GestureDetector(
          onTap: () => _openViewer(question),
          child: Hero(
            tag: 'review_image_${question.id}',
            child: Image.file(
              File(question.imagePath),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => Center(
                child: Icon(Icons.style, size: 64, color: Theme.of(context).colorScheme.secondary),
              ),
            ),
          ),
        ),
        // Kategori Etiketi
        if (question.category?.trim().isNotEmpty == true)
          Positioned(
            top: 24,
            left: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.secondary.withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 6, offset: const Offset(0, 3)),
                ]
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.label_outline, size: 14, color: Theme.of(context).scaffoldBackgroundColor),
                  const SizedBox(width: 4),
                  Text(
                    question.category!,
                    style: TextStyle(
                      fontSize: 12, 
                      color: Theme.of(context).scaffoldBackgroundColor, 
                      fontWeight: FontWeight.bold
                    ),
                  ),
                ],
              ),
            ),
          ),
        // Soruyu kalemle çözmek için görüntüleyiciyi doğrudan çizim modunda açar
        Positioned(
          top: 16,
          right: 16,
          child: Material(
            color: Colors.black.withValues(alpha: 0.55),
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: 'Kalemle çalış',
              // "Cevabı düzenle" kalem ikonunu kullanıyor; çizim için ayrı simge
              icon: const Icon(Icons.draw_outlined, color: Colors.white),
              onPressed: () => _openViewer(question, draw: true),
            ),
          ),
        ),
        // Açılan cevap fotoğrafın alt kısmına biner; kartın yüksekliği değişmez
        if (_revealed.contains(question.id) && question.hasAnswer)
          Positioned(
            left: 16,
            right: 16,
            bottom: 12,
            child: _buildRevealedAnswer(question),
          ),
      ],
    );
  }

  /// Ders, konu, tarih + cevap düğmesi ve not (dikey kartta fotoğrafın altında, yatayda yanında)
  Widget _buildCardInfo(Question question) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            // Hafif yeşil zemin: kart rengindeki etiket beyazdan kreme geçen şeritte kayboluyordu
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            question.subject, 
            style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          question.topic,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurface),
        ),
        const SizedBox(height: 8),
        // Tarih Zaman Damgası
        Row(
          children: [
            Icon(Icons.access_time, size: 12, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65)),
            const SizedBox(width: 4),
            // Dar kart / büyük yazı tipinde taşmasın
            Expanded(
              child: Text(
                DateFormat('dd.MM.yyyy - HH:mm').format(question.createdAt),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ),
            _buildAnswerAction(question),
          ],
        ),
        // Kartta en fazla üç satır; dokununca notun tamamı açılır
        if (question.note?.trim().isNotEmpty == true)
          GestureDetector(
            onTap: () => _showFullNote(question.note!.trim()),
            child: Padding(
            padding: const EdgeInsets.only(top: 12.0),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(8).copyWith(topLeft: Radius.zero, bottomLeft: Radius.zero),
                border: Border(
                  left: BorderSide(color: Theme.of(context).colorScheme.primary, width: 4),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  )
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lightbulb_outline, color: Theme.of(context).colorScheme.secondary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      question.note!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.8),
                        fontSize: 14,
                        height: 1.4,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ),
      ],
    );
  }
}
