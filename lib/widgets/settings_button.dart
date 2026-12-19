import 'package:flutter/material.dart';
import '../screens/settings/settings_page.dart';

/// Üst çubuktaki Ayarlar düğmesi (Bugün ve Ormanım). Ayarlar günlük bir hedef olmadığı için alt
/// çubukta yer kaplamaz.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Ayarlar',
      icon: const Icon(Icons.settings_outlined),
      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage())),
    );
  }
}
