import 'package:flutter/material.dart';
import 'package:signature/signature.dart';

/// Karalama kâğıdı: hesap için boş siyah sayfa. Kapatılıp yeniden açılınca çizim durur; [page]
/// değişince (tekrar ekranında sonraki soru) ya da "Temizle" ile boşalır.
class ScratchpadOverlay extends StatefulWidget {
  final bool isVisible;
  final VoidCallback onClose;
  final Object? page;

  const ScratchpadOverlay({
    super.key,
    required this.isVisible,
    required this.onClose,
    this.page,
  });

  @override
  State<ScratchpadOverlay> createState() => _ScratchpadOverlayState();
}

class _ScratchpadOverlayState extends State<ScratchpadOverlay> {
  late final SignatureController _controller;

  @override
  void initState() {
    super.initState();
    _controller = SignatureController(
      penStrokeWidth: 3.0,
      penColor: const Color(0xFFF4F1EA), // Zen Yulaf/Krem Rengi
      exportBackgroundColor: Colors.transparent,
      // Çizgi bitince geri al / temizle düğmeleri etkinleşsin
      onDrawEnd: () {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ScratchpadOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isVisible) return const SizedBox.shrink();

    final buttonStyle = TextButton.styleFrom(
      foregroundColor: Colors.white,
      disabledForegroundColor: Colors.white54,
    );
    return Positioned.fill(
      child: Container(
        color: Colors.black87,
        child: SafeArea(
          child: Column(
            children: [
              // Üst Araç Çubuğu
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        children: [
                          TextButton.icon(
                            style: buttonStyle,
                            onPressed: _controller.canUndo ? () => setState(_controller.undo) : null,
                            icon: const Icon(Icons.undo),
                            label: const Text('Geri al'),
                          ),
                          TextButton.icon(
                            style: buttonStyle,
                            onPressed: _controller.isNotEmpty ? () => setState(_controller.clear) : null,
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Temizle'),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Kapat', // ekran okuyucu da düğmeyi böyle duyurur
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close, color: Colors.white, size: 28),
                    ),
                  ],
                ),
              ),
              // Çizim Alanı
              Expanded(
                child: Signature(
                  controller: _controller,
                  backgroundColor: Colors.transparent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
