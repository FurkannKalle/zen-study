import 'dart:async';
import 'package:flutter/foundation.dart' show ValueListenable, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/motion.dart';
import '../../core/responsive.dart';
import '../../core/tab_back_handler.dart';
import '../../providers/question_provider.dart';
import '../../services/focus_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/scratchpad_overlay.dart';
import '../../widgets/hold_to_confirm_button.dart';

class FocusPage extends StatefulWidget {
  const FocusPage({super.key});

  @override
  State<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends State<FocusPage> with SingleTickerProviderStateMixin, WidgetsBindingObserver implements TabBackHandler {
  late AnimationController _breatheController;
  late Animation<double> _breatheAnimation;
  bool _isBreathing = false;
  bool isScratchpadActive = false;
  Timer? _breathTimer;

  @override
  void initState() {
    super.initState();
    _breatheController = AnimationController(vsync: this, duration: const Duration(milliseconds: 2500));
    _breatheAnimation = Tween<double>(begin: 0.8, end: 1.5).animate(
      CurvedAnimation(parent: _breatheController, curve: Curves.easeInOut),
    );
    WidgetsBinding.instance.addObserver(this);
    FocusService.instance.completedFocusCount.addListener(_onFocusCompleted);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FocusService.instance.completedFocusCount.removeListener(_onFocusCompleted);
    _breathTimer?.cancel();
    _breatheController.dispose();
    super.dispose();
  }

  // Geri tuşu önce açık karalama kâğıdını kapatır
  @override
  bool handleBack() {
    if (!isScratchpadActive) return false;
    setState(() => isScratchpadActive = false);
    return true;
  }

  // Seans başarıyla bitti (ağaç ormana eklendi): titreşim; görsel kutlama halkanın _CompletionGlow'unda
  void _onFocusCompleted() {
    if (!mounted) return;
    HapticFeedback.heavyImpact();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) {
      if (_breatheController.isAnimating) {
        _breatheController.stop(); // Pil tasarrufu: Arka planda animasyon dondur
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_isBreathing && !_breatheController.isAnimating && !reduceMotion(context)) {
        _breatheController.repeat(reverse: true); // Geri gelindiğinde devam et
      }
    }
  }

  void _startFocusWithBreathing(FocusService focusService) {
    if (_isBreathing) return;
    
    setState(() {
      _isBreathing = true;
    });

    // Animasyonlar kapalıysa daire durur (yarı açık), yazı ve süre aynı kalır
    if (reduceMotion(context)) {
      _breatheController.value = 0.5;
    } else {
      _breatheController.repeat(reverse: true);
    }

    _breathTimer?.cancel();
    _breathTimer = Timer(const Duration(seconds: 5), () => _finishBreathing(focusService));
  }

  /// Nefes bitti ya da kullanıcı "Atla"ya bastı: sayacı başlat
  void _finishBreathing(FocusService focusService) {
    if (!mounted || !_isBreathing) return;
    _breathTimer?.cancel();
    _breatheController.stop();
    setState(() {
      _isBreathing = false;
    });
    focusService.startTimer();
  }

  double _getTreeSize(FocusService focusService) {
    if (focusService.isFailed) return 100.0;
    if (focusService.isCompleted) return 180.0;
    
    double progress = 1 - (focusService.remainingSeconds / (focusService.selectedMinutes * 60));
    return 100.0 + (progress * 80.0);
  }

  Color _getTreeColor(FocusService focusService, BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return focusService.isFailed ? colorScheme.outline : colorScheme.primary;
  }

  void _showSubjectPicker(BuildContext context, FocusService focusService) {
    final provider = context.read<QuestionProvider>();
    final List<String> subjects = ['Genel', ...provider.currentSubjects];

    showModalBottomSheet(
      context: context,
      // Renk pencerenin kendisinde: ayrı renkli bir kutu derslerin dokunma dalgasını örtüyordu
      backgroundColor: Theme.of(context).colorScheme.surface, // köşeler temadan (24)
      builder: (BuildContext context) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Hangi derse odaklanıyorsun?',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.onSurface),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  'Bu seansın süresi istatistiklerde bu derse yazılır.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7)),
                ),
              ),
              const SizedBox(height: 16),
              if (focusService.selectedSubject != null)
                TextButton.icon(
                  onPressed: () {
                    focusService.setSubject(null);
                    Navigator.pop(context);
                  },
                  icon: Icon(Icons.clear, color: Theme.of(context).colorScheme.error),
                  label: Text('Ders etiketini kaldır', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              Expanded(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: subjects.length,
                  itemBuilder: (context, index) {
                    final subject = subjects[index];
                    final isSelected = focusService.selectedSubject == subject;

                    return ListTile(
                      title: Text(
                        subject,
                        style: TextStyle(
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          color: isSelected ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.75),
                        ),
                      ),
                      trailing: isSelected ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary) : null,
                      onTap: () {
                        focusService.setSubject(subject);
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Dikeyde tek sütun; yatay ekranda halka ve süre solda, ayarlar ve düğme sağda. Sığarsa ortada
  /// durur, sığmazsa kayar; [actions] (başlat, pes et) kaydırılan alanın dışında, hep görünür.
  /// Tablette kontroller ekran boyu uzamasın diye sınırlı genişlikte. [background]: sayfanın zemini,
  /// kaydırılan alanın alt kenarı aşağıda içerik varken bu renge solar.
  Widget _buildResponsiveBody({
    Widget? breathing,
    required List<Widget> timerPart,
    required List<Widget> controls,
    required List<Widget> actions,
    required Color background,
  }) {
    // Telefonun dikey ekranında sayfa çoğu zaman sığmaz (sekme çubuğu ve sistem çubukları yer kaplar),
    // "Ders seç" gibi alttaki öğeler kaydırınca görünür
    Widget column(List<Widget> children, BoxConstraints area) => _ScrollEdgeFade(
          color: background,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: area.maxHeight - 32),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: children),
                ),
              ),
            ),
          ),
        );
    Widget withActions(List<Widget> children) => Column(
          children: [
            Expanded(child: LayoutBuilder(builder: (context, area) => column(children, area))),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(mainAxisSize: MainAxisSize.min, children: actions),
            ),
          ],
        );
    // Yan gezinme çubuğu varken alt çubuk yok: sistem çubuğu ve çentik payı burada bırakılır
    return SafeArea(
      top: false,
      child: LayoutBuilder(builder: (context, constraints) {
        final Widget body;
        if (breathing != null) {
          body = KeyedSubtree(key: const ValueKey('breathing'), child: column([breathing], constraints));
        } else if (isWideLandscape(constraints.biggest)) {
          body = KeyedSubtree(
            key: const ValueKey('timer'),
            child: Row(
              children: [
                Expanded(child: LayoutBuilder(builder: (context, area) => column(timerPart, area))),
                Expanded(child: withActions(controls)),
              ],
            ),
          );
        } else {
          body = KeyedSubtree(key: const ValueKey('timer'), child: withActions([...timerPart, ...controls]));
        }
        // Nefes ekranı ile sayaç birbirine solarak geçer (ekran dönünce geçiş olmaz: anahtar aynı)
        return AnimatedSwitcher(duration: motion(context, const Duration(milliseconds: 400)), child: body);
      }),
    );
  }

  // Sayfanın ana düğmesi; molada mola renginde
  ButtonStyle _actionStyle(Color color) => FilledButton.styleFrom(
        backgroundColor: color,
        minimumSize: const Size(220, 52),
        textStyle: const TextStyle(fontFamily: 'Quicksand', fontSize: 16, fontWeight: FontWeight.bold),
      );

  Widget _buildSoundChipsRow(BuildContext context, FocusService focusService) {
    // Ortam sesleri: emoji yerine ikon
    final Map<String, (String, IconData)> sounds = {
      'sessiz': ('Sessiz', Icons.volume_off_outlined),
      'yagmur': ('Yağmur', Icons.water_drop_outlined),
      'orman': ('Orman', Icons.forest_outlined),
      'deniz': ('Deniz', Icons.waves),
      'somine': ('Şömine', Icons.fireplace_outlined),
      'kafe': ('Kafe', Icons.local_cafe_outlined),
      'beyaz_gurultu': ('Beyaz gürültü', Icons.graphic_eq),
    };
    // Kaynaklar ve lisanslar: assets/SES_KAYNAKLARI.md (yeni ses eklerken oraya da yaz)

    final colorScheme = Theme.of(context).colorScheme;
    final chips = [
      for (final MapEntry(key: id, value: (label, icon)) in sounds.entries)
        ChoiceChip(
          avatar: Icon(icon, size: 18, color: focusService.selectedSound == id ? colorScheme.onPrimary : colorScheme.onSurfaceVariant),
          label: Text(label),
          selected: focusService.selectedSound == id,
          onSelected: (_) => focusService.setSelectedSound(id),
        ),
    ];

    // Tablette hepsi görünsün diye satıra sarılır; telefonda yana kayar (dikey yer dar)
    if (MediaQuery.sizeOf(context).shortestSide >= kMediumWidth) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: chips),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [for (final chip in chips) Padding(padding: const EdgeInsets.only(right: 8.0), child: chip)],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FocusService.instance,
      builder: (context, child) {
        final focusService = FocusService.instance;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        // Yatay telefon: boşluklar küçülür, başlat düğmesi kaydırmadan görünsün
        final short = isShortHeight(MediaQuery.sizeOf(context));
        
        // --- KATI MOD (PENALTY) ARAYÜZÜ ---
        if (focusService.hasFailedFocus) {
          return Scaffold(
            appBar: AppBar(title: const Text('Odak')),
            body: EmptyState(
              icon: Icons.timer_off_outlined,
              title: 'Seans yarıda kaldı',
              body: 'Uygulamadan 10 saniyeden uzun süre ayrıldığın için seans sona erdi. Hazır olduğunda yeniden başlayabilirsin.',
              action: FilledButton(
                onPressed: () {
                  HapticFeedback.lightImpact();
                  focusService.resetPenalty();
                  focusService.resetTimer();
                },
                child: const Text('Yeniden başla'),
              ),
            ),
          );
        }

        // --- Mola Renkleri: uygulamanın yeşil ailesinin serin/ferah tonları (ayrı bir mavi palete geçmez) ---
        final Color bgColor = focusService.isBreakTime
            ? (isDark ? const Color(0xFF12291F) : const Color(0xFFEDF3EC)) // Serin gece yeşili / Açık adaçayı
            : Theme.of(context).scaffoldBackgroundColor;

        final Color primaryColor = focusService.isBreakTime
            ? (isDark ? const Color(0xFF8FC1A9) : const Color(0xFF3F7A6A)) // Nane yeşili / Okaliptüs
            : Theme.of(context).colorScheme.primary;

        final Color textColor = Theme.of(context).colorScheme.onSurface;

        // Odak ile mola arasında zemin rengi yumuşakça değişir (üst çubuk saydam; sayfa her karede kurulmaz)
        return TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: bgColor),
          duration: motion(context, const Duration(milliseconds: 700)),
          curve: Curves.easeInOut,
          builder: (context, color, child) => ColoredBox(color: color ?? bgColor, child: child),
          child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: Text(focusService.isBreakTime ? 'Mola' : 'Odak'),
            actions: [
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
              _buildResponsiveBody(
                background: bgColor,
                breathing: _isBreathing
                    ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedBuilder(
                        animation: _breatheAnimation,
                        builder: (context, child) {
                          return Transform.scale(
                            scale: _breatheAnimation.value,
                            child: Container(
                              width: 120,
                              height: 120,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: primaryColor.withValues(alpha: 0.3),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 60),
                      // Yazı dairenin ritmine eşlik eder: büyürken "Nefes al", küçülürken "Nefes ver"
                      // (animasyonlar kapalıysa daire durur, yazı sabit kalır)
                      AnimatedBuilder(
                        animation: _breatheController,
                        builder: (context, _) {
                          final String cue;
                          if (!_breatheController.isAnimating) {
                            cue = 'Derin bir nefes al.';
                          } else {
                            cue = _breatheController.status == AnimationStatus.reverse ? 'Nefes ver' : 'Nefes al';
                          }
                          return AnimatedSwitcher(
                            duration: motion(context, const Duration(milliseconds: 400)),
                            // Önce eski yazı söner, sonra yenisi gelir: iki yazı yarı saydam üst üste binmez
                            switchInCurve: const Interval(0.5, 1, curve: Curves.easeOut),
                            switchOutCurve: const Interval(0.5, 1, curve: Curves.easeIn),
                            child: Text(
                              cue,
                              key: ValueKey(cue),
                              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, height: 1.4, color: textColor),
                              textAlign: TextAlign.center,
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Seans birazdan başlıyor.',
                        style: TextStyle(fontSize: 16, height: 1.4, color: Theme.of(context).colorScheme.onSurfaceVariant),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      TextButton(
                        onPressed: () => _finishBreathing(focusService),
                        child: const Text('Atla'),
                      ),
                    ],
                  )
                    : null,
                timerPart: [
                  if (focusService.isFailed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Text(
                        'Seans yarıda kaldı, fidan kurudu.',
                        // Koyu zeminde de okunur uyarı rengi (önceden kahverengi koyu modda kayboluyordu)
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.error),
                        textAlign: TextAlign.center,
                      ),
                    )
                  else if (focusService.isCompleted && !focusService.isRunning)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Text(
                        'Seans tamamlandı, ormanına bir ağaç eklendi.\nŞimdi 5 dakika mola verebilirsin.',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textColor),
                        textAlign: TextAlign.center,
                      ),
                    )
                  else if (focusService.isRunning)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Text(
                        focusService.isBreakTime
                            ? 'Gözlerini ekrandan ayırıp biraz dinlen.'
                            // Kilit yalnızca Android'de algılanıyor (MainActivity "zen/device" kanalı)
                            : (defaultTargetPlatform == TargetPlatform.android
                                ? 'Ekranı kilitleyebilirsin. Başka uygulamaya geçersen seans 10 saniye sonra sona erer.'
                                : 'Uygulamadan ayrılırsan seans 10 saniye sonra sona erer.'),
                        style: TextStyle(fontSize: 14, height: 1.4, color: textColor),
                        textAlign: TextAlign.center,
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Text(
                         focusService.isBreakTime 
                            ? 'Mola zamanı' 
                            : 'Hazır olduğunda başlat.',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textColor),
                        textAlign: TextAlign.center,
                      ),
                    ),

                ValueListenableBuilder<int>(
                  valueListenable: focusService.remainingSecondsNotifier,
                  builder: (context, remainingSecs, child) {
                    // Mola başlayana kadar yetişen ağaç gösterilir; mola sırasında kahve
                    final showCoffee = focusService.isBreakTime && !focusService.isCompleted;
                    // Halka ekran yüksekliğine göre ölçeklenir (kısa ekranlarda sayfa taşmasın); bitki de onunla birlikte.
                    // Yatay telefonda halka ve sayaç daha küçük: ikisi birlikte kaydırmadan görünsün.
                    final screen = MediaQuery.sizeOf(context);
                    final ringSize = short
                        ? (screen.height * 0.4).clamp(120.0, 170.0)
                        : (screen.height * 0.28).clamp(170.0, 240.0);
                    final plantScale = ringSize / 240.0;
                    // İkon en büyük boyunda bir kez çizilir, ölçekle küçültülür: ikon boyutunu canlandırmak
                    // onu her karede yeniden çizdiriyordu. Boy tam piksele yuvarlanır, böylece bitki seans
                    // boyunca her saniye değil birkaç saniyede bir büyür (yoksa ekran hiç durmadan çizilirdi).
                    final plantMax = 180.0 * plantScale;
                    final plantSize = ((showCoffee ? 120.0 : _getTreeSize(focusService)) * plantScale).roundToDouble();
                    return Column(
                      children: [
                        // Seans tamamlanınca halkanın arkasından bir kez yumuşak bir ışık yayılır
                        _CompletionGlow(
                          trigger: focusService.completedFocusCount,
                          color: primaryColor,
                          child: SizedBox(
                          width: ringSize,
                          height: ringSize,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              // Kalan süreyi bir bakışta gösteren ilerleme halkası. Geçiş kısa: her saniye yeni bir
                              // 1 sn'lik geçiş, ekran açık tutulan seans boyunca kesintisiz çizim yapıyordu.
                              RepaintBoundary(
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(end: focusService.progress),
                                  duration: motion(context, const Duration(milliseconds: 300)),
                                  curve: Curves.easeOut,
                                  builder: (context, value, _) => SizedBox.expand(
                                    child: CircularProgressIndicator(
                                      value: value,
                                      strokeWidth: 6,
                                      strokeCap: StrokeCap.round,
                                      color: focusService.isFailed ? Theme.of(context).colorScheme.outline : primaryColor,
                                      backgroundColor: primaryColor.withValues(alpha: 0.12),
                                    ),
                                  ),
                                ),
                              ),
                              TweenAnimationBuilder<double>(
                                tween: Tween(end: plantSize),
                                duration: motion(context, const Duration(milliseconds: 900)),
                                curve: Curves.easeInOut,
                                builder: (context, size, child) => Transform.scale(scale: size / plantMax, child: child),
                                // Süre eşiği geçince (Filiz → Fidan → Ağaç) ya da molada kahveye geçerken
                                // yeni ikon hafifçe büyüyerek gelir
                                child: AnimatedSwitcher(
                                  duration: motion(context, const Duration(milliseconds: 220)),
                                  switchInCurve: Curves.easeOut,
                                  transitionBuilder: (child, animation) => FadeTransition(
                                    opacity: animation,
                                    child: ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(animation), child: child),
                                  ),
                                  child: Icon(
                                    showCoffee ? Icons.coffee : focusService.plantIcon,
                                    key: ValueKey(showCoffee ? Icons.coffee : focusService.plantIcon),
                                    size: plantMax,
                                    color: showCoffee ? primaryColor : _getTreeColor(focusService, context),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        ),
                        SizedBox(height: short ? 12 : 24),
                        Text(
                          focusService.formattedTime, // get metodu anlık notifer değerini okuduğu için güncel değer yansır.
                          style: TextStyle(
                            fontSize: short ? 48 : 64,
                            fontWeight: FontWeight.w300,
                            color: textColor,
                            // Sabit genişlikli rakamlar: sayaç akarken yazı sağa sola kaymaz
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    );
                  },
                ),
                ],
                controls: [
                SizedBox(height: short ? 4 : 16),
                
                if (!focusService.isRunning && !focusService.isBreakTime)
                  Column(
                    children: [
                      Text(
                        "${focusService.selectedMinutes} dakika · ${focusService.plantName}",
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                      Slider(
                        value: focusService.selectedMinutes.toDouble(),
                        min: 10,
                        max: 120,
                        divisions: 22,
                        activeColor: primaryColor,
                        inactiveColor: textColor.withValues(alpha: 0.2),
                        onChanged: (val) {
                          final before = focusService.plantIcon;
                          focusService.setDuration(val.toInt());
                          // Bitki eşiği geçilince hafif bir tık: seçimin anlamı elde de hissedilsin
                          if (focusService.plantIcon != before) HapticFeedback.selectionClick();
                        },
                      ),
                    ],
                  ),
                if (!focusService.isRunning && focusService.isBreakTime)
                   Text(
                        "5 dakika mola",
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),

                if (!focusService.isRunning) SizedBox(height: short ? 8 : 16),
                
                // Müzik / Ses Seçim Yatay Çubuğu
                _buildSoundChipsRow(context, focusService),
                
                SizedBox(height: short ? 12 : 20),

                if (!focusService.isRunning && !focusService.isBreakTime)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      children: [
                        ActionChip(
                          backgroundColor: focusService.selectedSubject != null ? primaryColor : null,
                          label: Text(
                            focusService.selectedSubject == null ? 'Ders seç' : 'Ders: ${focusService.selectedSubject}',
                            style: focusService.selectedSubject != null ? TextStyle(color: Theme.of(context).colorScheme.onPrimary) : null,
                          ),
                          avatar: Icon(
                            Icons.label_outline,
                            color: focusService.selectedSubject != null ? Theme.of(context).colorScheme.onPrimary : textColor,
                          ),
                          onPressed: () => _showSubjectPicker(context, focusService),
                        ),
                        // Seçmek zorunlu değil ama neden seçmeye değdiği görünsün
                        if (focusService.selectedSubject == null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6, left: 24, right: 24),
                            child: Text(
                              "Ders seçersen odak süren Ormanım'da derslere göre görünür.",
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          ),
                      ],
                    ),
                  ),

                ],
                actions: [
                if (!focusService.isRunning)
                  FilledButton.icon(
                    onPressed: () async {
                      HapticFeedback.lightImpact();
                      // Kilit ekranındaki sayaç için bildirim izni: henüz sorulmadıysa bir kez, sayaç
                      // başlamadan önce (izin penceresi uygulamayı arka plana atıp seansı bitirmesin).
                      // Reddedilirse seans yine başlar, yalnızca kilit ekranında görünmez.
                      await NotificationService.instance.requestPermissionsOnce();
                      if (!context.mounted || focusService.isRunning) return;
                      if (focusService.isBreakTime) {
                        focusService.startTimer(); // Direkt başlat (Breathe pass)
                      } else {
                        _startFocusWithBreathing(focusService);
                      }
                    },
                    icon: Icon(focusService.isBreakTime ? Icons.free_breakfast : Icons.play_arrow),
                    label: Text(
                      focusService.isBreakTime
                          ? 'Molayı başlat'
                          : (focusService.isFailed || focusService.isCompleted ? 'Yeniden başla' : 'Odaklanmaya başla'),
                    ),
                    style: _actionStyle(primaryColor),
                  )
                else if (focusService.isBreakTime)
                  FilledButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      focusService.stopTimer(); // Mola erken bitirilir; fidan kurumaz
                    },
                    icon: const Icon(Icons.skip_next),
                    label: const Text('Molayı bitir'),
                    style: _actionStyle(primaryColor),
                  )
                else
                  // Seriyi ve fidanı kaybettiren işlem: yanlışlıkla basılmasın diye basılı tutarak onay
                  HoldToConfirmButton(
                    label: 'Pes et',
                    icon: Icons.close,
                    hint: 'Pes etmek için basılı tut. Fidan kurur.',
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                    onConfirmed: focusService.stopTimer,
                  ),
                if (!focusService.isRunning && focusService.isBreakTime)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TextButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        focusService.skipBreak();
                      },
                      child: const Text('Molayı atla'),
                    ),
                  ),
                ],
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
          ),
        );
      },
    );
  }
}

/// Kaydırılan alanın altında içerik varken alt kenar zemine doğru solar: kenarda yarım kalan öğe
/// ("Ders seç") kesik değil, aşağıda devamı var gibi okunur; sona kaydırınca solma kalkar.
/// İçeriğin üstünde ayrı çizilir: her saniye değişen sayaç yeniden çizilirken bu katman çizilmez
/// (ShaderMask gibi tüm alanı katmana alan bir çözüm, seans boyunca her karede iş çıkarırdı).
class _ScrollEdgeFade extends StatefulWidget {
  final Color color;
  final Widget child;

  const _ScrollEdgeFade({required this.color, required this.child});

  @override
  State<_ScrollEdgeFade> createState() => _ScrollEdgeFadeState();
}

class _ScrollEdgeFadeState extends State<_ScrollEdgeFade> {
  bool _moreBelow = false;

  // İlk yerleşimde ve içerik boyu değişince (ScrollMetricsNotification) ve kaydırırken çağrılır.
  // Yalnızca bu alanın kendi kaydırması sayılır (depth 0); içerideki yana kayan ses çipleri sayılmaz.
  bool _update(ScrollMetrics metrics, int depth) {
    if (depth != 0) return false;
    final moreBelow = metrics.extentAfter > 1;
    if (moreBelow != _moreBelow) setState(() => _moreBelow = moreBelow);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) => _update(notification.metrics, notification.depth),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (notification) => _update(notification.metrics, notification.depth),
        child: Stack(
          fit: StackFit.passthrough, // kaydırılan alan eskisi gibi tüm yeri kaplar
          children: [
            widget.child,
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 32,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _moreBelow ? 1 : 0,
                  duration: motion(context, const Duration(milliseconds: 200)),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [widget.color.withValues(alpha: 0), widget.color],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Seans tamamlanınca bir kez: halkanın arkasından yumuşak bir ışık yayılıp söner, halka ve bitki
/// hafifçe büyüyüp yerine oturur (konfeti yerine, uygulamanın sakin diliyle). Sayfa görünmüyorsa
/// (başka sekme, uygulama donmuşken biten seans) ya da animasyonlar kapalıysa oynamaz.
class _CompletionGlow extends StatefulWidget {
  final ValueListenable<int> trigger;
  final Color color;
  final Widget child;

  const _CompletionGlow({required this.trigger, required this.color, required this.child});

  @override
  State<_CompletionGlow> createState() => _CompletionGlowState();
}

class _CompletionGlowState extends State<_CompletionGlow> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  // Işık halkanın boyunda belirir, dışa doğru genişleyerek söner
  static final Animatable<double> _glowScale = Tween(begin: 0.9, end: 1.4).chain(CurveTween(curve: Curves.easeOutCubic));
  static final Animatable<double> _glowOpacity = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: Curves.easeOut)), weight: 20),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: Curves.easeIn)), weight: 80),
  ]);
  // Halka ve bitki: %5 büyür, yerine oturur
  static final Animatable<double> _settle = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.05).chain(CurveTween(curve: Curves.easeOut)), weight: 30),
    TweenSequenceItem(tween: Tween(begin: 1.05, end: 1.0).chain(CurveTween(curve: Curves.easeInOut)), weight: 70),
  ]);

  @override
  void initState() {
    super.initState();
    widget.trigger.addListener(_play);
  }

  @override
  void didUpdateWidget(_CompletionGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger) {
      oldWidget.trigger.removeListener(_play);
      widget.trigger.addListener(_play);
    }
  }

  @override
  void dispose() {
    widget.trigger.removeListener(_play);
    _controller.dispose();
    super.dispose();
  }

  void _play() {
    if (!mounted || reduceMotion(context) || !TickerMode.valuesOf(context).enabled) return;
    _controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        // Yapı hep aynı (Stack + ölçek): halkanın içindeki geçişler kutlama başlarken sıfırlanmasın
        final playing = _controller.isAnimating;
        final t = _controller.value;
        final glow = 0.32 * _glowOpacity.transform(t);
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (playing)
              Positioned.fill(
              child: IgnorePointer(
                child: Transform.scale(
                  scale: _glowScale.transform(t),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      // Kenara doğru aynı rengin saydamına söner (saydam siyaha değil)
                      gradient: RadialGradient(
                        colors: [widget.color.withValues(alpha: 0), widget.color.withValues(alpha: glow), widget.color.withValues(alpha: 0)],
                        stops: const [0.45, 0.8, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Transform.scale(key: const ValueKey('settle'), scale: playing ? _settle.transform(t) : 1.0, child: child),
          ],
        );
      },
    );
  }
}

