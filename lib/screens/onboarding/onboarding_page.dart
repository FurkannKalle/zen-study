import 'package:flutter/material.dart';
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
      "icon": Icons.spa,
    },
    {
      "title": "Serini Koru",
      "description": "Uygulamayı her gün açtığında serin bir gün uzar. Hatırlatıcıyı istediğin saate kurabilirsin.",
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
      _pageController.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeIn,
      );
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
                            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.8),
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
                          child: Text(
                            "Geç",
                            style: TextStyle(
                              fontSize: 16,
                              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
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
                      ? ElevatedButton(
                          onPressed: _completeOnboarding,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colorScheme.primary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                          ),
                          child: Text(
                            "Başla",
                            style: TextStyle(
                              color: colorScheme.onPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        )
                      : TextButton.icon(
                          onPressed: _nextPage,
                          icon: Icon(Icons.arrow_forward_ios, size: 16, color: colorScheme.primary),
                          label: Text(
                            "İleri",
                            style: TextStyle(
                              fontSize: 16,
                              color: colorScheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          ),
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
