import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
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
import '../../services/backup_service.dart';
import '../../services/stats_service.dart';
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
  // pubspec.yaml'daki sürüm; elle yazılınca yeni sürümde eski kalıyordu
  String? _version;

  @override
  void initState() {
    super.initState();
    _loadNotificationSettings();
    _loadVersion();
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
      NotificationService.instance.cancelAllNotifications();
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
      body: SafeArea(
        child: Column(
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
            Text(
              'Zen Studyo',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            // Version
            Text(
              _version == null ? '' : 'Sürüm $_version',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 40),
            // Settings List
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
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
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontStyle: FontStyle.italic,
                                  color: Colors.grey.shade600,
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

                  // --- Gizlilik Politikası ---
                  Card(
                    elevation: 0,
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: ListTile(
                      leading: Icon(Icons.privacy_tip_outlined, color: theme.colorScheme.primary),
                      title: Text(
                        'Gizlilik Politikası',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                      onTap: () => _launchUrl('https://incredible-houseboat-c4a.notion.site/Zen-Study-Privacy-Policy-3e5942423f778001b958ff9ff77f7254?pvs=143'),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
