import 'package:flutter/widgets.dart';

/// Hareket kuralları: kullanıcı sistemde animasyonları kapattıysa (Android: Erişilebilirlik →
/// "Animasyonları kaldır") uygulamadaki animasyonlar atlanır. Flutter'ın Animated* widget'ları
/// bunu kendiliğinden yapmaz; süreleri [motion] üzerinden ver.
///
/// Sonsuz (repeat) animasyon ekleme: dikkat dağıtır, pil harcar ve testlerdeki pumpAndSettle'ı kilitler.
bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// "Animasyonları kaldır" açıksa sıfır, değilse [duration]
Duration motion(BuildContext context, Duration duration) => reduceMotion(context) ? Duration.zero : duration;
