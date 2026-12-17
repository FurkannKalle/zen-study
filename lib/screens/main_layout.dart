import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import '../core/responsive.dart';
import '../services/notification_service.dart';
import 'home/home_page.dart';
import 'home/focus_page.dart';
import 'home/stats_page.dart';
import 'settings/settings_page.dart';

class MainLayout extends StatefulWidget {
  final int initialIndex;
  const MainLayout({super.key, this.initialIndex = 0});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  late int _selectedIndex;
  StreamSubscription<Uri?>? _widgetClicks;
  StreamSubscription<void>? _focusNotificationTaps;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex;
    // Kilit ekranındaki odak sayacına / "Seans tamamlandı" bildirimine dokunulunca da Zen Odak açılsın
    _focusNotificationTaps = NotificationService.instance.focusTaps.listen((_) => _openFocusTab());
    // Uygulama zaten açıkken (arka planda) ana ekran widget'ına dokunulursa da Zen Odak açılsın.
    // Soğuk açılış main.dart'taki initiallyLaunchedFromHomeWidget ile ele alınıyor.
    try {
      _widgetClicks = HomeWidget.widgetClicked.listen(_onWidgetClicked, onError: (_) {});
    } catch (_) {
      // Eklentinin olmadığı ortamlarda (ör. testler) widget dinlenmez
    }
  }

  @override
  void dispose() {
    _widgetClicks?.cancel();
    _focusNotificationTaps?.cancel();
    super.dispose();
  }

  void _onWidgetClicked(Uri? uri) {
    if (uri?.toString() != 'zen://focus') return;
    _openFocusTab();
  }

  void _openFocusTab() {
    if (!mounted) return;
    // Üstte açık bir sayfa (ör. soru ekleme) varsa önce ana düzene dön
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _selectedIndex = 1);
  }

  final List<Widget> _pages = const [
    HomePage(),
    FocusPage(),
    StatsPage(),
    SettingsPage(),
  ];

  // Alt çubuk ve yan çubuk aynı sekmeleri gösterir
  static const List<({IconData icon, IconData selectedIcon, String label})> _tabs = [
    (icon: Icons.menu_book_outlined, selectedIcon: Icons.menu_book, label: 'Kütüphane'),
    (icon: Icons.spa_outlined, selectedIcon: Icons.spa, label: 'Odak'),
    (icon: Icons.forest_outlined, selectedIcon: Icons.forest, label: 'Ormanım'),
    (icon: Icons.settings_outlined, selectedIcon: Icons.settings, label: 'Ayarlar'),
  ];

  void _selectTab(int index) => setState(() => _selectedIndex = index);

  final GlobalKey _pagesKey = GlobalKey();

  Future<void> _showExitDialog(BuildContext context) async {
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          "Çıkış",
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
        content: const Text(
          "Uygulamadan çıkmak istiyor musun?",
          style: TextStyle(fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text("Vazgeç"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
            ),
            onPressed: () {
              SystemNavigator.pop();
            },
            child: const Text("Çık"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        // Başka sekmedeyken geri tuşu önce Kütüphane'ye döner; çıkış yalnızca oradan sorulur
        if (_selectedIndex != 0) {
          setState(() => _selectedIndex = 0);
          return;
        }
        await _showExitDialog(context);
      },
      child: Builder(builder: (context) {
        final colorScheme = Theme.of(context).colorScheme;
        // Anahtar: ekran dönüp çubuk alttan yana geçince sekmeler yeniden kurulmasın (durumları korunur)
        final pages = IndexedStack(key: _pagesKey, index: _selectedIndex, children: _pages);
        // Yatay telefon ve tablette sekmeler solda: alt çubuk zaten kısa olan yüksekliği yemesin
        final useRail = isWideLandscape(MediaQuery.sizeOf(context));
        return Scaffold(
          body: useRail
              ? Row(
                  children: [
                    NavigationRail(
                      selectedIndex: _selectedIndex,
                      onDestinationSelected: _selectTab,
                      labelType: NavigationRailLabelType.all,
                      groupAlignment: 0, // dikeyde ortada: yatay telefonda başparmağa yakın
                      backgroundColor: colorScheme.surface,
                      indicatorColor: colorScheme.primary.withValues(alpha: 0.2),
                      destinations: [
                        for (final tab in _tabs)
                          NavigationRailDestination(
                            icon: Icon(tab.icon),
                            selectedIcon: Icon(tab.selectedIcon),
                            label: Text(tab.label),
                          ),
                      ],
                    ),
                    VerticalDivider(width: 1, thickness: 1, color: colorScheme.onSurface.withValues(alpha: 0.08)),
                    // Çentik / sistem çubuğu payını soldaki çubuk karşıladı; sayfalar bir daha eklemesin
                    Expanded(child: MediaQuery.removePadding(context: context, removeLeft: true, child: pages)),
                  ],
                )
              : pages,
          bottomNavigationBar: useRail
              ? null
              : NavigationBar(
                  selectedIndex: _selectedIndex,
                  onDestinationSelected: _selectTab,
                  backgroundColor: colorScheme.surface,
                  indicatorColor: colorScheme.primary.withValues(alpha: 0.2),
                  destinations: [
                    for (final tab in _tabs)
                      NavigationDestination(icon: Icon(tab.icon), selectedIcon: Icon(tab.selectedIcon), label: tab.label),
                  ],
                ),
        );
      }),
    );
  }
}
