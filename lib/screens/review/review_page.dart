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
import '../../core/app_colors.dart';
import '../../core/motion.dart';
import '../../core/responsive.dart';
import '../../services/review_service.dart';
import '../../widgets/answer_editor.dart';
import '../../widgets/brand_mark.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/fade_slide_in.dart';
import '../../widgets/full_screen_image_viewer.dart';
import '../../widgets/scratchpad_overlay.dart';
import '../../widgets/streak_pill.dart';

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

/// Destede işaretlenmiş bir kart; sonuncusu geri alınabilir
class _Mark {
  _Mark({required this.before, required this.difficulty}) : archived = difficulty == null;

  /// Sorunun işaretlenmeden önceki hali
  final Question before;

  /// 0 = Zor, 1 = Orta, 2 = Kolay; null = "artık biliyorum"
  final int? difficulty;

  /// Arşivde mi ("Kolay"dan sonra gelen öneriyle de arşivlenmiş olabilir)
  bool archived;

  /// Sorunun ve serinin kaydı; geri alma bunun bitmesini bekler
  late final Future<void> saved;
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
  bool isScratchpadActive = false;
  bool _finished = false;

  /// İşaretlenen kartlar sırasıyla; ilerleme ve oturum özeti de buradan okunur
  final List<_Mark> _marks = [];
  int get _currentIndex => _marks.length;
  int _countOf(int difficulty) => _marks.where((m) => m.difficulty == difficulty).length;
  bool _undoing = false;

  /// Kart destesinin kaçıncı karttan kurulduğu. Deste kendi geçmişini tutar; bitince kapandığı için
  /// geri alınca bu karttan yeniden kurulur.
  int _deckStart = 0;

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
        onPressed: () {
          HapticFeedback.selectionClick();
          setState(() => _revealed.add(question.id));
        },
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
              // Fotoğraf daha dar olunca düğme kartın zeminine taşar; kenarı orada da görünsün
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            icon: const Icon(Icons.image_outlined, size: 18),
            label: const Text('Çözümü gör'),
          ),
      ],
    );
  }

  bool _onSwipe(int previousIndex, int? currentIndex, CardSwiperDirection direction) {
    if (_undoing || previousIndex >= _deck.length) return false;

    final provider = context.read<QuestionProvider>();
    final streak = context.read<StreakProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final question = provider.questionById(_deck[previousIndex].id) ?? _deck[previousIndex];

    final int? difficulty = switch (direction) {
      // Aşağı yön sürüklemeyle kapalı; yalnızca "Biliyorum" düğmesinden gelir: soru arşive kaldırılır
      CardSwiperDirection.bottom => null,
      CardSwiperDirection.right => 2,
      CardSwiperDirection.left => 0,
      _ => 1,
    };
    final mark = _Mark(before: question, difficulty: difficulty);

    if (difficulty == null) {
      HapticFeedback.mediumImpact();
      mark.saved = Future.wait([_archive(mark, provider, messenger), streak.incrementDailyReview()]);
    } else {
      HapticFeedback.lightImpact();
      mark.saved = Future.wait([provider.reviewQuestion(question, difficulty), streak.incrementDailyReview()]);
    }
    setState(() => _marks.add(mark));

    // Sorunun önceki tekrarı da "Kolay" mıydı?
    if (difficulty != null && shouldSuggestArchive(question, difficulty)) _suggestArchive(mark, provider, messenger);
    return true;
  }

  // --- GERİ AL ---

  /// Son işaretlemeyi geri alır: soru, bugünkü tekrar sayısı ve seri önceki haline, kart desteye döner
  Future<void> _undoLast() async {
    if (_undoing || _marks.isEmpty) return;
    _undoing = true; // kayıt geri yazılırken yeni kart işaretlenmesin
    final provider = context.read<QuestionProvider>();
    final streak = context.read<StreakProvider>();
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar(); // bu karta ait arşiv mesajı ya da önerisi kalmasın
    final mark = _marks.last;
    try {
      await mark.saved.catchError((_) {}); // kayıt hatası zaten raporlandı
      await provider.restoreQuestionState(mark.before);
      await streak.undoDailyReview();
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      messenger.showSnackBar(const SnackBar(content: Text('İşaretleme geri alınamadı. Lütfen tekrar dene.')));
      _undoing = false;
      return;
    }
    _undoing = false;
    if (!mounted) return;
    HapticFeedback.selectionClick();
    setState(() {
      _marks.removeLast();
      if (_finished || _currentIndex < _deckStart) {
        _deckStart = _currentIndex;
        _finished = false;
      } else {
        controller.undo(); // kart gittiği yönden geri gelir
      }
    });
  }

  // --- ARŞİV ("Artık biliyorum") ---

  // provider ve messenger çağıran tarafından verilir: öneri mesajındaki "Arşivle"ye
  // kullanıcı tekrar ekranından çıktıktan sonra da basabilir (o anda bu sayfanın context'i geçersizdir)
  Future<void> _archive(_Mark mark, QuestionProvider provider, ScaffoldMessengerState messenger) async {
    try {
      final before = await provider.archiveQuestion(mark.before);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: const Text('Arşive kaldırıldı. Bu soru artık tekrarlarında çıkmayacak.'),
          action: SnackBarAction(
            label: 'Geri al',
            onPressed: () {
              // Son karttıysa kart desteye de döner; sonrasında başka kart işaretlendiyse yalnızca arşivden çıkar
              if (mounted && mark.difficulty == null && _marks.isNotEmpty && identical(_marks.last, mark)) {
                _undoLast();
              } else {
                _undoArchive(mark, provider, messenger, before);
              }
            },
          ),
        ));
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      _setArchived(mark, false);
      messenger.showSnackBar(const SnackBar(content: Text('Soru arşive kaldırılamadı. Lütfen tekrar dene.')));
    }
  }

  void _setArchived(_Mark mark, bool archived) {
    mark.archived = archived;
    if (mounted) setState(() {});
  }

  // Sayfa kapanmış olabilir: provider ve messenger önceden alınır
  Future<void> _undoArchive(_Mark mark, QuestionProvider provider, ScaffoldMessengerState messenger, Question before) async {
    try {
      await provider.restoreQuestionState(before);
      _setArchived(mark, false);
      messenger.showSnackBar(const SnackBar(content: Text('Soru tekrar listene geri döndü.')));
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
  }

  /// Art arda ikinci "Kolay": arşivi nazikçe öner (karar kullanıcıda)
  void _suggestArchive(_Mark mark, QuestionProvider provider, ScaffoldMessengerState messenger) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('Bu soruyu art arda kolay buldun. Arşive kaldırmak ister misin?'),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Arşivle',
          onPressed: () {
            _setArchived(mark, true);
            _archive(mark, provider, messenger);
          },
        ),
      ));
  }

  @override
  Widget build(BuildContext context) {
    // Kütüphane kalan kart sayısından fazla gösterim isterse assert fırlattığı için dinamik tutuyoruz.
    int remaining = _deck.length - _currentIndex;
    int displayCount = remaining > 3 ? 3 : (remaining <= 0 ? 1 : remaining);

    final colorScheme = Theme.of(context).colorScheme;

    // Geri tuşu önce açık karalama kâğıdını kapatır
    return PopScope(
      canPop: !isScratchpadActive,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => isScratchpadActive = false);
      },
      child: Scaffold(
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
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            if (_deck.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.undo),
                tooltip: 'Son işaretlemeyi geri al',
                onPressed: _marks.isEmpty ? null : _undoLast,
              ),
            if (_deck.isNotEmpty && !_finished)
              IconButton(
                icon: const Icon(Icons.note_alt_outlined), // boş hesap kâğıdı; soru üzerine çizim "draw" simgesini kullanır
                tooltip: 'Karalama kağıdı',
                onPressed: () => setState(() => isScratchpadActive = !isScratchpadActive),
              ),
          ],
        ),
        body: Stack(
          children: [
            SafeArea(
              // Deste bitince özet solarak gelir (geri alınınca deste aynı yoldan döner)
              child: AnimatedSwitcher(
                duration: motion(context, const Duration(milliseconds: 300)),
                child: _deck.isEmpty
                    ? const EmptyState(
                        key: ValueKey('empty'),
                        icon: Icons.check_circle_outline,
                        title: 'Tekrar edilecek soru yok',
                        body: 'Zamanı gelen sorular Bugün sekmesinde görünür.',
                      )
                    : _finished
                        ? KeyedSubtree(key: const ValueKey('summary'), child: _buildSummary())
                        : Column(
                            key: const ValueKey('deck'),
                            children: [
                              // Kart işaretlenince çubuk atlamak yerine akar
                              TweenAnimationBuilder<double>(
                                tween: Tween(end: _currentIndex / _deck.length),
                                duration: motion(context, const Duration(milliseconds: 250)),
                                curve: Curves.easeOut,
                                builder: (context, value, _) => LinearProgressIndicator(
                                  value: value,
                                  minHeight: 3,
                                  backgroundColor: colorScheme.primary.withValues(alpha: 0.12),
                                ),
                              ),
                              Expanded(
                                child: LayoutBuilder(
                                  builder: (context, constraints) => _buildDeckArea(constraints, displayCount),
                                ),
                              ),
                            ],
                          ),
              ),
            ),
            ScratchpadOverlay(
              isVisible: isScratchpadActive,
              // Her sorunun hesabı ayrı kâğıtta: kart değişince önceki çizim temizlenir
              page: _currentIndex,
              onClose: () => setState(() => isScratchpadActive = false),
            ),
          ],
        ),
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
      key: ValueKey(_deckStart),
      initialIndex: _deckStart,
      controller: controller,
      cardsCount: _deck.length,
      onSwipe: _onSwipe,
      numberOfCardsDisplayed: displayCount,
      // Aşağı kaydırmanın karşılığı yok; yalnızca Zor / Orta / Kolay yönleri
      allowedSwipeDirection: const AllowedSwipeDirection.only(left: true, right: true, up: true),
      onEnd: () {
        HapticFeedback.mediumImpact();
        setState(() {
          _finished = true;
          isScratchpadActive = false;
        });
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

  static const List<({IconData icon, String text, CardSwiperDirection direction})> _choices = [
    (icon: Icons.sentiment_dissatisfied_outlined, text: 'Zor\n(Sola)', direction: CardSwiperDirection.left),
    (icon: Icons.sentiment_neutral_outlined, text: 'Orta\n(Yukarı)', direction: CardSwiperDirection.top),
    (icon: Icons.sentiment_satisfied_outlined, text: 'Kolay\n(Sağa)', direction: CardSwiperDirection.right),
  ];

  /// Zor / Orta / Kolay düğmeleri (listedeki sıra zorluk değeridir)
  List<Widget> _legendItems({bool compact = false}) => [
        for (final (difficulty, choice) in _choices.indexed)
          _buildLegendItem(choice.icon, AppColors.of(context).difficulty(difficulty), choice.text, choice.direction, compact: compact),
      ];

  /// Yatay ekranda kartın sağındaki dikey düğme sütunu
  Widget _buildSideLegend() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ..._legendItems(compact: true),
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
      label: const Text('Bu soruyu artık biliyorum', textAlign: TextAlign.center),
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
            children: _legendItems(),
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

    final colors = AppColors.of(context);
    final color = colors.difficulty(hint.difficulty);
    final textColor = colors.onDifficulty;
    final label = const ['ZOR', 'ORTA', 'KOLAY'][hint.difficulty];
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
    final counts = [for (var difficulty = 0; difficulty < 3; difficulty++) _countOf(difficulty)];
    final total = counts.fold(0, (sum, count) => sum + count);
    final archived = _marks.where((m) => m.archived).length;
    final streak = context.watch<StreakProvider>();
    final colors = AppColors.of(context);
    final colorScheme = Theme.of(context).colorScheme;

    // Bölümler sırayla, hafifçe yükselerek belirir (toplam ~0,7 sn); boşluk her bölümün içinde
    final sections = <Widget>[
      const BrandMark(size: 88),
      Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          children: [
            Text(
              'Oturum tamamlandı',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
            ),
            if (total > 0) ...[
              const SizedBox(height: 8),
              Text('$total soru tekrar edildi', style: TextStyle(fontSize: 16, color: colorScheme.onSurfaceVariant)),
            ],
            if (archived > 0) ...[
              const SizedBox(height: 6),
              Text(
                '$archived soru arşive kaldırıldı',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: colorScheme.primary),
              ),
            ],
          ],
        ),
      ),
      if (total > 0)
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildSummaryCount('Zor', counts[0], colors.hard),
              _buildSummaryCount('Orta', counts[1], colors.medium),
              _buildSummaryCount('Kolay', counts[2], colors.easy),
            ],
          ),
        ),
      if (counts[0] > 0)
        Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Text(
            'Zor işaretlediğin ${counts[0]} soru yarın tekrar karşına çıkacak.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: colorScheme.onSurfaceVariant),
          ),
        ),
      if (streak.currentStreak > 0)
        Padding(
          padding: const EdgeInsets.only(top: 20),
          child: StreakPill(switch ((streak.increasedToday, streak.currentStreak)) {
            (true, 1) => 'Serin bugün başladı',
            (true, final days) => 'Serin $days güne ulaştı',
            (false, final days) => 'Serin $days gün',
          }),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 32),
        child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Bitir')),
      ),
    ];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, section) in sections.indexed)
              FadeSlideIn(delay: Duration(milliseconds: 70 * i), child: section),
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
          // Sayı sıfırdan sayarak gelir
          child: TweenAnimationBuilder<int>(
            tween: IntTween(begin: 0, end: count),
            duration: motion(context, const Duration(milliseconds: 700)),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => Text(
              '$value',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: TextStyle(fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ],
    );
  }

  Widget _buildCardWidget(Question question, [int percentX = 0, int percentY = 0]) {
    final swipeHint = _buildSwipeHint(question, percentX, percentY);
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      // Key ile sarmak, swiper'ın kartları birbirinden net olarak ayırmasını sağlar. 
      key: ValueKey(question.id),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
          )
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23),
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
                      child: DecoratedBox(
                        decoration: BoxDecoration(border: Border(left: BorderSide(color: colorScheme.outlineVariant))),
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
                        decoration: BoxDecoration(border: Border(top: BorderSide(color: colorScheme.outlineVariant))),
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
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

  /// Kartın fotoğraf alanı. Sorunun tamamı görünür (kırpılan şık ya da şekil soruyu çözülemez yapar);
  /// kalem düğmesi ve açılan cevap üstüne biner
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
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) => Center(
                child: Icon(Icons.image_not_supported_outlined, size: 48, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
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
            child: FadeSlideIn(duration: const Duration(milliseconds: 220), offset: 8, child: _buildRevealedAnswer(question)),
          ),
      ],
    );
  }

  /// Ders, etiket, konu, tarih + cevap düğmesi ve not (dikey kartta fotoğrafın altında, yatayda yanında)
  Widget _buildCardInfo(Question question) {
    final colorScheme = Theme.of(context).colorScheme;
    final category = question.category?.trim() ?? '';
    final note = question.note?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _buildTag(question.subject, background: colorScheme.primary.withValues(alpha: 0.1), foreground: colorScheme.primary),
            if (category.isNotEmpty)
              _buildTag(category, background: colorScheme.surfaceContainerHighest, foreground: colorScheme.onSurfaceVariant),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          question.topic,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
        ),
        Row(
          children: [
            // Dar kart / büyük yazı tipinde taşmasın
            Expanded(
              child: Text(
                '${DateFormat('dd.MM.yyyy').format(question.createdAt)} tarihinde eklendi',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
              ),
            ),
            _buildAnswerAction(question),
          ],
        ),
        // Kartta en fazla üç satır; dokununca notun tamamı açılır
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Material(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _showFullNote(note),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lightbulb_outline, color: colorScheme.primary, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          note,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: colorScheme.onSurface, fontSize: 14, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTag(String text, {required Color background, required Color foreground}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: foreground),
      ),
    );
  }
}
