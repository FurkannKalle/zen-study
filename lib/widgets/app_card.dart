import 'package:flutter/material.dart';
import '../core/constants.dart';

/// Uygulamanın tek kart biçimi: kart renginde zemin, ince adaçayı kenarlık, 16 köşe, gölgesiz.
/// Zemin Material'da durur ki içindeki InkWell/ListTile dalgası görünsün.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// Verilirse kartın zemini (ör. günün tekrarı kartı); kenarlık çizilmez
  final Color? color;

  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Padding(padding: padding, child: child);
    return Material(
      color: color ?? theme.cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppConstants.borderRadiusMd),
        side: color == null ? BorderSide(color: theme.colorScheme.outlineVariant) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}
