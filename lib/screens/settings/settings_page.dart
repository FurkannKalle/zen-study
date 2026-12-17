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
        final colorScheme = Theme.of(context).colorScheme;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Hatırlatma saati ${newTime.format(context)} olarak ayarlandı.',
              style: TextStyle(color: colorScheme.onPrimary, fontWeight: FontWeight.bold),
            ),
            backgroundColor: colorScheme.primary,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
        );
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

  /// Destek kartındaki bir satır (diğer kartlardaki satırlarla aynı görünüm)
  Widget _supportTile(ThemeData theme, {required IconData icon, required String title, String? subtitle, required VoidCallback onTap}) {
    return ListTile(
      leading: Icon(icon, color: theme.colorScheme.primary),
      title: Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface)),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: const Icon(Icons.chevron_right, color: Colors.grey),
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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

  /// Hata raporları anahtarı, gizlilik politikası ve açık kaynak lisansları
  Widget _buildPrivacyCard(ThemeData theme) {
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          ListTile(
            leading: Icon(Icons.bug_report_outlined, color: theme.colorScheme.primary),
            title: Text('Hata Raporları', style: TextStyle(fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface)),
            subtitle: const Text('Uygulama hata verirse teknik ayrıntılar geliştiriciye iletilir. Soruların, fotoğrafların ve notların gönderilmez.'),
            trailing: Switch(
              value: _crashReportsEnabled,
              onChanged: (value) {
                HapticFeedback.lightImpact();
                _toggleCrashReports(value);
              },
              activeThumbColor: theme.colorScheme.primary,
            ),
            onTap: () {
              HapticFeedback.lightImpact();
              _toggleCrashReports(!_crashReportsEnabled);
            },
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          Divider(height: 1, color: theme.colorScheme.onSurface.withValues(alpha: 0.1)),
          _supportTile(theme,
              icon: Icons.privacy_tip_outlined,
              title: 'Gizlilik Politikası',
              onTap: () => _launchUrl('https://incredible-houseboat-c4a.notion.site/Zen-Studyo-Gizlilik-Politikas-3e5942423f778001b958ff9ff77f7254')),
          Divider(height: 1, color: theme.colorScheme.onSurface.withValues(alpha: 0.1)),
          _supportTile(theme,
              icon: Icons.description_outlined,
              title: 'Açık Kaynak Lisansları',
              subtitle: 'Kullanılan paketler ve yazı tipi.',
              onTap: () => showLicensePage(
                    context: context,
                    applicationName: AppConstants.appName,
                    applicationVersion: _version == null ? null : 'Sürüm $_version',
                  )),
        ],
      ),
    );
  }

  Widget _buildSupportCard(ThemeData theme) {
    final tiles = <Widget>[
      _supportTile(theme,
          icon: Icons.mail_outline,
          title: 'Geri Bildirim Gönder',
          subtitle: 'Bir hata ya da önerin varsa e-postayla yaz.',
          onTap: () => _sendFeedback(AppConstants.supportEmail)),
      if (canOpenStoreListing(defaultTargetPlatform))
        _supportTile(theme,
            icon: Icons.star_outline,
            title: 'Uygulamayı Değerlendir',
            subtitle: 'Mağazada puan ver ya da yorum yaz.',
            onTap: _rateApp),
      _supportTile(theme,
          icon: Icons.share_outlined,
          title: 'Arkadaşınla Paylaş',
          subtitle: 'Uygulamanın bağlantısını gönder.',
          onTap: _shareApp),
    ];
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) Divider(height: 1, color: theme.colorScheme.onSurface.withValues(alpha: 0.1)),
            tiles[i],
          ],
        ],
      ),
    );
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
      // İki listeyi yeniden okur; bildirimi yeniden kurar, eski görselleri temizler
      await questionProvider.retryLoad();
      await StatsService.instance.reload();
      await themeProvider.reload();
      await streakProvider.checkStreak(); // Widget'ı da günceller
      await _loadNotificationSettings();
      // Okuma hatası artık fırlatılmıyor (ana sayfada "Tekrar dene" çıkar); kullanıcıya başarı denmesin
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

  /// Hedef sınav; "Diğer" seçiliyse altında kullanıcının kendi sınav tarihi
  Widget _buildExamCard(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.watch<QuestionProvider>();
    final exam = provider.selectedExam;
    final customDate = provider.customExamDate;
    final titleStyle = TextStyle(fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface);

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          ListTile(
            leading: Icon(Icons.history_edu, color: theme.colorScheme.primary),
            title: Text('Hedef Sınav', style: titleStyle),
            subtitle: Text(exam != null ? 'Seçili: $exam' : 'Seçilmedi'),
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () {
              HapticFeedback.lightImpact();
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ExamSelectionPage()),
              );
            },
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          if (exam == 'Diğer') ...[
            Divider(height: 1, color: theme.colorScheme.onSurface.withValues(alpha: 0.1)),
            ListTile(
              leading: Icon(Icons.event_outlined, color: theme.colorScheme.primary),
              title: Text('Sınav Tarihi', style: titleStyle),
              subtitle: Text(
                customDate != null ? DateFormat('dd.MM.yyyy').format(customDate) : 'Geri sayım için sınav tarihini seç.',
              ),
              trailing: customDate != null
                  ? IconButton(
                      tooltip: 'Tarihi kaldır',
                      icon: const Icon(Icons.close, color: Colors.grey),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        provider.saveCustomExamDate(null);
                      },
                    )
                  : const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: () {
                HapticFeedback.lightImpact();
                pickCustomExamDate(context);
              },
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        title: const Text('Ayarlar'),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      // Başlık dahil bütün sayfa tek liste: başlık sabitken küçük ekranda kartlara yer kalmıyordu
      body: SafeArea(
        // Tablette ayarlar ortada, okunaklı genişlikte (kaydırma bütün ekranda çalışır)
        child: LayoutBuilder(builder: (context, constraints) => ListView(
                padding: centeredInsets(context, constraints.maxWidth, bottom: 24),
                children: [
                  const SizedBox(height: 40),
                  // App Logo veya Zen Icon
                  Center(
                    child: Icon(
                      Icons.spa,
                      size: 80,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  // App Name
                  Center(
                    child: Text(
                      'Zen Studyo',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Version
                  Center(
                    child: Text(
                      _version == null ? '' : 'Sürüm $_version',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                  const SizedBox(height: 40),
                  // --- Bildirim Ayarı ---
                  Card(
                    elevation: 0,
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Column(
                      children: [
                        ListTile(
                          leading: Icon(Icons.notifications_active_outlined, color: theme.colorScheme.primary),
                          title: Text(
                            'Günlük Hatırlatıcı',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Tekrar yapmadığın günlerde seçtiğin saatte hatırlatır.'),
                              const SizedBox(height: 4),
                              Text(
                                'Xiaomi, Huawei gibi bazı telefonlarda bildirimin zamanında gelmesi için bu uygulamanın pil kısıtlamasını kapatman gerekebilir.',
                                // Sabit gri koyu kartta okunmuyordu (yaklaşık 3:1)
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontStyle: FontStyle.italic,
                                  color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                                ),
                              ),
                            ],
                          ),
                          trailing: Switch(
                            value: _isNotificationEnabled,
                            onChanged: (value) {
                              HapticFeedback.lightImpact();
                              _toggleNotification(value);
                            },
                            activeThumbColor: theme.colorScheme.primary,
                          ),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        if (_isNotificationEnabled && _notificationTime != null) ...[
                          Divider(height: 1, color: theme.colorScheme.onSurface.withValues(alpha: 0.1)),
                          InkWell(
                            onTap: _changeNotificationTime,
                            child: Padding(
                              padding: const EdgeInsets.all(12.0),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.access_time_filled, size: 16, color: theme.colorScheme.primary.withValues(alpha: 0.7)),
                                  const SizedBox(width: 6),
                                  // Büyük yazı boyutunda dar ekranda taşmasın, alt satıra geçsin
                                  Flexible(
                                    child: Text(
                                      'Hatırlatma saati: ${_notificationTime!.format(context)} · Değiştir',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ]
                      ],
                    ),
                  ),
                  
                  const SizedBox(height: 12),

                  // --- Tema (Sistem / Açık / Koyu) ---
                  Card(
                    elevation: 0,
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.dark_mode_outlined, color: theme.colorScheme.primary),
                              const SizedBox(width: 16),
                              Text(
                                'Tema',
                                style: TextStyle(fontWeight: FontWeight.w600, color: theme.colorScheme.onSurface),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: SegmentedButton<ThemeMode>(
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
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  // --- Hedef Sınav (Dinamik) ---
                  _buildExamCard(context),
                  
                  const SizedBox(height: 12),

                  // --- Veri Yedekleme ---
                  Card(
                    elevation: 0,
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Column(
                      children: [
                        ListTile(
                          leading: Icon(Icons.upload_file_outlined, color: theme.colorScheme.primary),
                          title: Text(
                            'Yedeği Dışa Aktar',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          subtitle: const Text('Sorular, görseller ve istatistikler tek dosyada.'),
                          trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _exportBackup();
                          },
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        Divider(height: 1, color: theme.colorScheme.onSurface.withValues(alpha: 0.1)),
                        ListTile(
                          leading: Icon(Icons.restore_outlined, color: theme.colorScheme.primary),
                          title: Text(
                            'Yedekten Geri Yükle',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          subtitle: const Text('Mevcut verilerin yerine yedektekiler gelir.'),
                          trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _restoreBackup();
                          },
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // --- Destek: geri bildirim, değerlendirme, paylaşma ---
                  _buildSupportCard(theme),

                  const SizedBox(height: 12),

                  // --- Gizlilik: hata raporları, gizlilik politikası, lisanslar ---
                  _buildPrivacyCard(theme),
                ],
        )),
      ),
    );
  }
}
