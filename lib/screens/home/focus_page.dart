import 'dart:async';
import 'package:confetti/confetti.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/constants.dart';
import '../../core/responsive.dart';
import '../../providers/question_provider.dart';
import '../../services/focus_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/scratchpad_overlay.dart';
import '../../widgets/hold_to_confirm_button.dart';

class FocusPage extends StatefulWidget {
  const FocusPage({super.key});

  @override
  State<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends State<FocusPage> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late AnimationController _breatheController;
  late Animation<double> _breatheAnimation;
  bool _isBreathing = false;
  bool isScratchpadActive = false;
  Timer? _breathTimer;
  late final ConfettiController _confettiController;

  @override
  void initState() {
    super.initState();
    _breatheController = AnimationController(vsync: this, duration: const Duration(milliseconds: 2500));
    _breatheAnimation = Tween<double>(begin: 0.8, end: 1.5).animate(
      CurvedAnimation(parent: _breatheController, curve: Curves.easeInOut),
    );
    WidgetsBinding.instance.addObserver(this);
    _confettiController = ConfettiController(duration: const Duration(seconds: 2));
    FocusService.instance.completedFocusCount.addListener(_onFocusCompleted);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FocusService.instance.completedFocusCount.removeListener(_onFocusCompleted);
    _breathTimer?.cancel();
    _breatheController.dispose();
    _confettiController.dispose();
    super.dispose();
  }

  // Seans başarıyla bitti: kısa bir kutlama (ağaç ormana eklendi)
  void _onFocusCompleted() {
    if (!mounted) return;
    HapticFeedback.heavyImpact();
    _confettiController.play();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) {
      if (_breatheController.isAnimating) {
        _breatheController.stop(); // Pil tasarrufu: Arka planda animasyon dondur
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_isBreathing && !_breatheController.isAnimating) {
        _breatheController.repeat(reverse: true); // Geri gelindiğinde devam et
      }
    }
  }

  void _startFocusWithBreathing(FocusService focusService) {
    if (_isBreathing) return;
    
    setState(() {
      _isBreathing = true;
    });
    
    _breatheController.repeat(reverse: true);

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
    if (focusService.isFailed) return Colors.grey.shade500;
    if (focusService.isCompleted) return Theme.of(context).colorScheme.primary;
    return Theme.of(context).colorScheme.primary; 
  }

  void _showSubjectPicker(BuildContext context, FocusService focusService) {
    final provider = context.read<QuestionProvider>();
    final List<String> subjects = ['Genel', ...provider.currentSubjects];

    showModalBottomSheet(
      context: context,
      // Renk pencerenin kendisinde: ayrı renkli bir kutu derslerin dokunma dalgasını örtüyordu
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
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

  /// Dikeyde tek sütun; yatay ekranda halka ve süre solda, ayarlar ve düğme sağda (yatay telefonda
  /// tek sütunda başlat düğmesi ekranın altında kalıyordu). Sığarsa ortada durur, sığmazsa kayar.
  /// Tablette kontroller ekran boyu uzamasın diye sınırlı genişlikte.
  Widget _buildResponsiveBody({Widget? breathing, required List<Widget> timerPart, required List<Widget> controls}) {
    Widget column(List<Widget> children, BoxConstraints area) => SingleChildScrollView(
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
        );
    // Yan gezinme çubuğu varken alt çubuk yok: sistem çubuğu ve çentik payı burada bırakılır
    return SafeArea(
      top: false,
      child: LayoutBuilder(builder: (context, constraints) {
        if (breathing != null) return column([breathing], constraints);
        if (isWideLandscape(constraints.biggest)) {
          return Row(
            children: [
              Expanded(child: LayoutBuilder(builder: (context, area) => column(timerPart, area))),
              Expanded(child: LayoutBuilder(builder: (context, area) => column(controls, area))),
            ],
          );
        }
        return column([...timerPart, ...controls], constraints);
      }),
    );
  }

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

    final chips = sounds.entries.map((entry) {
          final isSelected = focusService.selectedSound == entry.key;
          final primaryColor = Theme.of(context).colorScheme.primary; 
          final onSurfaceColor = Theme.of(context).colorScheme.onSurface;
          final onPrimaryColor = Theme.of(context).colorScheme.onPrimary;

          return InkWell(
              onTap: () {
                focusService.setSelectedSound(entry.key);
              },
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: isSelected ? primaryColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isSelected ? primaryColor : onSurfaceColor.withValues(alpha: 0.5),
                    width: 1.5,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(entry.value.$2, size: 18, color: isSelected ? onPrimaryColor : onSurfaceColor),
                    const SizedBox(width: 6),
                    Text(
                      entry.value.$1,
                      style: TextStyle(
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        color: isSelected ? onPrimaryColor : onSurfaceColor,
                      ),
                    ),
                  ],
                ),
              ),
          );
        }).toList();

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
          // Zemin her iki temada da koyu: durum çubuğu simgeleri açık renk olsun
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: const SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: Brightness.light,
              statusBarBrightness: Brightness.dark,
            ),
            child: Scaffold(
              backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFF2A2E2A),
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.heart_broken, size: 100, color: Colors.grey),
                      const SizedBox(height: 24),
                      const Text(
                        "Seans yarıda kaldı",
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        "Uygulamadan 10 saniyeden uzun süre ayrıldığın için seans sona erdi. Hazır olduğunda yeniden başlayabilirsin.",
                        style: TextStyle(fontSize: 16, color: Colors.white70),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 48),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xFF1A3626), // Koyu Orman Yeşili
                          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                        ),
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          focusService.resetPenalty();
                          focusService.resetTimer();
                        },
                        child: const Text("Yeniden başla", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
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

        return Scaffold(
          backgroundColor: bgColor,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            iconTheme: IconThemeData(color: textColor),
            title: Text(
              focusService.isBreakTime ? 'Mola' : 'Odak', 
              style: TextStyle(color: textColor, fontWeight: FontWeight.bold)
            ),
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
                      Text(
                        "Derin bir nefes al.\nSeans birazdan başlıyor.",
                        style: TextStyle(
                          fontSize: 18,
                          fontStyle: FontStyle.italic,
                          color: textColor,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      TextButton(
                        onPressed: () => _finishBreathing(focusService),
                        child: Text('Atla', style: TextStyle(color: primaryColor, fontWeight: FontWeight.bold)),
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
                        style: TextStyle(fontSize: 14, fontStyle: FontStyle.italic, color: textColor),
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
                    return Column(
                      children: [
                        SizedBox(
                          width: ringSize,
                          height: ringSize,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              // Kalan süreyi bir bakışta gösteren ilerleme halkası (saniyeler arası yumuşak akar)
                              TweenAnimationBuilder<double>(
                                tween: Tween(end: focusService.progress),
                                duration: const Duration(seconds: 1),
                                builder: (context, value, _) => SizedBox.expand(
                                  child: CircularProgressIndicator(
                                    value: value,
                                    strokeWidth: 6,
                                    strokeCap: StrokeCap.round,
                                    color: focusService.isFailed ? Colors.grey.shade500 : primaryColor,
                                    backgroundColor: primaryColor.withValues(alpha: 0.12),
                                  ),
                                ),
                              ),
                              TweenAnimationBuilder<double>(
                                tween: Tween(end: (showCoffee ? 120.0 : _getTreeSize(focusService)) * plantScale),
                                duration: const Duration(milliseconds: 900),
                                curve: Curves.easeInOut,
                                builder: (context, size, _) => Icon(
                                  showCoffee ? Icons.coffee : focusService.plantIcon,
                                  size: size,
                                  color: showCoffee ? primaryColor : _getTreeColor(focusService, context),
                                ),
                              ),
                            ],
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
                          focusService.setDuration(val.toInt());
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
                
                SizedBox(height: short ? 16 : 32),

                if (!focusService.isRunning && !focusService.isBreakTime)
                  Padding(
                    padding: EdgeInsets.only(bottom: short ? 8 : 16),
                    child: Column(
                      children: [
                        ActionChip(
                          backgroundColor: focusService.selectedSubject != null ? primaryColor : Colors.transparent,
                          side: BorderSide(color: textColor.withValues(alpha: 0.5)),
                          label: Text(
                            focusService.selectedSubject == null
                                ? 'Ders seç'
                                : 'Ders: ${focusService.selectedSubject}',
                            style: TextStyle(
                              color: focusService.selectedSubject != null ? (isDark ? Colors.black : Colors.white) : textColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          avatar: Icon(
                            Icons.label_outline,
                            color: focusService.selectedSubject != null ? (isDark ? Colors.black : Colors.white) : textColor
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
                              style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.7)),
                            ),
                          ),
                      ],
                    ),
                  ),

                if (!focusService.isRunning)
                  ElevatedButton.icon(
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
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Theme.of(context).colorScheme.onPrimary,  
                      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(30),
                      ),
                      elevation: 5,
                    ),
                  )
                else if (focusService.isBreakTime)
                  ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      focusService.stopTimer(); // Mola erken bitirilir; fidan kurumaz
                    },
                    icon: const Icon(Icons.skip_next),
                    label: const Text('Molayı bitir', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Theme.of(context).colorScheme.onPrimary,
                      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(30),
                      ),
                    ),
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
                    padding: const EdgeInsets.only(top: 8),
                    child: TextButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        focusService.skipBreak();
                      },
                      child: Text('Molayı atla', style: TextStyle(color: textColor.withValues(alpha: 0.75))),
                    ),
                  ),
                ],
              ),

          Align(
            alignment: Alignment.topCenter,
            child: ConfettiWidget(
              confettiController: _confettiController,
              blastDirectionality: BlastDirectionality.explosive,
              shouldLoop: false,
              colors: [primaryColor, Theme.of(context).colorScheme.secondary, AppConstants.easyColor, Colors.amber],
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
      },
    );
  }
}

