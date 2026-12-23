import 'package:flutter/material.dart';
import '../../core/motion.dart';
import '../../core/responsive.dart';
import 'package:smooth_page_indicator/smooth_page_indicator.dart';
import 'exam_selection_page.dart';

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  final List<Map<String, dynamic>> _onboardingData = [
    {
      "title": "Yapamadığın Soruları Kaydet",
      "description": "Sorunun fotoğrafını çek, gereken kısmı kırp; ders, konu ve notunla birlikte kaydet.",
      "icon": Icons.crop,
    },
    {
      "title": "Zamanı Gelince Tekrar Et",
      "description": "Her soruyu zor, orta ya da kolay olarak işaretle. Zor dediğin soru ertesi gün, orta dediğin 3 gün sonra gelir. Kolay buldukça aralık 7 günden 60 güne uzar.",
      "icon": Icons.event_repeat,
    },
    {
      "title": "Odak Sayacı",
      "description": "Süreni seç ve çalışmaya başla. Tamamladığın her seans ormanına bir ağaç olarak eklenir.",
      "icon": Icons.timer_outlined,
    },
    {
      "title": "Serini Koru",
      "description": "Tekrar yaptığın ya da odak seansı bitirdiğin her gün serin uzar. Bekleyen tekrarın olmayan günler seriyi bozmaz.",
      "icon": Icons.local_fire_department,
    },
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _completeOnboarding() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => const ExamSelectionPage()),
    );
  }

  void _nextPage() {
    if (_currentPage < _onboardingData.length - 1) {
      // Animasyonlar kapalıysa doğrudan geç (kaydırma animasyonu sıfır süre kabul etmiyor)
      if (reduceMotion(context)) {
        _pageController.jumpToPage(_currentPage + 1);
      } else {
        _pageController.nextPage(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeIn,
        );
      }
    } else {
      _completeOnboarding();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Tüm renkler temadan: koyu modda da okunur kontrast (önceden sabit koyu yeşil koyu zeminde kayboluyordu)
    final colorScheme = Theme.of(context).colorScheme;
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    // Yatay telefonda simge ve boşluklar küçülür: başlık ve açıklama kaydırmadan görünsün
    final short = isShortHeight(MediaQuery.sizeOf(context));

    return Scaffold(
      backgroundColor: backgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _onboardingData.length,
                onPageChanged: (index) {
                  setState(() {
                    _currentPage = index;
                  });
                },
                itemBuilder: (context, index) {
                  // Ortalı; küçük ekran + büyük yazıda sığmazsa dikey kaydırılır (sayfalar yatay kayar, çakışmaz)
                  return Center(
                    child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 40.0),
                    // Tablette açıklama satırları ekran boyu uzamasın
                    child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // İkon Bölümü
                        Container(
                          padding: EdgeInsets.all(short ? 16 : 32),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _onboardingData[index]['icon'],
                            size: short ? 56 : 100,
                            color: colorScheme.primary,
                          ),
                        ),
                        SizedBox(height: short ? 16 : 48),
                        
                        // Başlık Bölümü
                        Text(
                          _onboardingData[index]['title'],
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        SizedBox(height: short ? 12 : 24),
                        
                        // Açıklama Bölümü
                        Text(
                          _onboardingData[index]['description'],
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 16,
                            height: 1.6,
                            fontWeight: FontWeight.w500,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    ),
                    ),
                  );
                },
              ),
            ),
            
            // Alt Navigasyon (SmoothPageIndicator ve Butonlar)
            CenteredContent(
              child: Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, short ? 12 : 32),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Sol: "Geç" Butonu
                  _currentPage == _onboardingData.length - 1
                      ? const SizedBox(width: 60)
                      : TextButton(
                          onPressed: _completeOnboarding,
                          child: const Text('Geç'),
                        ),
                  
                  // Orta: SmoothPageIndicator
                  SmoothPageIndicator(
                    controller: _pageController,
                    count: _onboardingData.length,
                    effect: ExpandingDotsEffect(
                      activeDotColor: colorScheme.primary,
                      dotColor: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.2),
                      dotHeight: 8,
                      dotWidth: 8,
                      expansionFactor: 3,
                    ),
                  ),

                  // Sağ: "İleri" veya "Başla" Butonu
                  _currentPage == _onboardingData.length - 1
                      ? FilledButton(onPressed: _completeOnboarding, child: const Text('Başla'))
                      : TextButton.icon(
                          onPressed: _nextPage,
                          iconAlignment: IconAlignment.end, // ok yazıdan sonra, ilerleme yönünde
                          icon: const Icon(Icons.arrow_forward, size: 18),
                          label: const Text('İleri'),
                        ),
                ],
              ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
