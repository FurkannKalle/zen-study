import 'package:flutter/material.dart';
import '../core/motion.dart';

/// İlk görünüşte bir kez, hafifçe yükselerek belirir. [delay] ile sırayla belirme (stagger) kurulur.
/// Yeniden çizimlerde tekrar oynamaz; animasyonlar kapalıysa hemen görünür.
class FadeSlideIn extends StatelessWidget {
  final Widget child;
  final Duration delay;
  final Duration duration;

  /// Başlangıçta kaç dp aşağıda durduğu
  final double offset;

  const FadeSlideIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 350),
    this.offset = 12,
  });

  @override
  Widget build(BuildContext context) {
    final total = delay + duration;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motion(context, total),
      // Gecikme süresince yerinde bekler, sonra yumuşakça yerine oturur
      curve: Interval(delay.inMicroseconds / total.inMicroseconds, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, offset * (1 - t)), child: child),
      ),
    );
  }
}
