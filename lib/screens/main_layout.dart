import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:provider/provider.dart';
import '../core/motion.dart';
import '../core/responsive.dart';
import '../core/tab_back_handler.dart';
import '../providers/question_provider.dart';
import '../services/notification_service.dart';
import 'add_question/add_question_page.dart';
import 'all_questions/all_questions_page.dart';
import 'home/home_page.dart';
import 'home/focus_page.dart';
import 'home/stats_page.dart';

typedef _Tab = ({IconData icon, IconData selectedIcon, String label});

class MainLayout extends StatefulWidget {
  static const int todayTab = 0;
  static const int libraryTab = 1;
  static const int focusTab = 2;
  static const int forestTab = 3;

  final int initialIndex;
  const MainLayout({super.key, this.initialIndex = todayTab});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late int _selectedIndex;
  // Sekme değişince yeni sekme kısa bir solmayla gelir (Material 3'ün gezinme çubuğu önerisi);
  // sekmeler IndexedStack'te kalır, durumları korunur
  late final AnimationController _tabFade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: 1,
  );
  late final Animation<double> _tabOpacity = CurvedAnimation(parent: _tabFade, curve: Curves.easeOut);
  // Sekmeler ilk açıldığında kurulur (açılışta kütüphanenin küçük resimleri boşuna çözülmesin),
  // sonra durumları korunur
  late final Set<int> _visited;
  StreamSubscription<Uri?>? _widgetClicks;
  StreamSubscription<void>? _focusNotificationTaps;
  DateTime _today = DateUtils.dateOnly(DateTime.now());

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex;
    _visited = {_selectedIndex, MainLayout.todayTab};
    WidgetsBinding.instance.addObserver(this);
    // Kilit ekranındaki odak sayacına / "Seans tamamlandı" bildirimine dokunulunca da Odak açılsın
    _focusNotificationTaps = NotificationService.instance.focusTaps.listen((_) => _openTab(MainLayout.focusTab));
    // Uygulama zaten açıkken (arka planda) ana ekran widget'ına dokunulursa. Soğuk açılış
    // main.dart'taki initiallyLaunchedFromHomeWidget ile ele alınıyor.
    try {
      _widgetClicks = HomeWidget.widgetClicked.listen(_onWidgetClicked, onError: (_) {});
    } catch (_) {
      // Eklentinin olmadığı ortamlarda (ör. testler) widget dinlenmez
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _widgetClicks?.cancel();
    _focusNotificationTaps?.cancel();
    _tabFade.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Uygulama geceyi açık geçirdiyse "Bugün" dünün listesinde kalmasın; seri de yeni güne göre hesaplansın
    final today = DateUtils.dateOnly(DateTime.now());
    if (today == _today) return;
    _today = today;
    final provider = context.read<QuestionProvider>();
    provider.loadDueQuestions();
    provider.loadAllQuestions();
  }

  void _onWidgetClicked(Uri? uri) {
    // Widget bekleyen tekrarları ve seriyi gösterir: Bugün'e götürür. zen://focus, uygulama
    // güncellenip widget henüz yenilenmediyse gelir.
    switch (uri?.toString()) {
      case 'zen://today':
        _openTab(MainLayout.todayTab);
      case 'zen://focus':
        _openTab(MainLayout.focusTab);
    }
  }

  void _openTab(int index) {
    if (!mounted) return;
    // Üstte açık bir sayfa (ör. soru ekleme) varsa önce ana düzene dön
    Navigator.of(context).popUntil((route) => route.isFirst);
    _selectTab(index);
  }

  static final List<_Tab> _tabs = [
    (icon: Icons.today_outlined, selectedIcon: Icons.today, label: 'Bugün'),
    (icon: Icons.menu_book_outlined, selectedIcon: Icons.menu_book, label: 'Kütüphane'),
    (icon: Icons.timer_outlined, selectedIcon: Icons.timer, label: 'Odak'),
    (icon: Icons.forest_outlined, selectedIcon: Icons.forest, label: 'Ormanım'),
  ];

  final List<GlobalKey> _pageKeys = List.generate(4, (_) => GlobalKey());
  late final List<Widget> _pages = [
    HomePage(key: _pageKeys[MainLayout.todayTab]),
    AllQuestionsPage(key: _pageKeys[MainLayout.libraryTab]),
    FocusPage(key: _pageKeys[MainLayout.focusTab]),
    StatsPage(key: _pageKeys[MainLayout.forestTab]),
  ];

  void _selectTab(int index) {
    if (index != _selectedIndex) {
      if (reduceMotion(context)) {
        _tabFade.value = 1;
      } else {
        _tabFade.forward(from: 0);
      }
    }
    setState(() {
      _selectedIndex = index;
      _visited.add(index);
    });
  }

  // Çubuğun ortasındaki "Soru ekle" sekme değildir: soru ekleme sayfasını açar, seçili sekme
  // değişmez. Yüzen düğme telefonda kaydırılan içeriğin üstüne biniyordu. Çubuktaki sıra:
  // Bugün, Kütüphane, Soru ekle, Odak, Ormanım; bu yüzden çubuk sırası sekme sırası değildir.
  static const int _addSlot = 2;
  static int _slotOf(int tab) => tab < _addSlot ? tab : tab + 1;

  void _onDestinationSelected(int slot) {
    if (slot == _addSlot) {
      _openAddQuestion();
      return;
    }
    _selectTab(slot < _addSlot ? slot : slot - 1);
  }

  void _openAddQuestion() {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(MaterialPageRoute(builder: (context) => const AddQuestionPage()));
  }

  // Etiketler tek satırda kalsın: alt çubukta yazı büyütmesi, en uzun etiket ("Kütüphane",
  // 1,0 ölçekte yaklaşık 62 dp) öğe genişliğine sığdığı kadar uygulanır. Yan çubukta Material'ın
  // alt çubuktaki sınırı (1,3): beş öğe yatay telefonun kısa yüksekliğine sığsın.
  static const double _longestLabelWidth = 62;
  static const double _railMaxTextScale = 1.3;

  /// Sekme simgelerinden ayrılsın diye dolu: uygulamanın ana eylemi
  static Widget _addIcon(ColorScheme colorScheme) => Container(
        width: 48,
        height: 32,
        decoration: BoxDecoration(color: colorScheme.primary, borderRadius: BorderRadius.circular(16)),
        child: Icon(Icons.add, color: colorScheme.onPrimary),
      );

  final GlobalKey _pagesKey = GlobalKey();

  Future<void> _showExitDialog(BuildContext context) async {
    final exit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Uygulamadan çıkılsın mı?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Vazgeç')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Çık')),
        ],
      ),
    );
    if (exit == true) SystemNavigator.pop();
  }

  void _onBack(BuildContext context) {
    // Önce sekmenin içindeki durum (seçim modu, karalama kağıdı) kapanır
    final page = _pageKeys[_selectedIndex].currentState;
    if (page is TabBackHandler && (page as TabBackHandler).handleBack()) return;
    // Başka sekmedeyken geri tuşu önce Bugün'e döner; çıkış yalnızca oradan sorulur
    if (_selectedIndex != MainLayout.todayTab) {
      _selectTab(MainLayout.todayTab);
      return;
    }
    _showExitDialog(context);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _onBack(context);
      },
      child: Builder(builder: (context) {
        final colorScheme = Theme.of(context).colorScheme;
        // Anahtar: ekran dönüp çubuk alttan yana geçince sekmeler yeniden kurulmasın (durumları korunur)
        final pages = FadeTransition(
          key: _pagesKey,
          opacity: _tabOpacity,
          child: IndexedStack(
            index: _selectedIndex,
            children: [
              for (var i = 0; i < _pages.length; i++)
                // Görünmeyen sekmede animasyon durur: hedef kutlaması sekme açılınca oynasın
                TickerMode(
                  enabled: i == _selectedIndex,
                  child: _visited.contains(i) ? _pages[i] : const SizedBox.shrink(),
                ),
            ],
          ),
        );
        // Yatay telefon ve tablette sekmeler solda: alt çubuk zaten kısa olan yüksekliği yemesin
        final useRail = isWideLandscape(MediaQuery.sizeOf(context));
        return Scaffold(
          body: useRail
              ? Row(
                  children: [
                    MediaQuery.withClampedTextScaling(
                      maxScaleFactor: _railMaxTextScale,
                      child: NavigationRail(
                        selectedIndex: _slotOf(_selectedIndex),
                        onDestinationSelected: _onDestinationSelected,
                        labelType: NavigationRailLabelType.all,
                        groupAlignment: 0, // dikeyde ortada: yatay telefonda başparmağa yakın
                        backgroundColor: colorScheme.surface,
                        indicatorColor: colorScheme.secondaryContainer,
                        destinations: [
                          for (final tab in _tabs.take(_addSlot)) _railDestination(tab),
                          NavigationRailDestination(icon: _addIcon(colorScheme), label: const Text('Soru ekle')),
                          for (final tab in _tabs.skip(_addSlot)) _railDestination(tab),
                        ],
                      ),
                    ),
                    VerticalDivider(width: 1, thickness: 1, color: colorScheme.outlineVariant),
                    // Çentik / sistem çubuğu payını soldaki çubuk karşıladı; sayfalar bir daha eklemesin.
                    // Builder: context Scaffold'un içinden gelmeli, yoksa klavye payı sayfalarda ikinci kez düşülür
                    Expanded(
                      child: Builder(
                        builder: (context) => MediaQuery.removePadding(context: context, removeLeft: true, child: pages),
                      ),
                    ),
                  ],
                )
              : pages,
          bottomNavigationBar: useRail
              ? null
              : MediaQuery.withClampedTextScaling(
                  maxScaleFactor: math.max(1.0, MediaQuery.sizeOf(context).width / (_tabs.length + 1) / _longestLabelWidth),
                  child: NavigationBar(
                    selectedIndex: _slotOf(_selectedIndex),
                    onDestinationSelected: _onDestinationSelected,
                    backgroundColor: colorScheme.surface,
                    indicatorColor: colorScheme.secondaryContainer,
                    destinations: [
                      for (final tab in _tabs.take(_addSlot)) _barDestination(tab),
                      NavigationDestination(icon: _addIcon(colorScheme), label: 'Soru ekle'),
                      for (final tab in _tabs.skip(_addSlot)) _barDestination(tab),
                    ],
                  ),
                ),
        );
      }),
    );
  }

  static NavigationDestination _barDestination(_Tab tab) =>
      NavigationDestination(icon: Icon(tab.icon), selectedIcon: Icon(tab.selectedIcon), label: tab.label);

  static NavigationRailDestination _railDestination(_Tab tab) =>
      NavigationRailDestination(icon: Icon(tab.icon), selectedIcon: Icon(tab.selectedIcon), label: Text(tab.label));
}
