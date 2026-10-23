import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Yanlışlıkla tetiklenmemesi gereken işlemler için: basılı tutunca dolar, dolunca [onConfirmed] çalışır.
/// Erken bırakılırsa geri boşalır. Kısa dokunuşta [hint] gösterilir.
class HoldToConfirmButton extends StatefulWidget {
  final String label;
  final IconData icon;
  final VoidCallback onConfirmed;
  final Color backgroundColor;
  final Color foregroundColor;
  final Duration holdDuration;
  final String hint;

  const HoldToConfirmButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onConfirmed,
    required this.backgroundColor,
    required this.foregroundColor,
    this.holdDuration = const Duration(milliseconds: 1200),
    this.hint = 'Onaylamak için basılı tut',
  });

  @override
  State<HoldToConfirmButton> createState() => _HoldToConfirmButtonState();
}

class _HoldToConfirmButtonState extends State<HoldToConfirmButton> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.holdDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          HapticFeedback.heavyImpact();
          widget.onConfirmed();
          _controller.reset();
        }
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _startHold() {
    HapticFeedback.selectionClick();
    _controller.forward();
  }

  void _cancelHold() {
    if (_controller.status != AnimationStatus.completed) {
      _controller.reverse();
    }
  }

  void _showHint() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(widget.hint), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${widget.label}. ${widget.hint}',
      child: GestureDetector(
        onTap: _showHint,
        onLongPressStart: (_) => _startHold(),
        onLongPressEnd: (_) => _cancelHold(),
        onLongPressCancel: _cancelHold,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: Stack(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                    color: widget.backgroundColor,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(widget.icon, color: widget.foregroundColor),
                        const SizedBox(width: 8),
                        Text(
                          widget.label,
                          style: TextStyle(color: widget.foregroundColor, fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ],
                    ),
                  ),
                  // Dolum göstergesi: basılı tuttukça soldan sağa koyulaşır
                  Positioned.fill(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: _controller.value,
                      child: Container(color: Colors.black.withValues(alpha: 0.25)),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
