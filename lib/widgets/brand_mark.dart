import 'package:flutter/material.dart';

/// Uygulamanın gerçek logosu (iki kart ve yaprak), [size] boyunda. Açılış ekranındaki görselle aynı
/// dosya; görselin yarısı saydam kenar boşluğu olduğu için iki kat büyük çizilir. Marka yerine
/// Material'ın hazır "spa" simgesi kullanılmaz.
class BrandMark extends StatelessWidget {
  final double size;

  const BrandMark({super.key, required this.size});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final canvas = size * 2;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: OverflowBox(
          maxWidth: canvas,
          maxHeight: canvas,
          child: Image.asset(
            dark ? 'assets/splash_logo_dark.png' : 'assets/splash_logo.png',
            width: canvas,
            height: canvas,
            cacheWidth: (canvas * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 960),
          ),
        ),
      ),
    );
  }
}
