import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/responsive.dart';
import '../../widgets/exam_date_picker.dart';
import '../../services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import '../../providers/question_provider.dart';
import '../onboarding/exam_selection_page.dart';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter/foundation.dart';
import '../../core/constants.dart';
import '../../services/backup_service.dart';
import '../../services/crash_reporting.dart';
import '../../services/review_service.dart';
import '../../services/stats_service.dart';
import '../../services/support_links.dart';
import '../../providers/theme_provider.dart';
import '../../providers/streak_provider.dart';
import '../../widgets/app_card.dart';
import '../../widgets/brand_mark.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _isNotificationEnabled = true;
  TimeOfDay? _notificationTime;
  bool _crashReportsEnabled = true;
  // pubspec.yaml'daki sürüm; elle yazılınca yeni sürümde eski kalıyordu
  String? _version;

  @override
  void initState() {
    super.initState();
    _loadNotificationSettings();
    _loadVersion();
    CrashReporting.isEnabled().then((enabled) {
      if (mounted) setState(() => _crashReportsEnabled = enabled);
    });
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _version = info.version);
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
  }

  Future<void> _loadNotificationSettings() async {
    final prefs = await SharedPreferences.getInstance();
    // Default olarak bildirimleri açık kabul edelim, istenirse 'notifications_enabled' da tutulabilir
    final enabled = prefs.getBool('notifications_enabled') ?? true;
    final time = await NotificationService.instance.getNotificationTime();
    
    if (mounted) {
      setState(() {
        _isNotificationEnabled = enabled;
        _notificationTime = time;
      });
    }
  }

  Future<void> _toggleNotification(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notifications_enabled', value);
    
    setState(() {
      _isNotificationEnabled = value;
    });

    if (value) {
      // Bildirimleri aç (izin reddedilirse anahtarı geri kapat)
      final granted = await NotificationService.instance.requestPermissions();
      if (!granted) {
        await prefs.setBool('notifications_enabled', false);
        if (mounted) {
          setState(() {
            _isNotificationEnabled = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Bildirim izni verilmedi. Telefon ayarlarından açabilirsin.')),
          );
        }
        return;
      }
      final time = _notificationTime ?? const TimeOfDay(hour: 20, minute: 0);
      await NotificationService.instance.scheduleDailyNotification(time.hour, time.minute);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
           const SnackBar(content: Text('Hatırlatıcı açıldı.')),
        );
      }
    } else {
      // Bildirimleri kapat
      NotificationService.instance.cancelDailyReminder();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
           const SnackBar(content: Text('Hatırlatıcı kapatıldı.')),
        );
      }
    }
  }
  
  Future<void> _changeNotificationTime() async {
    final initialTime = _notificationTime ?? const TimeOfDay(hour: 20, minute: 0);
    
    // Saat seçici uygulamanın temasını (açık/koyu) kullanır
    final TimeOfDay? newTime = await showTimePicker(
      context: context,
      initialTime: initialTime,
    );

    if (newTime != null && newTime != initialTime) {
      await NotificationService.instance.saveNotificationTime(newTime);
      setState(() {
        _notificationTime = newTime;
        _isNotificationEnabled = true; // Saati değiştirirse otomatik aç
      });
      
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('notifications_enabled', true);

      await NotificationService.instance.scheduleDailyNotification(newTime.hour, newTime.minute);

      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('Hatırlatma saati ${newTime.format(context)} olarak ayarlandı.')));
      }
    }
  }

  Future<void> _launchUrl(String urlString) async {
    final Uri url = Uri.parse(urlString);
    bool launched = false;
    try {
      launched = await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bağlantı açılamadı. İnternet bağlantını kontrol et.')),
      );
    }
  }

  // --- DESTEK ---

  Future<void> _sendFeedback(String email) async {
    final platformName = defaultTargetPlatform == TargetPlatform.iOS ? 'iOS' : 'Android';
    bool launched = false;
    try {
      launched = await launchUrl(
        feedbackMailUri(email, version: _version, platformName: platformName),
        mode: LaunchMode.externalApplication,
      );
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    }
    if (!launched) {
      // E-posta uygulaması yoksa adres yine de kaybolmasın
      await Clipboard.setData(ClipboardData(text: email));
      _showSnack('E-posta uygulaması açılamadı. Adres panoya kopyalandı: $email');
    }
  }

  Future<void> _rateApp() async {
    final opened = await ReviewService.instance.openStoreListing(appStoreId: AppConstants.appStoreId);
    if (!opened) _showSnack('Mağaza sayfası açılamadı.');
  }

  Future<void> _shareApp() async {
    // iPad'de paylaşım penceresinin konumu için gerekli
    final box = context.findRenderObject() as RenderBox?;
    try {
      await SharePlus.instance.share(ShareParams(
        text: appShareText(storeUrl(defaultTargetPlatform)),
        subject: AppConstants.appName,
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      _showSnack('Paylaşım menüsü açılamadı.');
    }
  }

  /// Bir ayar satırı; [trailing] verilmezse sağda ilerleme oku
  Widget _tile({required IconData icon, required String title, String? subtitle, Widget? trailing, VoidCallback? onTap}) {
    final theme = Theme.of(context);
    return ListTile(
      leading: Icon(icon, color: theme.colorScheme.primary),
      title: Text(title, style: theme.textTheme.titleSmall),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: trailing ?? Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
      onTap: onTap == null
          ? null
          : () {
              HapticFeedback.lightImpact();
              onTap();
            },
    );
  }

  /// Başlığıyla birlikte bir ayar grubu: satırlar tek kartta, aralarında ince çizgi
  Widget _section(String title, List<Widget> tiles) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(title, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
          ),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, tile) in tiles.indexed) ...[
                  if (index > 0) const Divider(height: 1),
                  tile,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleCrashReports(bool enabled) async {
    setState(() => _crashReportsEnabled = enabled);
    try {
      await CrashReporting.setEnabled(enabled);
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      if (mounted) setState(() => _crashReportsEnabled = !enabled);
      _showSnack('Ayar kaydedilemedi. Lütfen tekrar dene.');
      return;
    }
    // Çalışırken yeniden başlatılmaz; kapatmak ise hemen geçerli
    if (enabled) _showSnack('Hata raporları uygulamayı yeniden açtığında başlar.');
  }

  // --- YEDEKLEME ---

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _showProgressDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 20),
              Expanded(child: Text(message)),
            ],
          ),
        ),
      ),
    );
  }

  void _closeProgressDialog() {
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
  }

  Future<void> _exportBackup() async {
    _showProgressDialog('Yedek hazırlanıyor…');
    File? backupFile;
    try {
      backupFile = await BackupService.exportBackup();
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
    } finally {
      _closeProgressDialog();
    }

    if (!mounted) return;
    if (backupFile == null) {
      _showSnack('Yedek oluşturulamadı. Lütfen tekrar dene.');
      return;
    }

    // iPad'de paylaşım penceresinin konumu için gerekli
    final box = context.findRenderObject() as RenderBox?;
    try {
      await SharePlus.instance.share(ShareParams(
        files: [XFile(backupFile.path)],
        subject: 'Zen Studyo yedeği',
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      _showSnack('Paylaşım menüsü açılamadı.');
    }
  }

  Future<void> _restoreBackup() async {
    final picked = await FilePicker.pickFile(type: FileType.any);
    final path = picked?.path;
    if (path == null || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Yedekten geri yüklensin mi?'),
        content: const Text(
          'Telefondaki tüm sorular, görseller ve istatistikler silinip seçtiğin yedektekilerle değiştirilecek. Bu işlem geri alınamaz.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Geri yükle'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    // Provider'lar async boşluklardan önce alınır
    final questionProvider = context.read<QuestionProvider>();
    final themeProvider = context.read<ThemeProvider>();
    final streakProvider = context.read<StreakProvider>();

    _showProgressDialog('Yedek geri yükleniyor…');
    String message = 'Yedek geri yüklendi.';
    try {
      await BackupService.restoreBackup(path);

      // Uygulamanın tüm durumunu geri yüklenen veriden yeniden oku
      questionProvider.setFilter('Tümü');
      questionProvider.setCategoryFilter('Tümü');
      await questionProvider.loadUserExam();
      // Seri odak seanslarından da hesaplanır; sorular okununca güncel geçmiş hazır olsun
      await StatsService.instance.reload();
      // İki listeyi yeniden okur; bildirimi yeniden kurar, eski görselleri temizler
      await questionProvider.retryLoad();
      await themeProvider.reload();
      if (questionProvider.loadFailed) {
        await streakProvider.showStored();
      } else {
        await streakProvider.refresh(questionProvider.earliestReview); // Widget'ı da günceller
      }
      await _loadNotificationSettings();
      // Okuma hatası artık fırlatılmıyor (Bugün sekmesinde "Tekrar dene" çıkar); kullanıcıya başarı denmesin
      if (questionProvider.loadFailed) {
        message = 'Geri yükleme sırasında bir hata oluştu. Lütfen tekrar dene.';
      }
    } on BackupException catch (e) {
      message = e.message;
    } catch (e, stack) {
      Sentry.captureException(e, stackTrace: stack);
      message = 'Geri yükleme sırasında bir hata oluştu. Lütfen tekrar dene.';
    } finally {
      _closeProgressDialog();
    }
    _showSnack(message);
  }

  /// Tema satırı: Sistem / Açık / Koyu
  Widget _buildThemeTile() {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.dark_mode_outlined, color: theme.colorScheme.primary),
              const SizedBox(width: 16),
              Text('Tema', style: theme.textTheme.titleSmall),
            ],
          ),
          const SizedBox(height: 12),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('Sistem'), icon: Icon(Icons.brightness_auto_outlined)),
              ButtonSegment(value: ThemeMode.light, label: Text('Açık'), icon: Icon(Icons.light_mode_outlined)),
              ButtonSegment(value: ThemeMode.dark, label: Text('Koyu'), icon: Icon(Icons.dark_mode_outlined)),
            ],
            selected: {context.watch<ThemeProvider>().themeMode},
            showSelectedIcon: false,
            onSelectionChanged: (selection) {
              HapticFeedback.selectionClick();
              context.read<ThemeProvider>().setThemeMode(selection.first);
            },
          ),
        ],
      ),
    );
  }

  /// Küçük başlık: logo, ad ve sürüm
  Widget _buildHeader() {
    final theme = Theme.of(context);
    return Row(
      children: [
        const BrandMark(size: 52),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(AppConstants.appName, style: theme.textTheme.titleLarge),
              if (_version != null)
                Text('Sürüm $_version', style: TextStyle(fontSize: 14, color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<QuestionProvider>();
    final exam = provider.selectedExam;
    final customDate = provider.customExamDate;

    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      // Başlık dahil bütün sayfa tek liste: başlık sabitken küçük ekranda kartlara yer kalmıyordu
      body: SafeArea(
        top: false,
        // Tablette ayarlar ortada, okunaklı genişlikte (kaydırma bütün ekranda çalışır)
        child: LayoutBuilder(
          builder: (context, constraints) => ListView(
            padding: centeredInsets(context, constraints.maxWidth, bottom: 24).copyWith(top: 8),
            children: [
              _buildHeader(),
              _section('Çalışma', [
                _tile(
                  icon: Icons.history_edu,
                  title: 'Hedef Sınav',
                  subtitle: exam ?? 'Seçilmedi',
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ExamSelectionPage())),
                ),
                // "Diğer" seçiliyse kullanıcının kendi sınav tarihi
                if (exam == 'Diğer')
                  _tile(
                    icon: Icons.event_outlined,
                    title: 'Sınav Tarihi',
                    subtitle: customDate != null ? DateFormat('dd.MM.yyyy').format(customDate) : 'Geri sayım için sınav tarihini seç.',
                    trailing: customDate == null
                        ? null
                        : IconButton(
                            tooltip: 'Tarihi kaldır',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              provider.saveCustomExamDate(null);
                            },
                          ),
                    onTap: () => pickCustomExamDate(context),
                  ),
                _tile(
                  icon: Icons.notifications_active_outlined,
                  title: 'Günlük Hatırlatıcı',
                  subtitle: 'Tekrar yapmadığın günlerde seçtiğin saatte hatırlatır. Bazı telefonlarda (Xiaomi, Huawei gibi) '
                      'zamanında gelmesi için uygulamanın pil kısıtlamasını kapatman gerekebilir.',
                  trailing: Switch(
                    value: _isNotificationEnabled,
                    onChanged: (value) {
                      HapticFeedback.lightImpact();
                      _toggleNotification(value);
                    },
                  ),
                  onTap: () => _toggleNotification(!_isNotificationEnabled),
                ),
                if (_isNotificationEnabled && _notificationTime != null)
                  _tile(
                    icon: Icons.schedule,
                    title: 'Hatırlatma Saati',
                    subtitle: _notificationTime!.format(context),
                    onTap: _changeNotificationTime,
                  ),
              ]),
              _section('Görünüm', [_buildThemeTile()]),
              _section('Veriler', [
                _tile(
                  icon: Icons.upload_file_outlined,
                  title: 'Yedeği Dışa Aktar',
                  subtitle: 'Sorular, görseller ve istatistikler tek dosyada.',
                  onTap: _exportBackup,
                ),
                _tile(
                  icon: Icons.restore_outlined,
                  title: 'Yedekten Geri Yükle',
                  subtitle: 'Mevcut verilerin yerine yedektekiler gelir.',
                  onTap: _restoreBackup,
                ),
              ]),
              _section('Destek', [
                _tile(
                  icon: Icons.mail_outline,
                  title: 'Geri Bildirim Gönder',
                  subtitle: 'Bir hata ya da önerin varsa e-postayla yaz.',
                  onTap: () => _sendFeedback(AppConstants.supportEmail),
                ),
                if (canOpenStoreListing(defaultTargetPlatform))
                  _tile(
                    icon: Icons.star_outline,
                    title: 'Uygulamayı Değerlendir',
                    subtitle: 'Mağazada puan ver ya da yorum yaz.',
                    onTap: _rateApp,
                  ),
                _tile(
                  icon: Icons.share_outlined,
                  title: 'Arkadaşınla Paylaş',
                  subtitle: 'Uygulamanın bağlantısını gönder.',
                  onTap: _shareApp,
                ),
              ]),
              _section('Gizlilik', [
                _tile(
                  icon: Icons.bug_report_outlined,
                  title: 'Hata Raporları',
                  subtitle: 'Uygulama hata verirse teknik ayrıntılar geliştiriciye iletilir. Soruların, fotoğrafların ve notların gönderilmez.',
                  trailing: Switch(
                    value: _crashReportsEnabled,
                    onChanged: (value) {
                      HapticFeedback.lightImpact();
                      _toggleCrashReports(value);
                    },
                  ),
                  onTap: () => _toggleCrashReports(!_crashReportsEnabled),
                ),
                _tile(
                  icon: Icons.privacy_tip_outlined,
                  title: 'Gizlilik Politikası',
                  onTap: () => _launchUrl('https://incredible-houseboat-c4a.notion.site/Zen-Studyo-Gizlilik-Politikas-3e5942423f778001b958ff9ff77f7254'),
                ),
                _tile(
                  icon: Icons.description_outlined,
                  title: 'Açık Kaynak Lisansları',
                  subtitle: 'Kullanılan paketler ve yazı tipi.',
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: AppConstants.appName,
                    applicationVersion: _version == null ? null : 'Sürüm $_version',
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
