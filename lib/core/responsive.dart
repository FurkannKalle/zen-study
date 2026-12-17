import 'dart:math' as math;

import 'package:flutter/material.dart';

// Telefon (dikey/yatay) ve tablet düzenleri için ortak ölçüler. Eşikler Material 3'ün pencere
// sınıflarıyla aynı: 600 dp altı dar (dikey telefon), 840 dp ve üstü geniş.

/// Dar ve orta pencere arasındaki eşik (dikey telefon / yatay telefon ve tablet)
const double kMediumWidth = 600;

/// Liste ve formların en büyük genişliği: tablette satırlar ve alanlar ekranı boydan boya kaplamasın
const double kContentMaxWidth = 720;

/// Geniş pencerede (yatay telefon, tablet) yüzen SnackBar'ın genişliği
const double kSnackBarWidth = 560;

/// Yatay ve yeterince geniş pencere (yatay telefon, yatay tablet): gezinme çubuğu yana geçer,
/// dikeyde sığmayan sayfalar iki sütuna bölünür
bool isWideLandscape(Size size) => size.width >= kMediumWidth && size.width > size.height;

/// Kısa pencere (yatay telefon): büyük boşluklar ve süslemeler küçültülür
bool isShortHeight(Size size) => size.height < 500;

/// Kayan bir sayfanın iç boşluğu. İçerik ortada en fazla [maxWidth] genişlikte durur, kaydırma ise
/// bütün ekranda çalışır (içeriği bir kutuya sarmak yanlardaki boşlukta kaydırmayı öldürürdü).
/// Yatay telefonda kamera çentiği / gezinme çubuğu tarafındaki güvenli alan da eklenir.
/// [width] sayfanın kendi genişliği (LayoutBuilder): yan gezinme çubuğu varken ekrandan dardır.
EdgeInsets centeredInsets(
  BuildContext context,
  double width, {
  double min = 16,
  double maxWidth = kContentMaxWidth,
  double top = 0,
  double bottom = 0,
}) {
  final safe = MediaQuery.paddingOf(context);
  final side = math.max(0.0, (width - maxWidth) / 2);
  return EdgeInsets.fromLTRB(
    math.max(min + safe.left, side),
    top,
    math.max(min + safe.right, side),
    bottom,
  );
}

/// Kaymayan içeriği (ör. sabit alt düğme) ortalar ve genişliğini sınırlar
class CenteredContent extends StatelessWidget {
  final double maxWidth;
  final Widget child;

  const CenteredContent({super.key, this.maxWidth = kContentMaxWidth, required this.child});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: 1, // yükseklik içerik kadar (ör. Scaffold'un alt düğme yuvasında bütün ekranı kaplamasın)
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        // Sınıra kadar genişler (ör. alttaki düğme yazısı kadar daralmasın)
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}

/// Ortalanmış SingleChildScrollView ([centeredInsets]). [padding]'in yalnızca üst ve alt değeri
/// kullanılır; altta sistem gezinme çubuğunun payı da eklenir (Android 15+ uygulamayı ekranın
/// altına kadar çizer, yan gezinme çubuğunda alt çubuk da yoktur).
class CenteredScrollView extends StatelessWidget {
  final EdgeInsets padding;
  final double min;
  final double maxWidth;
  final Widget child;

  const CenteredScrollView({
    super.key,
    this.padding = EdgeInsets.zero,
    this.min = 16,
    this.maxWidth = kContentMaxWidth,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: centeredInsets(
          context,
          constraints.maxWidth,
          min: min,
          maxWidth: maxWidth,
          top: padding.top,
          bottom: padding.bottom + MediaQuery.paddingOf(context).bottom,
        ),
        child: child,
      ),
    );
  }
}

/// MaterialApp.builder için: geniş pencerede yüzen SnackBar ekranın bir ucundan öbürüne uzanıp
/// yan gezinme çubuğuna ve "Soru ekle" düğmesine binmesin, ortada [kSnackBarWidth] genişlikte dursun.
/// Genişlik temaya sabit yazılamaz (dar telefonda taşar), pencereye göre burada verilir. Theme her
/// zaman sarılır: dönünce ağacın şekli değişip açık sayfalar sıfırlanmasın.
Widget withAdaptiveSnackBars(BuildContext context, Widget? child) {
  final theme = Theme.of(context);
  final wide = MediaQuery.sizeOf(context).width >= kMediumWidth;
  return Theme(
    data: theme.copyWith(
      snackBarTheme: theme.snackBarTheme.copyWith(width: wide ? kSnackBarWidth : null),
    ),
    child: child ?? const SizedBox.shrink(),
  );
}
