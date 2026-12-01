import 'package:flutter/services.dart';

/// Cihaz durumu (MainActivity.kt'deki "zen/device" kanalı)
class DeviceState {
  DeviceState._();

  static const MethodChannel _channel = MethodChannel('zen/device');

  /// Ekran kapalı ya da kilit ekranı açık mı. Kanal yoksa (iOS, testler) false: odak sayacı
  /// eskisi gibi davranır ve uygulamadan ayrılmak çıkış sayılır.
  static Future<bool> isLocked() async {
    try {
      return await _channel.invokeMethod<bool>('isLocked') ?? false;
    } catch (_) {
      return false;
    }
  }
}
